-- 0022: Vender, Pedidos e Estoque no app V3.
-- Preço, custo e baixa de estoque são calculados aqui, nunca no aparelho.
-- Estoque: cada venda ou pedido entregue tem uma referência em movimentos; ao salvar, editar, desfazer ou apagar,
-- estoque_ref lança só a diferença. Por isso repetir uma operação não baixa duas vezes.

-- ============ PERMISSÕES: a equipe lê a lista de acessos, só o dono muda (antes dava para se promover a dono) ============
drop policy equipe_tudo on public.equipe;
create policy equipe_le on public.equipe for select to authenticated using (public.eh_equipe());
create policy dono_grava on public.equipe for all to authenticated using (public.eh_dono()) with check (public.eh_dono());

-- ============ COLUNAS ============
alter table public.insumos alter column custo_medio type numeric(14,6);   -- custo por grama precisa de mais casas
alter table public.skus add column if not exists ordem int not null default 0, add column if not exists minimo numeric(12,4) not null default 0;
alter table public.pedidos
  add column if not exists legado_id text unique,                    -- encomenda trazida do V2.1
  add column if not exists canal text,
  add column if not exists frete_quem text not null default 'cliente' check (frete_quem in ('cliente','melora'));
alter table public.pedido_itens add column if not exists n int check (n > 0);   -- drips no kit montado (null = tamanho normal do kit)
alter table public.vendas add column if not exists desconto numeric(10,2) not null default 0 check (desconto >= 0);
-- vendas anteriores já estão descontadas no saldo trazido do V2.1: não movimentam o estoque
alter table public.vendas add column if not exists baixa boolean not null default false;
alter table public.vendas alter column baixa set default true;
create index if not exists movimentos_ref on public.movimentos (ref) where ref is not null;

-- ============ CONSUMO E CUSTO ============
-- o que 1 unidade do produto tira da prateleira (kit: p_c drips de canela em p_n)
create or replace function public.consumo_produto(p_pid text, p_n int, p_c int) returns table (sku text, qtd numeric)
language sql stable security definer set search_path = public as $$
  select x.sku, x.qtd from produtos p cross join lateral (
    select e.key as sku, e.value::numeric as qtd from jsonb_each_text(p.consome) e where p.kit is null
    union all select 'drip_can', coalesce(p_c, 0) where p.kit is not null
    union all select 'drip_trad', coalesce(p_n, p.kit) - coalesce(p_c, 0) where p.kit is not null) x
  where p.id = p_pid and x.qtd > 0;
$$;

-- custo pela ficha técnica; sem ficha completa, o informado ou o da última venda. null = não sei
create or replace function public.custo_produto(p_pid text, p_n int, p_c int) returns numeric
language sql stable security definer set search_path = public as $$
  with k as (select c.qtd, (select sum(f.qtd * i.custo_medio) from composicao f join insumos i on i.id = f.insumo_id where f.sku_id = c.sku) as un
             from consumo_produto(p_pid, p_n, p_c) c)
  select round(case when count(*) > 0 and count(*) = count(un) then
      sum(k.qtd * un) + coalesce((select sum(e.value::numeric * i.custo_medio) from produtos p, jsonb_each_text(p.extras) e, insumos i
                                  where p.id = p_pid and i.id = e.key), 0)
    else fin_custo_item(p_pid) end, 4) from k;
$$;

