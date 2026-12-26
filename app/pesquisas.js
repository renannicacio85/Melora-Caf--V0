// MELORA APP: Relatórios, Pesquisas. Respostas da degustação (site/degustacao) por produto. Usa as funções de app.js e telas.js.
"use strict";
const PQ = { apresentacao:"Apresentação", aroma:"Aroma", sabor:"Sabor", cremosidade:"Cremosidade", corpo:"Corpo", canela:"Canela", docura:"Doçura", compra:"Compra" }, COMPRA = ["", "Tô fora", "Talvez", "Com certeza"];
const LINKQ = { "cappuccino-classico":"cappuccino", "cafe-tradicional":"tradicional", "cafe-canela-pura":"canela" };   // mesmas chaves de site/degustacao/produtos.js
let fQ = { prod:"", per:"", n:20 };
const rotQ = k => PQ[k] || k[0].toUpperCase() + k.slice(1), n1 = v => v.toLocaleString("pt-BR", { minimumFractionDigits:1, maximumFractionDigits:1 }), pct0 = (a, b) => b ? Math.round(a / b * 100) + "%" : "0%";
const mediaQ = l => l.length ? l.reduce((a, x) => a + x, 0) / l.length : 0, diaQ = r => new Intl.DateTimeFormat("en-CA", { timeZone:"America/Recife" }).format(new Date(r.criado_em));
const nomeQ = id => D.pesqProdutos.find(p => p.id === id)?.nome || id;
const resumoQ = l => { const ks = [...Object.keys(PQ), ...new Set(l.flatMap(r => Object.keys(r.notas)))].filter((k, i, a) => a.indexOf(k) === i && l.some(r => r.notas[k]));
  const per = ks.map(k => { const v = l.map(r => +r.notas[k]).filter(Boolean); return { k, m:mediaQ(v), n:v.length, baixas:v.filter(x => x <= 2).length }; });
  return { per, geral:mediaQ(l.flatMap(r => Object.values(r.notas).map(Number))), sim:l.filter(r => r.compra === 3).length, talvez:l.filter(r => r.compra === 2).length, nao:l.filter(r => r.compra === 1).length }; };
