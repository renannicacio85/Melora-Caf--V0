// Contas de estoque, produção, compras e pedidos (sem tela e sem rede). Testes: tests/estoque.test.js
(function (raiz) {
"use strict";
const r2 = v => Math.round((+v || 0) * 100 + (v < 0 ? -1e-6 : 1e-6)) / 100;
const dig = t => String(t || "").replace(/\D/g, "");
const semAc = t => String(t || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim().toLowerCase();
const saldo = (d, tipo, id, loc) => d.saldos.reduce((a, s) => a + (s.tipo === tipo && s.item_id === id && (!loc || s.local_id === loc) ? +s.qtd : 0), 0);

// ---------- custo pela composição ----------
const ficha = (d, sku) => Object.fromEntries(d.composicao.filter(c => c.sku_id === sku).map(c => [c.insumo_id, +c.qtd]));
const custoDe = (d, f) => Object.entries(f).reduce((a, [i, q]) => a + q * (+d.insumos.find(x => x.id === i)?.custo_medio || 0), 0);
const custoSku = (d, sku) => custoDe(d, ficha(d, sku));
const consumo = (p, n, c) => p.kit ? { drip_can: c || 0, drip_trad: (n || p.kit) - (c || 0) } : p.consome || {};
const custoProduto = (d, p, n, c) => Object.entries(consumo(p, n, c)).reduce((a, [s, q]) => a + q * custoSku(d, s), 0) + custoDe(d, p.extras || {});

// ---------- projeção: os pedidos abertos cabem no estoque? ----------
// Pela ordem das datas: produção planejada soma, entrega desconta. Falta é o que passa do saldo do local.
function projecao(d, hoje, extra) {
  const bal = {}, falta = {}, res = {}, k = (l, s) => l + "|" + s, pad = d.locais[0]?.id;
  for (const s of d.saldos) if (s.tipo === "sku") bal[k(s.local_id, s.item_id)] = +s.qtd;
  const ev = [...d.producoes.filter(p => p.status === "planejada").map(p => ({ d: p.data || hoje, o: 0, p })),
    ...[...d.pedidos.filter(e => e.status === "novo" || e.status === "aberto"), ...(extra ? [extra] : [])].map(e => ({ d: e.data_entrega || "9999", o: 1, e }))].sort((a, b) => a.d.localeCompare(b.d) || a.o - b.o);
  for (const x of ev) {
    if (x.p) { const q = k(x.p.local_estoque || pad, x.p.sku_id); bal[q] = (bal[q] || 0) + +x.p.qtd; continue; }
    const l = x.e.local_estoque || pad, b = {}, f = {};
    for (const i of x.e.itens) { const p = d.produtos.find(q => q.id === (i.produto_id || i.pid)); if (p) for (const [s, q] of Object.entries(consumo(p, i.n, i.canela ?? i.c))) if (q) b[s] = (b[s] || 0) + q * i.qtd; }
    for (const [s, q] of Object.entries(b)) { const y = k(l, s), antes = bal[y] || 0, fx = Math.min(q, Math.max(0, q - Math.max(antes, 0))); bal[y] = antes - q;
      if (fx > 0) { f[s] = fx; const g = falta[y] ||= { sku: s, local: l, q: 0, d: x.d }; g.q += fx; if (x.d < g.d) g.d = x.d; } }
    res[x.e.id || "_novo"] = { ok: !Object.keys(f).length, falta: f };
  }
  return { res, falta: Object.values(falta) };
}

// ---------- blend ----------
const ehCafe = i => !!i && i.unidade === "g" && /caf[eé]/i.test(i.nome || "");
function comBlend(f, blend) {
  const o = { ...f };
  for (const [l, rows] of Object.entries(blend || {})) { if (!(l in o)) continue; const g = o[l]; delete o[l]; for (const x of rows) if (x.id && +x.pct > 0) o[x.id] = (o[x.id] || 0) + g * x.pct / 100; }
  return o;
}
const blendOk = b => Object.values(b || {}).every(rows => rows.every(x => x.id && +x.pct > 0) && Math.abs(rows.reduce((a, x) => a + (+x.pct || 0), 0) - 100) < .001);

// ---------- compras (mesma regra de salvar_compra) ----------
const BASE = { kg: ["g", 1000], g: ["g", 1], l: ["ml", 1000], ml: ["ml", 1], unid: ["un", 1], un: ["un", 1] };
// quanto uma unidade comprada vale na unidade do estoque; null = precisa perguntar
const fator = (uni, ins) => { const b = BASE[(uni || "").toLowerCase()]; return b && (!ins || b[0] === ins.unidade) ? b[1] : null; };
const baseUn = (uni, ins) => ins ? ins.unidade : (BASE[(uni || "").toLowerCase()] || ["un"])[0];
function compra(itens, frete, taxas, desconto, insumos) {
  const base = r2(itens.reduce((a, i) => a + (+i.valor || 0), 0)), ad = r2((+frete || 0) + (+taxas || 0) - (+desconto || 0));
  return { base, total: r2(base + ad), itens: itens.map(i => { const v = +i.valor || 0, q = +i.qtd || 0, ins = insumos.find(x => x.id === i.insumo), stk = !!ins || !!i.novo, f = stk ? fator(i.unidade, ins) ?? (+i.conteudo || 0) : 1, fin = base ? v + ad * v / base : 0;
    return { final: fin, extra: base ? ad * v / base : 0, porCompra: q ? fin / q : 0, unidades: stk ? q * f : 0, custoUn: stk && q * f ? fin / (q * f) : 0, un: baseUn(i.unidade, ins), pedeConteudo: stk && !!i.unidade && fator(i.unidade, ins) === null, estoca: stk }; }) };
}
const catItem = i => i.categoria || "Outro", objItem = i => i.objetivo || "Produto";
function analise(compras, por, filtro) {
  const rows = [], gs = {}, lj = {}, it = {}, cf = {}, dup = [], vis = {};
  for (const k of compras) for (const i of k.itens || []) rows.push({ ...i, g: por === "obj" ? objItem(i) : catItem(i), loja: k.loja || "Outra", data: k.data, cid: k.id });
  for (const x of rows) { const o = gs[x.g] ||= { nome: x.g, v: 0, n: 0 }; o.v += +x.custoFinal || 0; o.n++; }
  const sel = filtro && gs[filtro] ? filtro : "", R = sel ? rows.filter(x => x.g === sel) : rows, soma = l => l.reduce((a, x) => a + (+x.custoFinal || 0), 0);
  for (const x of R) {
    const l = lj[x.loja] ||= { nome: x.loja, v: 0, ids: new Set() }; l.v += +x.custoFinal || 0; l.ids.add(x.cid);
    const o = it[(x.insumo || "o:" + semAc(x.nome)) + "|" + semAc(x.marca)] ||= { nome: x.nome + (x.marca ? " · " + x.marca : ""), g: catItem(x) + " · " + objItem(x), un: x.un || "", v: 0, u: 0, n: 0, lojas: new Set() };
    o.v += +x.custoFinal || 0; o.n++; o.lojas.add(x.loja);
    if (+x.unidades > 0) { o.u += +x.unidades; const p = { cu: x.custoFinal / x.unidades, loja: x.loja, data: x.data }; if (!o.min || p.cu < o.min.cu) o.min = p; if (!o.max || p.cu > o.max.cu) o.max = p; if (!o.ult || p.data >= o.ult.data) o.ult = p; }
  }
  for (const x of rows) if (x.un === "g" && /caf[eé]/i.test(x.nome || "")) { const o = cf[semAc(x.marca) || "-"] ||= { nome: String(x.marca || "").trim() || "Sem origem informada", g: 0, v: 0, n: 0, datas: new Set() }; o.g += +x.unidades || 0; o.v += +x.custoFinal || 0; o.n++; o.datas.add(x.data); }
  for (const k of compras) { const y = [k.data, k.loja, (+k.total).toFixed(2), (k.itens || []).map(i => semAc(i.nome) + i.qtd).join()].join("|"); if (vis[y]) dup.push([vis[y], k]); else vis[y] = k; }
  const cs = sel ? compras.filter(k => (k.itens || []).some(i => (por === "obj" ? objItem(i) : catItem(i)) === sel)) : compras, ord = [...cs].sort((a, b) => b.total - a.total), v = (a, b) => b.v - a.v;
  return { sel, total: soma(rows), totalSel: soma(R), n: cs.length, grupos: Object.values(gs).sort(v), lojas: Object.values(lj).sort(v), itens: Object.values(it).sort(v), cafes: Object.values(cf).sort((a, b) => b.g - a.g), dup, cara: ord[0], barata: ord.length > 1 ? ord.at(-1) : null };
}

// ---------- contatos e pedido colado ----------
const fmtTel = t => { let d = dig(t); if (d.length >= 12 && d.startsWith("55")) d = d.slice(2); return d.length === 11 ? `(${d.slice(0,2)}) ${d.slice(2,7)}-${d.slice(7)}` : d.length === 10 ? `(${d.slice(0,2)}) ${d.slice(2,6)}-${d.slice(6)}` : t || ""; };
function lerVcf(txt) {
  const qp = s => { try { return decodeURIComponent(s.replace(/=\r?\n/g, "").replace(/=([0-9A-F]{2})/gi, "%$1")); } catch (e) { return s; } }, out = [];
  for (const card of txt.replace(/\r?\n[ \t]/g, "").split(/BEGIN:VCARD/i).slice(1)) { let nome = "", n = "", tel = "";
    for (const l of card.split(/\r?\n/)) { const i = l.indexOf(":"); if (i < 0) continue; const k = l.slice(0, i).toUpperCase().replace(/^ITEM\d+\./, ""), v = /QUOTED-PRINTABLE/.test(k) ? qp(l.slice(i + 1).trim()) : l.slice(i + 1).trim();
      if (/^FN(;|$)/.test(k)) nome = v; else if (/^N(;|$)/.test(k)) n = v.split(";").filter(Boolean).reverse().join(" "); else if (/^TEL(;|$)/.test(k) && !tel) tel = v.replace(/^tel:/i, ""); }
    nome = (nome || n).replace(/\\,/g, ",").trim(); if (nome || tel) out.push({ nome: nome || tel, tel }); }
  return out;
}
const acharCli = (l, nome, tel) => { const n = semAc(nome), t = dig(tel).slice(-8); return (t.length === 8 && l.find(c => dig(c.tel).slice(-8) === t)) || l.find(c => n && semAc(c.nome) === n); };
function lerMLR1(t) { const m = /MLR1\.([A-Za-z0-9_-]+)/.exec(t || ""); if (!m) return null; try { let b = m[1].replace(/-/g, "+").replace(/_/g, "/"); while (b.length % 4) b += "="; const o = JSON.parse(decodeURIComponent(escape(atob(b)))); return o && o.id && Array.isArray(o.it) ? o : null; } catch (e) { return null; } }

const EST = { r2, dig, semAc, saldo, ficha, custoDe, custoSku, consumo, custoProduto, projecao, ehCafe, comBlend, blendOk, fator, baseUn, compra, catItem, objItem, analise, fmtTel, lerVcf, acharCli, lerMLR1 };
if (typeof module !== "undefined" && module.exports) module.exports = EST; else raiz.EST = EST;
})(globalThis);
