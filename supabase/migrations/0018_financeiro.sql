-- 0018: financeiro do app V3 (só o dono lê e grava as tabelas fin_*).
-- Dinheiro tem duas origens: 'caixa' (da empresa) ou 'bolso' (do sócio, conta como investimento dele).
-- Regra padrão: antes de fin_config.inicio_retiradas toda saída é 'bolso'; depois, 'caixa'. Dá para trocar caso a caso.

-- ============ VENDAS E COMPRAS: o que faltava para o caixa ============
alter table public.vendas
  add column if not exists tel text,
  add column if not exists frete numeric(10,2) not null default 0,
  add column if not exists frete_quem text not null default 'cliente' check (frete_quem in ('cliente','melora')),
  add column if not exists pago_em date,                             -- dia em que o dinheiro entrou
  add column if not exists vence_em date,                            -- data combinada com o cliente
  add column if not exists recebido_no_app boolean not null default false;  -- marcado no V3: a sincronização não desfaz

alter table public.pedidos add column if not exists venda_no_v2 boolean not null default false;  -- pedido do site já digitado à mão no V2.1

create table public.fin_socios (
  id uuid primary key default gen_random_uuid(),
  nome text not null check (trim(nome) <> ''),
  parte numeric(6,2) not null default 1 check (parte >= 0),          -- peso na divisão da parte dos sócios
  ativo boolean not null default true,
  criado_em timestamptz not null default now()
);

alter table public.compras
  add column if not exists codigo text,
  add column if not exists origem_dinheiro text check (origem_dinheiro in ('caixa','bolso')),  -- null = regra padrão pela data
  add column if not exists socio_id uuid references public.fin_socios(id) on delete set null;

-- ============ CONFIGURAÇÃO ============
create table public.fin_config (
  id int primary key default 1 check (id = 1),
  inicio_retiradas date not null default '2027-01-01' check (extract(day from inicio_retiradas) = 1),
  base_divisao text not null default 'lucro' check (base_divisao in ('lucro','recebido')),
  pct_giro numeric(5,2) not null default 40 check (pct_giro >= 0),
  pct_socios numeric(5,2) not null default 30 check (pct_socios >= 0),
  pct_invest numeric(5,2) not null default 30 check (pct_invest >= 0),
  meta_vendas numeric(12,2) not null default 0 check (meta_vendas >= 0),
  saldo_data date,                                                   -- saldo conferido no início deste dia
  saldo_valor numeric(12,2),
  socio_padrao uuid references public.fin_socios(id) on delete set null,
  atualizado_em timestamptz not null default now(),
  constraint fin_pct_soma check (pct_giro + pct_socios + pct_invest = 100),
  constraint fin_saldo_par check ((saldo_data is null) = (saldo_valor is null))
);
insert into public.fin_config (id) values (1);

create table public.fin_categorias (
  id uuid primary key default gen_random_uuid(),
  nome text not null unique check (trim(nome) <> ''),
  natureza text not null default 'variavel' check (natureza in ('fixa','variavel')),
  ativo boolean not null default true
);
insert into public.fin_categorias (nome, natureza) values
  ('Aluguel e espaço','fixa'), ('Energia, água e internet','fixa'), ('Sistemas e assinaturas','fixa'),
  ('Contador e taxas fixas','fixa'), ('Impostos (DAS)','variavel'), ('Anúncios e divulgação','variavel'),
  ('Taxas de cartão e marketplace','variavel'), ('Entregas e combustível','variavel'),
  ('Brindes e amostras','variavel'), ('Manutenção','variavel'), ('Outras despesas','variavel');

-- ============ LANÇAMENTOS ============
create table public.fin_recorrencias (
  id uuid primary key default gen_random_uuid(),
  descricao text not null check (trim(descricao) <> ''),
  categoria_id uuid references public.fin_categorias(id),
  valor numeric(12,2) not null check (valor > 0),
  dia int not null check (dia between 1 and 31),
  inicio date not null,
  fim date,
  ativo boolean not null default true,
  criado_em timestamptz not null default now()
);

