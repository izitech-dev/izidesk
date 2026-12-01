// Monta a amostra "Suporte conectado" (IZIDESK Cliente) sobre a janela da amostra APROVADA do
// Cliente (izidesk-cliente-v1.html): o mesmo CSS da janela, o mesmo brasão e o mesmo logotipo.
// Ícones: os da Plataforma (lucide), lidos do node_modules da 2.0.
// Uso: node monta.cjs   (gera izidesk-suporte-conectado-v1.html nesta pasta)
const fs = require("fs");
const path = require("path");

const P20 = "C:/DASHBOARD-IZITECH-2.0";
const AQUI = __dirname;
const le = (p) => fs.readFileSync(p, "utf8").replace(/\r\n/g, "\n");

// ---------------------------------------------------------------- a janela aprovada do Cliente
const aprovada = le(path.join(AQUI, "..", "izidesk-cliente-v1.html"));
const ini = aprovada.indexOf("/* ─────────── a janela do IZIDESK");
const fim = aprovada.indexOf("</style>");
if (ini < 0 || fim < ini) throw new Error("CSS da janela não encontrado na amostra aprovada");
const WINCSS = aprovada.slice(ini, fim).trimEnd();
const sym = WINCSS.match(/\.win \.sym\{display:block;background:url\("(data:[^"]+)"\)/);
if (!sym) throw new Error("brasão (sym) não encontrado");

// ---------------------------------------------------------------- ícones (lucide, os da Plataforma)
function lucide(nome) {
  const fonte = le(path.join(P20, "node_modules/lucide-react/dist/esm/icons", nome + ".js"));
  const m = fonte.match(/const __iconNode = (\[[\s\S]*?\]);\s*const /);
  if (!m) throw new Error("ícone sem __iconNode: " + nome);
  const nos = eval(m[1]); // eslint-disable-line no-eval
  const miolo = nos
    .map(([tag, attrs]) => `<${tag} ${Object.entries(attrs).filter(([k]) => k !== "key").map(([k, v]) => `${k}="${v}"`).join(" ")}/>`)
    .join("");
  return `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${miolo}</svg>`;
}

// ---------------------------------------------------------------- o brasão em traço (o do Operador)
const BRASAO =
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 840 860" width="24" height="24" aria-hidden="true">' +
  '<g fill="currentColor" stroke="currentColor" stroke-linejoin="round" stroke-linecap="round">' +
  '<polygon stroke="none" points="40,32 40,146 276,146 276,676 418,803 430,690 430,146 548,146 662,32"/>' +
  '<path stroke="none" d="M690 352 A327.8 327.8 0 0 1 539 790 L473 790 A459.0 459.0 0 0 0 690 352 Z"/>' +
  '<polyline fill="none" stroke-width="34" points="775,48 525,290 525,640 478,688"/>' +
  '<circle stroke="none" cx="775" cy="48" r="46"/>' +
  '<polyline fill="none" stroke-width="34" points="752,258 608,358 608,478"/>' +
  '<circle fill="none" stroke-width="21" cx="783" cy="228" r="34"/>' +
  '<circle fill="none" stroke-width="22" cx="611" cy="524" r="33"/></g></svg>';

// ---------------------------------------------------------------- montagem
let html = le(path.join(AQUI, "modelo.html"));
html = html.replace("{{WINCSS}}", WINCSS);
html = html.split("{{SYM}}").join(sym[1]);
html = html.split("{{BRASAO}}").join(BRASAO);
html = html.replace(/\{\{IC_([a-z0-9-]+)\}\}/g, (_, nome) => lucide(nome));
const sobrou = html.match(/\{\{[^}]+\}\}/);
if (sobrou) throw new Error("marcador sem valor: " + sobrou[0]);
const saida = path.join(AQUI, "izidesk-suporte-conectado-v1.html");
fs.writeFileSync(saida, html, "utf8");
console.log("gerado:", saida, Math.round(html.length / 1024) + " KB");