-- ============ ESTOQUE ============
create or replace function public.estoque_ref(p_ref text, p_local text, p_itens jsonb) returns void
language sql security definer set search_path = public as $$
  with quero as (
    select c.sku, coalesce(p_local, (select min(id) from locais)) as local_id, -sum(c.qtd * (i->>'qtd')::numeric) as q
    from jsonb_array_elements(p_itens) i
    cross join lateral consumo_produto(i->>'pid', (i->>'n')::int, (i->>'c')::int) c group by 1, 2
  ), dif as (
    select sku, local_id, sum(q) as q from (
      select * from quero
      union all select item_id, local_id, -qtd from movimentos where ref = p_ref and item_tipo = 'sku') t
    group by 1, 2 having sum(q) <> 0
  ), m as (
    insert into movimentos (tipo, item_tipo, item_id, local_id, qtd, ref)
    select case when q < 0 then 'venda' else 'estorno' end, 'sku', sku, local_id, q, p_ref from dif
    returning item_id, local_id, qtd
  )
  insert into saldos (tipo, item_id, local_id, qtd) select 'sku', item_id, local_id, qtd from m
  on conflict (tipo, item_id, local_id) do update set qtd = saldos.qtd + excluded.qtd;
$$;

create or replace function public.estoque_venda() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.pedido_id is null and old.baixa then perform estoque_ref('venda:' || old.id, old.local_estoque, '[]'); end if;
    return old;
  end if;
  if new.pedido_id is null and new.baixa then perform estoque_ref('venda:' || new.id, new.local_estoque, new.itens); end if;
  return new;
end $$;
create trigger estoque_venda after insert or update or delete on public.vendas for each row execute function public.estoque_venda();

-- Contagem (define o saldo), entrada (soma) ou transferência entre locais.
create or replace function public.estoque_mover(p_sku text, p_local text, p_tipo text, p_qtd numeric, p_destino text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_q numeric := p_qtd;
begin
  if not eh_equipe() then raise exception 'Sem acesso'; end if;
  if not exists (select 1 from skus where id = p_sku) or not exists (select 1 from locais where id = p_local) then raise exception 'Produto ou local não encontrado'; end if;
  if p_qtd is null or p_qtd < 0 or p_qtd > 100000 or (p_qtd = 0 and p_tipo is distinct from 'contagem') then raise exception 'Confira a quantidade'; end if;
  insert into saldos (tipo, item_id, local_id) values ('sku', p_sku, p_local) on conflict do nothing;
  if p_tipo = 'contagem' then
    select p_qtd - qtd into v_q from saldos where tipo = 'sku' and item_id = p_sku and local_id = p_local for update;
  elsif p_tipo = 'transferencia' then
    if p_destino is null or p_destino = p_local or not exists (select 1 from locais where id = p_destino) then raise exception 'Escolha outro local de destino'; end if;
    insert into movimentos (tipo, item_tipo, item_id, local_id, qtd) values (p_tipo, 'sku', p_sku, p_destino, p_qtd);
    insert into saldos (tipo, item_id, local_id, qtd) values ('sku', p_sku, p_destino, p_qtd)
      on conflict (tipo, item_id, local_id) do update set qtd = saldos.qtd + excluded.qtd;
    v_q := -p_qtd;
  elsif p_tipo is distinct from 'entrada' then raise exception 'Operação inválida';
  end if;
  if v_q = 0 then return; end if;
  insert into movimentos (tipo, item_tipo, item_id, local_id, qtd) values (p_tipo, 'sku', p_sku, p_local, v_q);
  update saldos set qtd = qtd + v_q where tipo = 'sku' and item_id = p_sku and local_id = p_local;
end $$;

-- ============ CARRINHO → ITENS ============
-- Entrada: [{"pid":"p_moido","qtd":2}, {"t":3,"c":4}] (t e c = drips tradicionais e de canela, que formam um kit só).
-- Mesma regra em app/vendas.js: a partir do menor kit, cada drip custa o preço por drip do maior kit que couber.
-- p_ant: itens já gravados; ao editar, o preço e o custo deles não mudam.
create or replace function public.monta_itens(p_itens jsonb, p_ant jsonb default '[]') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare x jsonb; o jsonb; p produtos; v_t int; v_c int; v_n int; v_q int; v_r jsonb := '[]'; v_l jsonb := '[]';
begin
  for x in select * from jsonb_array_elements(coalesce(p_itens, '[]')) loop
    if x ? 'pid' then v_l := v_l || jsonb_build_array(x); continue; end if;
    v_t := coalesce((x->>'t')::int, 0); v_c := coalesce((x->>'c')::int, 0); v_n := v_t + v_c;
    if v_t < 0 or v_c < 0 or v_n > 999 then raise exception 'Confira a quantidade de drips'; end if;
    if v_n = 0 then continue; end if;
    select * into p from produtos where kit <= v_n and ativo order by kit desc limit 1;
    if found then
      v_l := v_l || jsonb_build_array(jsonb_build_object('pid', p.id, 'qtd', 1, 'n', v_n, 'c', v_c));
    else
      if v_t > 0 then v_l := v_l || jsonb_build_array(jsonb_build_object('pid', (select id from produtos where consome = '{"drip_trad":1}' and kit is null order by ordem limit 1), 'qtd', v_t)); end if;
      if v_c > 0 then v_l := v_l || jsonb_build_array(jsonb_build_object('pid', (select id from produtos where consome = '{"drip_can":1}' and kit is null order by ordem limit 1), 'qtd', v_c)); end if;
    end if;
  end loop;
  for x in select * from jsonb_array_elements(v_l) loop
    v_q := (x->>'qtd')::int; v_n := (x->>'n')::int; v_c := (x->>'c')::int;
    if v_q is null or v_q < 1 or v_q > 999 then raise exception 'Confira as quantidades'; end if;
    select i into o from jsonb_array_elements(coalesce(p_ant, '[]')) i where i->>'pid' = x->>'pid' and (i->>'n')::int is not distinct from v_n limit 1;
    if not found then o := null; end if;
    select * into p from produtos where id = x->>'pid' and (ativo or o is not null);
    if not found or (p.kit is not null and v_n is null) then raise exception 'Produto não encontrado. Atualize a página.'; end if;
    v_r := v_r || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('pid', p.id, 'qtd', v_q, 'n', v_n, 'c', v_c,
        'nome', p.nome || coalesce(' · ' || v_n || ' drips', ''),
        'mix', case when v_n is not null then v_c || ' canela + ' || (v_n - v_c) || ' tradicional' end,
        'preco', coalesce((o->>'preco')::numeric, case when v_n is null then p.preco else round(p.preco / p.kit * v_n, 2) end)))
      || jsonb_build_object('custo', coalesce(case when (o->>'c')::int is not distinct from v_c then (o->>'custo')::numeric end, custo_produto(p.id, v_n, v_c))));
  end loop;
  if v_r = '[]' then raise exception 'Escolha pelo menos um produto'; end if;
  return v_r;
