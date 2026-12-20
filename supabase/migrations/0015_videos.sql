-- Vídeo opcional (1 por item) em cafés e acessórios. Arquivo no bucket "produtos" (até 20 MB).
alter table public.produtos add column if not exists video_url text;
grant select (video_url) on public.produtos to anon;
alter table public.acessorios add column if not exists video_url text;
update storage.buckets set file_size_limit = 20971520,
  allowed_mime_types = array['image/jpeg','image/png','image/webp','video/mp4','video/quicktime','video/webm']
where id = 'produtos';
