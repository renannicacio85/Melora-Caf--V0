-- Melora Café · base de dados v1
-- Espelha o app de vendas V2.1 (artefato) para permitir a migração sem perda.
-- Regras: equipe autenticada lê e grava tudo; visitante anônimo (site) só chama as funções públicas.

create extension if not exists pgcrypto;

-- ============ CADASTROS ============
create table public.equipe (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nome text not null,
  papel text not null default 'equipe' check (papel in ('dono','equipe')),
  criado_em timestamptz not null default now()
);

create table public.locais (
  id text primary key,                 -- ex.: 'afogados'
  nome text not null
);

create table public.insumos (
  id text primary key,
  nome text not null,
  unidade text not null default 'un',
  custo_medio numeric(12,4) not null default 0,
  categoria text,
  criado_em timestamptz not null default now()
);

-- Produto pronto (o que fica na prateleira): ex.: moido_trad, drip_can
create table public.skus (
  id text primary key,
  nome text not null,
  unidade text not null default 'un',
  criado_em timestamptz not null default now()
);

-- Ficha técnica: o que consome 1 unidade de sku
create table public.composicao (
  sku_id text references public.skus(id) on delete cascade,
  insumo_id text references public.insumos(id) on delete cascade,
  qtd numeric(12,4) not null check (qtd > 0),
  primary key (sku_id, insumo_id)
);

-- Produto de venda (o que o cliente compra): ex.: p_moido, p_kit5
create table public.produtos (
  id text primary key,
  nome text not null,
  preco numeric(10,2) not null check (preco >= 0),
  ordem int not null default 0,
  kit int,                              -- nº de drips quando é kit
  consome jsonb not null default '{}',  -- {sku_id: qtd}
  extras jsonb not null default '{}',   -- {insumo_id: qtd} (ex.: caixa do kit)
  site_slug text unique,                -- id usado no site (ex.: 'trad-moido')
  ativo boolean not null default true
);

-- Saldo por local (produto pronto ou insumo)
create table public.saldos (
  tipo text not null check (tipo in ('sku','insumo')),
  item_id text not null,
  local_id text not null references public.locais(id),
  qtd numeric(12,4) not null default 0,
  minimo numeric(12,4) not null default 0,
  primary key (tipo, item_id, local_id)
);

create table public.clientes (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  tel text,
  local text,
  obs text,
  origem text not null default 'app',
  criado_em timestamptz not null default now()
);
create index on public.clientes (lower(nome));
create index on public.clientes (right(regexp_replace(coalesce(tel,''),'\D','','g'),8));

-- ============ PEDIDOS / VENDAS ============
create table public.pedidos (
  id uuid primary key default gen_random_uuid(),
  codigo text unique not null,                 -- MELxxxxxx (site) ou gerado no app
  origem text not null default 'app' check (origem in ('site','app')),
  cliente_id uuid references public.clientes(id),
  cliente_nome text not null,
  tel text,
  entrega_tipo text,                           -- app | norte | sul | retirada
  endereco text,
  coleta text,
  turno text,
  data_encomenda date not null default current_date,
  data_entrega date,
  local_estoque text references public.locais(id),
  total numeric(10,2) not null default 0,      -- produtos
  frete numeric(10,2) not null default 0,
  custo numeric(10,2) not null default 0,
  status text not null default 'novo' check (status in ('novo','aberto','entregue','cancelado')),
  pagamento_status text not null default 'pendente' check (pagamento_status in ('pendente','informado','pago')),
  forma_pagamento text,
  pago_em timestamptz,
  preenchido_por text,
  obs text,
  criado_em timestamptz not null default now()
);
create index on public.pedidos (status, data_entrega);

create table public.pedido_itens (
  id bigserial primary key,
  pedido_id uuid not null references public.pedidos(id) on delete cascade,
  produto_id text not null references public.produtos(id),
  qtd int not null check (qtd > 0),
  preco numeric(10,2) not null,
  canela int not null default 0,               -- drips de canela dentro do kit
  custo numeric(12,4) not null default 0
);

create table public.vendas (
  id uuid primary key default gen_random_uuid(),
  legado_id text unique,                       -- id do app antigo (migração)
  data date not null default current_date,
  pedido_id uuid references public.pedidos(id),
  cliente_id uuid references public.clientes(id),
  cliente_nome text,
  canal text,
  vendedor text,
  local_estoque text references public.locais(id),
  itens jsonb not null default '[]',
  total numeric(10,2) not null default 0,
  custo numeric(10,2) not null default 0,
  pago boolean not null default false,
  forma_pagamento text,
  obs text,
  criado_em timestamptz not null default now()
);

