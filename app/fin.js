// Contas do financeiro (sem tela e sem rede). Testes: node --test tests/*.test.js
// Tudo é somado em centavos para não acumular erro de arredondamento.
(function (raiz) {
"use strict";
const c = v => Math.round((+v || 0) * 100);          // reais → centavos
const r = v => Math.round(v) / 100;                  // centavos → reais
const mesDe = d => (d || "").slice(0, 7);
const somaMes = (m, n) => { const [a, b] = m.split("-").map(Number), t = a * 12 + b - 1 + n; return `${Math.floor(t / 12)}-${String(t % 12 + 1).padStart(2, "0")}`; };
const soma = (l, f) => l.reduce((a, x) => a + f(x), 0);

// De onde saiu o dinheiro: o que foi marcado; sem marca, bolso antes do início das retiradas e caixa depois.
const origem = (data, marcada, cfg) => marcada || (data < cfg.inicio_retiradas ? "bolso" : "caixa");

// Item de compra do V2.1: estoque (vira custo quando vende), investimento (equipamento) ou despesa (não entra na venda).
const classeItem = i => i.categoria === "Equipamento" ? "investimento"
  : i.insumo && i.objetivo !== "Desenvolvimento" ? "estoque" : "despesa";
const partesCompra = k => {
  const p = { estoque: 0, investimento: 0, despesa: 0 };
  for (const i of k.itens || []) p[classeItem(i)] += c(i.custoFinal);
  p.estoque += c(k.total) - p.estoque - p.investimento - p.despesa;   // centavos de arredondamento
  return p;
};

// Frete cobrado do cliente está dentro de venda.total, mas é repassado: nunca é receita da Melora.
const receita = v => c(v.total) - (v.frete_quem === "melora" ? 0 : c(v.frete));
const freteMelora = v => v.frete_quem === "melora" ? c(v.frete) : 0;
const validos = d => d.lancamentos.filter(l => !l.cancelado);

// Resultado do mês pela data da venda e pela competência da despesa.
function resultado(d, mes) {
  const vs = d.vendas.filter(v => mesDe(v.data) === mes);
  const nat = Object.fromEntries(d.categorias.map(x => [x.id, x]));
  let fixas = 0, variaveis = 0; const porCat = {};
  for (const l of validos(d)) {
    if (l.tipo !== "despesa" || mesDe(l.competencia) !== mes) continue;
    const k = nat[l.categoria_id], v = c(l.valor);
    if (k && k.natureza === "fixa") fixas += v; else variaveis += v;
    const n = k ? k.nome : "Sem categoria"; porCat[n] = (porCat[n] || 0) + v;
  }
  let compras = 0, invest = 0;
  for (const k of d.compras) if (mesDe(k.data) === mes) { const p = partesCompra(k); compras += p.despesa; invest += p.investimento; }
  if (compras) porCat["Compras de teste e sem estoque"] = compras;
  for (const l of validos(d)) if (l.tipo === "investimento" && mesDe(l.competencia) === mes) invest += c(l.valor);
  variaveis += compras;
  const rec = soma(vs, receita), cmv = soma(vs, v => c(v.custo)), fr = soma(vs, freteMelora);
  const contrib = rec - cmv - fr - variaveis, lucro = contrib - fixas;
  // vendas necessárias para o lucro ser zero
  const equilibrio = fixas === 0 ? (contrib >= 0 ? 0 : null) : rec > 0 && contrib > 0 ? fixas * rec / contrib : null;
  return { mes, n: vs.length, receita: r(rec), cmv: r(cmv), frete: r(fr), variaveis: r(variaveis), fixas: r(fixas), lucro: r(lucro),
    investimentos: r(invest), equilibrio: equilibrio === null ? null : r(equilibrio),
    porCat: Object.entries(porCat).map(([nome, v]) => ({ nome, valor: r(v) })).sort((a, b) => b.valor - a.valor) };
}

// Vendas por vendedor. mes = "AAAA-MM" ou vazio para tudo. margem = vendas − custo − frete pago pela Melora.
function porVendedor(d, mes) {
  const g = {};
  for (const v of d.vendas) {
    if (mes && mesDe(v.data) !== mes) continue;
    const nome = (v.vendedor || "").trim(), x = g[nome.toLowerCase()] ||= { nome, n: 0, total: 0, margem: 0, aberto: 0 };
    x.n++; x.total += receita(v); x.margem += receita(v) - c(v.custo) - freteMelora(v); if (!v.pago) x.aberto += c(v.total);
  }
  const l = Object.values(g), t = soma(l, x => x.total);
  return l.sort((a, b) => !a.nome - !b.nome || b.total - a.total)   // sem vendedor fica por último
    .map(x => ({ nome: x.nome, n: x.n, total: r(x.total), ticket: r(x.total / x.n), margem: r(x.margem), aberto: r(x.aberto), parte: t ? x.total / t : 0 }));
}

// Tudo que entrou ou saiu, na data em que aconteceu. "bolso" não mexe no saldo do caixa.
function movimentos(d) {
  const cfg = d.config, m = [];
  const add = (data, desc, valor, tipo, o = "caixa", socio = null, ref = null) => valor && m.push({ data, desc, valor: r(valor), tipo, origem: o, socio_id: o === "bolso" ? socio || cfg.socio_padrao || null : socio, ref });
  for (const v of d.vendas) {
    if (v.pago) add(v.pago_em || v.data, "Venda · " + (v.cliente_nome || "sem nome"), c(v.total), "venda");
    if (c(v.frete)) add(v.data, "Frete · " + (v.cliente_nome || "sem nome"), -c(v.frete), "frete", origem(v.data, null, cfg));
  }
  for (const k of d.compras) { const p = partesCompra(k), o = origem(k.data, k.origem_dinheiro, cfg), n = `Compra ${k.codigo || ""} · ${k.loja || ""}`;
    add(k.data, n, -p.estoque, "estoque", o, k.socio_id, k.id); add(k.data, n, -p.investimento, "investimento", o, k.socio_id, k.id); add(k.data, n, -p.despesa, "despesa", o, k.socio_id, k.id); }
  for (const l of validos(d)) if (l.pago_em) add(l.pago_em, l.descricao, l.tipo === "aporte" ? c(l.valor) : -c(l.valor), l.tipo, l.origem_dinheiro, l.socio_id);
  return m.sort((a, b) => b.data.localeCompare(a.data));
}

// Saldo no fim do dia "ate". Se há saldo conferido, parte dele (vale para o início daquele dia).
function saldoCaixa(d, ate, movs = movimentos(d)) {
  const cfg = d.config, de = cfg.saldo_data || "", ini = cfg.saldo_data ? c(cfg.saldo_valor) : 0;
  return r(ini + soma(movs.filter(m => m.origem === "caixa" && m.data >= de && m.data <= ate), m => c(m.valor)));
}

// Base da divisão: só dinheiro que já entrou.
//  lucro    = recebido − fretes − custo dos produtos recebidos − despesas pagas
//  recebido = recebido − fretes
function baseMes(d, mes) {
  const rec = d.vendas.filter(v => v.pago && mesDe(v.pago_em || v.data) === mes);
  const recebido = soma(rec, v => c(v.total) - c(v.frete)), custo = soma(rec, v => c(v.custo));
  const desp = soma(validos(d).filter(l => l.tipo === "despesa" && l.pago_em && mesDe(l.pago_em) === mes), l => c(l.valor))
    + soma(d.compras.filter(k => mesDe(k.data) === mes), k => partesCompra(k).despesa);
  const lucro = recebido - custo - desp;
  return { recebido: r(recebido), custo: r(custo), despesas: r(desp), lucro: r(lucro), resultado: r(d.config.base_divisao === "recebido" ? recebido : lucro) };
}

// Divide entre os participantes ativos (fin_socios.pct). O Caixa (giro) fica com o que sobrar, inclusive os centavos.
const pctCaixa = socios => Math.round((100 - soma(socios.filter(s => s.ativo), s => +s.pct)) * 100) / 100;
function dividir(base, socios) {
  const b = Math.max(0, c(base)), partes = socios.filter(s => s.ativo).map(s => ({ id: s.id, nome: s.nome, tipo: s.tipo, pct: +s.pct, valor: r(Math.floor(b * s.pct / 100 + 1e-6)) }));
  const t = f => soma(partes.filter(f), p => c(p.valor)), i = t(p => p.tipo === "empresa"), s = t(p => p.tipo !== "empresa");
  return { giro: r(b - s - i), socios: r(s), invest: r(i), partes };
}

// Prévia do fechamento: prejuízo de meses anteriores é coberto antes de dividir.
function previa(d, mes) {
  const ant = d.fechamentos.filter(f => mesDe(f.mes) < mes).sort((a, b) => b.mes.localeCompare(a.mes))[0];
  const prej = ant ? Math.max(0, c(ant.prejuizo_anterior) - c(ant.resultado)) : 0;
  const b = baseMes(d, mes), base = Math.max(0, c(b.resultado) - prej);
  return { ...b, mes, prejuizo_anterior: r(prej), base: r(base), ...dividir(r(base), d.socios) };
}

// Vendas por trás de uma linha do relatório, da mais nova para a mais antiga. tipo: vendedor, produto, empresa, canal ou mes.
// valor = quanto a venda soma naquela linha (em produto, só os itens dele, sem desconto; em vendedor, sem o frete cobrado do cliente).
const SEM = "Não informado", nomeProd = n => (n || "").replace(/ · \d+ drips$/, "").trim() || SEM;
function vendasDe(d, mes, tipo, nome) {
  const k = nome.trim().toLowerCase(), igual = t => t.toLowerCase() === k, l = [];
  for (const v of d.vendas) {
    if (tipo === "mes" ? mesDe(v.data) !== nome : mes && mesDe(v.data) !== mes) continue;
    if (tipo === "produto") {
      const its = (v.itens || []).filter(i => igual(nomeProd(i.nome)));
      if (its.length) l.push({ v, valor: r(soma(its, i => i.qtd * c(i.preco))), un: its.reduce((a, i) => a + +i.qtd, 0) });
    } else if (tipo === "mes" || igual((v[tipo] || "").trim() || (tipo === "vendedor" ? "" : SEM))) l.push({ v, valor: tipo === "vendedor" ? r(receita(v)) : +v.total });
  }
  return l.sort((a, b) => b.v.data.localeCompare(a.v.data) || (b.v.criado_em || "").localeCompare(a.v.criado_em || ""));
}

// Meses já terminados, a partir do início das retiradas, que ainda não foram fechados.
function mesesAbertos(d, hoje) {
  const l = [], feitos = new Set(d.fechamentos.map(f => mesDe(f.mes)));
  for (let m = mesDe(d.config.inicio_retiradas); m < mesDe(hoje); m = somaMes(m, 1)) if (!feitos.has(m)) l.push(m);
  return l;
}

// Por participante: quanto pôs do bolso, quanto retirou e o saldo da parte dele (separado nos fechamentos − usado depois do início).
// Na "empresa", usado = investimentos pagos pelo caixa. Saldo negativo = retirou além da parte: quem cobriu foi o Caixa.
function porSocio(d, hoje, movs = movimentos(d).filter(m => m.data <= hoje)) {
  const ini = d.config.inicio_retiradas, sai = (l, f = () => true) => -soma(l.filter(f), m => c(m.valor));
  const linha = s => {
    const meus = movs.filter(m => (m.socio_id || null) === s.id), emp = s.tipo === "empresa";
    const investido = sai(meus, m => m.origem === "bolso") - sai(meus, m => m.tipo === "aporte");
    const usos = emp ? movs.filter(m => m.tipo === "investimento" && m.origem === "caixa").concat(meus.filter(m => m.tipo === "retirada")) : meus.filter(m => m.tipo === "retirada");
    const separado = soma(d.fechamentos, f => soma((f.partes || []).filter(p => p.id === s.id), p => c(p.valor)));
    return { id: s.id, nome: s.nome, tipo: s.tipo, pct: +s.pct, ativo: s.ativo, investido: r(investido), retirado: r(sai(usos)), falta: r(Math.max(0, investido - sai(usos))),
      saldo: r(separado - sai(usos, m => m.data >= ini)), ...(emp ? { patrimonio: r(sai(movs, m => m.tipo === "investimento")) } : {}) };
  };
  const l = d.socios.map(linha), sem = linha({ id: null, nome: "Sem sócio definido", tipo: "aporta", pct: 0, ativo: false });
  return sem.investido ? [...l, sem] : l;
}

// Dinheiro em caixa = o que está separado para os participantes + o Caixa (livre, para materiais e giro).
function partes(d, hoje) {
  const movs = movimentos(d).filter(m => m.data <= hoje), total = c(saldoCaixa(d, hoje, movs));
  const separado = soma(porSocio(d, hoje, movs), s => s.id ? Math.max(0, c(s.saldo)) : 0);
  return { caixa: r(total), separado: r(separado), livre: r(total - separado) };
}

const aPagar = d => validos(d).filter(l => !l.pago_em).sort((a, b) => a.vencimento.localeCompare(b.vencimento));
const aReceber = d => d.vendas.filter(v => !v.pago).sort((a, b) => (a.vence_em || a.data).localeCompare(b.vence_em || b.data));

// Converte os dados copiados do app V2.1 para as colunas da base. Aceita {vendas:[], compras:[], clientes:[]} com os documentos originais.
function doV2(arq) {
  if (!arq || !Array.isArray(arq.vendas) || !Array.isArray(arq.compras)) throw new Error("Estes dados não são a cópia do app de vendas.");
  const tels = Object.fromEntries((arq.clientes || []).filter(x => x.tel).map(x => [(x.nome || "").trim().toLowerCase(), x.tel]));
  const ok = d => { if (!/^\d{4}-\d\d-\d\d$/.test(d.data || "") || !d.id || !isFinite(+d.total)) throw new Error("Registro sem data, código ou valor: " + (d.id || "?")); return d; };
  return {
    vendas: arq.vendas.map(ok).map(v => ({ legado_id: v.id, data: v.data, cliente_nome: v.cliente || "", tel: v.tel || tels[(v.cliente || "").trim().toLowerCase()] || "",
      canal: v.canal || "", empresa: v.local || "", vendedor: v.vendedor || "", local_estoque: v.loc || "afogados", itens: v.itens || [], total: +v.total, custo: +v.custo || 0,
      frete: +v.frete || 0, frete_quem: v.freteQuem === "melora" ? "melora" : "cliente", pago: !!v.pago, forma_pagamento: v.pagamento || "", obs: v.obs || "", pedido_legado: v.pedidoId || "" })),
    compras: arq.compras.map(ok).map(k => ({ legado_id: k.id, codigo: k.codigo || "", data: k.data, loja: k.loja || "", local_estoque: k.loc || "afogados",
      itens: k.itens || [], frete: +k.frete || 0, total: +k.total })) };
}

const FIN = { mesDe, somaMes, origem, classeItem, resultado, porVendedor, vendasDe, nomeProd, movimentos, saldoCaixa, baseMes, pctCaixa, dividir, previa, mesesAbertos, partes, porSocio, aPagar, aReceber, doV2 };
if (typeof module !== "undefined" && module.exports) module.exports = FIN; else raiz.FIN = FIN;
})(globalThis);
