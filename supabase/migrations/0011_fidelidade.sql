-- Fidelidade via NFC: o cliente aproxima o celular da tag, abre /fidelidade/?t=TOKEN e recebe um cupom
-- individual (10% nos produtos em compras a partir de R$ 30, válido por 30 dias). Regras editáveis no painel.
-- Segurança:
--  * O link da tag tem um token secreto (trocável no painel: o link antigo para de funcionar na hora).
--  * Cupom aleatório (8 caracteres, ~1 trilhão de combinações), preso ao WhatsApp de quem pediu:
--    só vale no pedido feito com o mesmo número. Uso único, gravado no banco junto com o pedido.
--  * Um cupom ativo por WhatsApp e carência entre cupons; limite por IP e por dia; bloqueio após tentativas erradas.
--  * O desconto é calculado no banco (o navegador só mostra a prévia).

-- ============ CONFIGURAÇÃO (uma linha, editada pelo dono no painel) ============
create table if not exists public.fidelidade_config (
  id int primary key default 1 check (id = 1),
  ativo boolean not null default true,
  desconto_pct numeric(5,2) not null default 10 check (desconto_pct > 0 and desconto_pct <= 50),
  minimo numeric(10,2) not null default 30 check (minimo >= 0),
  validade_dias int not null default 30 check (validade_dias between 1 and 365),
  carencia_dias int not null default 30 check (carencia_dias between 0 and 365),
  limite_dia int not null default 50 check (limite_dia between 1 and 1000),
  token text not null default encode(extensions.gen_random_bytes(8), 'hex'),
  titulo text not null default 'Que bom ter você por aqui!',
  texto text not null default 'Você ganhou 10% de desconto na sua próxima compra no site. Informe seu nome e WhatsApp para gerar o seu cupom.',
  atualizado_em timestamptz not null default now()
);
insert into public.fidelidade_config (id) values (1) on conflict (id) do nothing;

-- ============ CUPONS ============
create table if not exists public.cupons_fidelidade (
  id uuid primary key default gen_random_uuid(),
  codigo text unique not null,                       -- XXXX-XXXX
  nome text not null,
  tel text not null,                                 -- só dígitos, DDD + número
  desconto_pct numeric(5,2) not null,                -- regra congelada no momento da emissão
  minimo numeric(10,2) not null,
  status text not null default 'ativo' check (status in ('ativo','usado','cancelado','expirado')),
  expira_em timestamptz not null,
  usado_em timestamptz,
  pedido_id uuid references public.pedidos(id) on delete set null,
  origem text not null default 'nfc',
  ip text,
  criado_em timestamptz not null default now()
);
create unique index if not exists cupons_fid_um_ativo_por_tel on public.cupons_fidelidade (tel) where status = 'ativo';
create index if not exists cupons_fid_criado on public.cupons_fidelidade (criado_em);

-- Tentativas (emissões e códigos errados) para limitar abuso. Só as funções acessam.
create table if not exists public.fidelidade_tentativas (
  id bigserial primary key,
  ip text not null,
  tipo text not null check (tipo in ('emissao','falha')),
  criado_em timestamptz not null default now()
);
create index if not exists fid_tent_ip on public.fidelidade_tentativas (ip, tipo, criado_em);

-- Desconto no pedido: total continua = produtos; valor a receber = total − desconto + frete.
alter table public.pedidos
  add column if not exists desconto numeric(10,2) not null default 0,
  add column if not exists cupom_id uuid references public.cupons_fidelidade(id) on delete set null;

-- ============ RLS ============
alter table public.fidelidade_config enable row level security;
alter table public.cupons_fidelidade enable row level security;
alter table public.fidelidade_tentativas enable row level security;
create policy equipe_le on public.fidelidade_config for select to authenticated using (public.eh_equipe());
create policy dono_grava on public.fidelidade_config for update to authenticated using (public.eh_dono()) with check (public.eh_dono());
create policy equipe_le on public.cupons_fidelidade for select to authenticated using (public.eh_equipe());
create policy dono_grava on public.cupons_fidelidade for update to authenticated using (public.eh_dono()) with check (public.eh_dono());
-- fidelidade_tentativas: sem política (ninguém lê pela API).
revoke all on public.fidelidade_config, public.cupons_fidelidade, public.fidelidade_tentativas from anon;

