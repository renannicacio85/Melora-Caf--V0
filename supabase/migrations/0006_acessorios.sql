-- Acessórios (copos, xícaras, moedor...): vitrine própria no site, gerida no painel /admin.
-- Status: em_breve (botão "Avise-me"), a_venda (preço + pedido pelo WhatsApp), oculto (some do site).
create table if not exists public.acessorios (
  id text primary key,
  nome text not null,
  grupo text not null default 'Outros',
  medida text,
  descricao text,
  preco numeric(10,2) check (preco >= 0),
  status text not null default 'em_breve' check (status in ('em_breve','a_venda','oculto')),
  fotos text[] not null default '{}',
  ordem int not null default 0,
  criado_em timestamptz not null default now()
);
alter table public.acessorios enable row level security;
create policy equipe_le on public.acessorios for select to authenticated using (public.eh_equipe());
create policy dono_grava on public.acessorios for all to authenticated using (public.eh_dono()) with check (public.eh_dono());
create policy vitrine on public.acessorios for select to anon using (status <> 'oculto');

insert into public.acessorios (id, nome, grupo, medida, descricao, fotos, ordem) values
 ('garrafa-termica','Garrafa térmica inox com alça','Copos e xícaras','350 ml ou 600 ml','Tampa com bico e alça para levar. O café vai com você para o trabalho, a faculdade ou a praia.','{img/acc-garrafa.jpg}',1),
 ('copo-termico','Copo térmico inox para café','Copos e xícaras','160 ml','Aço inox 304 com parede dupla, preto fosco por fora: o café fica quente e o copo não esquenta a mão.','{img/acc-copo-inox.jpg,img/acc-copo-inox-2.jpg}',2),
 ('xicara-bambu','Xícara de cerâmica com pires e tampa de bambu','Copos e xícaras','4 cores','Tampa e pires de bambu. Nas cores branca, rosa, verde e preta. Bonita para servir e para presentear.','{img/acc-xicara-bambu.jpg,img/acc-xicara-bambu-preta.jpg,img/acc-xicara-bambu-verde.jpg}',3),
 ('xicara-vidro','Xícara de vidro','Copos e xícaras','100 ml','Para ver a cor do café antes do primeiro gole. Ótima para o cafezinho depois do almoço.','{}',4),
 ('xicara-comestivel','Xícara comestível Marvi','Copos e xícaras','50 ml','Xícara de biscoito: tome o café e depois coma a xícara. O cafezinho vira sobremesa.','{img/acc-xicara-comestivel.jpg,img/acc-xicara-comestivel-2.jpg}',5),
 ('moedor-manual','Moedor de café manual','Para preparar','12,6 cm de altura','Compacto, cabe na gaveta. Mói os grãos na hora e as peças internas podem ser lavadas.','{img/acc-moedor.jpg}',6),
 ('coador-inox','Coador de café inox reutilizável','Para preparar','8 cm de boca','Encaixa direto na xícara, sem filtro de papel. Lavou, está pronto para o próximo café.','{img/acc-coador-inox.jpg}',7),
 ('filtros-drip','Filtros de papel com alças (drip)','Para preparar','Pacote','Os mesmos filtros do drip coffee, vazios, para você montar o seu com o café Melora moído.','{img/acc-filtro-papel.jpg}',8),
 ('espuma-cafe','Espuma preparada para café','Para acompanhar','Spray','Cobertura cremosa pronta para deixar o café com cara de cafeteria, sem máquina.','{img/acc-espuma.jpg}',9)
on conflict (id) do nothing;
