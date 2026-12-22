const { test } = require("node:test"), A = require("node:assert/strict"), V = require("../app/vendas.js");
const ps = [{ id: "m", nome: "Moído", preco: 25, consome: { moido_trad: 1 }, ativo: true }, { id: "t", nome: "Drip T", preco: 5, consome: { drip_trad: 1 }, ativo: true },
  { id: "c", nome: "Drip C", preco: 5, consome: { drip_can: 1 }, ativo: true }, { id: "k5", nome: "Kit 5", preco: 20, kit: 5, ativo: true }, { id: "k10", nome: "Kit 10", preco: 35, kit: 10, ativo: true }];
test("drips avulsos até o menor kit; depois, preço por drip da faixa", () => {
  A.equal(V.montar(ps, { q: {}, t: 3, c: 1 }).sub, 20);
  A.equal(V.montar(ps, { q: {}, t: 3, c: 4 }).sub, 28);
  A.equal(V.montar(ps, { q: { m: 2 }, t: 6, c: 6 }).sub, 92);
});
test("ao editar, o preço gravado continua", () => {
  A.equal(V.montar(ps, { q: { m: 2 }, t: 0, c: 0 }, [{ pid: "m", qtd: 1, preco: 22 }]).sub, 44);
});
test("desconto só nos produtos e nunca maior que eles", () => {
  A.equal(V.desconto(33.3, "pct", 10), 3.33); A.equal(V.desconto(20, "r", 50), 20); A.equal(V.desconto(20, "pct", 200), 20);
  A.equal(V.total(100, 10, 8, "cliente"), 98); A.equal(V.total(100, 10, 8, "melora"), 90);
});
test("abrir desfaz montar", () => {
  for (const x of [{ q: { m: 2 }, t: 3, c: 4 }, { q: {}, t: 2, c: 1 }]) A.deepEqual(V.abrir(ps, V.montar(ps, x).itens), x);
});