-- ============ AUXILIARES ============
create or replace function public.fid_tel(p text) returns text language plpgsql immutable as $$
declare d text := regexp_replace(coalesce(p,''), '\D', '', 'g');
begin
  if length(d) in (12,13) and left(d,2) = '55' then d := substr(d,3); end if;
  if length(d) not in (10,11) or left(d,1) = '0' then return null; end if;
  return d;
end $$;

create or replace function public.fid_norm_cod(p text) returns text language plpgsql immutable as $$
declare u text := upper(regexp_replace(coalesce(p,''), '[^A-Za-z0-9]', '', 'g'));
begin
  if length(u) <> 8 then return null; end if;
  return substr(u,1,4) || '-' || substr(u,5,4);
end $$;

create or replace function public.fid_codigo() returns text language plpgsql volatile set search_path = public, extensions as $$
declare a text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ'; b bytea := gen_random_bytes(8); s text := '';
begin
  for i in 0..7 loop
    s := s || substr(a, (get_byte(b,i) % 32) + 1, 1);
    if i = 3 then s := s || '-'; end if;
  end loop;
  return s;
end $$;

create or replace function public.fid_ip() returns text language sql stable as $$
  select left(coalesce(nullif(h->>'cf-connecting-ip',''), nullif(trim(split_part(h->>'x-forwarded-for', ',', 1)),''), 'desconhecido'), 64)
  from (select coalesce(nullif(current_setting('request.headers', true),''), '{}')::json h) x
$$;