create table public.fin_lancamentos (
  id uuid primary key default gen_random_uuid(),
  tipo text not null check (tipo in ('despesa','investimento','aporte','retirada')),
  descricao text not null check (trim(descricao) <> ''),
  categoria_id uuid references public.fin_categorias(id),
  valor numeric(12,2) not null check (valor > 0),
  competencia date not null,                                         -- mês em que conta no resultado
  vencimento date not null,
  pago_em date,                                                      -- null = conta a pagar
  origem_dinheiro text not null default 'caixa' check (origem_dinheiro in ('caixa','bolso')),
  socio_id uuid references public.fin_socios(id),
  recorrencia_id uuid references public.fin_recorrencias(id) on delete set null,
  cancelado boolean not null default false,                          -- apagado de uma série mensal: não volta a ser gerado
  obs text,
  criado_em timestamptz not null default now(),
  constraint fin_socio_obrigatorio check (tipo not in ('aporte','retirada') or socio_id is not null),
  constraint fin_socio_caixa check (tipo not in ('aporte','retirada') or (origem_dinheiro = 'caixa' and pago_em is not null))
);
create unique index fin_lanc_recorrencia on public.fin_lancamentos (recorrencia_id, competencia);
create index on public.fin_lancamentos (competencia);

-- ============ FECHAMENTO DO MÊS (guarda os percentuais daquele mês) ============
create table public.fin_fechamentos (
  mes date primary key check (extract(day from mes) = 1),
  base_divisao text not null,
  resultado numeric(12,2) not null,                                  -- resultado do mês
  prejuizo_anterior numeric(12,2) not null default 0 check (prejuizo_anterior >= 0),
  base numeric(12,2) not null check (base >= 0),                     -- o que foi dividido
  pct_giro numeric(5,2) not null, pct_socios numeric(5,2) not null, pct_invest numeric(5,2) not null,
  giro numeric(12,2) not null, socios numeric(12,2) not null, invest numeric(12,2) not null,
  criado_em timestamptz not null default now(),
  check (pct_giro + pct_socios + pct_invest = 100),
  check (giro + socios + invest = base)
);

