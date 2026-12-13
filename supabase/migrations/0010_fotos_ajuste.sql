-- Enquadramento e zoom por foto do acessório: lista paralela a "fotos", [{"pos":"50% 50%","zoom":1}, ...].
alter table public.acessorios add column if not exists fotos_ajuste jsonb not null default '[]';
