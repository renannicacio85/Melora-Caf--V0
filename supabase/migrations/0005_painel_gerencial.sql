-- Painel gerencial (site/admin): o dono cadastra produtos, fotos, preços e abas da loja.
-- O site passa a ler produtos e abas do banco (com fallback para a lista fixa do index.html).

-- ============ DONO ============
create or replace function public.eh_dono() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.equipe where user_id = auth.uid() and papel = 'dono') $$;
revoke all on function public.eh_dono() from public, anon;
grant execute on function public.eh_dono() to authenticated;

-- ============ ABAS DA LOJA ============
create table if not exists public.abas (
  id text primary key,                  -- ex.: 'principal', 'drip'
  nome text not null,
  ordem int not null default 0,
  ativo boolean not null default true
);
alter table public.abas enable row level security;
create policy equipe_le on public.abas for select to authenticated using (public.eh_equipe());
create policy dono_grava on public.abas for all to authenticated using (public.eh_dono()) with check (public.eh_dono());
create policy vitrine on public.abas for select to anon using (ativo);

insert into public.abas (id, nome, ordem) values
  ('principal','Linha Família',1), ('drip','Linha Drip Coffee',2)
on conflict (id) do nothing;

-- ============ CAMPOS DE VITRINE NOS PRODUTOS ============
alter table public.produtos
  add column if not exists nome_site text,
  add column if not exists aba_id text references public.abas(id) on update cascade on delete set null,
  add column if not exists peso text,
  add column if not exists tag text,
  add column if not exists descricao text,
  add column if not exists notas text,
  add column if not exists foto_url text,
  add column if not exists foto_pos text not null default '50% 58%';

update public.produtos p set nome_site = v.nome_site, aba_id = v.aba, peso = v.peso, tag = v.tag,
  descricao = v.descricao, notas = v.notas, foto_url = v.foto, foto_pos = v.pos
from (values
  ('p_moido','Café Tradicional Moído','principal','220 g','Mais vendido','Pronto para o coador. Encorpado, aromático e com final doce.','Chocolate · Amêndoa · Caramelo','img/tradicional.jpg','50% 58%'),
  ('p_canela','Café com Canela Pura Moído','principal','220 g','Queridinho','O tradicional com canela pura no blend. Aconchego em cada gole.','Chocolate · Caramelo · Canela','img/canela.jpg','50% 58%'),
  ('p_grao','Café em Grãos Tradicional','principal','200 g','Para moer na hora','Para quem gosta de moer na hora e ajustar a moagem ao método.','Chocolate · Amêndoa · Caramelo','img/graos.jpg','50% 58%'),
  ('p_drip_t','Drip Coffee Tradicional','drip','1 sachê · 14 g','Prático','14 g de café 100% arábica num filtro individual: café coado de verdade em qualquer lugar, sem cafeteira e sem bagunça.','Chocolate · Amêndoa · Caramelo','img/drip-trad-un.jpg','50% 58%'),
  ('p_drip_c','Drip Coffee Canela Pura','drip','1 sachê · 14 g','Prático','A versão com canela pura, também com 14 g por xícara. É café coado na hora, não pó solúvel.','Com toque de canela','img/drip-canela-un.jpg','50% 58%'),
  ('p_kit5','Kit 5 Drips (Tradicional ou Canela Pura)','drip','5 sachês · 70 g','Economize R$ 5','Escolha Tradicional, Canela Pura ou misture os dois nas observações.','R$ 4,00 por xícara','img/drip-canela.jpg','50% 50%'),
  ('p_kit10','Kit 10 Drips (Tradicional ou Canela Pura)','drip','10 sachês · 140 g','Economize R$ 15','Para a semana inteira ou para dividir no escritório.','R$ 3,50 por xícara','img/drip-canela.jpg','50% 50%')
) as v(id, nome_site, aba, peso, tag, descricao, notas, foto, pos)
where p.id = v.id and p.nome_site is null;

-- Só o dono altera produtos (a equipe continua lendo). Política restritiva soma-se à "equipe_tudo".
create policy so_dono_insere on public.produtos as restrictive for insert to authenticated with check (public.eh_dono());
create policy so_dono_altera on public.produtos as restrictive for update to authenticated using (public.eh_dono()) with check (public.eh_dono());
create policy so_dono_apaga on public.produtos as restrictive for delete to authenticated using (public.eh_dono());

-- O site anônimo vê só o necessário (sem ficha técnica de consumo).
revoke select on public.produtos from anon;
grant select (id, nome, preco, ordem, kit, site_slug, ativo, nome_site, aba_id, peso, tag, descricao, notas, foto_url, foto_pos)
  on public.produtos to anon;

-- ============ FOTOS (Storage) ============
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('produtos','produtos', true, 3145728, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy fotos_dono_insere on storage.objects for insert to authenticated
  with check (bucket_id = 'produtos' and public.eh_dono());
create policy fotos_dono_altera on storage.objects for update to authenticated
  using (bucket_id = 'produtos' and public.eh_dono());
create policy fotos_dono_apaga on storage.objects for delete to authenticated
  using (bucket_id = 'produtos' and public.eh_dono());
