-- 0016: acessórios na sacola do site (pagos no mesmo Pix dos cafés).
-- Item de pedido passa a ser café (produto_id) OU acessório (acessorio_id + cor).
-- Estoque por cor (acessorios.cores[].qtd) baixa no pedido e volta se o pedido for cancelado.

alter table public.pedido_itens alter column produto_id drop not null;
alter table public.pedido_itens add column if not exists acessorio_id text references public.acessorios(id);
alter table public.pedido_itens add column if not exists cor text;
alter table public.pedido_itens drop constraint if exists pedido_itens_um_item;
alter table public.pedido_itens add constraint pedido_itens_um_item
  check ((produto_id is null) <> (acessorio_id is null));

-- muda a quantidade de uma cor (d negativo = baixa). Interna: só as funções abaixo chamam.
create or replace function public.acc_estoque(p_id text, p_cor text, d int)
returns void language sql security definer set search_path = public as $$
  update acessorios set cores = (
    select coalesce(jsonb_agg(case when c->>'nome' = p_cor
      then jsonb_set(c, '{qtd}', to_jsonb(greatest(coalesce((c->>'qtd')::int,0) + d, 0))) else c end order by o), '[]')
    from jsonb_array_elements(cores) with ordinality as t(c, o))
  where id = p_id;
$$;
revoke all on function public.acc_estoque(text, text, int) from public, anon, authenticated;

-- pedido cancelado devolve o estoque das cores
create or replace function public.acc_devolve_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  if new.status = 'cancelado' and old.status is distinct from 'cancelado' then
    for r in select acessorio_id, cor, qtd from pedido_itens where pedido_id = new.id and acessorio_id is not null and cor is not null loop
      perform acc_estoque(r.acessorio_id, r.cor, r.qtd);
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists acc_devolve_estoque on public.pedidos;
create trigger acc_devolve_estoque after update of status on public.pedidos
  for each row execute function public.acc_devolve_estoque();

