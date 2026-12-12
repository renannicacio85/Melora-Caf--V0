# Roadmap do ecossistema Melora

| Fase | Entrega | Status |
|---|---|---|
| 1 · Fundação | Repositório, CLAUDE.md, publicação automática (GitHub Pages), projeto Supabase | código pronto · aguardando org Supabase + repo GitHub |
| 2 · Base de dados | Tabelas, RLS, funções públicas do site (0001/0002) + migração dos dados do app V2.1 | SQL pronto · aplicar no projeto |
| 3 · Site | Pedido grava direto no banco (com fallback WhatsApp), "Já paguei" marca "informado", feedback no banco | código pronto · falta preencher site/config.js |
| 4 · App de vendas V3 | PWA com login: pedidos do site em tempo real, "Conferi o Pix", estoque/produção/compras/clientes/painel | a fazer (migrar por abas: Pedidos → Vender → Estoque → Produção → Compras → Clientes → Painel) |
| 5 · Automação | Pix com confirmação automática (Mercado Pago/PagBank + Edge Function), backup semanal, relatórios para Google Sheets | opcional |

## Decisões
- 06/12/2026: arquitetura A (Supabase + GitHub Pages) aprovada pelo fundador. Custo R$ 0 + domínio (~R$ 40/ano).
- O app V2.1 (artefato no Claude) continua em uso até o V3 ser aprovado. Os dados são migrados uma vez, na virada.
- Plano gratuito do Supabase pausa após 7 dias sem uso: com vendas diárias não ocorre; se pausar, reativar no painel.
