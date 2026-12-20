-- Cores e estoque por cor dos acessórios: [{"nome":"Preta","qtd":3}, ...].
-- No site: cor com qtd 0 aparece esgotada; item à venda com todas as cores zeradas fica "Esgotado".
alter table public.acessorios add column if not exists cores jsonb not null default '[]';
