-- 0023: MELORA APP. Tudo o que ainda vivia só no app antigo passa a ter regra no banco:
-- produção (com blend), compras (custo médio), insumos com saldo, clientes, listas e edição das vendas antigas.
-- Todo estoque continua por referência em movimentos: repetir uma operação nunca baixa duas vezes.

-- ============ COLUNAS E TABELAS ============
alter table public.insumos add column if not exists minimo numeric(12,4) not null default 0 check (minimo >= 0),
  add column if not exists fornecedor text, add column if not exists ultimo_custo numeric(14,6);
alter table public.skus add column if not exists ativo boolean not null default true;
alter table public.locais add column if not exists ativo boolean not null default true;
alter table public.vendas add column if not exists empresa text,         -- onde o cliente trabalha ou compra
  add column if not exists editado_em timestamptz;                       -- editada aqui: a cópia do app antigo não sobrescreve
alter table public.pedidos add column if not exists empresa text;
alter table public.movimentos add column if not exists obs text;
alter table public.producoes add column if not exists responsavel text, add column if not exists lote text, add column if not exists blend text,
  add column if not exists consumo jsonb,                                -- insumos de 1 unidade deste lote; null = usar a composição
  add column if not exists custo_un numeric(14,4);
alter table public.compras add column if not exists taxas numeric(10,2) not null default 0, add column if not exists desconto numeric(10,2) not null default 0,
  add column if not exists comprador text, add column if not exists editado_em timestamptz;
-- compras anteriores já estão dentro do saldo trazido do app antigo
alter table public.compras add column if not exists baixa boolean not null default false;
alter table public.compras alter column baixa set default true;

create table public.listas (
  tipo text not null check (tipo in ('equipe','canal','pag','categoria','objetivo','unidade')),
  nome text not null check (trim(nome) <> '' and length(nome) <= 40),
  ordem int not null default 0,
  primary key (tipo, nome)
);
create table public.v2_apagados (legado_id text primary key);            -- apagado aqui: a cópia do app antigo não traz de volta
alter table public.listas enable row level security;
alter table public.v2_apagados enable row level security;
revoke all on public.listas, public.v2_apagados from anon;
grant select, insert, update, delete on public.listas, public.v2_apagados to authenticated;
create policy equipe_le on public.listas for select to authenticated using (public.eh_equipe());
create policy dono_grava on public.listas for all to authenticated using (public.eh_dono()) with check (public.eh_dono());
create policy so_dono on public.v2_apagados for all to authenticated using (public.eh_dono()) with check (public.eh_dono());
insert into public.listas (tipo, nome, ordem) select t.tipo, n.nome, n.ord from (values
  ('canal', array['Presencial','WhatsApp','Instagram','Shopee','TikTok Shop','Facebook']),
  ('pag', array['PIX','Dinheiro','Cartão']),
  ('categoria', array['Insumo','Embalagem','Equipamento','Outro']),
  ('objetivo', array['Produto','Desenvolvimento','Outro']),
  ('unidade', array['unid','kg','g','ml'])) t(tipo, nomes) cross join lateral unnest(t.nomes) with ordinality n(nome, ord);

-- ============ ESTOQUE POR REFERÊNCIA (produto pronto e insumo) ============
-- p_quero: [{"t":"sku|insumo","i":id,"l":local,"q":quantidade com sinal}]. Lança só a diferença do que já existe para p_ref.
create or replace function public.estoque_lanca(p_ref text, p_tipo text, p_quero jsonb, p_obs text default null) returns void
language sql security definer set search_path = public as $$
  with dif as (
    select t, i, l, sum(q) as q from (
      select x->>'t' as t, x->>'i' as i, coalesce(x->>'l', (select min(id) from locais)) as l, (x->>'q')::numeric as q from jsonb_array_elements(p_quero) x
      union all select item_tipo, item_id, local_id, -qtd from movimentos where ref = p_ref) u
    group by 1, 2, 3 having sum(q) <> 0
  ), m as (
    insert into movimentos (tipo, item_tipo, item_id, local_id, qtd, ref, obs)
    select coalesce(p_tipo, case when q < 0 then 'venda' else 'estorno' end), t, i, l, q, p_ref, left(p_obs, 120) from dif
    returning item_tipo, item_id, local_id, qtd
  )
  insert into saldos (tipo, item_id, local_id, qtd) select item_tipo, item_id, local_id, qtd from m
  on conflict (tipo, item_id, local_id) do update set qtd = saldos.qtd + excluded.qtd;
$$;

