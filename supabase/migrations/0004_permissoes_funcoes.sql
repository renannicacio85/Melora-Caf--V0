-- Funções internas só para a equipe logada (o site anônimo não precisa delas).
revoke all on function public.eh_equipe() from public, anon;
grant execute on function public.eh_equipe() to authenticated;
revoke all on function public.proxima_entrega(text, timestamptz) from public, anon;
grant execute on function public.proxima_entrega(text, timestamptz) to authenticated;