const periodoQ = () => { const de = fQ.per ? somaDia(hoje(), 1 - fQ.per) : ""; return D.pesquisas.filter(r => diaQ(r) >= de); };
const filtraQ = () => periodoQ().filter(r => !fQ.prod || r.produto_id === fQ.prod).reverse();
Object.assign(T, { pesquisas() {
  const l = filtraQ(), R = resumoQ(l), ids = [...new Set(D.pesquisas.map(r => r.produto_id))], sg = l.flatMap(r => Object.entries(r.sugestoes || {}).map(([k, t]) => ({ r, k, t }))), cli = l.filter(r => r.cliente_id).length, pior = [...R.per].sort((a, b) => a.m - b.m)[0], melhor = [...R.per].sort((a, b) => b.m - a.m)[0];
  const quem = r => { const c = D.clientes.find(x => x.id === r.cliente_id); return { nome:c?.nome || r.nome || "Anônimo", tel:c?.tel }; };
  const seg = (k, ops) => `<div class="seg w">${ops.map(([v, t]) => `<button data-a="fq" data-k="${k}" data-v="${esc(v)}" aria-pressed="${String(fQ[k]) === String(v)}">${esc(t)}</button>`).join("")}</div>`;
  return `<div class="ph"><h2>Pesquisas</h2><div class="acts" style="margin:0"><button class="btn ghost sm" data-a="linkQ">Copiar link</button>${l.length ? '<button class="btn ghost sm" data-a="csvQ">Copiar planilha</button>' : ""}</div></div>
  ${ids.length > 1 ? seg("prod", [["", "Todos"], ...ids.map(i => [i, nomeQ(i)])]) : ""}${seg("per", [["", "Desde o início"], ["30", "30 dias"], ["7", "7 dias"]])}
  ${!l.length ? `<div class="card"><p class="empty">Nenhuma resposta ${D.pesquisas.length ? "neste filtro" : "ainda. Copie o link e mande para quem provou"}.</p></div>` : `
  <div class="hero"><p>${esc(fQ.prod || ids.length === 1 ? nomeQ(fQ.prod || ids[0]) : "Todos os produtos")}</p><div class="big">${n1(R.geral)} de 5</div><p>${q1(l.length, "resposta", "respostas")}${melhor && melhor.m > pior.m ? ` · ponto forte: ${rotQ(melhor.k).toLowerCase()} · melhorar: ${rotQ(pior.k).toLowerCase()}` : ""}</p></div>
  <div class="kp"><div><span>Comprariam com certeza</span><b>${pct0(R.sim, l.length)}</b><small>${R.sim} de ${l.length}</small></div><div><span>Se identificaram</span><b>${cli}</b><small>estão em Clientes</small></div><div><span>Sugestões</span><b>${sg.length}</b></div></div>
  <div class="g2"><div class="card"><h3>Nota por pergunta</h3>${R.per.map(p => barra(rotQ(p.k), p.m, 5, n1(p.m) + (p.baixas ? ` · ${q1(p.baixas, "nota baixa", "notas baixas")}` : ""))).join("")}<p class="note">De 1 a 5. Nota baixa é 1 ou 2.</p></div>
   <div class="card"><h3>Levaria pra casa?</h3>${[["Com certeza", R.sim], ["Talvez", R.talvez], ["Tô fora", R.nao]].map(([t, n]) => barra(t, n, l.length, `${n} · ${pct0(n, l.length)}`)).join("")}</div></div>
  ${ids.length > 1 && !fQ.prod ? `<div class="card"><h3>Comparar produtos</h3><div class="scroll"><table><tr><th>Produto</th><th>Respostas</th><th>Nota</th><th>Comprariam</th></tr>${ids.map(i => { const x = l.filter(r => r.produto_id === i), y = resumoQ(x); return x.length ? `<tr><td>${esc(nomeQ(i))}</td><td>${x.length}</td><td>${n1(y.geral)}</td><td>${pct0(y.sim, x.length)}</td></tr>` : ""; }).join("")}</table></div></div>` : ""}
  ${sg.length ? `<div class="card"><h3>Sugestões</h3>${sg.slice(0, fQ.n).map(({ r, k, t }) => ln(`${esc(t)}<br><span class="note">${esc([rotQ(k), !fQ.prod && ids.length > 1 && nomeQ(r.produto_id), quem(r).nome, fd(diaQ(r))].filter(Boolean).join(" · "))}</span>`, r.notas[k] ? r.notas[k] + " de 5" : COMPRA[r.compra])).join("")}</div>` : ""}
  <div class="card"><h3>Respostas</h3>${l.slice(0, fQ.n).map(r => { const q = quem(r); return `<div class="it"><div class="a"><b>${esc(q.nome)}</b><b>${n1(mediaQ(Object.values(r.notas).map(Number)))}</b></div><span class="note">${esc([fd(diaQ(r)), !fQ.prod && ids.length > 1 && nomeQ(r.produto_id), q.tel && E.fmtTel(q.tel), COMPRA[r.compra]].filter(Boolean).join(" · "))}<br>${esc(Object.entries(r.notas).sort((a, b) => Object.keys(PQ).indexOf(a[0]) - Object.keys(PQ).indexOf(b[0])).map(([k, v]) => `${rotQ(k)} ${v}`).join(" · "))}</span><div class="acts">${q.tel ? `<a class="btn ghost sm" href="${esc(wa(q.tel, `Oi, ${q.nome.split(" ")[0]}! Aqui é da Melora Café. Obrigado por provar o ${nomeQ(r.produto_id)}!`))}" target="_blank" rel="noopener">WhatsApp</a>` : ""}${acao("apagaQ", r.id, "Excluir")}</div></div>`; }).join("")}${Math.max(l.length, sg.length) > fQ.n ? '<div class="acts"><button class="btn ghost" data-a="maisQ">Mostrar mais</button></div>' : ""}</div>`}`;
} });
Object.assign(A, {
  fq: d => { fQ[d.k] = d.v; fQ.n = 20; fica(); },
  maisQ: () => { fQ.n += 40; fica(); },
  linkQ: () => janela("Link da pesquisa", `<label>Qual link<select name="p">${op([["", "Link único: a pessoa escolhe o produto"], ...D.pesqProdutos.filter(p => p.ativo).map(p => [p.id, "Direto: " + p.nome])], "")}</select></label>`, async f => {
    const u = new URL("../degustacao/", location.href.split("#")[0]); if (LINKQ[f.p]) u.searchParams.set("p", LINKQ[f.p]); await navigator.clipboard.writeText(u.href); return "Link copiado" + (f.p ? ": " + nomeQ(f.p) : ""); }, { ok:"Copiar link" }),
  // célula que começa com = + - @ vira fórmula na planilha: o apóstrofo impede
  csvQ: () => { const l = filtraQ(), ks = [...new Set(l.flatMap(r => Object.keys(r.notas)))], sk = [...ks, "compra"], c = v => String(v ?? "").replace(/[\t\r\n]+/g, " ").replace(/^(?=[=+\-@])/, "'");
    copia([["data", "produto", "nome", "telefone", ...ks.map(rotQ), "Compraria", ...sk.map(k => "Sugestão: " + rotQ(k))], ...l.map(r => { const x = D.clientes.find(y => y.id === r.cliente_id); return [diaQ(r), nomeQ(r.produto_id), x?.nome || r.nome || "Anônimo", x?.tel, ...ks.map(k => r.notas[k]), COMPRA[r.compra], ...sk.map(k => r.sugestoes?.[k])]; })].map(x => x.map(c).join("\t")).join("\n"), "Copiado. Cole no Excel ou no Google Planilhas."); },
  apagaQ: d => janela("Excluir resposta", '<p style="margin:0">A resposta sai das médias. O cadastro do cliente continua.</p>', async () => { await apaga("pesquisas", d.id); return "Resposta excluída"; }, { ok:"Excluir" })
});
