# Marca IZIDESK

Esta pasta define o que transforma o RustDesk no IZIDESK. A compilação aplica isto sobre o
código do RustDesk na versão fixada em [`config.env`](config.env).

## `config.env`

Valores da marca e do servidor — **sem segredo**. A chave ali é PÚBLICA.

## Pontos que a marca troca (no código do RustDesk)

- **Nome do app:** `APP_NAME` em `libs/hbb_common/src/config.rs` ("RustDesk" → "IZIDESK").
  Só isso já faz o programa trocar o nome em quase todos os textos, parar de buscar atualização
  no site deles e usar o link `izidesk://`.
- **Servidor e chave** embutidos (`RENDEZVOUS_SERVER` + `RS_PUB_KEY`).
- **Ícone e logotipo** (arquivos a adicionar aqui: `icon.ico`, `logo.png`).
- **Textos e links** que a troca de nome não alcança: frase "Powered by RustDesk", tela "Sobre"
  (links e copyright), links para `rustdesk.com`, metadados do `.exe`/MSI.
- **O que permanece** do RustDesk: componentes não modificados (ex.: drivers assinados por
  terceiros, se incluídos) mantêm origem e assinatura.

## O que NÃO vai aqui

- A chave **privada** do servidor (fica só na VM).
- Qualquer senha, token ou segredo.

## Ícone

Adicionar `icon.ico` (256×256) quando a arte for aprovada.
