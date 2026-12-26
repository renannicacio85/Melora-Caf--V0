-- Cafés: a pessoa diz se provou o pacote ou o drip e, no pacote, como preparou. Cappuccino não tem essa pergunta (fica nulo).
alter table public.pesquisas
  add column formato text check (formato in ('pacote', 'drip')),
  add column preparo text check (preparo in ('pano', 'papel', 'expresso', 'prensa', 'outro')),
  add column preparo_outro text check (length(preparo_outro) <= 60),
  add constraint pesquisas_preparo_pacote check (preparo is null or formato = 'pacote');

create or replace function public.enviar_pesquisa(payload jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_prod pesquisa_produtos; v_envio uuid; v_notas jsonb := '{}'; v_sug jsonb := '{}'; v_compra int; k text; t text;
  v_nome text := nullif(left(trim(coalesce(payload->>'nome', '')), 80), ''); v_tel text := fid_tel(payload->>'tel'); v_cli uuid;
  v_fmt text := payload->>'formato'; v_prep text := payload->>'preparo'; v_outro text;
begin
  if length(payload::text) > 8000 then raise exception 'Resposta grande demais'; end if;
  begin v_envio := (payload->>'envio')::uuid; exception when others then raise exception 'Envio inválido'; end;
  if v_envio is null then raise exception 'Envio inválido'; end if;
  if exists (select 1 from pesquisas where envio = v_envio) then return true; end if;
  select * into v_prod from pesquisa_produtos where id = payload->>'produto' and ativo;
  if not found then raise exception 'Pesquisa encerrada'; end if;
  if jsonb_typeof(payload->'notas') is distinct from 'object' then raise exception 'Notas inválidas'; end if;
  for k, t in select * from jsonb_each_text(payload->'notas') loop
    if k !~ '^[a-z]{2,20}$' or coalesce(t, '') !~ '^[1-5]$' then raise exception 'Notas inválidas'; end if;
    v_notas := v_notas || jsonb_build_object(k, t::int);
  end loop;
  if (select count(*) from jsonb_object_keys(v_notas)) not between 1 and 10 then raise exception 'Notas inválidas'; end if;
  if coalesce(payload->>'compra', '') !~ '^[1-3]$' then raise exception 'Escolha inválida'; end if;
  v_compra := (payload->>'compra')::int;
  if v_fmt not in ('pacote', 'drip') then raise exception 'Escolha inválida'; end if;
  if v_prep not in ('pano', 'papel', 'expresso', 'prensa', 'outro') then raise exception 'Escolha inválida'; end if;
  if v_fmt is distinct from 'pacote' then v_prep := null; end if;   -- drip já vem com o preparo
  if v_prep = 'outro' then v_outro := nullif(left(trim(coalesce(payload->>'preparo_outro', '')), 60), ''); end if;
  if jsonb_typeof(payload->'sugestoes') = 'object' then
    for k, t in select * from jsonb_each_text(payload->'sugestoes') loop
      if k ~ '^[a-z]{2,20}$' and trim(coalesce(t, '')) <> '' then v_sug := v_sug || jsonb_build_object(k, left(trim(t), 300)); end if;
    end loop;
  end if;
  -- trava simples contra enxurrada de respostas falsas
  perform pg_advisory_xact_lock(hashtext('pesquisa:' || v_prod.id));
  if (select count(*) from pesquisas where produto_id = v_prod.id and criado_em > now() - interval '1 day') >= 500 then raise exception 'Limite do dia atingido'; end if;

  if v_nome is not null and v_tel is not null then
    perform pg_advisory_xact_lock(hashtext('cliente:' || v_tel));
    select id into v_cli from clientes where fid_tel(tel) = v_tel order by criado_em limit 1;
    if v_cli is null then
      insert into clientes (nome, tel, obs, origem) values (v_nome, v_tel, 'Veio da pesquisa: ' || v_prod.nome, 'pesquisa') returning id into v_cli;
    end if;
  end if;
  insert into pesquisas (envio, produto_id, notas, compra, sugestoes, nome, cliente_id, formato, preparo, preparo_outro)
  values (v_envio, v_prod.id, v_notas, v_compra, v_sug, v_nome, v_cli, v_fmt, v_prep, v_outro) on conflict (envio) do nothing;
  return true;
end $$;
revoke all on function public.enviar_pesquisa(jsonb) from public;
grant execute on function public.enviar_pesquisa(jsonb) to anon, authenticated;
