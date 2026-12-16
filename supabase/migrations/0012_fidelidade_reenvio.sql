-- Fidelidade: se o cliente volta da tela do Pix, edita a sacola e envia de novo com o mesmo cupom,
-- o pedido anterior (mesmo WhatsApp, Pix ainda pendente, menos de 2 h) é cancelado e o cupom passa para o novo.

create or replace function public.criar_pedido_site(payload jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_id uuid; v_total numeric := 0; v_frete numeric := 0; v_desc numeric := 0; v_cod text; r record; v_qtd int;
  v_ent text := coalesce(payload->>'entrega','app'); v_tel text := fid_tel(payload->>'tel');
  v_cupom text := fid_norm_cod(payload->>'cupom'); v_cup cupons_fidelidade;
begin
  if coalesce(trim(payload->>'nome'),'') = '' then raise exception 'nome obrigatório'; end if;
  if jsonb_array_length(coalesce(payload->'itens','[]')) = 0 then raise exception 'pedido vazio'; end if;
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
  for r in select p.*, (x->>1)::int as q from jsonb_array_elements(payload->'itens') x
           join produtos p on p.site_slug = x->>0 and p.ativo loop
    v_qtd := least(greatest(r.q,1),50);
    insert into pedido_itens (pedido_id, produto_id, qtd, preco, canela)
    values (v_id, r.id, v_qtd, r.preco, case when r.kit is not null then r.kit/2 else 0 end);
    v_total := v_total + v_qtd * r.preco;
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
      -- O cliente voltou da tela do Pix e editou o pedido: o anterior (mesmo WhatsApp, sem pagamento, < 2 h) é substituído.
      if exists (select 1 from pedidos o where o.id = v_cup.pedido_id and o.origem = 'site' and o.status = 'novo'
                 and o.pagamento_status = 'pendente' and o.tel = v_tel and o.criado_em > now() - interval '2 hours') then
        update pedidos set status = 'cancelado', obs = left(concat_ws(' · ', 'Substituído pelo pedido ' || v_cod, nullif(obs,'')), 500)
        where id = v_cup.pedido_id;                       -- o gatilho devolve o cupom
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
end $$;
