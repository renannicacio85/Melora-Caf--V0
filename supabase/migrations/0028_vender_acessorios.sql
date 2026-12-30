-- 0028: acessórios do site também em Vender e nas encomendas do app.
-- O estoque deles é um só, por cor (acessorios.cores[].qtd), o mesmo que o site mostra. Item gravado na venda: {pid, cor, qtd, nome, preco, custo}.

-- troca os itens antigos pelos novos: devolve o que saiu da lista e baixa o que entrou. Só itens com cor mexem no estoque.
create or replace function public.acc_baixa(p_ant jsonb, p_novo jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r record; v_tem int; v_nome text;
begin
  for r in select x.id, x.cor, sum(x.q)::int as q from (
      select i->>'pid' as id, i->>'cor' as cor, (i->>'qtd')::int as q from jsonb_array_elements(coalesce(p_novo, '[]')) i
      union all select i->>'pid', i->>'cor', -(i->>'qtd')::int from jsonb_array_elements(coalesce(p_ant, '[]')) i) x
    where x.cor is not null group by 1, 2 having sum(x.q) <> 0 order by 1, 2 loop
    select nome into v_nome from acessorios where id = r.id for update;
    if not found then continue; end if;
    if r.q > 0 then
      select (c->>'qtd')::int into v_tem from acessorios a cross join lateral jsonb_array_elements(a.cores) c where a.id = r.id and c->>'nome' = r.cor limit 1;
      if coalesce(v_tem, 0) < r.q then raise exception 'Só tem % de % (%) no estoque do site', coalesce(v_tem, 0), v_nome, r.cor; end if;
    end if;
    perform acc_estoque(r.id, r.cor, -r.q);
  end loop;
end $$;
revoke all on function public.acc_baixa(jsonb, jsonb) from public, anon, authenticated;

-- venda lançada no app baixa na hora; a que vem de pedido já baixou no pedido
create or replace function public.acc_venda() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform acc_baixa(case when tg_op <> 'INSERT' and old.pedido_id is null and old.baixa then old.itens end,
                    case when tg_op <> 'DELETE' and new.pedido_id is null and new.baixa then new.itens end);
  return null;
end $$;
revoke all on function public.acc_venda() from public, anon, authenticated;
create trigger acc_venda after insert or update or delete on public.vendas for each row execute function public.acc_venda();

-- pedido cancelado devolve (0016); reaberto baixa de novo
create or replace function public.acc_devolve_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if (new.status = 'cancelado') is distinct from (old.status = 'cancelado') then
    select jsonb_agg(jsonb_build_object('pid', acessorio_id, 'cor', cor, 'qtd', qtd)) into v from pedido_itens where pedido_id = new.id and acessorio_id is not null and cor is not null;
    if new.status = 'cancelado' then perform acc_baixa(v, null); else perform acc_baixa(null, v); end if;
  end if;
  return new;
end $$;

-- igual à 0023, mais os acessórios
create or replace function public.monta_itens(p_itens jsonb, p_ant jsonb default '[]') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare x jsonb; o jsonb; p produtos; a acessorios; v_cor text; v_t int; v_c int; v_n int; v_q int; v_r jsonb := '[]'; v_l jsonb := '[]';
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
    -- acessório: "id|cor" (ou só o id, se não tem cores). O custo é o informado em Custos
    select * into a from acessorios where id = split_part(x->>'pid', '|', 1);
    if found then
      v_cor := nullif(substr(x->>'pid', length(a.id) + 2), '');
      select i into o from jsonb_array_elements(coalesce(p_ant, '[]')) i where i->>'pid' = a.id and i->>'cor' is not distinct from v_cor limit 1;
      if not found then
        o := null;
        if a.status <> 'a_venda' or coalesce(a.preco, 0) <= 0 then raise exception 'Acessório indisponível: %. Atualize a página.', a.nome; end if;
        if jsonb_array_length(a.cores) > 0 and not exists (select 1 from jsonb_array_elements(a.cores) c where c->>'nome' = v_cor) then raise exception 'Escolha a cor de %', a.nome; end if;
      end if;
      v_r := v_r || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('pid', a.id, 'qtd', v_q, 'cor', v_cor, 'nome', a.nome || coalesce(' (' || v_cor || ')', ''),
          'preco', coalesce(case when eh_dono() then round((x->>'preco')::numeric, 2) end, (o->>'preco')::numeric, a.preco)))
        || jsonb_build_object('custo', coalesce(nullif((o->>'custo')::numeric, 0), fin_custo_item(a.id))));
      continue;
    end if;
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

-- igual à 0023, mais os acessórios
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
  select jsonb_agg(jsonb_build_object('pid', coalesce(produto_id, acessorio_id), 'cor', cor, 'qtd', qtd, 'n', n, 'c', case when n is not null then canela end, 'preco', preco, 'custo', custo)) into v_ant from pedido_itens where pedido_id = v_id;
  v_it := monta_itens(p->'itens', v_ant); k := confere_valores(p, v_it);
  if not v_ed then
    insert into pedidos (id, codigo, origem, cliente_nome, status, data_encomenda)
    values (v_id, 'APP' || upper(substr(replace(v_id::text, '-', ''), 1, 7)), 'app', left(trim(p->>'cliente'), 80), 'aberto', least(coalesce((p->>'encomenda')::date, v_hoje), v_hoje));
  end if;
  perform acc_baixa(v_ant, v_it);
  delete from pedido_itens where pedido_id = v_id;
  insert into pedido_itens (pedido_id, produto_id, acessorio_id, cor, qtd, preco, canela, n, custo)
  select v_id, case when a.id is null then i->>'pid' end, a.id, i->>'cor', (i->>'qtd')::int, (i->>'preco')::numeric, coalesce((i->>'c')::int, 0), (i->>'n')::int, coalesce((i->>'custo')::numeric, 0)
  from jsonb_array_elements(v_it) i left join acessorios a on a.id = i->>'pid';
  update pedidos set cliente_nome = left(trim(p->>'cliente'), 80), tel = left(nullif(trim(p->>'tel'), ''), 20), canal = left(p->>'canal', 40),
    preenchido_por = left(trim(p->>'vendedor'), 40), local_estoque = p->>'local', data_entrega = (p->>'entrega')::date, endereco = left(nullif(trim(p->>'endereco'), ''), 200),
    obs = left(nullif(trim(p->>'obs'), ''), 300), total = (k->>'sub')::numeric, desconto = (k->>'desconto')::numeric, frete = (k->>'frete')::numeric, frete_quem = k->>'quem',
    custo = soma_itens(v_it, 'custo'), forma_pagamento = v_forma, pagamento_status = case when v_pago then 'pago' else 'pendente' end,
    pago_em = case when v_pago then coalesce(pago_em, now()) end
    , empresa = left(nullif(trim(p->>'empresa'), ''), 60), data_encomenda = least(coalesce((p->>'encomenda')::date, data_encomenda), v_hoje)
  where id = v_id;
  return (select jsonb_build_object('id', id, 'codigo', codigo) from pedidos where id = v_id);
end $$;