-- venda ou pedido entregue: sai o produto pronto e o que vai junto do kit (extras: caixa, caneca…)
create or replace function public.estoque_ref(p_ref text, p_local text, p_itens jsonb) returns void
language sql security definer set search_path = public as $$
  select estoque_lanca(p_ref, null, (select coalesce(jsonb_agg(jsonb_build_object('t', x.t, 'i', x.id, 'l', p_local, 'q', -x.q)), '[]') from (
    select 'sku' as t, c.sku as id, c.qtd * (i->>'qtd')::numeric as q from jsonb_array_elements(p_itens) i
      cross join lateral consumo_produto(i->>'pid', (i->>'n')::int, (i->>'c')::int) c
    union all
    select 'insumo', e.key, e.value::numeric * (i->>'qtd')::numeric from jsonb_array_elements(p_itens) i
      join produtos p on p.id = i->>'pid' cross join lateral jsonb_each_text(p.extras) e) x));
$$;

drop function public.estoque_mover(text, text, text, numeric, text);
create function public.estoque_mover(p_sku text, p_local text, p_tipo text, p_qtd numeric, p_destino text default null, p_item text default 'sku', p_obs text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_q numeric := p_qtd; v_o text := left(nullif(trim(p_obs), ''), 120);
begin
  if not eh_equipe() then raise exception 'Sem acesso'; end if;
  if p_item is null or p_item not in ('sku','insumo') or not exists (select 1 from skus where id = p_sku and p_item = 'sku' union all select 1 from insumos where id = p_sku and p_item = 'insumo')
    or not exists (select 1 from locais where id = p_local) then raise exception 'Item ou local não encontrado'; end if;
  if p_qtd is null or p_qtd < 0 or p_qtd > 10000000 or (p_qtd = 0 and p_tipo is distinct from 'contagem') then raise exception 'Confira a quantidade'; end if;
  insert into saldos (tipo, item_id, local_id) values (p_item, p_sku, p_local) on conflict do nothing;
  if p_tipo = 'contagem' then
    select p_qtd - qtd into v_q from saldos where tipo = p_item and item_id = p_sku and local_id = p_local for update;
  elsif p_tipo = 'transferencia' then
    if p_destino is null or p_destino = p_local or not exists (select 1 from locais where id = p_destino) then raise exception 'Escolha outro local de destino'; end if;
    insert into movimentos (tipo, item_tipo, item_id, local_id, qtd, obs) values (p_tipo, p_item, p_sku, p_destino, p_qtd, v_o);
    insert into saldos (tipo, item_id, local_id, qtd) values (p_item, p_sku, p_destino, p_qtd)
      on conflict (tipo, item_id, local_id) do update set qtd = saldos.qtd + excluded.qtd;
    v_q := -p_qtd;
  elsif p_tipo is distinct from 'entrada' then raise exception 'Operação inválida';
  end if;
  if v_q = 0 then return; end if;
  insert into movimentos (tipo, item_tipo, item_id, local_id, qtd, obs) values (p_tipo, p_item, p_sku, p_local, v_q, v_o);
  update saldos set qtd = qtd + v_q where tipo = p_item and item_id = p_sku and local_id = p_local;
end $$;

-- ============ PRODUÇÃO ============
-- Ao ficar pronta: o produto entra, os insumos saem e o custo do lote fica gravado com o custo médio daquele dia.
create or replace function public.producao_antes() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'planejada' then
    new.custo_un := null; if new.blend is null then new.consumo := null; end if;
  elsif new.consumo is null or new.custo_un is null then
    new.consumo := coalesce(new.consumo, (select jsonb_object_agg(insumo_id, qtd) from composicao where sku_id = new.sku_id), '{}');
    new.custo_un := (select round(sum(e.value::numeric * i.custo_medio), 4) from jsonb_each_text(new.consumo) e join insumos i on i.id = e.key);
  end if;
  return new;
end $$;
create or replace function public.producao_depois() returns trigger
language plpgsql security definer set search_path = public as $$
declare p producoes := case when tg_op = 'DELETE' then old else new end;
begin
  perform estoque_lanca('producao:' || p.id, case when tg_op = 'DELETE' or p.status = 'planejada' then 'estorno' else 'producao' end,
    case when tg_op = 'DELETE' or p.status = 'planejada' then '[]' else
      jsonb_build_array(jsonb_build_object('t', 'sku', 'i', p.sku_id, 'l', p.local_estoque, 'q', p.qtd))
      || (select coalesce(jsonb_agg(jsonb_build_object('t', 'insumo', 'i', key, 'l', p.local_estoque, 'q', -value::numeric * p.qtd)), '[]') from jsonb_each_text(p.consumo)) end,
    concat_ws(' · ', (select nome from skus where id = p.sku_id), 'lote ' || nullif(p.lote, '')));
  return p;
end $$;
create trigger producao_antes before insert or update on public.producoes for each row execute function public.producao_antes();
create trigger producao_depois after insert or update or delete on public.producoes for each row execute function public.producao_depois();

-- p.blend: {"<insumo da composição>": [{"id": insumo, "pct": 75}, …]} troca aquele insumo pela mistura (tem de somar 100%).
create or replace function public.salvar_producao(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v producoes; v_id uuid := (p->>'id')::uuid; v_ed boolean := coalesce((p->>'editar')::boolean, false); v_q numeric := (p->>'qtd')::numeric;
  v_st text := coalesce(p->>'status', 'feita'); v_c jsonb; v_b text; k text; l jsonb; v_g numeric; v_hoje date := (now() at time zone 'America/Recife')::date;
begin
  if not eh_equipe() then raise exception 'Sem acesso'; end if;
  if v_id is null or (p->>'data')::date is null then raise exception 'Informe a data'; end if;
  if v_q is null or v_q < 1 or v_q > 100000 or v_q <> trunc(v_q) then raise exception 'Confira a quantidade'; end if;
  if v_st not in ('feita','planejada') then raise exception 'Situação inválida'; end if;
  if v_st = 'feita' and (p->>'data')::date > v_hoje then raise exception 'Produção feita não pode ter data futura. Use Planejar.'; end if;
  if not exists (select 1 from skus where id = p->>'sku') or not exists (select 1 from locais where id = p->>'local') then raise exception 'Escolha o produto e o estoque'; end if;
  select * into v from producoes where id = v_id for update;
  if found and not v_ed then return v_id; end if;
  if v_ed and v.id is null then raise exception 'Esta produção não existe mais'; end if;
  if jsonb_typeof(p->'blend') = 'object' and p->'blend' <> '{}' then
    select coalesce(jsonb_object_agg(insumo_id, qtd), '{}') into v_c from composicao where sku_id = p->>'sku';
    for k, l in select * from jsonb_each(p->'blend') loop
      v_g := (v_c->>k)::numeric;
      if v_g is null then raise exception 'O café escolhido não está na composição deste produto'; end if;
      if (select sum((x->>'pct')::numeric) from jsonb_array_elements(l) x) is distinct from 100 or exists (select 1 from jsonb_array_elements(l) x where (x->>'pct')::numeric <= 0) then raise exception 'O blend precisa somar 100%%'; end if;
      if exists (select 1 from jsonb_array_elements(l) x where not exists (select 1 from insumos i where i.id = x->>'id')) then raise exception 'Escolha os cafés do blend'; end if;
      v_c := (v_c - k);
      select v_c || jsonb_object_agg(id, q) into v_c from (select x->>'id' as id, round(sum(v_g * (x->>'pct')::numeric / 100) + coalesce((v_c->>(x->>'id'))::numeric, 0), 4) as q from jsonb_array_elements(l) x group by 1) t;
      v_b := concat_ws(' | ', v_b, (select string_agg(trim(to_char((x->>'pct')::numeric, 'FM990.##'), '.') || '% ' || i.nome, ' + ' order by o) from jsonb_array_elements(l) with ordinality e(x, o) join insumos i on i.id = x->>'id'));
    end loop;
  end if;
  if v_ed and v.sku_id = p->>'sku' and v.status = 'feita' and v_st = 'feita' and v.blend is not distinct from v_b then v_c := v.consumo;   -- mesma receita: o custo do lote não muda
  else v.custo_un := null; end if;
  insert into producoes (id, data, sku_id, qtd, local_estoque, status, responsavel, lote, blend, consumo, custo_un)
  values (v_id, (p->>'data')::date, p->>'sku', v_q, p->>'local', v_st, left(nullif(trim(p->>'responsavel'), ''), 40), left(nullif(trim(p->>'lote'), ''), 60), v_b, v_c, v.custo_un)
  on conflict (id) do update set data = excluded.data, sku_id = excluded.sku_id, qtd = excluded.qtd, local_estoque = excluded.local_estoque, status = excluded.status,
    responsavel = excluded.responsavel, lote = excluded.lote, blend = excluded.blend, consumo = excluded.consumo, custo_un = excluded.custo_un;
  return v_id;
end $$;

-- ============ COMPRAS ============
-- Compra nova: custo médio ponderado com o saldo atual. Editar ou apagar: média de todas as compras do item.
create or replace function public.compra_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
declare k compras := case when tg_op = 'DELETE' then old else new end;
begin
  if not k.baixa then return k; end if;
  if tg_op = 'INSERT' then
    update insumos i set ultimo_custo = x.v / x.u, fornecedor = coalesce(k.loja, i.fornecedor),
      custo_medio = case when i.custo_medio = 0 then x.v / x.u else (x.e * i.custo_medio + x.v) / (x.e + x.u) end
    from (select t.id, sum(t.u) as u, sum(t.v) as v, greatest(0, coalesce((select sum(qtd) from saldos s where s.tipo = 'insumo' and s.item_id = t.id), 0)) as e
          from (select o->>'insumo' as id, (o->>'unidades')::numeric as u, (o->>'custoFinal')::numeric as v from jsonb_array_elements(k.itens) o) t
          where t.id is not null and t.u > 0 group by t.id) x where i.id = x.id;
  end if;
  perform estoque_lanca('compra:' || k.id, case tg_op when 'INSERT' then 'compra' when 'DELETE' then 'estorno' else 'compra corrigida' end,
    case when tg_op = 'DELETE' then '[]' else (select coalesce(jsonb_agg(jsonb_build_object('t', 'insumo', 'i', o->>'insumo', 'l', k.local_estoque, 'q', (o->>'unidades')::numeric)), '[]')
      from jsonb_array_elements(k.itens) o join insumos i on i.id = o->>'insumo' where (o->>'unidades')::numeric > 0) end, concat_ws(' · ', k.codigo, k.loja));
  if tg_op <> 'INSERT' then
    if tg_op = 'UPDATE' and new.itens = old.itens then return k; end if;
    update insumos i set custo_medio = x.v / x.u, ultimo_custo = x.ult
    from (select o->>'insumo' as id, sum((o->>'unidades')::numeric) as u, sum((o->>'custoFinal')::numeric) as v,
            (array_agg((o->>'custoFinal')::numeric / (o->>'unidades')::numeric order by c.data desc, c.criado_em desc))[1] as ult
          from compras c cross join lateral jsonb_array_elements(c.itens) o where (o->>'unidades')::numeric > 0 group by 1) x
    where i.id = x.id and i.id in (
      -- só o insumo que mudou de quantidade ou de valor nesta compra
      select o->>'insumo' from (select 1 as s, e as o from jsonb_array_elements(old.itens) e
        union all select -1, e from jsonb_array_elements(case when tg_op = 'UPDATE' then new.itens else '[]' end) e) y
      group by 1 having abs(sum(s * coalesce((o->>'unidades')::numeric, 0))) > 0.0001 or abs(sum(s * coalesce((o->>'custoFinal')::numeric, 0))) > 0.005);
  end if;
  return k;
end $$;
create trigger compra_mudou after insert or update or delete on public.compras for each row execute function public.compra_mudou();

-- itens: [{"insumo":id ou null,"novo":true,"nome","marca","categoria","objetivo","unidade","qtd","valor","conteudo"}].
-- Frete, taxas e desconto são divididos entre os itens na proporção do preço.
create or replace function public.salvar_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras; v_id uuid := (p->>'id')::uuid; v_ed boolean := coalesce((p->>'editar')::boolean, false); v_hoje date := (now() at time zone 'America/Recife')::date;
  v_data date := (p->>'data')::date; v_f numeric := round(coalesce((p->>'frete')::numeric, 0), 2); v_t numeric := round(coalesce((p->>'taxas')::numeric, 0), 2);
  v_d numeric := round(coalesce((p->>'desconto')::numeric, 0), 2); v_base numeric; v_tot numeric; x jsonb; o int; v_i insumos; v_q numeric; v_v numeric; v_fin numeric; v_un numeric;
  v_ub text; v_fat numeric; v_r jsonb := '[]'; v_cod text; v_n int := jsonb_array_length(coalesce(p->'itens', '[]')); v_sobra numeric;
begin
  if not eh_dono() then raise exception 'Só o dono lança compras'; end if;
  if v_id is null or v_data is null or v_data > v_hoje then raise exception 'Confira a data da compra'; end if;
  if v_f < 0 or v_t < 0 or v_d < 0 then raise exception 'Confira frete, taxas e desconto'; end if;
  if v_n = 0 or v_n > 60 then raise exception 'Preencha pelo menos um item'; end if;
  if not exists (select 1 from locais where id = p->>'local') then raise exception 'Escolha em qual estoque entra'; end if;
  perform pg_advisory_xact_lock(230001);
  select * into v from compras where id = v_id for update;
  if found and not v_ed then return jsonb_build_object('id', v.id, 'codigo', v.codigo, 'total', v.total); end if;
  if v_ed and v.id is null then raise exception 'Esta compra não existe mais'; end if;
  select sum(round((i->>'valor')::numeric, 2)) into v_base from jsonb_array_elements(p->'itens') i;
  v_tot := v_base + v_f + v_t - v_d; v_sobra := v_tot;
  if v_tot is null or v_tot < 0 then raise exception 'O desconto não pode passar do valor da compra'; end if;
  if (p->>'total')::numeric is distinct from v_tot then raise exception 'O total não confere. Atualize a página.'; end if;
  for x, o in select * from jsonb_array_elements(p->'itens') with ordinality loop
    v_q := (x->>'qtd')::numeric; v_v := round((x->>'valor')::numeric, 2); v_i := null;
    if v_q is null or v_q <= 0 or v_v is null or v_v <= 0 then raise exception 'Item %: informe quantidade e preço', o; end if;
    if nullif(trim(x->>'categoria'), '') is null or nullif(trim(x->>'objetivo'), '') is null or nullif(trim(x->>'unidade'), '') is null then raise exception 'Item %: escolha categoria, objetivo e unidade', o; end if;
    v_ub := case lower(x->>'unidade') when 'kg' then 'g' when 'g' then 'g' when 'l' then 'ml' when 'ml' then 'ml' else 'un' end;
    v_fat := case lower(x->>'unidade') when 'kg' then 1000 when 'l' then 1000 when 'g' then 1 when 'ml' then 1 when 'unid' then 1 when 'un' then 1 end;
    if x->>'insumo' is not null then
      select * into v_i from insumos where id = x->>'insumo'; if not found then raise exception 'Item %: insumo não encontrado', o; end if;
    elsif coalesce(trim(x->>'nome'), '') = '' then raise exception 'Item %: dê um nome', o;
    elsif (x->>'novo')::boolean then
      if exists (select 1 from insumos where lower(nome) = lower(trim(x->>'nome'))) then raise exception 'Item %: já existe um insumo com esse nome', o; end if;
      insert into insumos (id, nome, unidade, categoria) values (left(trim(both '_' from regexp_replace(lower(trim(x->>'nome')), '[^a-z0-9]+', '_', 'g')), 28) || '_' || substr(md5(random()::text), 1, 4),
        left(trim(x->>'nome'), 60), v_ub, x->>'categoria') returning * into v_i;
    end if;
    if v_i.id is not null then
      if v_fat is null or v_ub <> v_i.unidade then v_fat := (x->>'conteudo')::numeric; end if;
      if v_fat is null or v_fat <= 0 then raise exception 'Item %: informe quanto vem em cada %', o, x->>'unidade'; end if;
      if v_i.categoria is null then update insumos set categoria = x->>'categoria' where id = v_i.id; end if;
    else v_fat := 1; end if;
    v_un := round(v_q * v_fat, 4);
    v_fin := case when o = v_n then v_sobra else round(v_v + (v_tot - v_base) * v_v / v_base, 2) end; v_sobra := v_sobra - v_fin;   -- o último fica com os centavos
    v_r := v_r || jsonb_build_array(jsonb_build_object('insumo', v_i.id, 'nome', coalesce(v_i.nome, left(trim(x->>'nome'), 60)), 'marca', left(coalesce(trim(x->>'marca'), ''), 60), 'categoria', x->>'categoria',
      'objetivo', x->>'objetivo', 'unidade', x->>'unidade', 'qtd', v_q, 'valor', v_v, 'conteudo', v_fat, 'unidades', v_un, 'un', coalesce(v_i.unidade, x->>'unidade'),
      'custoFinal', v_fin, 'custoUn', round(v_fin / v_un, 6), 'precoUn', round(v_fin / v_q, 4)));
  end loop;
  v_cod := coalesce(v.codigo, 'C' || lpad((select coalesce(max(substring(codigo from '^C(\d+)$')::int), 0) + 1 from compras)::text, 4, '0'));
  insert into compras (id, codigo, data, loja, local_estoque, itens, frete, taxas, desconto, total, comprador, obs, origem_dinheiro, socio_id)
  values (v_id, v_cod, v_data, coalesce(left(nullif(trim(p->>'loja'), ''), 40), 'Não informado'), p->>'local', v_r, v_f, v_t, v_d, v_tot, left(nullif(trim(p->>'comprador'), ''), 40),
    left(nullif(trim(p->>'obs'), ''), 300), nullif(p->>'origem', ''), case when p->>'origem' = 'bolso' then nullif(p->>'socio', '')::uuid end)
  on conflict (id) do update set codigo = excluded.codigo, data = excluded.data, loja = excluded.loja, local_estoque = excluded.local_estoque, itens = excluded.itens, frete = excluded.frete, taxas = excluded.taxas,
    desconto = excluded.desconto, total = excluded.total, comprador = excluded.comprador, obs = excluded.obs, origem_dinheiro = excluded.origem_dinheiro, socio_id = excluded.socio_id, editado_em = now();
  return jsonb_build_object('id', v_id, 'codigo', v_cod, 'total', v_tot);
end $$;

-- ============ CLIENTES: quem compra entra na carteira ============
create or replace function public.cliente_guarda() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_n text := trim(new.cliente_nome); v_t text := right(regexp_replace(coalesce(new.tel, ''), '\D', '', 'g'), 8); v_id uuid;
begin
  if coalesce(v_n, '') = '' or lower(v_n) = 'sem nome' then return new; end if;
  select id into v_id from clientes where (length(v_t) = 8 and right(regexp_replace(coalesce(tel, ''), '\D', '', 'g'), 8) = v_t) or lower(trim(nome)) = lower(v_n)
  order by (lower(trim(nome)) = lower(v_n)) desc limit 1;
  if v_id is null then insert into clientes (nome, tel, local, origem) values (v_n, nullif(new.tel, ''), new.empresa, 'venda');
  else update clientes set tel = coalesce(nullif(tel, ''), nullif(new.tel, '')), local = coalesce(nullif(local, ''), new.empresa)
    where id = v_id and ((coalesce(tel, '') = '' and coalesce(new.tel, '') <> '') or (coalesce(local, '') = '' and new.empresa is not null)); end if;
  return new;
end $$;
create trigger cliente_guarda after insert or update of cliente_nome, tel, empresa on public.vendas for each row execute function public.cliente_guarda();
create trigger cliente_guarda after insert or update of cliente_nome, tel, empresa on public.pedidos for each row when (new.origem = 'app') execute function public.cliente_guarda();

create or replace function public.venda_empresa() returns trigger
language plpgsql security definer set search_path = public as $$
begin new.empresa := (select empresa from pedidos where id = new.pedido_id); return new; end $$;
create trigger venda_empresa before insert or update on public.vendas for each row when (new.pedido_id is not null) execute function public.venda_empresa();

create or replace function public.v2_apagou() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('melora.sync', true), '') <> '1' then insert into v2_apagados values (old.legado_id) on conflict do nothing; end if;
  return old;
end $$;
create trigger v2_apagou after delete on public.vendas for each row when (old.legado_id is not null) execute function public.v2_apagou();
create trigger v2_apagou after delete on public.compras for each row when (old.legado_id is not null) execute function public.v2_apagou();

-- ============ CADASTROS: excluir com segurança ============
-- Devolve 'apagado' ou 'guardado' (já tem histórico: some das listas, mas o passado continua certo).
create or replace function public.apagar_cadastro(p_tipo text, p_id text) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  if not eh_dono() then raise exception 'Só o dono exclui cadastros'; end if;
  if p_tipo = 'insumo' then
    update produtos set extras = extras - p_id where extras ? p_id;
    delete from saldos where tipo = 'insumo' and item_id = p_id;
    delete from insumos where id = p_id;          -- sai também das composições
    return 'apagado';
  elsif p_tipo = 'sku' then
    select string_agg(nome, ', ') into v from produtos where ativo and (consome ? p_id or (kit is not null and p_id in ('drip_trad','drip_can')));
    if v is not null then raise exception 'Ele é usado em: %. Edite ou exclua esses produtos de venda antes.', v; end if;
    if exists (select 1 from producoes where sku_id = p_id) then update skus set ativo = false where id = p_id; return 'guardado'; end if;
    delete from saldos where tipo = 'sku' and item_id = p_id;
    delete from skus where id = p_id; return 'apagado';
  elsif p_tipo = 'produto' then
    if exists (select 1 from vendas where itens @> jsonb_build_array(jsonb_build_object('pid', p_id))) or exists (select 1 from pedido_itens where produto_id = p_id) then
      update produtos set ativo = false where id = p_id; return 'guardado'; end if;
    delete from produtos where id = p_id; return 'apagado';
  elsif p_tipo = 'local' then
    if (select count(*) from locais where ativo) <= 1 then raise exception 'Precisa ficar pelo menos um estoque'; end if;
    select string_agg(distinct coalesce(k.nome, i.nome, s.item_id), ', ') into v from saldos s left join skus k on s.tipo = 'sku' and k.id = s.item_id left join insumos i on s.tipo = 'insumo' and i.id = s.item_id
    where s.local_id = p_id and s.qtd <> 0;
    if v is not null then raise exception 'Este estoque ainda tem saldo em: %. Transfira ou zere antes.', left(v, 200); end if;
    begin
      delete from saldos where local_id = p_id; delete from locais where id = p_id; return 'apagado';
    exception when foreign_key_violation then update locais set ativo = false where id = p_id; return 'guardado'; end;
  end if;
  raise exception 'Cadastro desconhecido';
end $$;

-- ============ VENDER E PEDIDOS (iguais à 0022, mais: vendas antigas e pedidos entregues editáveis, empresa, data da encomenda) ============
-- "preco" no item: só o dono pode combinar um preço diferente da tabela. Mesma regra em app/vendas.js.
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
      v_l := v_l || jsonb_build_array(jsonb_build_object('pid', p.id, 'qtd', 1, 'n', v_n, 'c', v_c, 'preco', x->'preco'));
    else
      if v_t > 0 then v_l := v_l || jsonb_build_array(jsonb_build_object('pid', (select id from produtos where consome = '{"drip_trad":1}' and kit is null order by ordem limit 1), 'qtd', v_t)); end if;
      if v_c > 0 then v_l := v_l || jsonb_build_array(jsonb_build_object('pid', (select id from produtos where consome = '{"drip_can":1}' and kit is null order by ordem limit 1), 'qtd', v_c)); end if;
    end if;
  end loop;
  for x in select * from jsonb_array_elements(v_l) loop
    v_q := (x->>'qtd')::int; v_n := (x->>'n')::int; v_c := (x->>'c')::int;
    if v_q is null or v_q < 1 or v_q > 999 then raise exception 'Confira as quantidades'; end if;
    if (x->>'preco')::numeric not between 0 and 99999 then raise exception 'Confira o preço'; end if;
    select i into o from jsonb_array_elements(coalesce(p_ant, '[]')) i where i->>'pid' = x->>'pid' and (i->>'n')::int is not distinct from v_n limit 1;
    if not found then o := null; end if;
    select * into p from produtos where id = x->>'pid' and (ativo or o is not null);
    if not found or (p.kit is not null and v_n is null) then raise exception 'Produto não encontrado. Atualize a página.'; end if;
    v_r := v_r || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('pid', p.id, 'qtd', v_q, 'n', v_n, 'c', v_c,
        'nome', p.nome || coalesce(' · ' || v_n || ' drips', ''),
        'mix', case when v_n is not null then v_c || ' canela + ' || (v_n - v_c) || ' tradicional' end,
        'preco', coalesce(case when eh_dono() then round((x->>'preco')::numeric, 2) end, (o->>'preco')::numeric, case when v_n is null then p.preco else round(p.preco / p.kit * v_n, 2) end)))
      || jsonb_build_object('custo', coalesce(case when (o->>'c')::int is not distinct from v_c then (o->>'custo')::numeric end, custo_produto(p.id, v_n, v_c))));
  end loop;
  if v_r = '[]' then raise exception 'Escolha pelo menos um produto'; end if;
  return v_r;
