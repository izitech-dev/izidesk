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
- **Ícone e logotipo** (ver a seção "Ícone", abaixo).
- **Textos e links** que a troca de nome não alcança: frase "Powered by RustDesk", tela "Sobre"
  (links e copyright), links para `rustdesk.com`, metadados do `.exe`/MSI.
- **O que permanece** do RustDesk: componentes não modificados (ex.: drivers assinados por
  terceiros, se incluídos) mantêm origem e assinatura.

## O que NÃO vai aqui

- A chave **privada** do servidor (fica só na VM).
- Qualquer senha, token ou segredo.

## Ícone

O ícone do IZIDESK é um arquivo só, repetido nos quatro lugares em que o programa o procura.
Trocar a arte = substituir os quatro pelo mesmo arquivo.

| arquivo | onde aparece |
|---|---|
| `res/icon.ico` | executável portátil (o arquivo que o cliente baixa) |
| `res/tray-icon.ico` | bandeja, ao lado do relógio |
| `flutter/windows/runner/resources/app_icon.ico` | executável instalado e barra de tarefas |
| `flutter/assets/icon.ico` | atalhos da Área de Trabalho e do Menu Iniciar, e a linha do Painel de Controle |

O último existe porque um atalho sem ícone próprio herda o do executável, e o Windows guarda
esse desenho na memória pelo caminho do arquivo: numa máquina que já teve outro programa no
mesmo caminho, o atalho nascia com o desenho antigo. Com o arquivo em `flutter/assets/`, o
instalador aponta o atalho direto para ele.

O logotipo e o símbolo da janela do Cliente ficam em `flutter/assets/izidesk_logo.png` e
`flutter/assets/izidesk_symbol.webp`.
