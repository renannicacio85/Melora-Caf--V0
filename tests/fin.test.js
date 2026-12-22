const { test } = require("node:test"), A = require("node:assert/strict"), F = require("../app/fin.js");
const cfg = { inicio_retiradas: "2027-01-01", base_divisao: "lucro", pct_giro: 40, pct_socios: 30, pct_invest: 30, saldo_data: null, saldo_valor: null, socio_padrao: "s1" };
const base = o => ({ vendas: [], compras: [], lancamentos: [], fechamentos: [],
  categorias: [{ id: "f", nome: "Aluguel", natureza: "fixa" }, { id: "v", nome: "Anúncios", natureza: "variavel" }],
  socios: [{ id: "s1", nome: "A", parte: 1, ativo: true }, { id: "s2", nome: "B", parte: 1, ativo: true }], ...o, config: { ...cfg, ...(o.config || {}) } });
const venda = (data, total, custo, x = {}) => ({ data, total, custo, frete: 0, frete_quem: "cliente", pago: true, pago_em: data, cliente_nome: "C", ...x });
const desp = (d, valor, x = {}) => ({ tipo: "despesa", descricao: "D", valor, competencia: d, vencimento: d, pago_em: d, origem_dinheiro: "caixa", categoria_id: "f", ...x });

test("lucro do mês desconta custo, frete da Melora e despesas; frete do cliente não é receita", () => {
  const d = base({ vendas: [venda("2027-01-05", 110, 50, { frete: 10 }), venda("2027-01-06", 100, 50, { frete: 8, frete_quem: "melora" })],
    lancamentos: [desp("2027-01-10", 20), desp("2027-01-10", 12, { categoria_id: "v" })] });
  const r = F.resultado(d, "2027-01");
  A.deepEqual([r.receita, r.cmv, r.frete, r.variaveis, r.fixas, r.lucro], [200, 100, 8, 12, 20, 60]);
  A.equal(r.equilibrio, 50);   // contribuição 80 em 200 = 40%; 20 / 40%
});
test("compra de insumo não é despesa; equipamento é investimento; teste é despesa", () => {
  const d = base({ compras: [{ id: 1, data: "2027-01-02", total: 100, itens: [
    { categoria: "Insumo", insumo: "cafe", custoFinal: 60 }, { categoria: "Equipamento", insumo: null, custoFinal: 30 }, { categoria: "Insumo", insumo: "x", objetivo: "Desenvolvimento", custoFinal: 10 }] }] });
  const r = F.resultado(d, "2027-01"); A.deepEqual([r.lucro, r.investimentos], [-10, 30]);
  A.equal(F.saldoCaixa(d, "2027-01-31"), -100);
});
test("antes de janeiro a saída é do bolso: vira investimento do sócio e não mexe no caixa", () => {
  const d = base({ vendas: [venda("2026-12-05", 50, 20)], compras: [{ id: 1, data: "2026-12-02", total: 100, itens: [] }, { id: 2, data: "2026-12-03", total: 7, itens: [], origem_dinheiro: "caixa" }] });
  A.equal(F.saldoCaixa(d, "2026-12-31"), 43);
  A.equal(F.porSocio(d, "2026-12-31")[0].investido, 100);
});
test("divide 40/30/30 sem perder centavo", () => {
  A.deepEqual(F.dividir(100, cfg), { giro: 40, socios: 30, invest: 30 });
  const p = F.dividir(100.01, cfg); A.equal(Math.round((p.giro + p.socios + p.invest) * 100), 10001);
  A.deepEqual(F.dividir(-5, cfg), { giro: 0, socios: 0, invest: 0 });
});
test("só divide dinheiro recebido, no mês em que entrou", () => {
  const d = base({ vendas: [venda("2027-01-05", 100, 40), venda("2027-01-20", 100, 40, { pago: false, pago_em: null }), venda("2027-01-25", 50, 20, { pago_em: "2027-02-03" })] });
  A.equal(F.previa(d, "2027-01").base, 60); A.equal(F.previa(d, "2027-02").base, 30);
  d.config.base_divisao = "recebido"; A.equal(F.previa(d, "2027-01").base, 100);
});
test("prejuízo é coberto antes de dividir de novo", () => {
  const d = base({ vendas: [venda("2027-02-05", 100, 40)], fechamentos: [{ mes: "2027-01-01", resultado: -50, prejuizo_anterior: 0, socios: 0, invest: 0, giro: 0 }] });
  const p = F.previa(d, "2027-02"); A.deepEqual([p.prejuizo_anterior, p.base], [50, 10]);
  d.fechamentos.push({ mes: "2027-02-01", resultado: 20, prejuizo_anterior: 50, socios: 0, invest: 0, giro: 0 });
  A.equal(F.previa(d, "2027-03").prejuizo_anterior, 30);
});
test("partes sempre somam o caixa e a retirada sai da parte do sócio certo", () => {
  const d = base({ vendas: [venda("2027-01-05", 200, 100)], fechamentos: [{ mes: "2027-01-01", resultado: 100, prejuizo_anterior: 0, giro: 40, socios: 30, invest: 30 }],
    lancamentos: [{ tipo: "retirada", descricao: "R", valor: 10, pago_em: "2027-02-02", origem_dinheiro: "caixa", socio_id: "s1" }] });
  const p = F.partes(d, "2027-02-10"); A.deepEqual(p, { caixa: 190, socios: 20, invest: 30, giro: 140 });
  A.deepEqual(F.porSocio(d, "2027-02-10").map(s => s.disponivel), [5, 15]);
});
test("saldo conferido substitui o histórico anterior", () => {
  const d = base({ config: { saldo_data: "2027-01-01", saldo_valor: 500 }, vendas: [venda("2026-12-05", 999, 1), venda("2027-01-01", 10, 1)] });
  A.equal(F.saldoCaixa(d, "2027-01-02"), 510);
});
test("meses a fechar: só os terminados, a partir do início", () => {
  A.deepEqual(F.mesesAbertos(base({}), "2026-12-22"), []);
  A.deepEqual(F.mesesAbertos(base({ fechamentos: [{ mes: "2027-01-01" }] }), "2027-04-02"), ["2027-02", "2027-03"]);
});

test("vendas por vendedor somam o total do mês; sem vendedor fica por último", () => {
  const x = (nome, total, o = {}) => ({ data: "2027-01-05", total, custo: 10, frete: 0, frete_quem: "cliente", pago: true, vendedor: nome, ...o });
  const d = base({ vendas: [x("", 500), x("Ana", 30), x("ana ", 50, { pago: false }), x("Bia", 100, { frete: 8 }), x("Bia", 40, { data: "2027-02-01" })] });
  const l = F.porVendedor(d, "2027-01");
  A.deepEqual(l.map(v => [v.nome, v.n, v.total]), [["Bia", 1, 92], ["Ana", 2, 80], ["", 1, 500]]);
  A.deepEqual([l[1].ticket, l[1].margem, l[1].aberto], [40, 60, 50]);
  A.equal(l.reduce((a, v) => a + v.total, 0), F.resultado(d, "2027-01").receita);
  A.equal(F.porVendedor(d, "")[0].total, 132);
});
