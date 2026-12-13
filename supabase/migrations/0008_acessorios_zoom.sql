-- Enquadramento e zoom das fotos dos acessórios (vale para todas as fotos do item).
alter table public.acessorios
  add column if not exists foto_pos text not null default '50% 50%',
  add column if not exists foto_zoom numeric(3,2) not null default 1 check (foto_zoom between 0.5 and 2.5);
