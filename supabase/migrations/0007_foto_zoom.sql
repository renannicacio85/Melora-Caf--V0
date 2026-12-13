-- Zoom da foto do produto no card do site (1 = normal; <1 afasta; >1 aproxima).
alter table public.produtos add column if not exists foto_zoom numeric(3,2) not null default 1
  check (foto_zoom between 0.5 and 2.5);
grant select (foto_zoom) on public.produtos to anon;