end $$;

create or replace function public.soma_itens(p_itens jsonb, p_campo text) returns numeric
language sql immutable set search_path = public as $$
  select coalesce(round(sum((i->>'qtd')::numeric * coalesce((i->>p_campo)::numeric, 0)), 2), 0) from jsonb_array_elements(p_itens) i;
$$;

-- confere o que vem do aparelho e devolve produtos, desconto, frete e total
create or replace function public.confere_valores(p jsonb, p_itens jsonb) returns jsonb
language plpgsql immutable set search_path = public as $$
declare v_sub numeric := soma_itens(p_itens, 'preco'); v_d numeric := round(coalesce((p->>'desconto')::numeric, 0), 2);
  v_f numeric := round(coalesce((p->>'frete')::numeric, 0), 2); v_q text := coalesce(p->>'frete_quem', 'cliente'); v_t numeric;
begin
  if v_d < 0 or v_d > v_sub then raise exception 'O desconto não pode passar do valor dos produtos'; end if;
  if v_f < 0 or v_f > 9999 or v_q not in ('cliente','melora') then raise exception 'Confira o frete'; end if;
  v_t := v_sub - v_d + case when v_q = 'cliente' then v_f else 0 end;
  if (p->>'total')::numeric is distinct from v_t then raise exception 'Os preços mudaram. Atualize a página e confira o total.'; end if;
  return jsonb_build_object('sub', v_sub, 'desconto', v_d, 'frete', v_f, 'quem', v_q, 'total', v_t);