-- criar_pedido_site: igual à 0012/0013, mais payload.acess = [[id, qtd, cor], ...]
create or replace function public.criar_pedido_site(payload jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_id uuid; v_total numeric := 0; v_frete numeric := 0; v_desc numeric := 0; v_cod text; r record; v_qtd int;
  v_ent text := coalesce(payload->>'entrega','app'); v_tel text := fid_tel(payload->>'tel');
  v_cupom text := fid_norm_cod(payload->>'cupom'); v_cup cupons_fidelidade;
  v_ac jsonb; a acessorios; v_cor text; v_tem int;
begin
  if coalesce(trim(payload->>'nome'),'') = '' then raise exception 'nome obrigatório'; end if;
  if jsonb_array_length(coalesce(payload->'itens','[]')) + jsonb_array_length(coalesce(payload->'acess','[]')) = 0 then raise exception 'pedido vazio'; end if;
  if v_ent not in ('app','norte','sul') then raise exception 'entrega inválida'; end if;
  if nullif(trim(payload->>'cupom'),'') is not null and v_cupom is null then raise exception 'Cupom inválido'; end if;
  v_cod := coalesce(nullif(payload->>'codigo',''), 'MEL'||upper(substr(md5(random()::text),1,6)));
  if exists (select 1 from pedidos where codigo = v_cod) then
    return (select jsonb_build_object('codigo',codigo,'total',total-desconto+frete,'desconto',desconto,'entrega',data_entrega) from pedidos where codigo = v_cod);
  end if;
  insert into pedidos (codigo, origem, cliente_nome, tel, entrega_tipo, endereco, coleta, turno, obs, status, preenchido_por, data_encomenda)
  values (v_cod, 'site', left(payload->>'nome',80), v_tel, v_ent, left(payload->>'endereco',200), left(payload->>'coleta',120),
          left(payload->>'turno',40), left(payload->>'obs',500), 'novo', 'Site', (now() at time zone 'America/Recife')::date)
  returning id into v_id;
  for r in select p.*, (x->>1)::int as q from jsonb_array_elements(coalesce(payload->'itens','[]')) x
           join produtos p on p.site_slug = x->>0 and p.ativo loop
    v_qtd := least(greatest(r.q,1),50);
    insert into pedido_itens (pedido_id, produto_id, qtd, preco, canela)
    values (v_id, r.id, v_qtd, r.preco, case when r.kit is not null then r.kit/2 else 0 end);
    v_total := v_total + v_qtd * r.preco;
  end loop;

  -- acessórios: só "à venda", com preço; se tem cores, a cor é obrigatória e precisa ter estoque
  for v_ac in select * from jsonb_array_elements(coalesce(payload->'acess','[]')) loop
    select * into a from acessorios where id = v_ac->>0 and status = 'a_venda' and preco > 0 for update;
    if not found then raise exception 'Acessório indisponível. Atualize a página.'; end if;
    v_qtd := least(greatest(coalesce((v_ac->>1)::int,1),1),50);
    v_cor := nullif(trim(v_ac->>2),'');
    if jsonb_array_length(a.cores) > 0 then
      select coalesce((c->>'qtd')::int,0) into v_tem from jsonb_array_elements(a.cores) c where c->>'nome' = v_cor;
      if v_cor is null or v_tem is null then raise exception 'Escolha a cor de %', a.nome; end if;
      if v_tem < v_qtd then
        raise exception '% na cor %: só % em estoque', a.nome, v_cor, v_tem;
      end if;
      perform acc_estoque(a.id, v_cor, -v_qtd);
    else
      v_cor := null;
    end if;
    insert into pedido_itens (pedido_id, acessorio_id, cor, qtd, preco) values (v_id, a.id, v_cor, v_qtd, a.preco);
    v_total := v_total + v_qtd * a.preco;
  end loop;

  if v_total = 0 then raise exception 'produtos inválidos'; end if;
  if v_ent in ('norte','sul') then
    if v_total < 30 then raise exception 'pedido mínimo de R$ 30 para Entrega Melora'; end if;
    v_frete := 2;
  end if;

  if v_cupom is not null then
    select * into v_cup from cupons_fidelidade where codigo = v_cupom for update;
    if not found or v_tel is null or v_cup.tel <> v_tel then raise exception 'Cupom inválido para este WhatsApp'; end if;
    if v_cup.status = 'usado' then
      if exists (select 1 from pedidos o where o.id = v_cup.pedido_id and o.origem = 'site' and o.status = 'novo'
                 and o.pagamento_status = 'pendente' and o.tel = v_tel and o.criado_em > now() - interval '2 hours') then
        update pedidos set status = 'cancelado', obs = left(concat_ws(' · ', 'Substituído pelo pedido ' || v_cod, nullif(obs,'')), 500)
        where id = v_cup.pedido_id;
        select * into v_cup from cupons_fidelidade where id = v_cup.id;
      else
        raise exception 'Este cupom já foi usado';
      end if;
    end if;
    if v_cup.status <> 'ativo' or v_cup.expira_em <= now() then raise exception 'Este cupom não está mais válido'; end if;
    if v_total < v_cup.minimo then
      raise exception 'O cupom vale para compras a partir de R$ %', replace(to_char(v_cup.minimo, 'FM999990.00'), '.', ',');
    end if;
    v_desc := round(v_total * v_cup.desconto_pct / 100, 2);
    update cupons_fidelidade set status = 'usado', usado_em = now(), pedido_id = v_id where id = v_cup.id;
  end if;

  update pedidos set total = v_total, frete = v_frete, desconto = v_desc, cupom_id = v_cup.id,
    obs = case when v_cup.id is null then obs
               else left(concat_ws(' · ', 'Cupom fidelidade ' || v_cup.codigo || ' (−R$ ' || replace(to_char(v_desc,'FM999990.00'), '.', ',') || ')', nullif(obs,'')), 500) end,
    data_entrega = public.proxima_entrega(v_ent)
  where id = v_id;
  return jsonb_build_object('codigo', v_cod, 'total', v_total - v_desc + v_frete, 'desconto', v_desc, 'entrega', public.proxima_entrega(v_ent));
end $function$;
