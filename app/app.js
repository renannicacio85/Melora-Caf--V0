// MELORA APP: sessão, dados, financeiro e ajustes. As telas de vendas, estoque, relatórios e gerencial estão em telas.js.
"use strict";
const U = window.MELORA.supabaseUrl, ANON = window.MELORA.supabaseAnon, KEY = "melora-app", F = window.FIN, E = window.EST;
const $ = s => document.querySelector(s);
const esc = t => String(t ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const brl = v => (Object.is(+v, -0) ? 0 : +v || 0).toLocaleString("pt-BR", { style:"currency", currency:"BRL" });
const hoje = () => new Intl.DateTimeFormat("en-CA", { timeZone:"America/Recife" }).format(new Date());
const fd = d => d ? d.slice(8,10) + "/" + d.slice(5,7) + (d.slice(0,4) === hoje().slice(0,4) ? "" : "/" + d.slice(2,4)) : "";
const MES = ["janeiro","fevereiro","março","abril","maio","junho","julho","agosto","setembro","outubro","novembro","dezembro"];
const nm = m => MES[+m.slice(5) - 1] + " " + m.slice(0,4), nmc = m => MES[+m.slice(5) - 1].slice(0,3) + "/" + m.slice(2,4);
const fimMes = m => new Date(Date.UTC(+m.slice(0,4), +m.slice(5), 0)).toISOString().slice(0,10);
const somaMesData = (d, n) => { const m = F.somaMes(d.slice(0,7), n), u = fimMes(m); return m + "-" + (d.slice(8) > u.slice(8) ? u.slice(8) : d.slice(8)); };
const val = s => { const n = Number(String(s).trim().replace(/\s|R\$/g, "").replace(/\.(?=\d{3}(\D|$))/g, "").replace(",", ".")); return isFinite(n) ? Math.round(n * 100) / 100 : NaN; };
const vtxt = v => v == null || v === "" ? "" : Number(v).toFixed(2).replace(".", ",");

// ---------- avisos ----------
let tt; const toast = (t, desfaz) => { const el = $("#toast"); el.textContent = t; if (desfaz) { const b = document.createElement("button"); b.textContent = "Desfazer"; b.onclick = () => { el.hidden = true; faz(desfaz); }; el.append(b); }
  el.hidden = false; clearTimeout(tt); tt = setTimeout(() => el.hidden = true, desfaz ? 7000 : 3200); };

// ---------- sessão ----------
let ses = null, renova = null; try { ses = JSON.parse(localStorage.getItem(KEY)); } catch (e) {}
const guarda = s => { ses = s; s ? localStorage.setItem(KEY, JSON.stringify(s)) : localStorage.removeItem(KEY); };
const sair = m => { guarda(null); D = null; if ($("#dlg").open) $("#dlg").close(); $("#tela").innerHTML = ""; $("#app").hidden = true; document.title = "MELORA APP"; $("#login").hidden = false; $("#lErr").textContent = m || ""; };
// o painel do site (Gerencial) usa a mesma sessão: se ele renovou, vale aqui também
const relê = () => { try { const n = JSON.parse(localStorage.getItem(KEY)); if (n && n.exp > (ses?.exp || 0)) ses = n; } catch (e) {} };
addEventListener("storage", e => { if (e.key !== KEY) return; if (e.newValue) relê(); else if (ses) sair("Sessão encerrada."); });
const auth = async (grant, body) => {
  const r = await fetch(`${U}/auth/v1/token?grant_type=${grant}`, { method:"POST", headers:{ apikey:ANON, "Content-Type":"application/json" }, body: JSON.stringify(body) });
  const j = await r.json().catch(() => ({})); if (!r.ok) { const e = new Error(j.error_description || j.msg || "falha no login"); e.status = r.status; throw e; }
  guarda({ access:j.access_token, refresh:j.refresh_token, exp: Date.now() + (j.expires_in - 60) * 1000 });
};
const api = async (path, opt = {}) => {
  if (!ses) throw new Error("Entre de novo.");
  if (Date.now() > ses.exp) relê();
  if (Date.now() > ses.exp) {   // várias leituras em paralelo dividem a mesma renovação
    renova ||= auth("refresh_token", { refresh_token: ses.refresh }).finally(() => renova = null);
    try { await renova; } catch (e) { if (e.status) sair("Sessão expirada, entre de novo."); throw e; } }
  const r = await fetch(U + "/rest/v1/" + path, { ...opt, headers:{ apikey:ANON, Authorization:"Bearer " + ses.access, "Content-Type":"application/json", Prefer:"return=representation", ...opt.headers } });
  const t = await r.text(); let j = null; try { j = t ? JSON.parse(t) : null; } catch (e) {}
  if (r.status === 401) { sair("Sessão expirada, entre de novo."); throw new Error("Sessão expirada."); }
  if (!r.ok) throw new Error(j?.message || "Erro " + r.status);
  return j;
};
const todos = async (tab, ordem, sel = "*") => { const l = []; for (;;) { const p = await api(`${tab}?select=${sel}&order=${ordem}&limit=1000&offset=${l.length}`); l.push(...p); if (p.length < 1000) return l; } };
const cria = (t, b) => api(t, { method:"POST", body: JSON.stringify(b) });
// sem linha alterada = alguém apagou ou não há permissão: não pode parecer que salvou
const muda = async (t, id, b) => { const r = await api(`${t}?id=eq.${id}`, { method:"PATCH", body: JSON.stringify(b) }); if (!r?.length) throw new Error("Registro não encontrado. Atualize a página."); return r; };
const apaga = (t, id) => api(`${t}?id=eq.${id}`, { method:"DELETE" });
const rpc = (f, b) => api("rpc/" + f, { method:"POST", body: JSON.stringify(b) });

// ---------- dados ----------
let D = null, mes = hoje().slice(0,7), abaContas = "pagar", vendTudo = false, imp = null;
let dono = false;
const carregar = async quieto => {
  if (dono) await rpc("fin_gerar_recorrentes", { p_ate: fimMes(F.somaMes(hoje().slice(0,7), 1)) });
  const [vendas, todosP, produtos, skus, saldos, locais, equipe, insumos, composicao, clientes, listas, producoes, movs, pesquisas, pesqProdutos, acessorios] = await Promise.all([todos("vendas","data,criado_em,id"),
    todos("pedidos","criado_em,id","*,itens:pedido_itens(id,qtd,cor,n,canela,preco,produto_id,acessorio_id,produto:produtos(nome,kit),acessorio:acessorios(nome))"),
    api("produtos?select=*&order=ordem,nome"), api("skus?select=*&order=ordem,nome"), todos("saldos","item_id,local_id,tipo"), api("locais?select=*&order=id"), api("equipe?select=*&order=nome"),
    todos("insumos","nome"), todos("composicao","sku_id,insumo_id"), todos("clientes","nome,id"), api("listas?select=*&order=ordem,nome"), todos("producoes","data,criado_em,id"), api("movimentos?select=*&order=criado_em.desc,id.desc&limit=400"),
    todos("pesquisas","criado_em,id"), api("pesquisa_produtos?select=*&order=criado_em"), api("acessorios?select=id,nome,grupo,preco,status,cores,ordem&order=ordem,nome")]);
  // em andamento: falta entregar ou receber
  const pedidos = todosP.filter(p => !["cancelado"].includes(p.status) && !p.venda_no_v2 && (p.status !== "entregue" || p.pagamento_status !== "pago")).sort((a, b) => (a.data_entrega || "9").localeCompare(b.data_entrega || "9"));
  const fin = !dono ? {} : await Promise.all([
    api("fin_config?select=*"), todos("fin_socios","criado_em,id"), todos("fin_categorias","nome"), todos("fin_recorrencias","dia,id"),
    todos("fin_lancamentos","vencimento,id"), todos("fin_fechamentos","mes"), todos("compras","data,criado_em,id")])
    .then(([cfg, socios, categorias, recorrencias, lancamentos, fechamentos, compras]) => ({ config: cfg[0], socios, categorias, recorrencias, lancamentos, fechamentos, compras }));
  const promo = todosP.filter(p => p.aceita_promo && p.tel).sort((a, b) => (b.aceita_promo_em || "").localeCompare(a.aceita_promo_em || "")).filter((p, i, l) => l.findIndex(x => x.tel === p.tel) === i);
  D = { vendas, pedidos, todosP, produtos, skus, saldos, locais, equipe, insumos, composicao, clientes, listas, producoes, movs, pesquisas, pesqProdutos, acessorios, promo, ...fin };
  $("#nPed").textContent = pedidos.filter(p => p.status === "novo").length; $("#nPed").hidden = $("#nPed").textContent === "0";
  if (!quieto) desenha();
};
let ocup = false;
const faz = async fn => { if (ocup) return false; ocup = true; try { await fn(); await carregar(); return true; } catch (e) { const el = $("#dlg").open && $("#dlg .err"); el ? el.textContent = e.message : toast(e.message); return false; } finally { ocup = false; } };
const entrar = async () => {
  dono = await rpc("eh_dono", {}) === true; if (!dono && await rpc("eh_equipe", {}) !== true) return sair("Esta conta ainda não foi liberada. Peça ao dono.");
  document.querySelectorAll("nav.tabs [data-dono]").forEach(e => e.hidden = !dono); $("#bSair").hidden = dono; V = null; ultima = "";
  await carregar(); $("#login").hidden = true; $("#app").hidden = false; desenha(); };
$("#fLogin").onsubmit = async e => { e.preventDefault(); const b = $("#fLogin button"); b.disabled = true; $("#lErr").textContent = "";
  try { await auth("password", { email: $("#lEmail").value.trim(), password: $("#lSenha").value }); $("#lSenha").value = ""; await entrar(); }
  catch (er) { $("#lErr").textContent = /invalid/i.test(er.message) ? "E-mail ou senha incorretos." : er.message; } b.disabled = false; };

// ---------- telas ----------
const navMes = () => `<div class="mes"><button data-a="mes" data-n="-1" aria-label="Mês anterior">‹</button><b>${nm(mes)}</b><button data-a="mes" data-n="1" aria-label="Próximo mês">›</button></div>`;
const ln = (a, b, k = "") => `<div class="ln ${k}"><span>${a}</span><span>${b}</span></div>`;
const socio = id => D.socios.find(s => s.id === id)?.nome || "sem sócio definido";
const q1 = (n, a, b) => n + " " + (n === 1 ? a : b);
const pc = v => Number(v).toLocaleString("pt-BR") + "%";
const TS = { aporta:["aporta e retira","Põe dinheiro e faz retiradas"], retira:["só retira","Só faz retiradas"], empresa:["investe na empresa","É a própria Melora: o que retira vira investimento e patrimônio"] };
const lnPartes = v => v.partes.map(x => ln(`${esc(x.nome)} · ${pc(x.pct)}`, brl(x.valor))).join("") + ln("Caixa · " + pc(Math.round((100 - v.partes.reduce((a, x) => a + x.pct, 0)) * 100) / 100), brl(v.giro));
const T = {
painel() {
  const h = hoje(), x = F.resultado(D, mes), p = F.partes(D, h), pg = F.aPagar(D), rc = F.aReceber(D), meta = +D.config.meta_vendas, at = pg.filter(l => l.vencimento < h);
  const inv = F.porSocio(D, h).reduce((a, s) => a + s.investido, 0), ab = F.mesesAbertos(D, h);
  const sum = (l, k) => l.reduce((a, i) => a + +i[k], 0);
  return `<div class="ph"><h2>Resumo</h2>${navMes()}</div>
  ${ab.length ? `<div class="card"><h3>Fechar ${nm(ab[0])}</h3><p class="note" style="margin-bottom:12px">O mês terminou. Confira os números e separe a parte de cada um.</p><a class="btn" href="#socios">Conferir e fechar</a></div>` : ""}
  ${D.pedidos.length ? `<div class="card"><h3>${q1(D.pedidos.length, "pedido em andamento", "pedidos em andamento")}</h3><div class="acts" style="margin-top:0"><a class="btn sm" href="#pedidos">Ver pedidos</a></div></div>` : ""}${semCusto()}
  <div class="hero"><p>${x.lucro < 0 ? "Prejuízo" : "Lucro"} de ${nm(mes)}</p><div class="big">${brl(x.lucro)}</div><p>${x.receita ? `${brl(x.receita)} em ${x.n} venda${x.n > 1 ? "s" : ""} · margem de ${Math.round(x.lucro / x.receita * 100)}%` : "Nenhuma venda neste mês"}</p></div>
  <div class="kp"><a href="#caixa"><span>Em caixa hoje</span><b class="${p.caixa < 0 ? "bad" : ""}">${brl(p.caixa)}</b></a>
   <a href="#contas" data-a="receber"><span>A receber</span><b>${brl(sum(rc, "total"))}</b><small>${q1(rc.length, "venda", "vendas")}</small></a>
   <a href="#contas" data-a="pagar"><span>A pagar</span><b>${brl(sum(pg, "valor"))}</b><small class="${at.length ? "bad" : ""}">${at.length ? q1(at.length, "vencida", "vencidas") : q1(pg.length, "conta", "contas")}</small></a>
   <a href="#socios"><span>Investido do bolso</span><b>${brl(inv)}</b></a></div>
  <div class="g2"><div class="card"><h3>De onde vem o resultado</h3>
    ${ln("Vendas", brl(x.receita))}${ln("Custo dos produtos vendidos", brl(-x.cmv))}${x.frete ? ln("Frete pago pela Melora", brl(-x.frete)) : ""}
    ${ln("Despesas", brl(-(x.fixas + x.variaveis)))}${x.porCat.map(k => ln(esc(k.nome), brl(-k.valor), "sub")).join("")}
    ${ln(x.lucro < 0 ? "Prejuízo" : "Lucro", brl(x.lucro), "tot")}
    ${x.investimentos ? `<p class="note">Além disso, ${brl(x.investimentos)} em equipamentos. É investimento, não entra no lucro.</p>` : ""}</div>
   <div class="card"><h3>Meta e ponto de equilíbrio</h3>
    ${meta ? `<div class="meter"><i style="width:${Math.min(100, x.receita / meta * 100)}%"></i></div>${ln(`Vendido, ${Math.round(x.receita / meta * 100)}% da meta`, brl(x.receita))}${ln("Meta do mês", brl(meta))}${ln(x.receita >= meta ? "Passou da meta em" : "Falta vender", brl(Math.abs(meta - x.receita)))}` : `<p class="empty">Sem meta definida.</p><a class="btn ghost sm" href="#ajustes">Definir meta</a>`}
    ${x.fixas ? ln("Vendas para cobrir os custos", x.equilibrio === null ? "sem base" : brl(x.equilibrio)) : ""}
    <p class="note">${x.fixas ? (x.equilibrio !== null && x.receita >= x.equilibrio ? "Os custos do mês já estão cobertos." : "As despesas fixas ainda não estão cobertas.") : "Lance as despesas fixas para saber quanto precisa vender para cobrir os custos."}</p></div></div>
  <div class="acts"><a class="btn ghost" href="#geral">Ver relatórios de vendas e lucro</a></div>`;
},
contas() {
  const h = hoje(), pg = F.aPagar(D), rc = F.aReceber(D), p = abaContas === "pagar";
  const quando = d => { const n = Math.round((Date.parse(d) - Date.parse(h)) / 864e5); return n < 0 ? `<span class="pill r">venceu há ${-n} dia${n < -1 ? "s" : ""}</span>` : n === 0 ? `<span class="pill r">vence hoje</span>` : `<span class="note">vence ${fd(d)}</span>`; };
  return `<div class="ph"><h2>Contas</h2></div><div class="seg"><button data-a="pagar" aria-pressed="${p}">A pagar<br>${brl(pg.reduce((a, l) => a + +l.valor, 0))}</button><button data-a="receber" aria-pressed="${!p}">A receber<br>${brl(rc.reduce((a, v) => a + +v.total, 0))}</button></div><div class="card">` +
  (p ? pg.map(l => `<div class="it"><div class="a"><b>${esc(l.descricao)}</b><b>${brl(l.valor)}</b></div>${quando(l.vencimento)} ${l.recorrencia_id ? '<span class="pill">todo mês</span>' : ""} ${l.origem_dinheiro === "bolso" ? '<span class="pill">do bolso</span>' : ""}
     <div class="acts"><button class="btn sm" data-a="pagarL" data-id="${l.id}">Marcar como paga</button><button class="btn ghost sm" data-a="editaL" data-id="${l.id}">Editar</button></div></div>`).join("") || `<p class="empty">Nenhuma conta a pagar.</p>`
   : rc.map(v => { const n = Math.round((Date.parse(h) - Date.parse(v.data)) / 864e5);
     return `<div class="it"><div class="a"><b>${esc(v.cliente_nome || "Sem nome")}</b><b>${brl(v.total)}</b></div><span class="note">${n > 0 ? `vendido em ${fd(v.data)}, há ${q1(n, "dia", "dias")}` : "vendido hoje"}</span> ${v.vence_em ? quando(v.vence_em) : ""}
     <div class="acts"><button class="btn sm" data-a="recebe" data-id="${v.id}">Recebi</button>${v.tel ? `<a class="btn ghost sm" target="_blank" rel="noopener" href="${esc(zap(v))}">Cobrar no WhatsApp</a>` : ""}<button class="btn ghost sm" data-a="combina" data-id="${v.id}">Combinar data</button></div></div>`; }).join("") || `<p class="empty">Tudo recebido.</p>`) + `</div>`;
},
caixa() {
  const h = hoje(), movs = F.movimentos(D), ls = movs.filter(m => F.mesDe(m.data) === mes), cx = ls.filter(m => m.origem === "caixa"), s = (l, f) => l.filter(f).reduce((a, m) => a + m.valor, 0);
  const ant = new Date(Date.parse(mes + "-01") - 864e5).toISOString().slice(0,10), fim = fimMes(mes), ate = fim < h ? fim : h, ini = D.config.saldo_data;
  const vis = cx.filter(m => m.data <= ate && (!ini || m.data >= ini)), fut = mes > h.slice(0,7);
  const NT = { venda:"venda", frete:"frete", estoque:"insumos", despesa:"despesa", investimento:"investimento", aporte:"aporte", retirada:"retirada" };
  return `<div class="ph"><h2>Caixa</h2>${navMes()}</div>${fut ? '<div class="card"><p class="empty">Este mês ainda não começou.</p></div>' : `<div class="card">
   ${ln(ini && F.mesDe(ini) === mes ? `Saldo conferido em ${fd(ini)}` : "Saldo no começo do mês", brl(ini && F.mesDe(ini) === mes ? D.config.saldo_valor : F.saldoCaixa(D, ant, movs)))}${ln("Entrou", brl(s(vis, m => m.valor > 0)))}${ln("Saiu", brl(s(vis, m => m.valor < 0)))}
   ${ln(ate === h ? "Saldo hoje" : "Saldo no fim do mês", brl(F.saldoCaixa(D, ate, movs)), "tot")}
   ${s(ls, m => m.origem === "bolso") ? `<p class="note">Fora do caixa: ${brl(-s(ls, m => m.origem === "bolso"))} saíram do bolso dos sócios e contam como investimento.</p>` : ""}
   <div class="acts"><button class="btn ghost sm" data-a="saldo">Conferir saldo</button></div></div>
  <div class="card"><h3>Movimentos</h3>${ls.map(m => `<div class="it"><div class="a"><b style="font-weight:600">${esc(m.desc)}</b><b class="${m.valor < 0 ? "bad" : "good"}">${brl(m.valor)}</b></div><span class="note">${fd(m.data)}</span> <span class="pill">${NT[m.tipo]}</span> ${m.origem === "bolso" ? `<span class="pill">do bolso · ${esc(socio(m.socio_id))}</span>` : ""}
   ${m.ref ? `<div class="acts"><button class="btn ghost sm" data-a="origem" data-id="${m.ref}">Quem pagou</button></div>` : ""}</div>`).join("") || '<p class="empty">Nenhum movimento neste mês.</p>'}</div>`}`;
},
socios() {
  const h = hoje(), c = D.config, p = F.partes(D, h), ab = F.mesesAbertos(D, h), comecou = h >= c.inicio_retiradas, m = ab[0] || (comecou ? h.slice(0,7) : null), v = m && F.previa(D, m), ls = F.porSocio(D, h).filter(s => s.ativo || s.investido || s.retirado || s.saldo), px = F.pctCaixa(D.socios), at = D.socios.filter(s => s.ativo);
  const muda = '<button class="btn ghost sm" data-a="divisao">Definir percentuais</button>', falta = at.length && px === 100 ? '<p class="note">Percentuais ainda não definidos: por enquanto, tudo fica no Caixa.</p>' : "";
  return `<div class="ph"><h2>Sócios e retiradas</h2></div>
  ${!comecou ? `<div class="card"><h3>As retiradas começam em ${fd(c.inicio_retiradas)}</h3><p>Até lá, tudo o que sai conta como investimento do bolso. Depois, o ${c.base_divisao === "lucro" ? "lucro recebido" : "dinheiro recebido"} de cada mês é dividido assim:</p>
    ${at.map(s => ln(esc(s.nome), pc(s.pct))).join("")}${ln("Caixa (o que sobrar)", pc(px), "tot")}${falta}<div class="acts">${muda}</div></div>`
  : `<div class="card"><h3>${ab.length ? "Fechar " + nm(m) : "Prévia de " + nm(m)}</h3>${ln("Recebido, sem fretes", brl(v.recebido))}
    ${c.base_divisao === "lucro" ? ln("Custo dos produtos (fica para repor estoque)", brl(-v.custo)) + ln("Despesas pagas", brl(-v.despesas)) : ""}${v.prejuizo_anterior ? ln("Prejuízo de meses anteriores", brl(-v.prejuizo_anterior)) : ""}
    ${ln("Para dividir", brl(v.base), "tot")}${lnPartes(v)}${falta}
    <p class="note">${ab.length ? "Ao fechar, estes valores e percentuais ficam guardados neste mês." : "O mês ainda está correndo. Dá para fechar a partir do dia 1º."}</p><div class="acts">${ab.length ? `<button class="btn" data-a="fechar" data-m="${m}">Fechar ${nm(m)}</button>` : ""}${muda}</div></div>`}
  <div class="card"><h3>Participantes</h3>${ls.map(s => `<div class="it"><div class="a"><b>${esc(s.nome)}</b><span>${s.id ? (s.ativo ? pc(s.pct) : "fora da divisão") : ""}</span></div>${s.id ? `<span class="pill">${TS[s.tipo][0]}</span>` : ""}
    ${s.tipo === "empresa" ? ln("Patrimônio: tudo o que já foi investido", brl(s.patrimonio)) + ln("Pago com o dinheiro da Melora", brl(s.retirado)) : (s.tipo === "aporta" || s.investido ? ln("Aportou (do bolso)", brl(s.investido)) : "") + ln("Já retirou", brl(s.retirado)) + (s.investido ? ln("Falta recuperar", brl(s.falta)) : "")}
    ${s.id && (comecou || s.saldo) ? ln(s.tipo === "empresa" ? "Separado para investir" : "Pode retirar agora", brl(Math.max(0, s.saldo))) + (s.saldo < 0 ? `<p class="note">Usou ${brl(-s.saldo)} além da parte. Saiu do Caixa e será descontado das próximas divisões.</p>` : "") : ""}
    ${s.id ? `<div class="acts">${s.ativo ? `<button class="btn sm" data-a="novo" data-t="retirada" data-s="${s.id}">${s.tipo === "empresa" ? "Investir" : "Retirar"}</button>` : ""}${s.ativo && s.tipo === "aporta" ? `<button class="btn ghost sm" data-a="novo" data-t="aporte" data-s="${s.id}">Aportar</button>` : ""}<button class="btn ghost sm" data-a="socio" data-id="${s.id}">Editar</button></div>` : ""}</div>`).join("") || '<p class="empty">Cadastre os sócios para saber quem investiu quanto.</p>'}
   <div class="it"><div class="a"><b>Caixa</b><span>${pc(px)}</span></div><span class="pill">fica com o que sobrar</span>${ln("Dinheiro em caixa hoje", brl(p.caixa))}${p.separado ? ln("Separado para os participantes", brl(-p.separado)) : ""}${ln("Livre para materiais e giro", brl(p.livre), "tot")}${p.livre < 0 ? '<p class="note bad">O dinheiro em caixa não cobre o que foi separado. Evite retirar agora.</p>' : ""}
    <div class="acts"><a class="btn sm" href="#compras">Comprar material</a><button class="btn ghost sm" data-a="novo" data-t="despesa">Lançar despesa</button></div></div>
   <div class="acts"><button class="btn ghost sm" data-a="socio">+ Participante</button></div></div>
  ${D.fechamentos.length ? `<div class="card"><h3>Meses fechados</h3>${[...D.fechamentos].reverse().map(f => `<div class="it"><div class="a"><b>${nmc(f.mes.slice(0,7))}</b><b>${brl(f.base)}</b></div>${lnPartes(f)}</div>`).join("")}<div class="acts"><button class="btn ghost sm" data-a="reabrir">Reabrir ${nm(D.fechamentos.at(-1).mes.slice(0,7))}</button></div></div>` : ""}`;
},
ajustes() {
  const c = D.config, op = (l, s) => l.map(([v, t]) => `<option value="${v}"${v === s ? " selected" : ""}>${esc(t)}</option>`).join("");
  return `<div class="ph"><h2>Ajustes</h2></div>
  <div class="card"><h3>Aparência</h3><div class="seg" style="margin:0"><button data-a="tema" data-t="claro" aria-pressed="${!escuro()}">Modo claro</button><button data-a="tema" data-t="escuro" aria-pressed="${escuro()}">Modo escuro</button></div></div>
  <form class="card" id="fCfg"><h3>Divisão e meta</h3>
   <div class="f2"><label>Dividir o quê<select name="base_divisao">${op([["lucro","Lucro recebido (já sem custos)"],["recebido","Tudo o que foi recebido"]], c.base_divisao)}</select></label>
   <label>Retiradas começam em<input type="month" name="inicio" value="${c.inicio_retiradas.slice(0,7)}" required></label>
   <label>Meta de vendas por mês<input name="meta" inputmode="decimal" value="${vtxt(+c.meta_vendas || "")}" placeholder="0,00"></label>
   <label>Quem costuma pagar do bolso<select name="socio_padrao"><option value="">Não definido</option>${optS(c.socio_padrao)}</select></label></div>
   <p class="err"></p><button class="btn">Salvar</button></form>
  <div class="card"><h3>Sócios</h3>${D.socios.map(s => `<div class="ln"><span>${esc(s.nome)}${s.ativo ? "" : ' <span class="pill">inativo</span>'}<br><span class="note">${TS[s.tipo][0]} · ${pc(s.pct)}</span></span><span><button class="btn ghost sm" data-a="socio" data-id="${s.id}">Editar</button></span></div>`).join("") || '<p class="empty">Nenhum sócio cadastrado.</p>'}<div class="acts"><button class="btn ghost sm" data-a="socio">+ Participante</button><button class="btn ghost sm" data-a="divisao">Definir percentuais</button></div><p class="note">Mudar os percentuais vale para os próximos fechamentos. Os meses já fechados não mudam.</p></div>
  <div class="card"><h3>Contas de todo mês</h3>${D.recorrencias.filter(r => r.ativo).map(r => `<div class="ln"><span>${esc(r.descricao)}<br><span class="note">todo dia ${r.dia} · ${brl(r.valor)}</span></span><span><button class="btn ghost sm" data-a="recor" data-id="${r.id}">Editar</button></span></div>`).join("") || '<p class="empty">Nenhuma. Ao lançar uma despesa, escolha "Todo mês".</p>'}</div>
  <div class="card"><h3>Categorias de despesa</h3>${D.categorias.filter(k => k.ativo).map(k => `<div class="ln"><span>${esc(k.nome)} <span class="pill">${k.natureza === "fixa" ? "fixa" : "variável"}</span></span><span><button class="btn ghost sm" data-a="cat" data-id="${k.id}">Editar</button></span></div>`).join("")}<div class="acts"><button class="btn ghost sm" data-a="cat">+ Categoria</button></div></div>
  <div class="card"><h3>Trazer do app antigo</h3><p class="note" style="margin-bottom:10px">As vendas e compras antigas já estão aqui. Se alguma coisa nova foi lançada no app antigo, abra lá Configurações, toque em "Copiar dados para o Financeiro" e cole aqui. Nada é duplicado, e o que você editou ou apagou aqui não volta.</p>
   <label>Dados copiados<input id="arq" autocomplete="off" placeholder="Toque e cole aqui"></label><div id="impr">${imp ? `<p>${imp.vendas.length} vendas (${brl(imp.vendas.reduce((a, v) => a + v.total, 0))}) e ${imp.compras.length} compras (${brl(imp.compras.reduce((a, v) => a + v.total, 0))}).</p>${imp.somem ? `<label style="display:flex;gap:10px;align-items:center;margin:10px 0"><input type="checkbox" id="rem"> Apagar daqui ${q1(imp.somem, "registro que não está", "registros que não estão")} nos dados colados</label>` : ""}<button class="btn" data-a="importar">Trazer dados</button>` : ""}</div></div>
  <div class="card"><h3>Quem usa o app</h3><p class="note">Hoje só você usa. Se um dia liberar alguém, a pessoa vê Vendas e Estoque; Financeiro, Relatórios e Gerencial continuam só seus.</p>${D.equipe.map(e => `<div class="ln"><span>${esc(e.nome)} ${e.papel === "dono" ? '<span class="pill">dono</span>' : ""}</span><span>${e.papel === "dono" ? "" : `<button class="btn ghost sm" data-a="tiraEq" data-id="${e.user_id}">Tirar acesso</button>`}</span></div>`).join("")}<div class="acts"><button class="btn ghost sm" data-a="poeEq">+ Liberar pessoa</button></div></div>
  <button class="btn ghost" data-a="sair">Sair da conta</button>`;
} };

let V = null;
const num = (v, c = 2) => Number(v || 0).toLocaleString("pt-BR", { maximumFractionDigits:c });
const saldo = (id, loc, tipo = "sku") => E.saldo(D, tipo, id, loc);
const itTxt = v => (v.itens || []).map(i => `${i.qtd}x ${i.nome}${i.mix ? ` (${i.mix})` : ""}`).join(", ");
const zap = v => { let d = v.tel.replace(/\D/g, "").replace(/^0+/, ""); if (d.length === 10 || d.length === 11) d = "55" + d;
  return `https://wa.me/${d}${v.data === undefined ? "" : "?text="}${v.data === undefined ? "" : encodeURIComponent(`Oi, ${(v.cliente_nome || "").split(" ")[0]}! Aqui é da Melora Café. Passando para lembrar do seu pedido de ${fd(v.data)}, no valor de ${brl(v.total)}. Quer que eu mande a chave Pix?`)}`; };

// ---------- pedidos ----------
const FP = { pix:"Pix", link_cartao:"Link de cartão", cartao_entrega:"Cartão na entrega", dinheiro:"Dinheiro na entrega" };
const totP = p => (Math.round(p.total * 100) - Math.round(p.desconto * 100) + (p.frete_quem === "melora" ? 0 : Math.round(p.frete * 100))) / 100;
const semCusto = () => { const f = {}; for (const v of D.vendas) if (!v.legado_id) for (const i of v.itens || []) if (i.custo === null) (f[i.pid] ||= { nome:i.cor ? i.nome.replace(` (${i.cor})`, "") : i.nome, n:0 }).n += i.qtd;
  const l = Object.entries(f); return l.length ? `<div class="card"><h3>Falta o custo</h3><p class="note">Sem ele, o lucro aparece maior do que é.</p>${l.map(([id, x]) => `<div class="it"><div class="a"><b>${esc(x.nome)}</b><span class="note">${q1(x.n, "vendido", "vendidos")}</span></div><div class="acts"><button class="btn sm" data-a="custo" data-id="${esc(id)}" data-n="${esc(x.nome)}">Informar custo</button></div></div>`).join("")}</div>` : ""; };

// linha do relatório que abre as vendas dela. Uma aberta por vez; continua aberta quando a tela se atualiza.
let abre = null, voltaY = null;   // voltaY: ponto do relatório para onde voltar depois de editar
const aberta = (k, v) => abre && abre.k === k && abre.v === v.toLowerCase();
const linhaV = (k, v, nome, pct, txt, extra = "") => { const on = aberta(k, v);
  return `<div class="gv${on ? " on" : ""}"><button class="barra" data-a="abreG" data-k="${k}" data-v="${esc(v)}" aria-expanded="${!!on}"><span class="a"><span class="nm">${esc(nome)}</span><b>${txt}</b></span><span class="meter"><i style="width:${Math.max(0, pct)}%"></i></span>${extra}</button>${on ? vendasG(k, v) : ""}</div>`; };
const vendasG = (k, nome) => { const l = F.vendasDe(D, vendTudo ? "" : mes, k, nome), n = abre.n, fr = k === "vendedor" ? l.reduce((a, x) => a + x.v.total - x.valor, 0) : 0;
  return `<div class="gvs">${l.slice(0, n).map(({ v, valor, un }) => `<div class="gvi"><div class="a"><b>${esc(v.cliente_nome || "Sem nome")}</b><b>${brl(valor)}</b></div><div class="a"><span class="note">${fd(v.data)}${v.pago ? "" : ' <span class="pill r">a receber</span>'}<br>${esc(itTxt(v))}${k === "produto" ? `<br>${q1(un, "unidade", "unidades")} nesta venda, que somou ${brl(v.total)}` : ""}${k !== "vendedor" && v.vendedor ? `<br>Vendido por ${esc(v.vendedor)}` : ""}</span><button class="btn ghost sm" data-a="editaG" data-id="${v.id}" aria-label="Editar venda de ${esc(v.cliente_nome || "sem nome")}, ${fd(v.data)}">Editar</button></div></div>`).join("") || '<p class="empty">Nenhuma venda neste período.</p>'}${l.length > n ? `<button class="btn ghost sm" data-a="maisG">Mostrar mais ${Math.min(20, l.length - n)} de ${l.length - n}</button>` : ""}${fr > .004 ? `<p class="note">Sem contar ${brl(fr)} de frete cobrado dos clientes.</p>` : ""}</div>`; };
const vendedores = () => { const l = F.porVendedor(D, vendTudo ? "" : mes), mx = Math.max(1, ...l.map(v => v.total));
  return `<div class="card"><h3>Vendas por vendedor</h3>
   ${l.map(v => linhaV("vendedor", v.nome, v.nome || "Sem vendedor", v.total / mx * 100, brl(v.total), `<span class="note">${q1(v.n, "venda", "vendas")} · ${Math.round(v.parte * 100)}% do total · ticket médio ${brl(v.ticket)} · margem ${brl(v.margem)}${v.aberto ? ` · <b class="bad">a receber ${brl(v.aberto)}</b>` : ""}</span>`)).join("") || '<p class="empty">Nenhuma venda neste período.</p>'}
   ${l.some(v => !v.nome) ? '<p class="note">"Sem vendedor" são vendas lançadas sem esse campo. Toque na linha e edite a venda para corrigir.</p>' : ""}</div>`; };

// Lucro por mês: uma série, barras a partir do zero, valor em cada barra e tabela logo abaixo.
let barras = [];
const grafico = () => {
  const ult = mes > hoje().slice(0,7) ? mes : hoje().slice(0,7), datas = [...D.vendas, ...D.compras].map(x => x.data).concat(D.lancamentos.filter(l => !l.cancelado).map(l => l.competencia)).sort(), pri = (datas[0] || ult).slice(0,7);
  barras = []; for (let i = 5; i >= 0; i--) { const m = F.somaMes(ult, -i); if (m >= pri) barras.push(F.resultado(D, m)); }
  if (barras.length < 2) return "";
  const W = Math.max(240, Math.min(980, $("#tela").clientWidth) - 2 * Math.max(16, innerWidth * .04) - 39), H = 220, tp = 26, bt = 30, mx = Math.max(0, ...barras.map(b => b.lucro)), mn = Math.min(0, ...barras.map(b => b.lucro)), am = mx - mn || 1, baseTxt = mn < 0 ? 18 : 0, y = v => tp + (mx - v) / am * (H - tp - bt - baseTxt), sl = W / barras.length, lg = Math.min(56, sl * .5);
  return `<div class="card"><h3>Lucro por mês</h3><div class="chart"><svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Lucro por mês. Os valores estão na tabela abaixo.">
   ${barras.map((b, i) => { const cx = sl * (i + .5), y0 = y(0), y1 = y(b.lucro), h = Math.abs(y1 - y0), q = Math.min(4, h), x = cx - lg / 2, s = b.lucro < 0 ? -1 : 1;
     return `<path fill="#C88A2B" d="M${x} ${y0}V${y1 + s * q}Q${x} ${y1} ${x + q} ${y1}H${x + lg - q}Q${x + lg} ${y1} ${x + lg} ${y1 + s * q}V${y0}Z"/><text x="${cx}" y="${b.lucro < 0 ? y1 + 15 : y1 - 7}" text-anchor="middle" style="font-weight:600;fill:var(--ink)">${brl(b.lucro)}</text><text x="${cx}" y="${H - 8}" text-anchor="middle">${nmc(b.mes)}</text><rect x="${sl * i}" y="0" width="${sl}" height="${H}" fill="transparent" data-b="${i}"/>`; }).join("")}
   <line x1="0" x2="${W}" y1="${y(0)}" y2="${y(0)}" stroke="var(--line2)"/></svg><div id="tip" hidden></div></div>
   <details><summary>Ver em tabela</summary><div class="scroll" tabindex="0" role="group" aria-label="Tabela, role para o lado"><table><tr><th>Mês</th><th>Vendas</th><th>Custo</th><th>Despesas</th><th>Lucro</th></tr>${barras.map(b => `<tr><td>${nmc(b.mes)}</td><td>${brl(b.receita)}</td><td>${brl(b.cmv + b.frete)}</td><td>${brl(b.fixas + b.variaveis)}</td><td>${brl(b.lucro)}</td></tr>`).join("")}</table></div></details></div>`;
};
$("#tela").addEventListener("pointermove", e => { const t = $("#tip"); if (!t) return; const i = e.target.dataset?.b; if (i == null) return t.hidden = true; const b = barras[i];
  t.hidden = false; t.textContent = `${brl(b.receita)} em vendas · ${brl(b.fixas + b.variaveis)} em despesas`; const w = t.parentNode.clientWidth, m = t.offsetWidth / 2; t.style.left = Math.max(m, Math.min(w - m, (+i + .5) / barras.length * w)) + "px"; });

let ultima = "";
const MENU = {
  vendas: [["vender","Vender"],["vendas","Vendas"],["pedidos","Pedidos"],["agenda","Calendário"],["clientes","Clientes"]],
  estoque: [["estoque","Saldos"],["producao","Produção"],["compras","Compras", 1],["movs","Histórico"]],
  financeiro: [["painel","Resumo", 1],["contas","Contas", 1],["caixa","Caixa", 1],["socios","Sócios", 1]],
  relatorios: [["geral","Vendas e lucro", 1],["custos","Custos", 1],["relcompras","Compras", 1],["pesquisas","Pesquisas", 1]],
  gerencial: [["site","Site", 1],["produtos","Produtos", 1],["cadastros","Cadastros", 1],["promo","Promoções", 1],["ajustes","Ajustes", 1]] };
const grupoDe = a => Object.keys(MENU).find(g => MENU[g].some(([k, , d]) => k === a && (dono || !d)));
// a tela é refeita a cada toque: guarda em que botão a pessoa estava e devolve o foco a ele
const marca = e => { if (!e || !$("#tela").contains(e)) return null; const p = x => x.id ? "#" + x.id : x.tagName + "|" + (x.getAttribute("href") || "") + JSON.stringify(x.dataset), a = e.dataset.a;
  return { k:p(e), p, a, i: a ? [...document.querySelectorAll(`#tela [data-a="${a}"]`)].indexOf(e) : -1 }; };
const devolve = m => { if (!m) return; const L = [...document.querySelectorAll("#tela :is(a,button,input,select,textarea,summary)")];
  let e = L.find(x => m.p(x) === m.k) || (m.a && document.querySelectorAll(`#tela [data-a="${m.a}"]`)[m.i]); if (!e) { e = $("#tela h2"); if (e) e.tabIndex = -1; }
  e?.focus({ preventScroll:true }); };
const desenha = () => { if (!D || $("#app").hidden) return; let a = location.hash.slice(1); if (!T[a] || !grupoDe(a)) a = dono ? "geral" : "vender"; const g = grupoDe(a), fin = g === "financeiro";
  if (a === "site" && ultima === "site" && $("#tela iframe")) return;   // não recarrega o painel do site
  const onde = marca(document.activeElement);
  $("#tela").innerHTML = `<nav class="sub" aria-label="Seções">${MENU[g].filter(m => dono || !m[2]).map(([k, t]) => `<a href="#${k}"${k === a ? ' aria-current="page"' : ""}>${t}</a>`).join("")}</nav>` + T[a](); $("#bLanca").hidden = !fin;
  document.querySelectorAll("nav.tabs a").forEach(x => { const on = x.dataset.g === g; x.classList.toggle("on", on); on ? x.setAttribute("aria-current", "page") : x.removeAttribute("aria-current"); });
  document.title = MENU[g].find(m => m[0] === a)[1] + " · MELORA APP"; devolve(onde);
  if (a !== ultima) scrollTo(0, a === "geral" && voltaY || 0); if (a !== "vender") voltaY = null; ultima = a; };
const fica = () => { const y = scrollY; desenha(); scrollTo(0, y); };
addEventListener("hashchange", desenha);
let larg = innerWidth; addEventListener("resize", () => { if (innerWidth !== larg && !imp) { larg = innerWidth; if (ultima === "geral") desenha(); } });

// ---------- janelas ----------
const dlg = $("#dlg"); let aoSalvar = null, abriu = null;
dlg.addEventListener("close", () => { if (document.activeElement === document.body) devolve(abriu); });
const janela = (tit, corpo, salvar, { ok = "Salvar", apagar } = {}) => {
  dlg.innerHTML = `<form><h3 id="dlgT">${tit}</h3>${corpo}<p class="err" role="alert"></p><div class="foot">${apagar ? '<button type="button" class="btn danger" id="dDel">Apagar</button>' : ""}<button type="button" class="btn ghost" id="dNao">Cancelar</button><button class="btn">${ok}</button></div></form>`;
  $("#dNao").onclick = () => dlg.close(); aoSalvar = salvar;
  if (apagar) $("#dDel").onclick = async e => { if (!e.target.dataset.c) { e.target.dataset.c = 1; e.target.textContent = "Confirmar: apagar"; return; } if (await faz(apagar)) { dlg.close(); toast("Apagado"); } };
  if (!dlg.open) { abriu = marca(document.activeElement); dlg.showModal(); } };
dlg.addEventListener("submit", async e => { e.preventDefault(); const f = Object.fromEntries(new FormData(e.target)); $("#dlg .err").textContent = "";
  let msg; if (await faz(async () => { msg = await aoSalvar(f); })) { dlg.close(); toast(msg?.t || msg || "Salvo", msg?.desfaz); } });
const exige = (ok, m) => { if (!ok) throw new Error(m); };
const valor = s => { const v = val(s); exige(v > 0, "Informe um valor maior que zero."); return v; };
// quem = quais tipos aparecem; padrão: só quem põe dinheiro do bolso
const optS = (s, vazio, quem = ["aporta"]) => (vazio ? `<option value="">${vazio}</option>` : "") + D.socios.filter(x => x.ativo && quem.includes(x.tipo) || s && x.id === s).map(x => `<option value="${x.id}"${x.id === s ? " selected" : ""}>${esc(x.nome)}</option>`).join("");
const TP = [["despesa","Despesa"],["investimento","Equipamento / investimento"],["retirada","Retirada de sócio"],["aporte","Aporte de sócio"]];

const lancar = (tipo = "despesa", l = null, quem = null) => {
  const h = hoje(), v = l || { tipo, descricao:"", valor:"", vencimento:h, competencia:h, pago_em:h, origem_dinheiro: F.origem(h, null, D.config), socio_id: quem || D.config.socio_padrao };
  if (["retirada","aporte"].includes(tipo) && !D.socios.length) return editaSocio();
  janela(l ? "Editar lançamento" : "Novo lançamento", `
   <label>Tipo<select name="tipo" id="nT" ${l ? "disabled" : ""}>${TP.map(([a, b]) => `<option value="${a}"${a === v.tipo ? " selected" : ""}>${b}</option>`).join("")}${l ? "" : '<option value="compra">Compra de material (café, embalagens…)</option>'}</select></label>
   <div class="f2"><label>Valor<input name="valor" inputmode="decimal" placeholder="0,00" value="${vtxt(v.valor)}" required></label><label><span id="nDt">Vencimento</span><input type="date" name="data" value="${["retirada","aporte"].includes(v.tipo) ? v.pago_em : v.vencimento}" required></label></div>
   <label>Descrição<input name="descricao" maxlength="80" value="${esc(v.descricao)}" placeholder="Ex.: internet de janeiro"></label>
   <label data-so="despesa">Categoria<select name="categoria_id">${D.categorias.filter(k => k.ativo || k.id === v.categoria_id).map(k => `<option value="${k.id}"${k.id === v.categoria_id ? " selected" : ""}>${esc(k.nome)}</option>`).join("")}</select></label>
   ${l ? "" : `<div class="f2" data-so="despesa investimento"><label>Repetir<select name="rep" id="nR"><option value="">Não</option><option value="mes">Todo mês</option><option value="parc">Em parcelas</option></select></label><label id="nPw" hidden>Quantas parcelas<input name="parc" type="number" min="2" max="48" value="2"></label></div><p class="note" id="nRn" hidden></p>`}
   <div class="f2" data-so="despesa investimento"><label id="nPgW">Situação<select name="pago" id="nPg"><option value="1"${v.pago_em ? " selected" : ""}>Já paguei</option><option value=""${v.pago_em ? "" : " selected"}>A pagar</option></select></label><label id="nPd">Pago em<input type="date" name="pago_em" value="${v.pago_em || h}"></label></div>
   <label data-so="despesa investimento">Dinheiro saiu de<select name="origem" id="nO"><option value="caixa"${v.origem_dinheiro === "caixa" ? " selected" : ""}>Caixa da Melora</option><option value="bolso"${v.origem_dinheiro === "bolso" ? " selected" : ""}>Bolso de um sócio (conta como investimento dele)</option></select></label>
   <label id="nS">Sócio<select name="socio_id">${optS(v.socio_id, "Não definido", ["aporta","retira","empresa"])}</select></label><p class="note" id="nE" hidden>Entra como investimento da empresa. Escreva na descrição em que foi investido.</p>`,
  async f => {
    const emp = !l && f.tipo === "retirada" && D.socios.find(x => x.id === f.socio_id)?.tipo === "empresa";
    if (emp) Object.assign(f, { tipo:"investimento", pago:"1", pago_em:f.data, origem:"caixa", rep:"" });   // a Melora retira para investir
    const t = l ? l.tipo : f.tipo, vl = valor(f.valor), soc = t === "retirada" || t === "aporte", desc = f.descricao.trim() || (emp ? "Investimento da Melora" : soc || t === "investimento" ? TP.find(x => x[0] === t)[1] : D.categorias.find(k => k.id === f.categoria_id)?.nome) || "Despesa";
    exige(!soc || f.socio_id, D.socios.length ? "Escolha o sócio." : "Cadastre o sócio em Ajustes primeiro."); exige(!soc || f.data <= hoje(), "A data não pode ser futura."); exige(!f.pago || soc || f.rep || f.pago_em, "Informe quando foi pago."); exige(soc || !f.pago || f.rep || f.pago_em <= hoje(), "A data do pagamento não pode ser futura.");
    const b = { tipo:t, descricao:desc, valor:vl, categoria_id: t === "despesa" ? f.categoria_id : null, competencia:f.data, vencimento:f.data, pago_em: soc ? f.data : f.pago ? f.pago_em : null, origem_dinheiro: soc ? "caixa" : f.origem, socio_id: soc || f.origem === "bolso" ? f.socio_id || null : null };
    if (l) { if (l.recorrencia_id) delete b.competencia; else if (F.mesDe(l.vencimento) !== F.mesDe(l.competencia) || f.data === l.vencimento) b.competencia = l.competencia; await muda("fin_lancamentos", l.id, b); return; }
    if (f.rep === "mes") { exige(t === "despesa", "Só despesas se repetem todo mês. Para equipamento, use parcelas."); await cria("fin_recorrencias", { descricao:desc, categoria_id:f.categoria_id, valor:vl, dia:+f.data.slice(8), inicio:f.data }); return "Conta mensal criada"; }
    if (f.rep === "parc") { const n = +f.parc, cent = Math.round(vl * 100), p = Math.floor(cent / n); exige(n >= 2 && n <= 48 && p > 0, "Confira o número de parcelas.");
      await cria("fin_lancamentos", Array.from({ length:n }, (_, i) => { const d = somaMesData(f.data, i), o = F.origem(d, null, D.config); return { ...b, descricao:`${desc} (${i + 1}/${n})`, valor:(i ? p : cent - p * (n - 1)) / 100, vencimento:d, competencia:d, pago_em:null, origem_dinheiro:o, socio_id: o === "bolso" ? f.socio_id || null : null }; })); return n + " parcelas criadas"; }
    await cria("fin_lancamentos", b); return "Lançado: " + brl(vl);
  }, { apagar: l && (() => l.recorrencia_id ? muda("fin_lancamentos", l.id, { cancelado:true }) : apaga("fin_lancamentos", l.id)) });
  const upd = () => { if (!l && $("#nT").value === "compra") return A.compra({});   // compra tem tela própria: entra no estoque
    const t = l ? l.tipo : $("#nT").value, soc = t === "retirada" || t === "aporte", rep = $("#nR")?.value;
    dlg.querySelectorAll("[data-so]").forEach(x => x.hidden = !x.dataset.so.split(" ").includes(t));
    $("#nDt").textContent = soc ? "Data" : rep ? "Primeiro vencimento" : "Vencimento"; $("#nPgW").hidden = !!rep; $("#nPd").hidden = !!rep || !$("#nPg").value; if (rep) $("#nO").parentNode.hidden = true;
    if ($("#nR")) { $("#nPw").hidden = rep !== "parc"; $("#nRn").hidden = !rep; $("#nRn").textContent = rep === "parc" ? "Informe o valor total. Ele é dividido entre as parcelas, que entram em Contas a pagar." : "Entra em Contas a pagar todo mês, neste mesmo dia."; }
    const sel = $("#nS select"), a = sel.value; sel.innerHTML = optS(l ? l.socio_id : null, "Não definido", t === "retirada" ? ["aporta","retira", ...(l ? [] : ["empresa"])] : ["aporta"]); sel.value = a; if (sel.selectedIndex < 0) sel.value = "";
    $("#nE").hidden = l || t !== "retirada" || D.socios.find(x => x.id === sel.value)?.tipo !== "empresa";
    $("#nS").hidden = !(soc || (!rep && $("#nO").value === "bolso")); };
  dlg.querySelector("form").onchange = upd; upd();
};
const editaSocio = id => { const s = D.socios.find(x => x.id === id) || { nome:"", tipo:"aporta", pct:0, ativo:true }, outros = D.socios.filter(x => x.ativo && x.id !== id).reduce((a, x) => a + +x.pct, 0), max = Math.round((100 - outros) * 100) / 100;
  janela(id ? "Editar participante" : "Novo participante", `<label>Nome<input name="nome" maxlength="40" value="${esc(s.nome)}" required></label>
   <label>O que faz<select name="tipo">${Object.entries(TS).filter(([k]) => k !== "empresa" || s.tipo === k || !D.socios.some(x => x.tipo === k)).map(([k, t]) => `<option value="${k}"${k === s.tipo ? " selected" : ""}>${t[1]}</option>`).join("")}</select></label>
   <label>Parte na divisão (%)<input name="pct" inputmode="decimal" value="${String(+s.pct).replace(".", ",")}" required></label><p class="note">Pode ir até ${pc(max)}. O que sobrar fica no Caixa. Com 0% ainda dá para fazer retiradas pontuais: elas saem do Caixa.</p>
   ${id ? `<label style="display:flex;gap:10px;align-items:center"><input type="checkbox" name="ativo"${s.ativo ? " checked" : ""}> Participa da divisão</label>` : ""}`,
   async f => { const p = val(f.pct), ativo = !id || !!f.ativo; exige(f.nome.trim(), "Informe o nome."); exige(p >= 0 && p <= 100, "Confira o percentual."); exige(!ativo || p <= max, `Os outros já somam ${pc(100 - max)}. Aqui cabe até ${pc(max)}.`);
     const b = { nome:f.nome.trim(), tipo:f.tipo, pct:ativo ? p : 0, ativo };
     if (id) { await muda("fin_socios", id, b); if (D.config.socio_padrao === id && (!ativo || b.tipo !== "aporta")) await muda("fin_config", 1, { socio_padrao:null }); return; }
     const [n] = await cria("fin_socios", b); if (!D.config.socio_padrao && b.tipo === "aporta") await muda("fin_config", 1, { socio_padrao:n.id }); },
   { apagar: id && (() => rpc("fin_apagar_socio", { p_id:id })) }); };
const pctT = l => { const t = e => Math.round(l.filter(x => (x.tipo === "empresa") === e).reduce((a, x) => a + x.pct, 0) * 100) / 100, s = t(false), i = t(true); return { pct_giro:Math.round((100 - s - i) * 100) / 100, pct_socios:s, pct_invest:i }; };
const divisao = () => { const l = D.socios.filter(s => s.ativo); if (!l.length) return editaSocio();
  janela("Definir percentuais", `${l.map(s => `<label>${esc(s.nome)} (%)<input name="${s.id}" inputmode="decimal" value="${String(+s.pct).replace(".", ",")}" required></label>`).join("")}<p id="dvC" style="margin:0"></p><p class="note">Vale para os próximos fechamentos. Os meses já fechados não mudam.</p>`,
   async f => { const p = Object.fromEntries(Object.entries(f).map(([k, v]) => [k, val(v)])), vs = Object.values(p); exige(vs.every(v => v >= 0 && v <= 100), "Confira os percentuais."); exige(vs.reduce((a, v) => a + v, 0) <= 100.0001, "A soma passa de 100%."); await rpc("fin_divisao", { p }); return "Percentuais salvos"; });
  const upd = () => { const t = Math.round([...dlg.querySelectorAll("input")].reduce((a, i) => a + (val(i.value) || 0), 0) * 100) / 100, el = $("#dvC"); el.innerHTML = t > 100 ? `Soma ${pc(t)}: passou de 100%.` : `Caixa fica com <b>${pc(Math.round((100 - t) * 100) / 100)}</b>`; el.className = t > 100 ? "bad" : ""; };
  dlg.querySelector("form").oninput = upd; upd(); };
const editaCat = id => { const k = D.categorias.find(x => x.id === id) || { nome:"", natureza:"variavel" };
  janela(id ? "Editar categoria" : "Nova categoria", `<label>Nome<input name="nome" maxlength="50" value="${esc(k.nome)}" required></label><label>Tipo<select name="natureza"><option value="fixa"${k.natureza === "fixa" ? " selected" : ""}>Fixa: vem todo mês, vendendo ou não</option><option value="variavel"${k.natureza === "variavel" ? " selected" : ""}>Variável: cresce com as vendas</option></select></label>`,
   async f => { exige(f.nome.trim(), "Informe o nome."); const b = { nome:f.nome.trim(), natureza:f.natureza }; id ? await muda("fin_categorias", id, b) : await cria("fin_categorias", b); }, { apagar: id && (() => muda("fin_categorias", id, { ativo:false })) }); };
const editaRec = id => { const r = D.recorrencias.find(x => x.id === id), fut = `fin_lancamentos?recorrencia_id=eq.${id}&pago_em=is.null&vencimento=gte.${hoje()}`;
  janela("Conta de todo mês", `<p style="margin:0"><b>${esc(r.descricao)}</b>, todo dia ${r.dia}</p><label>Valor<input name="valor" inputmode="decimal" value="${vtxt(r.valor)}" required></label><p class="note">O novo valor vale para as contas que ainda vão vencer. Apagar encerra a repetição e mantém o histórico.</p>`,
   async f => { const v = valor(f.valor); await muda("fin_recorrencias", id, { valor:v }); await api(fut, { method:"PATCH", body: JSON.stringify({ valor:v }) }); },
   { apagar: async () => { await muda("fin_recorrencias", id, { ativo:false }); await api(fut, { method:"DELETE" }); } }); };

// ---------- ações ----------
const A = {
  vend: d => { vendTudo = !!d.t; fica(); },
  abreG: d => { abre = aberta(d.k, d.v) ? null : { k:d.k, v:d.v.toLowerCase(), n:20 }; fica(); }, maisG: () => { abre.n += 20; fica(); },
  editaG: d => { const v = D.vendas.find(x => x.id === d.id), site = v.pedido_id && D.todosP.find(p => p.id === v.pedido_id)?.origem === "site", y = scrollY;
    v.pedido_id ? A.verP({ id:v.pedido_id }) : A.editaV({ id:v.id }); if (!site) { V.volta = true; voltaY = y; } },
  mes: d => { mes = F.somaMes(mes, +d.n); desenha(); }, pagar: () => { abaContas = "pagar"; desenha(); }, receber: () => { abaContas = "receber"; desenha(); },
  novo: d => lancar(d.t, null, d.s), divisao: () => divisao(), editaL: d => lancar(null, D.lancamentos.find(l => l.id === d.id)), socio: d => editaSocio(d.id), cat: d => editaCat(d.id), recor: d => editaRec(d.id),
  pagarL: async d => { const l = D.lancamentos.find(x => x.id === d.id); if (await faz(() => muda("fin_lancamentos", l.id, { pago_em:hoje() }))) toast("Paga hoje: " + brl(l.valor), () => muda("fin_lancamentos", l.id, { pago_em:null })); },
  pagoP: d => { const p = D.pedidos.find(x => x.id === d.id); janela("Confirmar pagamento", `<p style="margin:0">${esc(p.cliente_nome)} · ${esc(p.codigo)}<br><b style="font-size:20px">${brl(totP(p))}</b></p><div class="f2"><label>Recebido em<input type="date" name="data" value="${hoje()}" min="${p.data_encomenda}" max="${hoje()}" required></label><label>Forma<select name="forma">${Object.entries(FP).map(([k, t]) => `<option value="${k}"${k === (p.forma_pagamento || "pix") ? " selected" : ""}>${t}</option>`).join("")}</select></label></div><p class="note">Confira o valor no extrato antes de confirmar.</p>`,
    async f => { await muda("pedidos", p.id, { pagamento_status:"pago", pago_em:f.data + "T12:00:00-03:00", forma_pagamento:f.forma }); return "Venda lançada: " + brl(totP(p)); }, { ok:"Confirmar" }); },
  entregaP: d => { const p = D.pedidos.find(x => x.id === d.id), pg = p.pagamento_status === "pago", ks = p.itens.filter(i => i.produto?.kit);
    janela("Entregar pedido", `<p style="margin:0"><b>${esc(p.cliente_nome)}</b> · ${esc(p.codigo)}</p><label>Saiu de qual estoque<select name="loc">${D.locais.map(l => `<option value="${esc(l.id)}"${l.id === (p.local_estoque || pref().local) ? " selected" : ""}>${esc(l.nome)}</option>`).join("")}</select></label>
     ${ks.map(i => `<label>${esc(i.produto.nome)}: quantos de canela${i.qtd > 1 ? " em cada kit" : ""}?<input name="k${i.id}" type="number" inputmode="numeric" min="0" max="${i.n || i.produto.kit}" value="${i.canela}" required></label><p class="note">O resto, até ${i.n || i.produto.kit}, sai como tradicional.</p>`).join("")}`,
    async f => { await rpc("entregar_pedido", { p_id:p.id, p_local:f.loc, p_canela:Object.fromEntries(ks.map(i => [i.id, +f["k" + i.id]])) }); return { t: pg ? "Pedido entregue" : "Entregue. Falta receber", desfaz: () => muda("pedidos", p.id, { status:p.status }) }; }, { ok:"Entregue" }); },
  poeEq: () => janela("Liberar pessoa", `<p class="note" style="margin:0">Primeiro crie o usuário no painel do Supabase: Authentication, Users, Add user, com e-mail e senha. Depois libere aqui.</p><label>Nome (o mesmo usado nas vendas)<input name="n" maxlength="40" required></label><label>E-mail<input name="e" type="email" required></label>`, async f => { await rpc("equipe_liberar", { p_email:f.e, p_nome:f.n }); return "Acesso liberado"; }, { ok:"Liberar" }),
  tiraEq: d => { const e = D.equipe.find(x => x.user_id === d.id); janela("Tirar acesso", `<p style="margin:0">${esc(e.nome)} não vai mais conseguir abrir o app. As vendas continuam registradas.</p>`, async () => { await api("equipe?papel=eq.equipe&user_id=eq." + d.id, { method:"DELETE" }); return "Acesso retirado"; }, { ok:"Tirar acesso" }); },
  copiaPromo: async () => { try { await navigator.clipboard.writeText(D.promo.map(p => [p.cliente_nome, p.tel, p.email || ""].join("\t")).join("\n")); toast(q1(D.promo.length, "contato copiado", "contatos copiados")); } catch (e) { toast("O navegador bloqueou a cópia."); } },
  tiraPromo: d => { const p = D.promo.find(x => x.tel === d.tel); janela("Tirar da lista", `<p style="margin:0">${esc(p.cliente_nome)} não vai mais aparecer entre os contatos para promoções.</p>`, async () => { await api(`pedidos?tel=eq.${encodeURIComponent(p.tel)}`, { method:"PATCH", body: JSON.stringify({ aceita_promo:false }) }); return "Contato retirado"; }, { ok:"Tirar" }); },
  custo: d => janela("Custo de " + esc(d.n), `<label>Quanto custa 1 unidade para a Melora<input name="v" inputmode="decimal" placeholder="0,00" required></label><p class="note">Vale para as vendas que estão sem custo e para as próximas.</p>`,
    async f => { const v = val(f.v); exige(v >= 0 && f.v.trim() !== "", "Informe o custo."); await api("fin_custos", { method:"POST", headers:{ Prefer:"resolution=merge-duplicates,return=representation" }, body: JSON.stringify({ item:d.id, custo:v }) }); return "Custo salvo"; }),
  recebe: d => { const v = D.vendas.find(x => x.id === d.id); janela(`Receber de ${esc(v.cliente_nome || "cliente")}`, `<p style="margin:0;font-size:20px"><b>${brl(v.total)}</b></p><div class="f2"><label>Recebido em<input type="date" name="data" value="${hoje()}" min="${v.data}" max="${hoje()}" required></label><label>Forma<select name="forma">${lista("pag").map(x => `<option>${esc(x)}</option>`).join("")}</select></label></div>`,
    async f => { if (v.pedido_id) await muda("pedidos", v.pedido_id, { pagamento_status:"pago", pago_em:f.data + "T12:00:00-03:00", forma_pagamento:{ PIX:"pix", Dinheiro:"dinheiro" }[f.forma] || "cartao_entrega" }); else await muda("vendas", v.id, { pago:true, pago_em:f.data, forma_pagamento:f.forma, recebido_no_app:true }); return "Recebido: " + brl(v.total); }, { ok:"Confirmar" });  },
  combina: d => { const v = D.vendas.find(x => x.id === d.id); janela("Combinar data", `<label>Cliente vai pagar em<input type="date" name="data" value="${v.vence_em || hoje()}" required></label>`, async f => { await muda("vendas", v.id, { vence_em:f.data }); }); },
  origem: d => { const k = D.compras.find(x => x.id === d.id), o = F.origem(k.data, k.origem_dinheiro, D.config); janela("Quem pagou esta compra", `<p style="margin:0">${esc(k.loja)} · ${fd(k.data)} · <b>${brl(k.total)}</b></p><label>Dinheiro saiu de<select name="o"><option value="caixa"${o === "caixa" ? " selected" : ""}>Caixa da Melora</option><option value="bolso"${o === "bolso" ? " selected" : ""}>Bolso de um sócio</option></select></label><label>Sócio (se foi do bolso)<select name="s">${optS(k.socio_id || D.config.socio_padrao, "Não definido")}</select></label>`,
    async f => { await muda("compras", k.id, { origem_dinheiro:f.o, socio_id: f.o === "bolso" ? f.s || null : null }); }); },
  saldo: () => { const h = hoje(); janela("Conferir saldo", `<p class="note" style="margin:0">Some o banco e o dinheiro em espécie. O app calcula ${brl(F.saldoCaixa(D, h))} para hoje. Se o real for outro, informe aqui.</p><label>Saldo real agora<input name="v" inputmode="decimal" placeholder="0,00" required></label>`,
    async f => { const v = val(f.v); exige(isFinite(v) && f.v.trim() !== "", "Informe o saldo."); const dia = F.movimentos(D).filter(m => m.origem === "caixa" && m.data === h).reduce((a, m) => a + m.valor, 0);   // o saldo é guardado como o do início do dia
      await muda("fin_config", 1, { saldo_data:h, saldo_valor: Math.round((v - dia) * 100) / 100 }); return "Saldo ajustado"; }); },
  fechar: d => { const v = F.previa(D, d.m), c = D.config; janela("Fechar " + nm(d.m), `${ln("Para dividir", brl(v.base))}${lnPartes(v)}${F.pctCaixa(D.socios) === 100 ? '<p class="note bad">Nenhum percentual definido: tudo ficará no Caixa.</p>' : ""}<p class="note">Confira antes se todas as vendas, compras e despesas de ${nm(d.m)} já estão aqui.</p>`,
    async () => { await cria("fin_fechamentos", { mes:d.m + "-01", base_divisao:c.base_divisao, resultado:v.resultado, prejuizo_anterior:v.prejuizo_anterior, base:v.base, ...pctT(v.partes), giro:v.giro, socios:v.socios, invest:v.invest, partes:v.partes }); return "Mês fechado"; }, { ok:"Fechar mês" }); },
  reabrir: () => { const f = D.fechamentos.at(-1); janela("Reabrir " + nm(f.mes.slice(0,7)), `<p style="margin:0">A divisão deste mês é desfeita e você poderá fechar de novo. As retiradas já registradas continuam.</p>`, async () => { await api("fin_fechamentos?mes=eq." + f.mes, { method:"DELETE" }); return "Mês reaberto"; }, { ok:"Reabrir" }); },
  importar: async () => { const p = { p_vendas:imp.vendas, p_compras:imp.compras, p_remover: !!$("#rem")?.checked }; let r; if (await faz(async () => { r = await rpc("fin_sincronizar_v2", p); imp = null; })) toast(`${r.vendas} vendas e ${r.compras} compras atualizadas`); },
  sair: () => { const t = ses?.access; V = null; sair(); if (t) fetch(U + "/auth/v1/logout?scope=local", { method:"POST", headers:{ apikey:ANON, Authorization:"Bearer " + t } }).catch(() => {}); } };
document.addEventListener("click", e => { const b = e.target.closest("[data-a]"); if (b && A[b.dataset.a]) A[b.dataset.a](b.dataset); });
$("#tela").addEventListener("submit", async e => { e.preventDefault(); if (e.target.id === "fV") return salvaV(); if (e.target.id !== "fCfg") return; const f = Object.fromEntries(new FormData(e.target)), er = e.target.querySelector(".err"), meta = f.meta.trim() ? val(f.meta) : 0;
  if (!(meta >= 0)) return er.textContent = "Confira a meta."; er.textContent = "";
  if (await faz(() => muda("fin_config", 1, { base_divisao:f.base_divisao, inicio_retiradas:f.inicio + "-01", meta_vendas:meta, socio_padrao:f.socio_padrao || null, atualizado_em:new Date().toISOString() }))) toast("Ajustes salvos"); });
$("#tela").addEventListener("input", e => { if (e.target.id !== "arq" || !e.target.value.trim()) return;
  try { imp = F.doV2(JSON.parse(e.target.value)); const v = new Set(imp.vendas.map(x => x.legado_id)), k = new Set(imp.compras.map(x => x.legado_id)); imp.somem = D.vendas.filter(x => x.legado_id && !v.has(x.legado_id)).length + D.compras.filter(x => x.legado_id && !k.has(x.legado_id)).length; desenha(); }
  catch (er) { imp = null; toast(er instanceof SyntaxError ? "Isso não parece ser a cópia do app de vendas. Copie de novo e cole aqui." : er.message); } });

// venda nova do site aparece sozinha: atualiza ao voltar para o app e a cada minuto (nunca com janela aberta ou em Ajustes)
const atualiza = async () => { if (!D || ocup || document.hidden || dlg.open || ultima === "ajustes") return; ocup = true; try { const y = scrollY; if (["vender","site"].includes(ultima) || $("#tela :is(input,select,textarea):focus")) await carregar(true); else { await carregar(); scrollTo(0, y); } } catch (e) {} finally { ocup = false; } };
document.addEventListener("visibilitychange", atualiza); setInterval(atualiza, 60000);

