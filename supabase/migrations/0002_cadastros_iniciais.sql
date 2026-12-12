-- Cadastros iniciais (sem dados de clientes: esses entram pela migração direto no banco, nunca pelo repositório)
insert into public.locais (id, nome) values ('afogados','Afogados') on conflict do nothing;

insert into public.produtos (id, nome, preco, ordem, kit, consome, site_slug) values
  ('p_grao',    'Grãos 200 g',              24, 1, null, '{"grao":1}',       'trad-graos'),
  ('p_moido',   'Moído tradicional 220 g',  25, 2, null, '{"moido_trad":1}', 'trad-moido'),
  ('p_canela',  'Moído com canela 220 g',   26, 3, null, '{"moido_can":1}',  'canela-moido'),
  ('p_drip_t',  'Drip tradicional',          5, 4, null, '{"drip_trad":1}',  'drip-trad'),
  ('p_drip_c',  'Drip canela',               5, 5, null, '{"drip_can":1}',   'drip-canela'),
  ('p_kit5',    'Kit 5 drips',              20, 6, 5,    '{}',               'kit5'),
  ('p_kit10',   'Kit 10 drips',             35, 7, 10,   '{}',               'kit10')
on conflict (id) do update set nome = excluded.nome, preco = excluded.preco, ordem = excluded.ordem,
  kit = excluded.kit, site_slug = excluded.site_slug;
