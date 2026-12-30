// Carrinho de Vender e Pedidos (sem tela e sem rede). O banco refaz a conta em monta_itens/confere_valores (0028): as regras têm de ser iguais.
(function (raiz) {
"use strict";
const c = v => Math.round((+v || 0) * 100 + 1e-6), r = v => v / 100;
const so = (p, sku) => !p.kit && Object.keys(p.consome || {}).length === 1 && +p.consome[sku] === 1;
const drip = (ps, l) => ps.find(p => p.ativo && so(p, l === "c" ? "drip_can" : "drip_trad"));
const kits = ps => ps.filter(p => p.kit && p.ativo).sort((a, b) => a.kit - b.kit);
// acessório: um item por cor, com id "acessório|cor" (sem cores, só o id). qtd null = sem controle de estoque
const chave = i => i.cor ? i.pid + "|" + i.cor : i.pid;
function vendaveis(ps, acs, ant = []) {
  const l = [...ps];
  for (const a of acs) for (const k of a.cores?.length ? a.cores : [null]) l.push({ id: k ? a.id + "|" + k.nome : a.id, acc: a.id, cor: k?.nome || "", nome: a.nome + (k ? ` (${k.nome})` : ""), preco: +a.preco || 0, ativo: a.status === "a_venda" && +a.preco > 0, qtd: k ? +k.qtd || 0 : null, consome: {} });
  for (const i of ant) if (!l.some(p => p.id === chave(i)) && acs.some(a => a.id === i.pid)) l.push({ id: chave(i), acc: i.pid, cor: i.cor || "", nome: i.nome, preco: +i.preco, ativo: false, qtd: 0, consome: {} });
  return l;
}
// cart: { q: {pid: qtd}, t, c, pr: {pid: preço combinado} } · ant: itens já gravados (o preço deles não muda ao editar)
function montar(ps, cart, ant = []) {
  const pr = cart.pr || {}, fix = pid => pr[pid] == null ? {} : { preco: r(c(pr[pid])) };
  const de = (pid, n, novo) => { if (pr[pid] != null) return c(pr[pid]); const o = ant.find(i => chave(i) === pid && (i.n ?? null) === n); return o ? c(o.preco) : novo; };
  const itens = [], env = [], un = (p, qtd) => itens.push({ pid: p.id, nome: p.nome, qtd, preco: r(de(p.id, null, c(p.preco))) });
  for (const p of ps) if (cart.q[p.id] > 0) { un(p, cart.q[p.id]); env.push({ pid: p.id, qtd: cart.q[p.id], ...fix(p.id) }); }
  const n = cart.t + cart.c;
  if (n) {
    const k = kits(ps).filter(p => p.kit <= n).at(-1);
    env.push({ t: cart.t, c: cart.c, ...(k ? fix(k.id) : {}) });
    if (k) itens.push({ pid: k.id, nome: `${k.nome} · ${n} drips`, qtd: 1, n, c: cart.c, preco: r(de(k.id, n, Math.round(c(k.preco) * n / k.kit + 1e-6))) });
    else for (const l of ["t", "c"]) if (cart[l]) { const p = drip(ps, l); if (p) itens.push({ pid: p.id, nome: p.nome, qtd: cart[l], preco: r(de(p.id, null, c(p.preco))) }); }
  }
  return { itens, env, sub: r(itens.reduce((a, i) => a + i.qtd * c(i.preco), 0)) };
}
// desconto em reais: só sobre os produtos e nunca maior que eles
const desconto = (sub, tipo, v) => { const n = Math.max(0, +v || 0); return r(Math.min(c(sub), tipo === "pct" ? Math.round(c(sub) * Math.min(100, n) / 100 + 1e-6) : c(n))); };
const total = (sub, desc, frete, quem) => r(c(sub) - c(desc) + (quem === "cliente" ? c(frete) : 0));
// itens gravados → carrinho (para editar)
function abrir(ps, itens) {
  const cart = { q: {}, t: 0, c: 0 }, temKit = kits(ps).length > 0, dt = drip(ps, "t")?.id, dc = drip(ps, "c")?.id;
  for (const i of itens) {
    if (i.n) { cart.c += i.c * i.qtd; cart.t += (i.n - i.c) * i.qtd; }
    else if (temKit && i.pid === dt) cart.t += i.qtd; else if (temKit && i.pid === dc) cart.c += i.qtd;
    else cart.q[chave(i)] = (cart.q[chave(i)] || 0) + i.qtd;
  }
  return cart;
}
const VND = { montar, desconto, total, abrir, kits, drip, vendaveis, chave };
if (typeof module !== "undefined" && module.exports) module.exports = VND; else raiz.VND = VND;
})(globalThis);
