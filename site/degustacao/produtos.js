// Pesquisas de degustação: um bloco por produto. Link único: /degustacao/ (a pessoa escolhe). Direto no produto: ?p=chave.
// Pesquisa nova: linha em pesquisa_produtos (banco), bloco aqui, cor de capa ([data-p=…]) e chave no início do index.html.
// formatos: foto dupla (pacote | drip). Com ela, a página pergunta pacote ou drip e, no pacote, o modo de preparo (listas em index.html e no banco).
// Mudou este arquivo: suba o ?v= dele no index.html, senão o navegador usa o antigo.
// O id de cada pergunta é o que o app mostra em Relatórios, Pesquisas (rótulos em app/pesquisas.js).
window.MELORA_PESQUISA={
cappuccino:{id:'cappuccino-classico',nome:'Cappuccino Clássico',foto:'../img/sache-cappuccino.jpg',alt:'Sachê de Cappuccino Clássico Melora, 20 g',recorte:'50% 0',
intro:'Sua língua foi convocada para o nosso júri. Relaxe: a prova é de sabor, não de matemática.',
resumo:'Café, leite, cacau e um toque de canela. Fica cremoso só com água quente.',alergenicos:'Contém leite e derivados. Contém lactose. Não contém glúten.',
perguntas:(FORA,TALVEZ,SIM)=>[
{id:'apresentacao',k:'Apresentação',q:'Foi amor à primeira vista?',e:'Pense na embalagem, no visual e na praticidade do sachê.',w:['Passei reto','Olhei de lado','Chamou atenção','Bonito e prático','Amor à primeira vista']},
{id:'aroma',k:'Aroma',q:'O cheirinho chegou chegando?',w:['Que cheiro?','Meio tímido','Simpático','Abraçou meu nariz','Quero de perfume']},
{id:'sabor',k:'Sabor',q:'E o sabor, conquistou?',w:['Não rolou','Só amizade','Deu match','Paixão à vista','Já pode casar']},
{id:'cremosidade',k:'Cremosidade',q:'A espuma rendeu bigode?',w:['Cara lisa','Buço discreto','Bigodinho respeitável','Bigodão','Papai Noel aprova']},
{id:'docura',k:'Doçura',q:'A doçura acertou o ponto?',w:['Errou o endereço','Passou perto','Tá no caminho','Quase perfeita','Na medida']},
{id:'compra',k:'Compra',q:'E aí, levaria pra casa?',o:['Tô fora','Talvez','Com certeza'],f:[FORA,TALVEZ,SIM],w:['Oxe! Conta pra gente o que faltou.','Em cima do muro a vista é boa.','Já pode separar a caneca!']}]},
tradicional:{id:'cafe-tradicional',nome:'Café Tradicional',foto:'../img/degustacao-tradicional.jpg',formatos:'../img/formato-tradicional.jpg',alt:'Café Tradicional Melora: pacote moído de 220 g e sachê Drip Coffee lado a lado',recorte:'42% 50%',
intro:'Sem firula: só você, o café e a sua sinceridade.',
resumo:'100% arábica do Sul de Minas, torra média. Notas de chocolate, amêndoa e caramelo.',
xicara:"<g stroke=\"#2B1B14\" stroke-width=\"3.5\" stroke-linejoin=\"round\" stroke-linecap=\"round\"><path d=\"M92 62q20-2 17 17t-22 17\" fill=\"none\" stroke-width=\"7\"/><path d=\"M27 46H99Q100 84 88 102Q82 111 72 111H54Q44 111 38 102Q26 84 27 46Z\" fill=\"#fffdf8\"/><ellipse cx=\"63\" cy=\"46\" rx=\"36\" ry=\"8.5\" fill=\"#6B3A1E\"/></g>",
perguntas:(FORA,TALVEZ,SIM)=>[
{id:"apresentacao",k:"Apresentação",q:"Foi amor à primeira vista?",e:"Pense na embalagem, no visual e na praticidade.",w:["Passei reto", "Olhei de lado", "Chamou atenção", "Bonito e prático", "Amor à primeira vista"]},
{id:"aroma",k:"Aroma",q:"O cheirinho acordou você?",w:["Voltei a dormir", "Abri um olho", "Acordei", "Pulei da cama", "Despertador oficial"]},
{id:"sabor",k:"Sabor",q:"E o sabor, conquistou?",w:["Não rolou", "Só amizade", "Deu match", "Paixão à vista", "Já pode casar"]},
{id:"corpo",k:"Corpo",q:"Marcou presença na boca?",e:"Corpo é aquela sensação de café cheio, encorpado.",w:["Passou correndo", "Meio tímido", "Fez uma visita", "Puxou a cadeira", "Dono da festa"]},
{id:"docura",k:"Doçura",q:"Dá pra tomar sem açúcar?",w:["Traz o açucareiro", "Só com açúcar", "Meia colherinha", "Quase puro", "Puro e feliz"]},
{id:'compra',k:'Compra',q:'E aí, levaria pra casa?',o:['Tô fora','Talvez','Com certeza'],f:[FORA,TALVEZ,SIM],w:['Oxe! Conta pra gente o que faltou.','Em cima do muro a vista é boa.','Já pode separar a caneca!']}]},
canela:{id:'cafe-canela-pura',nome:'Café com Canela Pura',foto:'../img/degustacao-canela.jpg',formatos:'../img/formato-canela.jpg',alt:'Café com Canela Melora: pacote moído de 220 g e sachê Drip Coffee lado a lado',recorte:'42% 50%',
intro:'A canela entrou no café sem pedir licença. Ela pode ficar?',
resumo:'100% arábica do Sul de Minas com canela pura no blend, sem aroma artificial.',
xicara:"<g stroke=\"#2B1B14\" stroke-width=\"3.5\" stroke-linejoin=\"round\" stroke-linecap=\"round\"><path d=\"M92 62q20-2 17 17t-22 17\" fill=\"none\" stroke-width=\"7\"/><path d=\"M27 46H99Q100 84 88 102Q82 111 72 111H54Q44 111 38 102Q26 84 27 46Z\" fill=\"#F3E8D0\"/><ellipse cx=\"63\" cy=\"46\" rx=\"36\" ry=\"8.5\" fill=\"#6B3A1E\"/><path d=\"M43 48L31 20l8-4 13 31Z\" fill=\"#8F5E16\"/><path d=\"M37 21l10 24\" stroke-width=\"2\" fill=\"none\"/></g>",
perguntas:(FORA,TALVEZ,SIM)=>[
{id:"apresentacao",k:"Apresentação",q:"Foi amor à primeira vista?",e:"Pense na embalagem, no visual e na praticidade.",w:["Passei reto", "Olhei de lado", "Chamou atenção", "Bonito e prático", "Amor à primeira vista"]},
{id:"aroma",k:"Aroma",q:"O cheirinho chegou abraçando?",w:["Nem um aceno", "Aperto de mão", "Abraço de lado", "Abraço apertado", "Abraço de vó"]},
{id:"sabor",k:"Sabor",q:"E o sabor, conquistou?",w:["Não rolou", "Só amizade", "Deu match", "Paixão à vista", "Já pode casar"]},
{id:"canela",k:"Canela",q:"A canela veio na medida?",w:["Errou a mão", "Passou perto", "Tá no caminho", "Quase perfeita", "Na medida"]},
{id:"docura",k:"Doçura",q:"Dá pra tomar sem açúcar?",w:["Traz o açucareiro", "Só com açúcar", "Meia colherinha", "Quase puro", "Puro e feliz"]},
{id:'compra',k:'Compra',q:'E aí, levaria pra casa?',o:['Tô fora','Talvez','Com certeza'],f:[FORA,TALVEZ,SIM],w:['Oxe! Conta pra gente o que faltou.','Em cima do muro a vista é boa.','Já pode separar a caneca!']}]}
};
