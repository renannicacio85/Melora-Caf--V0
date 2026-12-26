-- Pesquisa de degustação: o site grava pela função enviar_pesquisa; a equipe lê em Relatórios, Pesquisas.
create table public.pesquisa_produtos (
  id text primary key check (id ~ '^[a-z0-9-]{2,40}$'),
  nome text not null check (trim(nome) <> ''),
  ativo boolean not null default true,
  criado_em timestamptz not null default now()
);
create table public.pesquisas (
  id uuid primary key default gen_random_uuid(),
  envio uuid not null unique,                       -- gerado no aparelho: tentar de novo não duplica
  produto_id text not null references public.pesquisa_produtos(id),
  notas jsonb not null check (jsonb_typeof(notas) = 'object'),   -- { "sabor": 5, ... } de 1 a 5
  compra smallint not null check (compra between 1 and 3),       -- 1 tô fora, 2 talvez, 3 com certeza
  sugestoes jsonb not null default '{}'::jsonb check (jsonb_typeof(sugestoes) = 'object'),
  nome text,
  cliente_id uuid references public.clientes(id) on delete set null,
  criado_em timestamptz not null default now()
);
create index pesquisas_produto on public.pesquisas (produto_id, criado_em);
create index pesquisas_cliente on public.pesquisas (cliente_id);
alter table public.pesquisa_produtos enable row level security;
alter table public.pesquisas enable row level security;
create policy equipe_tudo on public.pesquisa_produtos for all to authenticated using (eh_equipe()) with check (eh_equipe());
create policy equipe_tudo on public.pesquisas for all to authenticated using (eh_equipe()) with check (eh_equipe());
revoke all on public.pesquisa_produtos, public.pesquisas from anon;

insert into public.pesquisa_produtos (id, nome) values ('cappuccino-classico', 'Cappuccino Clássico');

-- Anônimo é anônimo: não guarda IP nem telefone. Com nome e WhatsApp, a pessoa entra em clientes.
-- Cliente que já existe (mesmo WhatsApp) só é ligado à resposta: o site nunca altera cadastro.
create or replace function public.enviar_pesquisa(payload jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_prod pesquisa_produtos; v_envio uuid; v_notas jsonb := '{}'; v_sug jsonb := '{}'; v_compra int; k text; t text;
  v_nome text := nullif(left(trim(coalesce(payload->>'nome', '')), 80), ''); v_tel text := fid_tel(payload->>'tel'); v_cli uuid;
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
  insert into pesquisas (envio, produto_id, notas, compra, sugestoes, nome, cliente_id)
  values (v_envio, v_prod.id, v_notas, v_compra, v_sug, v_nome, v_cli) on conflict (envio) do nothing;
  return true;
end $$;
revoke all on function public.enviar_pesquisa(jsonb) from public;
grant execute on function public.enviar_pesquisa(jsonb) to anon, authenticated;