-- ============ FUNÇÕES PÚBLICAS (site) ============
-- Página do NFC: confere o token e devolve só o que a página mostra.
create or replace function public.fidelidade_info(p_token text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c fidelidade_config;
begin
  select * into c from fidelidade_config where id = 1;
  if c.token is distinct from p_token then return jsonb_build_object('ok', false, 'motivo', 'link_invalido'); end if;
  if not c.ativo then return jsonb_build_object('ok', false, 'motivo', 'pausado'); end if;
  return jsonb_build_object('ok', true, 'titulo', c.titulo, 'texto', c.texto, 'desconto_pct', c.desconto_pct,
    'minimo', c.minimo, 'validade_dias', c.validade_dias);
end $$;

-- Gera (ou devolve o cupom ativo) para o WhatsApp informado.
create or replace function public.gerar_cupom_fidelidade(p_token text, p_nome text, p_tel text)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  c fidelidade_config; v_tel text := fid_tel(p_tel); v_nome text := left(trim(coalesce(p_nome,'')), 80);
  v_ip text := fid_ip(); v_cup cupons_fidelidade; v_ult timestamptz; v_cod text;
  v_hoje timestamptz := date_trunc('day', now() at time zone 'America/Recife') at time zone 'America/Recife';
begin
  select * into c from fidelidade_config where id = 1;
  if c.token is distinct from p_token then return jsonb_build_object('ok', false, 'motivo', 'link_invalido'); end if;
  if not c.ativo then return jsonb_build_object('ok', false, 'motivo', 'pausado'); end if;
  if length(v_nome) < 2 then return jsonb_build_object('ok', false, 'motivo', 'nome'); end if;
  if v_tel is null then return jsonb_build_object('ok', false, 'motivo', 'tel'); end if;

  -- serializa emissões do mesmo número (evita dois cupons em cliques simultâneos)
  perform pg_advisory_xact_lock(hashtext('fid:' || v_tel));
  update cupons_fidelidade set status = 'expirado' where tel = v_tel and status = 'ativo' and expira_em <= now();

  -- já tem cupom ativo: devolve o mesmo (o código só vale com este WhatsApp)
  select * into v_cup from cupons_fidelidade where tel = v_tel and status = 'ativo';
  if found then
    return jsonb_build_object('ok', true, 'novo', false, 'codigo', v_cup.codigo, 'expira_em', v_cup.expira_em,
      'desconto_pct', v_cup.desconto_pct, 'minimo', v_cup.minimo);
  end if;

  select max(criado_em) into v_ult from cupons_fidelidade where tel = v_tel and status <> 'cancelado';
  if v_ult is not null and v_ult > now() - make_interval(days => c.carencia_dias) then
    return jsonb_build_object('ok', false, 'motivo', 'carencia', 'liberado_em', v_ult + make_interval(days => c.carencia_dias));
  end if;
  if (select count(*) from fidelidade_tentativas where ip = v_ip and tipo = 'emissao' and criado_em > now() - interval '1 day') >= 3 then
    return jsonb_build_object('ok', false, 'motivo', 'limite_ip');
  end if;
  if (select count(*) from cupons_fidelidade where criado_em >= v_hoje) >= c.limite_dia then
    return jsonb_build_object('ok', false, 'motivo', 'limite_dia');
  end if;

  loop
    v_cod := fid_codigo();
    exit when not exists (select 1 from cupons_fidelidade where codigo = v_cod);
  end loop;
  insert into cupons_fidelidade (codigo, nome, tel, desconto_pct, minimo, expira_em, ip)
  values (v_cod, v_nome, v_tel, c.desconto_pct, c.minimo, now() + make_interval(days => c.validade_dias), v_ip)
  returning * into v_cup;
  insert into fidelidade_tentativas (ip, tipo) values (v_ip, 'emissao');
  return jsonb_build_object('ok', true, 'novo', true, 'codigo', v_cup.codigo, 'expira_em', v_cup.expira_em,
    'desconto_pct', v_cup.desconto_pct, 'minimo', v_cup.minimo);
end $$;

-- Checkout: confere código + WhatsApp antes de enviar o pedido (prévia do desconto).
create or replace function public.validar_cupom_fidelidade(p_codigo text, p_tel text)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v_ip text := fid_ip(); v_cup cupons_fidelidade; v_cod text := fid_norm_cod(p_codigo); v_tel text := fid_tel(p_tel);
begin
  if (select count(*) from fidelidade_tentativas where ip = v_ip and tipo = 'falha' and criado_em > now() - interval '1 hour') >= 8 then
    return jsonb_build_object('ok', false, 'motivo', 'bloqueado');
  end if;
  select * into v_cup from cupons_fidelidade where codigo = v_cod;
  if not found or v_tel is null or v_cup.tel <> v_tel then
    insert into fidelidade_tentativas (ip, tipo) values (v_ip, 'falha');
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;
  if v_cup.status = 'usado' then return jsonb_build_object('ok', false, 'motivo', 'usado'); end if;
  if v_cup.status = 'cancelado' then return jsonb_build_object('ok', false, 'motivo', 'cancelado'); end if;
  if v_cup.status = 'expirado' or v_cup.expira_em <= now() then return jsonb_build_object('ok', false, 'motivo', 'expirado'); end if;
  return jsonb_build_object('ok', true, 'codigo', v_cup.codigo, 'desconto_pct', v_cup.desconto_pct, 'minimo', v_cup.minimo, 'expira_em', v_cup.expira_em);
end $$;

-- ============ PEDIDO DO SITE (agora com WhatsApp e cupom) ============
-- payload: {codigo, nome, tel, cupom, itens:[[site_slug,qtd]], entrega, coleta, endereco, turno, obs}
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
    if v_cup.status = 'usado' then raise exception 'Este cupom já foi usado'; end if;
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

-- Pedido cancelado devolve o cupom (se ainda estiver no prazo).
create or replace function public.fid_devolve_cupom() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'cancelado' and old.status <> 'cancelado' and new.cupom_id is not null then
    update cupons_fidelidade set status = case when expira_em > now() then 'ativo' else 'expirado' end, usado_em = null, pedido_id = null
    where id = new.cupom_id and status = 'usado'
      and not exists (select 1 from cupons_fidelidade o where o.tel = cupons_fidelidade.tel and o.status = 'ativo');
  end if;
  return new;
end $$;
drop trigger if exists fid_devolve_cupom on public.pedidos;
create trigger fid_devolve_cupom after update of status on public.pedidos for each row execute function public.fid_devolve_cupom();

-- ============ PERMISSÕES ============
revoke all on function public.fid_tel(text), public.fid_norm_cod(text), public.fid_codigo(), public.fid_ip(),
  public.fid_devolve_cupom() from public, anon, authenticated;
revoke all on function public.fidelidade_info(text), public.gerar_cupom_fidelidade(text,text,text),
  public.validar_cupom_fidelidade(text,text) from public;
grant execute on function public.fidelidade_info(text), public.gerar_cupom_fidelidade(text,text,text),
  public.validar_cupom_fidelidade(text,text) to anon, authenticated;
