-- Fidelidade: fixa o search_path das funções auxiliares (aviso do linter do Supabase).
alter function public.fid_tel(text) set search_path = public;
alter function public.fid_norm_cod(text) set search_path = public;
alter function public.fid_ip() set search_path = public;
