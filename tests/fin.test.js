const { test } = require("node:test"), A = require("node:assert/strict"), F = require("../app/fin.js");
const cfg = { inicio_retiradas: "2027-01-01", base_divisao: "lucro", saldo_data: null, saldo_valor: null, socio_padrao: "s1" };
const S = (id, tipo, pct, ativo = true) => ({ id, nome: id, tipo, pct, ativo }), SOC = [S("s1", "aporta", 15), S("s2", "retira", 15), S("em", "empresa", 30)];
const base = o => ({ vendas: [], compras: [], lancamentos: [], fechamentos: [],
  categorias: [{ id: "f", nome: "Aluguel", natureza: "fixa" }, { id: "v", nome: "Anúncios", natureza: "variavel" }],
  socios: SOC, ...o, config: { ...cfg, ...(o.config || {}) } });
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
test("divide pelos percentuais e o Caixa fica com a sobra, sem perder centavo", () => {
  const p = F.dividir(100, SOC); A.deepEqual([p.giro, p.socios, p.invest], [40, 30, 30]); A.deepEqual(p.partes.map(x => x.valor), [15, 15, 30]);
  const q = F.dividir(100.01, SOC); A.equal(Math.round((q.giro + q.partes.reduce((a, x) => a + x.valor, 0)) * 100), 10001);
  A.equal(F.dividir(-5, SOC).giro, 0); A.equal(F.pctCaixa(SOC), 40);
  const z = [S("a", "aporta", 0), S("b", "retira", 50, false)]; A.equal(F.dividir(80, z).giro, 80); A.equal(F.pctCaixa(z), 100);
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
const fech = { mes: "2027-01-01", resultado: 100, prejuizo_anterior: 0, partes: F.dividir(100, SOC).partes };
const lan = (tipo, valor, socio_id, x = {}) => ({ tipo, descricao: "R", valor, competencia: "2027-02-02", pago_em: "2027-02-02", origem_dinheiro: "caixa", socio_id, ...x });
test("separado + Caixa = dinheiro; cada retirada sai da parte certa e a Melora usa a dela investindo", () => {
  const d = base({ vendas: [venda("2027-01-05", 200, 100)], fechamentos: [fech], lancamentos: [lan("retirada", 10, "s1"), lan("investimento", 12, null)] });
  A.deepEqual(F.partes(d, "2027-02-10"), { caixa: 178, separado: 38, livre: 140 });
  const l = F.porSocio(d, "2027-02-10"); A.deepEqual(l.map(s => s.saldo), [5, 15, 18]); A.equal(l[2].patrimonio, 12);
});
test("retirada pontual além da parte sai do Caixa e é descontada depois", () => {
  const d = base({ vendas: [venda("2027-01-05", 200, 100)], fechamentos: [fech], lancamentos: [lan("retirada", 50, "s1")] });
  A.equal(F.porSocio(d, "2027-02-10")[0].saldo, -35); A.deepEqual(F.partes(d, "2027-02-10"), { caixa: 150, separado: 45, livre: 105 });
  d.fechamentos.push({ ...fech, mes: "2027-02-01" }); A.equal(F.porSocio(d, "2027-03-10")[0].saldo, -20);
});
test("aporte entra no caixa e conta para quem aportou; patrimônio soma o que foi pago do bolso", () => {
  const d = base({ lancamentos: [lan("aporte", 100, "s1"), lan("investimento", 30, "s1", { pago_em: "2026-12-01", origem_dinheiro: "bolso" })] });
  const l = F.porSocio(d, "2027-02-10"); A.equal(l[0].investido, 130); A.equal(l[2].patrimonio, 30); A.equal(l[2].saldo, 0); A.equal(F.partes(d, "2027-02-10").livre, 100);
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

test("vendas por trás de cada linha do relatório: a soma bate com a linha", () => {
  const v = (id, o) => ({ id, data:"2027-01-10", total:0, frete:0, custo:0, frete_quem:"cliente", itens:[], ...o });
  const d = { vendas:[
    v(1, { vendedor:"Ana", canal:"Feira", total:50, frete:10, itens:[{ nome:"Kit · 8 drips", qtd:1, preco:40 }] }),
    v(2, { vendedor:" ana ", empresa:"Loja", total:30, data:"2027-01-20", itens:[{ nome:"Kit · 5 drips", qtd:1, preco:20 }, { nome:"Moído", qtd:2, preco:5 }] }),
    v(3, { total:7, data:"2027-02-01" })] };
  A.deepEqual(F.vendasDe(d, "2027-01", "vendedor", "Ana").map(x => [x.v.id, x.valor]), [[2, 30], [1, 40]]);
  A.equal(F.vendasDe(d, "", "vendedor", "Ana").reduce((a, x) => a + x.valor, 0), F.porVendedor(d, "")[0].total);
  A.deepEqual(F.vendasDe(d, "", "vendedor", "").map(x => x.v.id), [3]);
  A.deepEqual(F.vendasDe(d, "2027-01", "produto", "kit").map(x => [x.valor, x.un]), [[20, 1], [40, 1]]);
  A.deepEqual(F.vendasDe(d, "2027-01", "canal", "Não informado").map(x => x.v.id), [2]);
  A.deepEqual(F.vendasDe(d, "2027-01", "mes", "2027-02").map(x => x.v.id), [3]);
});
