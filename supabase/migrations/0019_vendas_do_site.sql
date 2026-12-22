-- 0019: pedido do site vira venda sozinho.
-- Concretizado = pagamento confirmado pela equipe OU pedido entregue (o "já paguei" do cliente não basta).
-- Cancelar ou desfazer a confirmação tira a venda. Pedido com venda_no_v2 não gera venda (já foi digitado no V2.1).
create unique index if not exists vendas_um_por_pedido on public.vendas (pedido_id) where pedido_id is not null;

-- custo informado pelo dono para o que nunca foi vendido no V2.1 (ex.: acessórios). Fica fora de produtos/acessorios, que são públicos.
create table public.fin_custos (
  item text primary key,                       -- id do produto ou do acessório
  custo numeric(12,4) not null check (custo >= 0),
  atualizado_em timestamptz not null default now()
);
alter table public.fin_custos enable row level security;
revoke all on public.fin_custos from anon;
grant select, insert, update, delete on public.fin_custos to authenticated;
create policy so_dono on public.fin_custos for all to authenticated using (public.eh_dono()) with check (public.eh_dono());

-- custo de 1 unidade: o informado; senão, o da última venda do V2.1 (kit só vale com a mesma quantidade de drips). null = não sei
create or replace function public.fin_custo_item(p_item text) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select custo from fin_custos where item = p_item),
    (select (i->>'custo')::numeric from vendas v cross join lateral jsonb_array_elements(v.itens) i
     where v.legado_id is not null and i->>'pid' = p_item and (i->>'custo')::numeric > 0
       and (i->>'n' is null or i->>'n' = (select kit::text from produtos where id = p_item))
     order by v.data desc, v.criado_em desc limit 1));
$$;

create or replace function public.fin_venda_do_pedido(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p pedidos; v_ant jsonb; v_itens jsonb; v_custo numeric; v_dia date;
begin
  select * into p from pedidos where id = p_id;
  if not found or p.origem <> 'site' then return; end if;
  if p.status = 'cancelado' or p.venda_no_v2 or (p.pagamento_status <> 'pago' and p.status <> 'entregue') then
    delete from vendas where pedido_id = p.id and legado_id is null;
    return;
  end if;
  select itens into v_ant from vendas where pedido_id = p.id;
  -- custo já gravado na venda não muda depois
  select jsonb_agg(jsonb_build_object('pid', t.item, 'nome', t.nome, 'qtd', t.qtd, 'preco', t.preco, 'custo', t.custo) order by t.id),
         coalesce(sum(t.qtd * t.custo), 0)
  into v_itens, v_custo
  from (select i.id, coalesce(i.produto_id, i.acessorio_id) as item, i.qtd, i.preco,
          coalesce(pr.nome, a.nome) || coalesce(' (' || i.cor || ')', '') as nome,
          coalesce((select (o->>'custo')::numeric from jsonb_array_elements(coalesce(v_ant, '[]')) o
                    where o->>'pid' = coalesce(i.produto_id, i.acessorio_id) and o->>'custo' is not null limit 1),
                   fin_custo_item(coalesce(i.produto_id, i.acessorio_id))) as custo
        from pedido_itens i left join produtos pr on pr.id = i.produto_id left join acessorios a on a.id = i.acessorio_id
        where i.pedido_id = p.id) t;
  v_dia := (coalesce(p.pago_em, now()) at time zone 'America/Recife')::date;
  insert into vendas (pedido_id, data, cliente_id, cliente_nome, tel, canal, vendedor, local_estoque, itens, total, custo, frete, frete_quem,
                      pago, pago_em, forma_pagamento, obs)
  values (p.id, v_dia, p.cliente_id, p.cliente_nome, p.tel, 'Site', 'Site', p.local_estoque, coalesce(v_itens, '[]'),
          p.total - p.desconto + p.frete, round(v_custo, 2), p.frete, 'cliente',
          p.pagamento_status = 'pago', case when p.pagamento_status = 'pago' then v_dia end, p.forma_pagamento, 'Pedido ' || p.codigo)
  on conflict (pedido_id) where pedido_id is not null do update set
    cliente_nome = excluded.cliente_nome, tel = excluded.tel, itens = excluded.itens, total = excluded.total, custo = excluded.custo,
    frete = excluded.frete, pago = excluded.pago, forma_pagamento = excluded.forma_pagamento,
    pago_em = case when not excluded.pago then null when p.pago_em is null then coalesce(vendas.pago_em, excluded.pago_em) else excluded.pago_em end;
end $$;

create or replace function public.fin_pedido_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin perform fin_venda_do_pedido(new.id); return new; end $$;
create trigger fin_pedido_mudou after update on public.pedidos for each row when (new.origem = 'site')
  execute function public.fin_pedido_mudou();

-- informou um custo que faltava: completa as vendas do site que estavam sem ele
create or replace function public.fin_custo_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform fin_venda_do_pedido(v.pedido_id) from vendas v
  where v.pedido_id is not null and v.legado_id is null
    and v.itens @> jsonb_build_array(jsonb_build_object('pid', new.item, 'custo', null));
  return new;
end $$;
create trigger fin_custo_mudou after insert or update on public.fin_custos for each row execute function public.fin_custo_mudou();

revoke all on function public.fin_custo_item(text), public.fin_venda_do_pedido(uuid), public.fin_pedido_mudou(), public.fin_custo_mudou()
  from public, anon, authenticated;
