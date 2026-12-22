# Melora Café · ecossistema (leia antes de mexer)

Você é o programador da Melora Café. Este repositório tem tudo o que é código: base de dados, site e app de vendas.
Responda em português, direto, e mostre a conta quando envolver dinheiro.

## Arquitetura
```
site/   → site público (HTML/CSS/JS puro, sem build). GitHub Pages: raiz do domínio.
site/admin/ → painel gerencial do dono (produtos, acessórios, fotos, preços, abas, fidelidade). GitHub Pages: /admin/.
site/fidelidade/ → página aberta pela tag NFC (cupom de fidelidade). GitHub Pages: /fidelidade/.
app/    → app V3 (PWA, login Supabase). GitHub Pages: /app/. Vender, Pedidos e Estoque para a equipe; Financeiro e Ajustes só para o dono.
tests/  → testes das contas do financeiro: `node --test tests/*.test.js` (rodar sempre que mexer em app/fin.js).
supabase/migrations/ → SQL da base (Postgres + RLS). Aplicar em ordem numérica.
docs/   → decisões e manuais.
```
- **Base:** Supabase (Postgres). Equipe autenticada (tabela `equipe`) lê e grava tudo via RLS.
  Visitante anônimo do site NÃO acessa tabelas; só chama as funções `criar_pedido_site`,
  `informar_pagamento`, `enviar_feedback` e as da fidelidade (`fidelidade_info`, `gerar_cupom_fidelidade`,
  `validar_cupom_fidelidade`) e lê `produtos` ativos.
- **Fidelidade (NFC):** tag NFC → `site/fidelidade/?t=TOKEN` (token em `fidelidade_config`, trocável no painel).
  Cupom individual `XXXX-XXXX` preso ao WhatsApp, uso único, validade e regras no painel (aba Fidelidade).
  Desconto calculado no banco: `pedidos.total` = produtos; **valor a receber = total − desconto + frete**.
  Pedido cancelado devolve o cupom (gatilho). Conferir no WhatsApp se o número é o mesmo do cupom.
- **Preços e vitrine:** a fonte da verdade é a tabela `produtos` (+ `abas`; acessórios na tabela `acessorios`, página #acessorios), editada pelo dono no painel
  `site/admin/` (login Supabase, só `papel = 'dono'`; fotos no bucket `produtos`). O site lê do banco ao abrir;
  o array `P` em site/index.html é só reserva se o banco falhar (atualize de vez em quando). O banco recalcula o total do pedido.
  Acessórios à venda entram na mesma sacola/Pix (`payload.acess` = [[id, qtd, cor]]); o estoque por cor baixa no pedido e volta se cancelar.
- **Pix:** QR e Copia e Cola gerados no navegador (padrão BR Code, CRC16). Chave aleatória em `PIX.chave`.
  O cliente só "informa" o pagamento; quem marca "pago" é a equipe, depois de conferir o extrato.
  Outras formas (`pedidos.forma_pagamento`): `link_cartao` (equipe manda link pelo WhatsApp), `cartao_entrega` e `dinheiro`
  (troco vai em obs). Cartão/dinheiro na entrega só na Entrega Melora (regra também no banco).
- **Financeiro (0018, tabelas `fin_*`, só dono):** contas em `app/fin.js`, tela em `app/index.html`.
  Lucro = vendas − custo dos produtos vendidos − frete pago pela Melora − despesas. Compra de insumo não é despesa (vira custo ao vender);
  equipamento é investimento; frete cobrado do cliente é repasse, nunca receita.
  Antes de `fin_config.inicio_retiradas` toda saída é "bolso" (investimento do sócio, não mexe no caixa); depois é "caixa". Dá para trocar item a item.
  Divisão giro/sócios/investimentos: percentuais editáveis (somam 100), gravados no fechamento de cada mês. Mudar depois não altera mês fechado.
  Nomes dos sócios ficam só no banco. Enquanto o V2.1 estiver em uso, `fin_sincronizar_v2` traz vendas e compras (repetível, por `legado_id`):
  no V2.1, Config. → "Copiar dados para o Financeiro"; no V3, Ajustes → colar.
  Pedido do site vira venda sozinho (0019) quando `pagamento_status = pago` ou `status = entregue`; cancelar tira a venda.
  Pedido do site importado no V2.1 (obs "Site MELxxxx") não é contado de novo. Custo vem da última venda; o que não tem fica em `fin_custos` (só dono).
- **WhatsApp:** principal `wa.me/558194776613` (SEM o 9 extra, conta antiga), reserva `wa.me/5581933008872`.
  Na tela, mostrar (81) 99477-6613 e (81) 93300-8872. Nunca mostrar nomes da equipe no site.
- **Vender, Pedidos e Estoque (0022):** a tela só manda produto e quantidade; preço, custo e baixa são feitos no banco (`salvar_venda`, `salvar_pedido`,
  `entregar_pedido`, `estoque_mover`). A regra do kit de drips existe em `app/vendas.js` e em `monta_itens`: mudar uma exige mudar a outra.
  Baixa de estoque é por referência (`estoque_ref`): sai na venda direta ou na entrega do pedido, e se corrige ao editar, desfazer ou apagar.
  Só `skus` tem saldo aqui; insumos, produção e compras continuam no V2.1. Custo vem de `composicao` × `insumos.custo_medio` (carga de 22/12/2026).
  Novo acesso: o dono cria o usuário no painel do Supabase e libera em Ajustes. A equipe não altera a tabela `equipe`.
- **Contato e promoções (0020):** WhatsApp e e-mail são opcionais no pedido. `pedidos.aceita_promo` só fica verdadeiro se o cliente marcar
  a caixa (nunca pré-marcada) e informar o WhatsApp. Lista e retirada em /app/ → Ajustes. Regras do pedido ficam em `criar_pedido_base`.
- **Entrega Melora:** R$ 2, pedido mínimo R$ 30 (regra também no banco). Por segurança, nunca dizer quem entrega
  (sem "nós mesmos", "de moto", "nossa rota", "os donos"). Use "Entrega Melora" e "o pedido saiu para entrega".

## Regras de marca (resumo da BASE DE MARCA V1)
- Cores: Café Profundo #2B1B14, Mel Âmbar #C88A2B (nunca como texto pequeno sobre creme: use #8F5E16),
  Creme Natural #F3E8D0, fundo #FBF7EF, Verde Oliva #5C6540 (acento ≤5%). Sem vermelho, degradê ou brilho.
- Fontes: Playfair Display (títulos) e Montserrat (textos). O letreiro MELORA é imagem, nunca texto digitado.
- Não usar "café especial". Frase aprovada: "blend com torra artesanal em pequenos lotes no Recife".
- Slogan: "O sabor que adoça o momento." Assinatura: "Prove antes de adoçar."
- Humor recifense: no máximo uma expressão por página. Fotos sempre reais.

## Como trabalhar (economia de tokens)
- Leia só o arquivo/trecho que vai mudar (grep antes de abrir). Não reescreva arquivos inteiros.
- Mudança de banco = novo arquivo `supabase/migrations/000N_descricao.sql`. Nunca editar migração já aplicada.
- Dados de clientes NUNCA entram no repositório (é público). Migração de dados vai direto ao banco.
- Teste o site abrindo `site/index.html` no navegador; o checkout funciona offline (fallback WhatsApp + código MLR1).
- Commit pequeno, mensagem em português: `site: ...`, `app: ...`, `db: ...`.
- Publicação: push na `main` → GitHub Actions publica `site/` (e `app/`) no GitHub Pages.

## Pendências conhecidas
Ver `docs/ROADMAP.md`.
