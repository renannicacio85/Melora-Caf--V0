-- Pesquisas do Tradicional e do Canela Pura (mesma página do cappuccino, com ?p=).
insert into public.pesquisa_produtos (id, nome) values
  ('cafe-tradicional', 'Café Tradicional'), ('cafe-canela-pura', 'Café com Canela Pura') on conflict (id) do nothing;
