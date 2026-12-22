-- 0021: a 0020 recusava pedido com telefone e sem o campo promo (página antiga aberta, com cupom). Sem o campo = não autorizou.
create or replace function public.criar_pedido_site(payload jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_novo boolean; v_r jsonb; v_email text := lower(left(nullif(trim(payload->>'email'), ''), 120));
begin
  if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Confira o e-mail'; end if;
  if nullif(trim(payload->>'tel'), '') is not null and fid_tel(payload->>'tel') is null then raise exception 'Confira o telefone, com DDD'; end if;
  v_novo := not exists (select 1 from pedidos where codigo = nullif(payload->>'codigo', ''));
  v_r := criar_pedido_base(payload);
  if v_novo then   -- repetir o envio nunca troca o contato de um pedido que já existe
    update pedidos set email = v_email,
      aceita_promo = tel is not null and coalesce(payload->'promo' = 'true'::jsonb, false),
      aceita_promo_em = case when tel is not null and coalesce(payload->'promo' = 'true'::jsonb, false) then now() end
    where codigo = v_r->>'codigo';
  end if;
  return v_r;
end $$;
