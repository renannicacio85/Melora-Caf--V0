# Roadmap do ecossistema Melora

| Fase | Entrega | Status |
|---|---|---|
| 1 · Fundação | Repositório, CLAUDE.md, publicação automática (GitHub Pages), projeto Supabase | ✅ 12/12/2026 · projeto `melora` (uxmjdmxabvmhbtxoseki, São Paulo) na org Melora Café |
| 2 · Base de dados | Tabelas, RLS, funções públicas do site (0001–0004) + migração dos dados do app V2.1 | ✅ estrutura aplicada e testada · falta migrar os dados do app V2.1 |
| 3 · Site | Pedido grava direto no banco (com fallback WhatsApp), "Já paguei" marca "informado", feedback no banco | ✅ config.js preenchido · testar pedido real |
| 4 · App de vendas V3 | PWA com login: pedidos do site em tempo real, "Conferi o Pix", estoque/produção/compras/clientes/painel | a fazer (migrar por abas: Pedidos → Vender → Estoque → Produção → Compras → Clientes → Painel) |
| 5 · Automação | Pix com confirmação automática (Mercado Pago/PagBank + Edge Function), backup semanal, relatórios para Google Sheets | opcional |

## Decisões
- 06/12/2026: arquitetura A (Supabase + GitHub Pages) aprovada pelo fundador. Custo R$ 0 + domínio (~R$ 40/ano).
- O app V2.1 (artefato no Claude) continua em uso até o V3 ser aprovado. Os dados são migrados uma vez, na virada.
- Plano gratuito do Supabase pausa após 7 dias sem uso: com vendas diárias não ocorre; se pausar, reativar no painel.