create table public.producoes (
  id uuid primary key default gen_random_uuid(),
  legado_id text unique,
  data date not null default current_date,
  sku_id text not null references public.skus(id),
  qtd numeric(12,4) not null,
  local_estoque text references public.locais(id),
  status text not null default 'feita' check (status in ('planejada','feita')),
  obs text,
  criado_em timestamptz not null default now()
);

create table public.compras (
  id uuid primary key default gen_random_uuid(),
  legado_id text unique,
  data date not null default current_date,
  loja text,
  local_estoque text references public.locais(id),
  itens jsonb not null default '[]',
  frete numeric(10,2) not null default 0,
  total numeric(10,2) not null default 0,
  obs text,
  criado_em timestamptz not null default now()
);

create table public.movimentos (
  id bigserial primary key,
  tipo text not null,                          -- venda, producao, compra, contagem, transferencia
  item_tipo text not null check (item_tipo in ('sku','insumo')),
  item_id text not null,
  local_id text not null references public.locais(id),
  qtd numeric(12,4) not null,                  -- + entrada / - saída
  ref text,
  criado_por uuid default auth.uid(),
  criado_em timestamptz not null default now()
);

create table public.feedbacks (
  id bigserial primary key,
  tipo text, sobre text, nota int check (nota between 1 and 5),
  mensagem text not null, nome text, bairro text,
  quer_resposta boolean default false,
  respondido boolean default false,
  criado_em timestamptz not null default now()
);

-- ============ SEGURANÇA (RLS) ============
create or replace function public.eh_equipe() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.equipe where user_id = auth.uid()) $$;

do $$
declare t text;
begin
  foreach t in array array['equipe','locais','insumos','skus','composicao','produtos','saldos','clientes',
    'pedidos','pedido_itens','vendas','producoes','compras','movimentos','feedbacks'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy equipe_tudo on public.%I for all to authenticated using (public.eh_equipe()) with check (public.eh_equipe())', t);
  end loop;
end $$;

-- Vitrine pública: o site lê produtos ativos e preços (só leitura)
create policy vitrine on public.produtos for select to anon using (ativo);

-- ============ FUNÇÕES PÚBLICAS DO SITE ============
-- Cria o pedido com preços do BANCO (o cliente não consegue alterar valores).
-- payload: {codigo, nome, itens:[[site_slug,qtd]], entrega, coleta, endereco, turno, obs}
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
    return (select jsonb_build_object('codigo',codigo,'total',total+frete) from pedidos where codigo = v_cod);
  end if;
  insert into pedidos (codigo, origem, cliente_nome, entrega_tipo, endereco, coleta, turno, obs, status, preenchido_por)
  values (v_cod, 'site', left(payload->>'nome',80), v_ent, left(payload->>'endereco',200), left(payload->>'coleta',120),
          left(payload->>'turno',40), left(payload->>'obs',500), 'novo', 'Site')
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
  update pedidos set total = v_total, frete = v_frete,
    data_entrega = case v_ent when 'norte' then current_date + ((6 - extract(dow from current_date)::int + 7) % 7)
                              when 'sul' then current_date + ((7 - extract(dow from current_date)::int) % 7)
                              else current_date end
  where id = v_id;
  return jsonb_build_object('codigo', v_cod, 'total', v_total + v_frete);
end $$;

-- Cliente avisa que pagou (vira "informado"; só a equipe marca "pago").
create or replace function public.informar_pagamento(p_codigo text)
returns boolean language sql security definer set search_path = public as $$
  update pedidos set pagamento_status = 'informado'
  where codigo = p_codigo and pagamento_status = 'pendente' and criado_em > now() - interval '2 days'
  returning true;
$$;

create or replace function public.enviar_feedback(payload jsonb)
returns boolean language sql security definer set search_path = public as $$
  insert into feedbacks (tipo, sobre, nota, mensagem, nome, bairro, quer_resposta)
  values (left(payload->>'tipo',40), left(payload->>'sobre',60), nullif(payload->>'nota','')::int,
          left(payload->>'mensagem',2000), left(payload->>'nome',80), left(payload->>'bairro',80),
          coalesce((payload->>'quer_resposta')::boolean,false))
  returning true;
$$;

revoke all on function public.criar_pedido_site(jsonb), public.informar_pagamento(text), public.enviar_feedback(jsonb) from public;
grant execute on function public.criar_pedido_site(jsonb), public.informar_pagamento(text), public.enviar_feedback(jsonb) to anon, authenticated;

-- Tempo real para o app de vendas ver pedidos novos na hora
alter publication supabase_realtime add table public.pedidos;