end $$;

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
  if v_ed and (v.id is null or v.pedido_id is not null) then raise exception 'Esta venda veio de um pedido: edite o pedido'; end if;
  -- sem "itens" na edição = manter os produtos como estão (vendas antigas têm kits montados de outro jeito)
  v_it := case when v_ed and p->'itens' is null then v.itens else monta_itens(p->'itens', v.itens) end; k := confere_valores(p, v_it);
  insert into vendas (id, data, cliente_nome, tel, canal, vendedor, local_estoque, itens, total, custo, desconto, frete, frete_quem, pago, pago_em, forma_pagamento, obs, empresa, editado_em)
  values (v_id, v_data, left(trim(p->>'cliente'), 80), left(nullif(trim(p->>'tel'), ''), 20), left(p->>'canal', 40), left(trim(p->>'vendedor'), 40), p->>'local', v_it,
          (k->>'total')::numeric, soma_itens(v_it, 'custo'), (k->>'desconto')::numeric, (k->>'frete')::numeric, k->>'quem',
          v_pago, case when v_pago then case when v_ed then coalesce((p->>'pago_em')::date, v.pago_em, v_hoje) else v_data end end,
          case when v_pago then p->>'forma' end, left(nullif(trim(p->>'obs'), ''), 300),
          left(nullif(trim(p->>'empresa'), ''), 60), case when v_ed then now() end)
  on conflict (id) do update set data = excluded.data, cliente_nome = excluded.cliente_nome, tel = excluded.tel, canal = excluded.canal, vendedor = excluded.vendedor,
    local_estoque = excluded.local_estoque, itens = excluded.itens, total = excluded.total, custo = excluded.custo, desconto = excluded.desconto,
    frete = excluded.frete, frete_quem = excluded.frete_quem, pago = excluded.pago, pago_em = excluded.pago_em, forma_pagamento = excluded.forma_pagamento, obs = excluded.obs,
    empresa = excluded.empresa, editado_em = excluded.editado_em;
  return jsonb_build_object('id', v_id, 'total', (k->>'total')::numeric);
