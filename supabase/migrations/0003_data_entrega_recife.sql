-- Data de entrega no fuso do Recife e respeitando o corte (sexta 20h para sábado; sábado 20h para domingo).
create or replace function public.proxima_entrega(p_ent text, p_agora timestamptz default now())
returns date language plpgsql stable as $$
declare
  v_local timestamp := p_agora at time zone 'America/Recife';
  v_dia date := v_local::date;
  v_alvo int := case p_ent when 'norte' then 6 when 'sul' then 0 else null end;
  v_data date;
begin
  if v_alvo is null then return v_dia; end if;
  v_data := v_dia + ((v_alvo - extract(dow from v_dia)::int + 7) % 7);
  if v_local >= (v_data - 1) + time '20:00' then v_data := v_data + 7; end if;
  return v_data;
end $$;

create or replace function public.criar_pedido_site(payload jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_id uuid; v_total numeric := 0; v_frete numeric := 0; v_cod text; r record; v_qtd int;
  v_ent text := coalesce(payload->>'entrega','app');
begin
  if coalesce(trim(payload->>'nome'),'') = '' then raise exception 'nome obrigatório'; end if;
  if jsonb_array_length(coalesce(payload->'itens','[]')) = 0 then raise exception 'pedido vazio'; end if;
  if v_ent not in ('app','norte','sul') then raise exception 'entrega inválida'; end if;
  v_cod := coalesce(nullif(payload->>'codigo',''), 'MEL'||upper(substr(md5(random()::text),1,6)));
  if exists (select 1 from pedidos where codigo = v_cod) then
    return (select jsonb_build_object('codigo',codigo,'total',total+frete,'entrega',data_entrega) from pedidos where codigo = v_cod);
  end if;
  insert into pedidos (codigo, origem, cliente_nome, entrega_tipo, endereco, coleta, turno, obs, status, preenchido_por, data_encomenda)
  values (v_cod, 'site', left(payload->>'nome',80), v_ent, left(payload->>'endereco',200), left(payload->>'coleta',120),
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
  update pedidos set total = v_total, frete = v_frete, data_entrega = public.proxima_entrega(v_ent) where id = v_id;
  return jsonb_build_object('codigo', v_cod, 'total', v_total + v_frete, 'entrega', public.proxima_entrega(v_ent));
end $$;
