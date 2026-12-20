# Roadmap do ecossistema Melora

| Fase | Entrega | Status |
|---|---|---|
| 1 · Fundação | Repositório, CLAUDE.md, publicação automática (GitHub Pages), projeto Supabase | ✅ 12/12/2026 · projeto `melora` (uxmjdmxabvmhbtxoseki, São Paulo) na org Melora Café |
| 2 · Base de dados | Tabelas, RLS, funções públicas do site (0001–0004) + migração dos dados do app V2.1 | ✅ estrutura aplicada e testada · falta migrar os dados do app V2.1 |
| 3 · Site | Pedido grava direto no banco (com fallback WhatsApp), "Já paguei" marca "informado", feedback no banco | ✅ 12/12: pedido real MELL0L5R2 gravado no banco (R$ 30 + R$ 2 frete, Pix informado) · ⚠️ WhatsApp principal não abriu no iPhone |
| 3b · Painel gerencial | /admin/: login do dono, produtos (foto, preço, textos, ativo, ordem) e abas da loja; site lê do banco (0005) | ✅ 13/12 · no ar, login do dono funcionando · aba Acessórios (0006) no ar |
| 3c · Fidelidade NFC | Página /fidelidade/ (tag NFC), cupom individual por WhatsApp (10% a partir de R$ 30, 30 dias), cupom na sacola, aba Fidelidade no painel (0011–0012) | ✅ 16/12 · banco aplicado · falta gravar as tags com o link do painel |
| 4 · App de vendas V3 | PWA com login: pedidos do site em tempo real, "Conferi o Pix", estoque/produção/compras/clientes/painel | a fazer (migrar por abas: Pedidos → Vender → Estoque → Produção → Compras → Clientes → Painel) |
| 5 · Automação | Pix com confirmação automática (Mercado Pago/PagBank + Edge Function), backup semanal, relatórios para Google Sheets | opcional |

## Decisões
- 06/12/2026: arquitetura A (Supabase + GitHub Pages) aprovada pelo fundador. Custo R$ 0 + domínio (~R$ 40/ano).
- O app V2.1 (artefato no Claude) continua em uso até o V3 ser aprovado. Os dados são migrados uma vez, na virada.
- Plano gratuito do Supabase pausa após 7 dias sem uso: com vendas diárias não ocorre; se pausar, reativar no painel.

## Pendências abertas (12/12/2026)
- **WhatsApp principal:** wa.me/558194776613 deu "não foi possível encontrar" no teste real (o pedido chegou ao banco mesmo assim). Testar `wa.me/558194776613` e `wa.me/5581994776613` no celular e fixar o que abrir.
- Migrar dados do app V2.1 (artefato acae0d93-37a9-48cf-83ab-4ef86276a330) para o Supabase: direto no banco, nunca no repositório.
- Fase 4: app V3 começando pela aba Pedidos (tempo real + "Conferi o Pix").
- Dados a confirmar: endereço do ponto 1, número na Estrada dos Remédios (691 ou 688), horários de coleta, fotos reais, logo D oficial, domínio meloracafe.com.br.
- Link curto: tinyurl.com/meloracafe-loja (rodapé do site). O antigo tinyurl.com/meloracafe segue no artefato e não pode ser editado no plano grátis.
- Sugestão de segurança: atacarejo como 1ª opção de coleta.