end $$;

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
  if v_ed and (v.id is null or v.origem <> 'app' or v.status not in ('aberto','entregue')) then raise exception 'Este pedido não pode mais ser editado'; end if;
  select jsonb_agg(jsonb_build_object('pid', produto_id, 'n', n, 'c', case when n is not null then canela end, 'preco', preco, 'custo', custo)) into v_ant from pedido_itens where pedido_id = v_id;
  v_it := monta_itens(p->'itens', v_ant); k := confere_valores(p, v_it);
  if not v_ed then
    insert into pedidos (id, codigo, origem, cliente_nome, status, data_encomenda)
    values (v_id, 'APP' || upper(substr(replace(v_id::text, '-', ''), 1, 7)), 'app', left(trim(p->>'cliente'), 80), 'aberto', least(coalesce((p->>'encomenda')::date, v_hoje), v_hoje));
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
    , empresa = left(nullif(trim(p->>'empresa'), ''), 60), data_encomenda = least(coalesce((p->>'encomenda')::date, data_encomenda), v_hoje)
  where id = v_id;
  return (select jsonb_build_object('id', id, 'codigo', codigo) from pedidos where id = v_id);
end $$;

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
  perform set_config('melora.sync', '1', true);
  delete from vendas where legado_id = any (v_site);
  update pedidos p set status = 'entregue',
    pagamento_status = case when (x->>'pago')::boolean then 'pago' else p.pagamento_status end,
    pago_em = case when (x->>'pago')::boolean then coalesce(p.pago_em, ((x->>'data') || ' 12:00-03')::timestamptz) else p.pago_em end
  from jsonb_array_elements(p_vendas) x
  where x->>'legado_id' = any (v_site) and (p.codigo = substring(x->>'obs' from 'Site ([A-Z0-9]{4,20})') or p.legado_id = nullif(x->>'pedido_legado',''))
    and (p.status <> 'entregue' or ((x->>'pago')::boolean and p.pagamento_status <> 'pago'));

  insert into vendas (legado_id, data, cliente_nome, tel, canal, vendedor, local_estoque, itens, total, custo, frete, frete_quem,
                      pago, pago_em, forma_pagamento, obs, empresa)
  select x->>'legado_id', (x->>'data')::date, x->>'cliente_nome', nullif(x->>'tel',''), x->>'canal', x->>'vendedor',
         (select id from locais where id = x->>'local_estoque'), coalesce(x->'itens','[]'), (x->>'total')::numeric, (x->>'custo')::numeric,
         coalesce((x->>'frete')::numeric,0), coalesce(x->>'frete_quem','cliente'),
         (x->>'pago')::boolean, case when (x->>'pago')::boolean then (x->>'data')::date end, x->>'forma_pagamento', x->>'obs', nullif(x->>'empresa','')
  from jsonb_array_elements(p_vendas) x
  where x->>'legado_id' <> all (v_site) and x->>'legado_id' not in (select legado_id from v2_apagados)
  on conflict (legado_id) do update set
    data = excluded.data, cliente_nome = excluded.cliente_nome, tel = coalesce(excluded.tel, vendas.tel), canal = excluded.canal,
    vendedor = excluded.vendedor, local_estoque = excluded.local_estoque, itens = excluded.itens, total = excluded.total,
    custo = excluded.custo, frete = excluded.frete, frete_quem = excluded.frete_quem, obs = excluded.obs,
    pago = vendas.recebido_no_app or excluded.pago,
    -- continuava em aberto e agora apareceu paga: entrou hoje
    pago_em = case when vendas.recebido_no_app then vendas.pago_em
                   when not excluded.pago then null
                   when vendas.pago then vendas.pago_em else v_hoje end,
    forma_pagamento = case when vendas.recebido_no_app then vendas.forma_pagamento else excluded.forma_pagamento end,
    empresa = coalesce(excluded.empresa, vendas.empresa)
  where vendas.editado_em is null;
  get diagnostics v_v = row_count;

  insert into compras (legado_id, codigo, data, loja, local_estoque, itens, frete, total)
  select x->>'legado_id', x->>'codigo', (x->>'data')::date, x->>'loja', (select id from locais where id = x->>'local_estoque'),
         coalesce(x->'itens','[]'), coalesce((x->>'frete')::numeric,0), (x->>'total')::numeric
  from jsonb_array_elements(p_compras) x
  where x->>'legado_id' not in (select legado_id from v2_apagados)
  on conflict (legado_id) do update set codigo = excluded.codigo, data = excluded.data, loja = excluded.loja,
    local_estoque = excluded.local_estoque, itens = excluded.itens, frete = excluded.frete, total = excluded.total
  where compras.editado_em is null;
  get diagnostics v_c = row_count;

  if p_remover then
    delete from vendas where legado_id is not null and legado_id not in (select x->>'legado_id' from jsonb_array_elements(p_vendas) x);
    get diagnostics v_rv = row_count;
    delete from compras where legado_id is not null and legado_id not in (select x->>'legado_id' from jsonb_array_elements(p_compras) x);
    get diagnostics v_rc = row_count;
  end if;
  perform set_config('melora.sync', '', true);
  return jsonb_build_object('vendas', v_v, 'compras', v_c, 'do_site', cardinality(v_site), 'vendas_removidas', v_rv, 'compras_removidas', v_rc);
end $$;

revoke all on function public.estoque_lanca(text, text, jsonb, text), public.estoque_ref(text, text, jsonb), public.producao_antes(), public.producao_depois(), public.compra_mudou(),
  public.cliente_guarda(), public.venda_empresa(), public.v2_apagou() from public, anon, authenticated;
revoke all on function public.estoque_mover(text, text, text, numeric, text, text, text), public.salvar_producao(jsonb), public.salvar_compra(jsonb), public.apagar_cadastro(text, text) from public, anon;
grant execute on function public.estoque_mover(text, text, text, numeric, text, text, text), public.salvar_producao(jsonb), public.salvar_compra(jsonb), public.apagar_cadastro(text, text) to authenticated;
