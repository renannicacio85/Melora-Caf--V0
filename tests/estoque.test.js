const { test } = require("node:test"), A = require("node:assert/strict"), E = require("../app/estoque.js"), V = require("../app/vendas.js");
const d = () => ({ locais: [{ id: "a" }, { id: "b" }], producoes: [], insumos: [{ id: "cafe", nome: "Café", unidade: "g", custo_medio: .05 }, { id: "c2", nome: "Café 87", unidade: "g", custo_medio: .1 }, { id: "cx", nome: "Caixa", unidade: "un", custo_medio: 2 }],
  composicao: [{ sku_id: "moido", insumo_id: "cafe", qtd: 220 }, { sku_id: "drip_trad", insumo_id: "cafe", qtd: 14 }, { sku_id: "drip_can", insumo_id: "cafe", qtd: 14 }],
  saldos: [{ tipo: "sku", item_id: "moido", local_id: "a", qtd: 3 }, { tipo: "sku", item_id: "drip_trad", local_id: "a", qtd: 4 }, { tipo: "insumo", item_id: "cafe", local_id: "a", qtd: 500 }],
  produtos: [{ id: "p", consome: { moido: 1 }, extras: { cx: 1 } }, { id: "k", kit: 5, consome: {} }], pedidos: [] });
test("custo do produto soma composição e o que vai junto", () => { const x = d(); A.equal(E.custoProduto(x, x.produtos[0]), 13); A.equal(+E.custoProduto(x, x.produtos[1], 7, 3).toFixed(4), 4.9); });
test("projeção: pela data, produção planejada cobre", () => {
  const x = d(); x.pedidos = [{ id: 1, status: "aberto", data_entrega: "2026-12-10", local_estoque: "a", itens: [{ produto_id: "p", qtd: 2 }] }, { id: 2, status: "novo", data_entrega: "2026-12-12", local_estoque: "a", itens: [{ produto_id: "p", qtd: 2 }] }, { id: 3, status: "entregue", itens: [{ produto_id: "p", qtd: 9 }] }];
  let r = E.projecao(x, "2026-12-09"); A.equal(r.res[1].ok, true); A.deepEqual(r.res[2].falta, { moido: 1 }); A.deepEqual(r.falta, [{ sku: "moido", local: "a", q: 1, d: "2026-12-12" }]);
  x.producoes = [{ status: "planejada", data: "2026-12-11", sku_id: "moido", qtd: 1, local_estoque: "a" }]; A.equal(E.projecao(x, "2026-12-09").falta.length, 0);
  x.producoes[0].data = "2026-12-13"; A.equal(E.projecao(x, "2026-12-09").falta.length, 1);
});
test("saldo negativo não aumenta a falta do pedido", () => { const x = d(); x.saldos[0].qtd = -10; x.pedidos = [{ id: 1, status: "aberto", data_entrega: "2026-12-10", local_estoque: "a", itens: [{ produto_id: "p", qtd: 2 }] }]; A.equal(E.projecao(x, "2026-12-09").falta[0].q, 2); });
test("blend troca só o café e exige 100%", () => { A.deepEqual(E.comBlend({ cafe: 220, cx: 1 }, { cafe: [{ id: "cafe", pct: 75 }, { id: "c2", pct: 25 }] }), { cx: 1, cafe: 165, c2: 55 }); A.equal(E.blendOk({ cafe: [{ id: "cafe", pct: 70 }] }), false); });
test("compra: frete e desconto na proporção, conversão de unidade", () => {
  const r = E.compra([{ insumo: "cafe", unidade: "kg", qtd: 2, valor: 60 }, { insumo: "cx", unidade: "pacote", conteudo: 50, qtd: 2, valor: 30 }], 9, 0, 0, d().insumos);
  A.equal(r.total, 99); A.equal(r.itens[0].unidades, 2000); A.equal(+r.itens[0].custoUn.toFixed(4), .033); A.equal(r.itens[1].pedeConteudo, true); A.equal(r.itens[1].unidades, 100);
  A.equal(E.compra([{ unidade: "unid", qtd: 1, valor: 100 }], 0, 0, 5, []).itens[0].estoca, false);
});
test("análise de compras: grupos, café por origem e repetida", () => {
  const k = (id, m) => ({ id, data: "2026-12-01", loja: "X", total: 50, itens: [{ nome: "Café", insumo: "cafe", marca: m, un: "g", unidades: 1000, qtd: 1, custoFinal: 50, categoria: "Insumo" }] }), r = E.analise([k(1, "A"), k(2, "A"), k(3, "B")], "cat");
  A.equal(r.total, 150); A.equal(r.cafes[0].g, 2000); A.equal(r.dup.length, 2); A.equal(r.itens.length, 2);
});
test("contatos, telefone e pedido colado", () => {
  A.deepEqual(E.lerVcf("BEGIN:VCARD\r\nN:Silva;Ana;;;\r\nitem1.TEL;TYPE=CELL:+55 81 99999-0000\r\nEND:VCARD"), [{ nome: "Ana Silva", tel: "+55 81 99999-0000" }]);
  A.equal(E.fmtTel("5581999990000"), "(81) 99999-0000"); A.equal(E.acharCli([{ nome: "Zé" }], "ze ").nome, "Zé");
  const c = "MLR1." + btoa(unescape(encodeURIComponent(JSON.stringify({ id: "MELX", it: [["a", 1]], nome: "João" })))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, ""); A.equal(E.lerMLR1("oi\n" + c).nome, "João"); A.equal(E.lerMLR1("MLR1.xx"), null);
});
test("preço combinado vale no lugar da tabela", () => { const ps = [{ id: "m", nome: "M", preco: 25, consome: { moido: 1 }, ativo: true }], r = V.montar(ps, { q: { m: 2 }, t: 0, c: 0, pr: { m: 30 } }); A.equal(r.sub, 60); A.deepEqual(r.env, [{ pid: "m", qtd: 2, preco: 30 }]); });