-- ============ SEGURANÇA ============
do $$
declare t text;
begin
  foreach t in array array['fin_config','fin_socios','fin_categorias','fin_recorrencias','fin_lancamentos','fin_fechamentos'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('create policy so_dono on public.%I for all to authenticated using (public.eh_dono()) with check (public.eh_dono())', t);
  end loop;
end $$;

-- ============ FUNÇÕES ============
-- Cria as contas mensais que faltam até a data (não repete nem ressuscita as apagadas).
create or replace function public.fin_gerar_recorrentes(p_ate date)
returns int language plpgsql set search_path = public as $$
declare v_n int;
begin
  if not eh_dono() then raise exception 'Só o dono acessa o financeiro'; end if;
  if p_ate > current_date + 400 then raise exception 'Data distante demais'; end if;
  insert into fin_lancamentos (tipo, descricao, categoria_id, valor, competencia, vencimento, origem_dinheiro, socio_id, recorrencia_id)
  select 'despesa', r.descricao, r.categoria_id, r.valor, m::date, v.venc,
         case when v.venc < c.inicio_retiradas then 'bolso' else 'caixa' end,
         case when v.venc < c.inicio_retiradas then c.socio_padrao end, r.id
  from fin_recorrencias r
  cross join fin_config c
  cross join lateral generate_series(date_trunc('month', r.inicio::timestamp), date_trunc('month', least(coalesce(r.fim, p_ate), p_ate)::timestamp), interval '1 month') m
  cross join lateral (select least(m::date + r.dia - 1, (m + interval '1 month')::date - 1) as venc) v
  where r.ativo and v.venc >= r.inicio and (r.fim is null or v.venc <= r.fim)
  on conflict (recorrencia_id, competencia) do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- Sincroniza vendas e compras do app V2.1 enquanto ele estiver em uso (pode rodar quantas vezes quiser).
-- p_remover: apaga daqui o que foi excluído no V2.1.
create or replace function public.fin_sincronizar_v2(p_vendas jsonb, p_compras jsonb, p_remover boolean default false)
returns jsonb language plpgsql set search_path = public as $$
declare v_hoje date := (now() at time zone 'America/Recife')::date; v_v int; v_c int; v_rv int := 0; v_rc int := 0; v_site text[];
begin
  if not eh_dono() then raise exception 'Só o dono acessa o financeiro'; end if;
  if jsonb_array_length(p_vendas) = 0 or jsonb_array_length(p_compras) = 0 then raise exception 'Arquivo sem vendas ou sem compras'; end if;

  -- pedido do site importado no V2.1 (obs "Site MELxxxx"): a venda daqui já nasce do pedido (0019), então não entra de novo
  select coalesce(array_agg(x->>'legado_id'), '{}') into v_site
  from jsonb_array_elements(p_vendas) x join pedidos p on p.codigo = substring(x->>'obs' from 'Site ([A-Z0-9]{4,20})')
  where p.origem = 'site' and p.status <> 'cancelado' and not p.venda_no_v2;
  delete from vendas where legado_id = any (v_site);
  update pedidos p set status = 'entregue',
    pagamento_status = case when (x->>'pago')::boolean then 'pago' else p.pagamento_status end,
    pago_em = case when (x->>'pago')::boolean then coalesce(p.pago_em, ((x->>'data') || ' 12:00-03')::timestamptz) else p.pago_em end
  from jsonb_array_elements(p_vendas) x
  where x->>'legado_id' = any (v_site) and p.codigo = substring(x->>'obs' from 'Site ([A-Z0-9]{4,20})')
    and (p.status <> 'entregue' or ((x->>'pago')::boolean and p.pagamento_status <> 'pago'));

  insert into vendas (legado_id, data, cliente_nome, tel, canal, vendedor, local_estoque, itens, total, custo, frete, frete_quem,
                      pago, pago_em, forma_pagamento, obs)
  select x->>'legado_id', (x->>'data')::date, x->>'cliente_nome', nullif(x->>'tel',''), x->>'canal', x->>'vendedor',
         (select id from locais where id = x->>'local_estoque'), coalesce(x->'itens','[]'), (x->>'total')::numeric, (x->>'custo')::numeric,
         coalesce((x->>'frete')::numeric,0), coalesce(x->>'frete_quem','cliente'),
         (x->>'pago')::boolean, case when (x->>'pago')::boolean then (x->>'data')::date end, x->>'forma_pagamento', x->>'obs'
  from jsonb_array_elements(p_vendas) x
  where x->>'legado_id' <> all (v_site)
  on conflict (legado_id) do update set
    data = excluded.data, cliente_nome = excluded.cliente_nome, tel = coalesce(excluded.tel, vendas.tel), canal = excluded.canal,
    vendedor = excluded.vendedor, local_estoque = excluded.local_estoque, itens = excluded.itens, total = excluded.total,
    custo = excluded.custo, frete = excluded.frete, frete_quem = excluded.frete_quem, obs = excluded.obs,
    pago = vendas.recebido_no_app or excluded.pago,
    -- continuava em aberto e agora apareceu paga: entrou hoje
    pago_em = case when vendas.recebido_no_app then vendas.pago_em
                   when not excluded.pago then null
                   when vendas.pago then vendas.pago_em else v_hoje end,
    forma_pagamento = case when vendas.recebido_no_app then vendas.forma_pagamento else excluded.forma_pagamento end;
  get diagnostics v_v = row_count;

  insert into compras (legado_id, codigo, data, loja, local_estoque, itens, frete, total)
  select x->>'legado_id', x->>'codigo', (x->>'data')::date, x->>'loja', (select id from locais where id = x->>'local_estoque'),
         coalesce(x->'itens','[]'), coalesce((x->>'frete')::numeric,0), (x->>'total')::numeric
  from jsonb_array_elements(p_compras) x
  on conflict (legado_id) do update set codigo = excluded.codigo, data = excluded.data, loja = excluded.loja,
    local_estoque = excluded.local_estoque, itens = excluded.itens, frete = excluded.frete, total = excluded.total;
  get diagnostics v_c = row_count;

  if p_remover then
    delete from vendas where legado_id is not null and legado_id not in (select x->>'legado_id' from jsonb_array_elements(p_vendas) x);
    get diagnostics v_rv = row_count;
    delete from compras where legado_id is not null and legado_id not in (select x->>'legado_id' from jsonb_array_elements(p_compras) x);
    get diagnostics v_rc = row_count;
  end if;
  return jsonb_build_object('vendas', v_v, 'compras', v_c, 'do_site', cardinality(v_site), 'vendas_removidas', v_rv, 'compras_removidas', v_rc);
end $$;

revoke all on function public.fin_gerar_recorrentes(date), public.fin_sincronizar_v2(jsonb, jsonb, boolean) from public, anon;
grant execute on function public.fin_gerar_recorrentes(date), public.fin_sincronizar_v2(jsonb, jsonb, boolean) to authenticated;
