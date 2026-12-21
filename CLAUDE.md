# Melora Café · ecossistema (leia antes de mexer)

Você é o programador da Melora Café. Este repositório tem tudo o que é código: base de dados, site e app de vendas.
Responda em português, direto, e mostre a conta quando envolver dinheiro.

## Arquitetura
```
site/   → site público (HTML/CSS/JS puro, sem build). GitHub Pages: raiz do domínio.
site/admin/ → painel gerencial do dono (produtos, acessórios, fotos, preços, abas, fidelidade). GitHub Pages: /admin/.
site/fidelidade/ → página aberta pela tag NFC (cupom de fidelidade). GitHub Pages: /fidelidade/.
app/    → app de vendas da equipe (PWA, login Supabase). GitHub Pages: /app/. (Fase 4)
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
- **WhatsApp:** principal `wa.me/558194776613` (SEM o 9 extra, conta antiga), reserva `wa.me/5581933008872`.
  Na tela, mostrar (81) 99477-6613 e (81) 93300-8872. Nunca mostrar nomes da equipe no site.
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
