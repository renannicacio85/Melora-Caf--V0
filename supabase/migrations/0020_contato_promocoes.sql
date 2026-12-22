-- 0020: telefone e e-mail (opcionais) no pedido do site e autorização para promoções no WhatsApp.
-- A autorização só vale com telefone válido e começa sempre desmarcada; guarda quando foi dada (LGPD).
alter table public.pedidos
  add column if not exists email text,
  add column if not exists aceita_promo boolean not null default false,
  add column if not exists aceita_promo_em timestamptz;

-- criar_pedido_site vira a porta de entrada: chama a função de sempre (agora criar_pedido_base, interna) e completa o contato.
-- Para mudar as regras do pedido, edite criar_pedido_base.
alter function public.criar_pedido_site(jsonb) rename to criar_pedido_base;
revoke all on function public.criar_pedido_base(jsonb) from public, anon, authenticated;

create function public.criar_pedido_site(payload jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_novo boolean; v_r jsonb; v_email text := lower(left(nullif(trim(payload->>'email'), ''), 120));
begin
  if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Confira o e-mail'; end if;
  if nullif(trim(payload->>'tel'), '') is not null and fid_tel(payload->>'tel') is null then raise exception 'Confira o telefone, com DDD'; end if;
  v_novo := not exists (select 1 from pedidos where codigo = nullif(payload->>'codigo', ''));
  v_r := criar_pedido_base(payload);
  if v_novo then   -- repetir o envio nunca troca o contato de um pedido que já existe
    update pedidos set email = v_email,
      aceita_promo = tel is not null and payload->'promo' = 'true'::jsonb,
      aceita_promo_em = case when tel is not null and payload->'promo' = 'true'::jsonb then now() end
    where codigo = v_r->>'codigo';
  end if;
  return v_r;
end $$;
revoke all on function public.criar_pedido_site(jsonb) from public;
grant execute on function public.criar_pedido_site(jsonb) to anon, authenticated;
