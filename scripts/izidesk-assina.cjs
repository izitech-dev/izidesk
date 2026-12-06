// Assina uma versão do IZIDESK na compilação (Fase 3, 06/12/2026).
//
// Uso (na CI, logo depois de gerar o executável):
//   node scripts/izidesk-assina.cjs <exe> <cliente|operador> <2.0.0.N>
// Lê a chave privada do Segredo IZIDESK_SIGNING_KEY (variável de ambiente; nunca é impressa) e
// assina `IZIDESK|<edição>|<versão>|<sha256 do exe>` com Ed25519. Confere a assinatura com as
// chaves públicas embutidas no programa e na Plataforma antes de aceitar: um Segredo trocado ou
// estragado falha aqui, e não numa Estação. Imprime uma linha JSON com a edição, a versão, o
// SHA-256 e a assinatura (nada disso é segredo); é ela que vai para o catálogo da Plataforma.
"use strict";
const { createHash, createPrivateKey, createPublicKey, sign, verify } = require("node:crypto");
const fs = require("node:fs");

// As mesmas de src/izidesk_atualiza.rs e do catálogo da Plataforma.
const CHAVES_PUBLICAS = [
  "kaTHRQN6d4AGlYObxJzZhmO5Aov7gmdeOdSfz9JdsGk=", // principal
  "Hg9mLLh9Q7s8jhzDf4z4w4fRR4RUPX49QJ0qm8T1Jlc=", // reserva
];
const PREFIXO_DER = Buffer.from("302a300506032b6570032100", "hex");

function sai(mensagem) {
  console.error(`::error::${mensagem}`);
  process.exit(1);
}

const [exe, edicao, versao] = process.argv.slice(2);
if (!exe || !fs.existsSync(exe)) sai(`o executável não existe: ${exe}`);
if (edicao !== "cliente" && edicao !== "operador") sai("a edição tem de ser cliente ou operador");
if (!/^2\.\d{1,3}\.\d{1,3}\.\d{1,6}$/.test(versao || "")) sai(`versão fora da forma 2.0.0.N: ${versao}`);
const pem = process.env.IZIDESK_SIGNING_KEY;
if (!pem || !pem.includes("PRIVATE KEY")) sai("falta o Segredo IZIDESK_SIGNING_KEY neste repositório");

let privada;
try {
  privada = createPrivateKey(pem);
} catch {
  sai("o Segredo IZIDESK_SIGNING_KEY não é uma chave privada válida");
}
if (privada.asymmetricKeyType !== "ed25519") sai("o Segredo IZIDESK_SIGNING_KEY não é uma chave Ed25519");

const sha256 = createHash("sha256").update(fs.readFileSync(exe)).digest("hex");
const mensagem = Buffer.from(`IZIDESK|${edicao}|${versao}|${sha256}`, "utf8");
const assinatura = sign(null, mensagem, privada);
const confere = CHAVES_PUBLICAS.some((chave) => {
  const publica = createPublicKey({ key: Buffer.concat([PREFIXO_DER, Buffer.from(chave, "base64")]), format: "der", type: "spki" });
  return verify(null, mensagem, publica, assinatura);
});
if (!confere) sai("a assinatura não confere com as chaves públicas do IZIDESK: o Segredo não é a chave da IZITECH");

console.log(JSON.stringify({ edicao, versao, sha256, assinatura: assinatura.toString("base64") }));
