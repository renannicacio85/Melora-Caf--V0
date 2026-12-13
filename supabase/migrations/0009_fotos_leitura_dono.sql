-- Corrige envio de fotos pelo painel (erro 400): o Storage exige permissão de leitura do dono no bucket.
create policy fotos_dono_le on storage.objects for select to authenticated
  using (bucket_id = 'produtos' and public.eh_dono());