end $$;

-- ============ VENDER ============
-- O id vem do aparelho: se a internet cair e o envio se repetir, a venda não duplica.
create or replace function public.salvar_venda(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v vendas; v_it jsonb; k jsonb; v_id uuid := (p->>'id')::uuid; v_hoje date := (now() at time zone 'America/Recife')::date;
  v_data date := (p->>'data')::date; v_pago boolean := coalesce((p->>'pago')::boolean, false); v_ed boolean := coalesce((p->>'editar')::boolean, false);
begin
  if not eh_equipe() then raise exception 'Sem acesso'; end if;
  if v_id is null or v_data is null or v_data > v_hoje then raise exception 'Confira a data da venda'; end if;
  if not exists (select 1 from locais where id = p->>'local') then raise exception 'Escolha de qual estoque saiu'; end if;
  select * into v from vendas where id = v_id for update;
  if found and not v_ed then return jsonb_build_object('id', v.id, 'total', v.total); end if;
  if v_ed and (v.id is null or v.legado_id is not null or v.pedido_id is not null) then raise exception 'Esta venda não pode ser editada aqui'; end if;
  v_it := monta_itens(p->'itens', v.itens); k := confere_valores(p, v_it);
  insert into vendas (id, data, cliente_nome, tel, canal, vendedor, local_estoque, itens, total, custo, desconto, frete, frete_quem, pago, pago_em, forma_pagamento, obs)
  values (v_id, v_data, left(trim(p->>'cliente'), 80), left(nullif(trim(p->>'tel'), ''), 20), left(p->>'canal', 40), left(trim(p->>'vendedor'), 40), p->>'local', v_it,
          (k->>'total')::numeric, soma_itens(v_it, 'custo'), (k->>'desconto')::numeric, (k->>'frete')::numeric, k->>'quem',
          v_pago, case when v_pago then case when v_ed then coalesce(v.pago_em, v_hoje) else v_data end end,
          case when v_pago then p->>'forma' end, left(nullif(trim(p->>'obs'), ''), 300))
  on conflict (id) do update set data = excluded.data, cliente_nome = excluded.cliente_nome, tel = excluded.tel, canal = excluded.canal, vendedor = excluded.vendedor,
    local_estoque = excluded.local_estoque, itens = excluded.itens, total = excluded.total, custo = excluded.custo, desconto = excluded.desconto,
    frete = excluded.frete, frete_quem = excluded.frete_quem, pago = excluded.pago, pago_em = excluded.pago_em, forma_pagamento = excluded.forma_pagamento, obs = excluded.obs;
  return jsonb_build_object('id', v_id, 'total', (k->>'total')::numeric);
end $$;

-- ============ PEDIDOS ============
create or replace function public.salvar_pedido(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v pedidos; v_ant jsonb; v_it jsonb; k jsonb; v_id uuid := (p->>'id')::uuid; v_ed boolean := coalesce((p->>'editar')::boolean, false);
  v_hoje date := (now() at time zone 'America/Recife')::date; v_pago boolean := coalesce((p->>'pago')::boolean, false); v_forma text := nullif(p->>'forma', '');
begin
  if not eh_equipe() then raise exception 'Sem acesso'; end if;
  if v_id is null or coalesce(trim(p->>'cliente'), '') = '' then raise exception 'Informe o nome do cliente'; end if;
  if (p->>'entrega')::date is null then raise exception 'Informe a data de entrega'; end if;
  if not exists (select 1 from locais where id = p->>'local') then raise exception 'Escolha de qual estoque vai sair'; end if;
  if v_forma is not null and v_forma not in ('pix','dinheiro','cartao_entrega','link_cartao') then raise exception 'Forma de pagamento inválida'; end if;
  select * into v from pedidos where id = v_id for update;
  if found and not v_ed then return jsonb_build_object('id', v.id, 'codigo', v.codigo); end if;
  if v_ed and (v.id is null or v.origem <> 'app' or v.status <> 'aberto') then raise exception 'Este pedido não pode mais ser editado'; end if;
  select jsonb_agg(jsonb_build_object('pid', produto_id, 'n', n, 'c', case when n is not null then canela end, 'preco', preco, 'custo', custo)) into v_ant from pedido_itens where pedido_id = v_id;
  v_it := monta_itens(p->'itens', v_ant); k := confere_valores(p, v_it);
  if not v_ed then
    insert into pedidos (id, codigo, origem, cliente_nome, status, data_encomenda)
    values (v_id, 'APP' || upper(substr(replace(v_id::text, '-', ''), 1, 7)), 'app', left(trim(p->>'cliente'), 80), 'aberto', v_hoje);
  end if;
  delete from pedido_itens where pedido_id = v_id;
  insert into pedido_itens (pedido_id, produto_id, qtd, preco, canela, n, custo)
  select v_id, i->>'pid', (i->>'qtd')::int, (i->>'preco')::numeric, coalesce((i->>'c')::int, 0), (i->>'n')::int, coalesce((i->>'custo')::numeric, 0)
  from jsonb_array_elements(v_it) i;
  update pedidos set cliente_nome = left(trim(p->>'cliente'), 80), tel = left(nullif(trim(p->>'tel'), ''), 20), canal = left(p->>'canal', 40),
    preenchido_por = left(trim(p->>'vendedor'), 40), local_estoque = p->>'local', data_entrega = (p->>'entrega')::date, endereco = left(nullif(trim(p->>'endereco'), ''), 200),
    obs = left(nullif(trim(p->>'obs'), ''), 300), total = (k->>'sub')::numeric, desconto = (k->>'desconto')::numeric, frete = (k->>'frete')::numeric, frete_quem = k->>'quem',
    custo = soma_itens(v_it, 'custo'), forma_pagamento = v_forma, pagamento_status = case when v_pago then 'pago' else 'pendente' end,
    pago_em = case when v_pago then coalesce(pago_em, now()) end
  where id = v_id;
  return (select jsonb_build_object('id', id, 'codigo', codigo) from pedidos where id = v_id);
end $$;

-- p_canela: {"<id do item>": drips de canela em cada kit} (o site não pergunta a mistura)
create or replace function public.entregar_pedido(p_id uuid, p_local text, p_canela jsonb default '{}') returns void
language plpgsql security definer set search_path = public as $$
begin
  if not eh_equipe() then raise exception 'Sem acesso'; end if;
  if not exists (select 1 from locais where id = p_local) then raise exception 'Escolha de qual estoque saiu'; end if;
  perform 1 from pedidos where id = p_id and status in ('novo','aberto') for update;
  if not found then raise exception 'Este pedido já foi entregue ou cancelado'; end if;
  if exists (select 1 from pedido_itens i join produtos p on p.id = i.produto_id
             where i.pedido_id = p_id and p.kit is not null and p_canela ? i.id::text and (p_canela->>i.id::text)::int not between 0 and coalesce(i.n, p.kit)) then
    raise exception 'Confira quantos drips são de canela'; end if;
  update pedido_itens i set canela = (p_canela->>i.id::text)::int from produtos p
  where i.pedido_id = p_id and p.id = i.produto_id and p.kit is not null and p_canela ? i.id::text;
  update pedidos set status = 'entregue', local_estoque = p_local where id = p_id;
end $$;

-- Pedido (do site ou encomenda) → venda, quando pago ou entregue; e → baixa de estoque, quando entregue.
create or replace function public.fin_venda_do_pedido(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p pedidos; v_ant jsonb; v_itens jsonb; v_custo numeric; v_dia date;
begin
  select * into p from pedidos where id = p_id;
  if not found then return; end if;
  select itens into v_ant from vendas where pedido_id = p.id;
  -- custo já gravado na venda não muda depois (só se a mistura do kit mudar)
  select coalesce(jsonb_agg(jsonb_build_object('pid', t.item, 'nome', t.nome, 'qtd', t.qtd, 'preco', t.preco, 'custo', t.custo)
           || jsonb_strip_nulls(jsonb_build_object('n', t.n, 'c', t.c, 'mix', t.c || ' canela + ' || (t.n - t.c) || ' tradicional')) order by t.id), '[]'),
         coalesce(sum(t.qtd * t.custo), 0)
  into v_itens, v_custo
  from (select s.*, coalesce((select (o->>'custo')::numeric from jsonb_array_elements(coalesce(v_ant, '[]')) o
                    where o->>'pid' = s.item and o->>'custo' is not null and (o->>'n')::int is not distinct from s.n and (o->>'c')::int is not distinct from s.c limit 1),
                   case when s.produto_id is null then fin_custo_item(s.item) else custo_produto(s.item, s.n, s.c) end) as custo
        from (select i.id, i.produto_id, coalesce(i.produto_id, i.acessorio_id) as item, i.qtd, i.preco,
                case when pr.kit is not null then coalesce(i.n, pr.kit) end as n, case when pr.kit is not null then i.canela end as c,
                coalesce(pr.nome || coalesce(' · ' || i.n || ' drips', ''), a.nome) || coalesce(' (' || i.cor || ')', '') as nome
              from pedido_itens i left join produtos pr on pr.id = i.produto_id left join acessorios a on a.id = i.acessorio_id
              where i.pedido_id = p.id) s) t;
  perform estoque_ref('pedido:' || p.id, p.local_estoque, case when p.status = 'entregue' and not p.venda_no_v2 then v_itens else '[]' end);
  if p.status = 'cancelado' or p.venda_no_v2 or (p.pagamento_status <> 'pago' and p.status <> 'entregue') then
    delete from vendas where pedido_id = p.id and legado_id is null;
    return;
  end if;
  v_dia := (coalesce(p.pago_em, now()) at time zone 'America/Recife')::date;
  insert into vendas (pedido_id, data, cliente_id, cliente_nome, tel, canal, vendedor, local_estoque, itens, total, custo, desconto, frete, frete_quem,
                      pago, pago_em, forma_pagamento, obs)
  values (p.id, v_dia, p.cliente_id, p.cliente_nome, p.tel, case when p.origem = 'site' then 'Site' else coalesce(p.canal, 'Pedido') end,
          case when p.origem = 'site' then 'Site' else p.preenchido_por end, p.local_estoque, v_itens,
          p.total - p.desconto + case when p.frete_quem = 'cliente' then p.frete else 0 end, round(v_custo, 2), p.desconto, p.frete, p.frete_quem,
          p.pagamento_status = 'pago', case when p.pagamento_status = 'pago' then v_dia end, p.forma_pagamento, 'Pedido ' || p.codigo)
  on conflict (pedido_id) where pedido_id is not null do update set
    cliente_nome = excluded.cliente_nome, tel = excluded.tel, canal = excluded.canal, vendedor = excluded.vendedor, local_estoque = excluded.local_estoque,
    itens = excluded.itens, total = excluded.total, custo = excluded.custo, desconto = excluded.desconto,
    frete = excluded.frete, frete_quem = excluded.frete_quem, pago = excluded.pago, forma_pagamento = excluded.forma_pagamento,
    pago_em = case when not excluded.pago then null when p.pago_em is null then coalesce(vendas.pago_em, excluded.pago_em) else excluded.pago_em end;
end $$;
drop trigger fin_pedido_mudou on public.pedidos;
create trigger fin_pedido_mudou after update on public.pedidos for each row execute function public.fin_pedido_mudou();

-- informou um custo que faltava: completa também as vendas lançadas no app
create or replace function public.fin_custo_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform fin_venda_do_pedido(v.pedido_id) from vendas v
  where v.pedido_id is not null and v.legado_id is null
    and v.itens @> jsonb_build_array(jsonb_build_object('pid', new.item, 'custo', null));
  update vendas v set itens = x.itens, custo = soma_itens(x.itens, 'custo')
  from (select w.id, jsonb_agg(case when i->>'pid' = new.item and i->>'custo' is null then i || jsonb_build_object('custo', new.custo) else i end order by ord) as itens
        from vendas w cross join lateral jsonb_array_elements(w.itens) with ordinality e(i, ord)
        where w.pedido_id is null and w.legado_id is null and w.itens @> jsonb_build_array(jsonb_build_object('pid', new.item, 'custo', null)) group by w.id) x
  where v.id = x.id;
  return new;
end $$;

-- ============ ACESSO DA EQUIPE ============
-- O dono cria o usuário no painel do Supabase (Authentication → Users) e libera aqui pelo e-mail.
create or replace function public.equipe_liberar(p_email text, p_nome text) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not eh_dono() then raise exception 'Só o dono libera acesso'; end if;
  if coalesce(trim(p_nome), '') = '' then raise exception 'Informe o nome'; end if;
  select id into v_id from auth.users where lower(email) = lower(trim(p_email));
  if v_id is null then raise exception 'Não há usuário com este e-mail. Crie primeiro no painel do Supabase.'; end if;
  insert into equipe (user_id, nome, papel) values (v_id, left(trim(p_nome), 40), 'equipe') on conflict (user_id) do update set nome = excluded.nome;
end $$;

-- ============ SINCRONIZAÇÃO COM O V2.1 (igual à 0018, mais as encomendas trazidas) ============
create or replace function public.fin_sincronizar_v2(p_vendas jsonb, p_compras jsonb, p_remover boolean default false)
returns jsonb language plpgsql set search_path = public as $$
declare v_hoje date := (now() at time zone 'America/Recife')::date; v_v int; v_c int; v_rv int := 0; v_rc int := 0; v_site text[];
begin
  if not eh_dono() then raise exception 'Só o dono acessa o financeiro'; end if;
  if jsonb_array_length(p_vendas) = 0 or jsonb_array_length(p_compras) = 0 then raise exception 'Arquivo sem vendas ou sem compras'; end if;

  -- pedido do site importado no V2.1 (obs "Site MELxxxx"): a venda daqui já nasce do pedido (0019), então não entra de novo.
  -- O mesmo vale para a encomenda do V2.1 que já foi trazida para cá (legado_id)
  select coalesce(array_agg(x->>'legado_id'), '{}') into v_site
  from jsonb_array_elements(p_vendas) x
  join pedidos p on p.codigo = substring(x->>'obs' from 'Site ([A-Z0-9]{4,20})') or p.legado_id = nullif(x->>'pedido_legado','')
  where (p.origem = 'site' or p.legado_id is not null) and p.status <> 'cancelado' and not p.venda_no_v2;
  delete from vendas where legado_id = any (v_site);
  update pedidos p set status = 'entregue',
    pagamento_status = case when (x->>'pago')::boolean then 'pago' else p.pagamento_status end,
    pago_em = case when (x->>'pago')::boolean then coalesce(p.pago_em, ((x->>'data') || ' 12:00-03')::timestamptz) else p.pago_em end
  from jsonb_array_elements(p_vendas) x
  where x->>'legado_id' = any (v_site) and (p.codigo = substring(x->>'obs' from 'Site ([A-Z0-9]{4,20})') or p.legado_id = nullif(x->>'pedido_legado',''))
    and (p.status <> 'entregue' or ((x->>'pago')::boolean and p.pagamento_status <> 'pago'));

  insert into vendas (legado_id, data, cliente_nome, tel, canal, vendedor, local_estoque, itens, total, custo, frete, frete_quem,
                      pago, pago_em, forma_pagamento, obs)
  select x->>'legado_id', (x->>'data')::date, x->>'cliente_nome', nullif(x->>'tel',''), x->>'canal', x->>'vendedor',
         (select id from locais where id = x->>'local_estoque'), coalesce(x->'itens','[]'), (x->>'total')::numeric, (x->>'custo')::numeric,
         coalesce((x->>'frete')::numeric,0), coalesce(x->>'frete_quem','cliente'),
         (x->>'pago')::boolean, case when (x->>'pago')::boolean then (x->>'data')::date end, x->>'forma_pagamento', x->>'obs'
  from jsonb_array_elements(p_vendas) x
  where x->>'legado_id' <> all (v_site)
  on conflict (legado_id) do update set
    data = excluded.data, cliente_nome = excluded.cliente_nome, tel = coalesce(excluded.tel, vendas.tel), canal = excluded.canal,
    vendedor = excluded.vendedor, local_estoque = excluded.local_estoque, itens = excluded.itens, total = excluded.total,
    custo = excluded.custo, frete = excluded.frete, frete_quem = excluded.frete_quem, obs = excluded.obs,
    pago = vendas.recebido_no_app or excluded.pago,
    -- continuava em aberto e agora apareceu paga: entrou hoje
    pago_em = case when vendas.recebido_no_app then vendas.pago_em
                   when not excluded.pago then null
                   when vendas.pago then vendas.pago_em else v_hoje end,
    forma_pagamento = case when vendas.recebido_no_app then vendas.forma_pagamento else excluded.forma_pagamento end;
  get diagnostics v_v = row_count;

  insert into compras (legado_id, codigo, data, loja, local_estoque, itens, frete, total)
  select x->>'legado_id', x->>'codigo', (x->>'data')::date, x->>'loja', (select id from locais where id = x->>'local_estoque'),
         coalesce(x->'itens','[]'), coalesce((x->>'frete')::numeric,0), (x->>'total')::numeric
  from jsonb_array_elements(p_compras) x
  on conflict (legado_id) do update set codigo = excluded.codigo, data = excluded.data, loja = excluded.loja,
    local_estoque = excluded.local_estoque, itens = excluded.itens, frete = excluded.frete, total = excluded.total;
  get diagnostics v_c = row_count;

  if p_remover then
    delete from vendas where legado_id is not null and legado_id not in (select x->>'legado_id' from jsonb_array_elements(p_vendas) x);
    get diagnostics v_rv = row_count;
    delete from compras where legado_id is not null and legado_id not in (select x->>'legado_id' from jsonb_array_elements(p_compras) x);
    get diagnostics v_rc = row_count;
  end if;
  return jsonb_build_object('vendas', v_v, 'compras', v_c, 'do_site', cardinality(v_site), 'vendas_removidas', v_rv, 'compras_removidas', v_rc);
end $$;

revoke all on function public.consumo_produto(text, int, int), public.custo_produto(text, int, int), public.estoque_ref(text, text, jsonb), public.estoque_venda(),
  public.monta_itens(jsonb, jsonb), public.soma_itens(jsonb, text), public.confere_valores(jsonb, jsonb), public.fin_venda_do_pedido(uuid),
  public.fin_pedido_mudou(), public.fin_custo_mudou() from public, anon, authenticated;
revoke all on function public.estoque_mover(text, text, text, numeric, text), public.salvar_venda(jsonb), public.salvar_pedido(jsonb),
  public.entregar_pedido(uuid, text, jsonb), public.equipe_liberar(text, text) from public, anon;
grant execute on function public.estoque_mover(text, text, text, numeric, text), public.salvar_venda(jsonb), public.salvar_pedido(jsonb),
  public.entregar_pedido(uuid, text, jsonb), public.equipe_liberar(text, text) to authenticated;
