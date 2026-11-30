# Arquitetura do IZIDESK

> Como o IZIDESK é construído, de onde vem o código, como a marca é aplicada, como o
> executável chega ao cliente e como a licença AGPL é cumprida.

## Visão geral

O IZIDESK é o cliente de acesso remoto da IZITECH, derivado do RustDesk, falando com
um servidor próprio. Três peças:

1. **Servidor** (VM Linux da IZITECH): o `hbbs`/`hbbr` do RustDesk, que faz o encontro
   entre operador e cliente. Exige chave — só o cliente IZIDESK o usa.
2. **Cliente IZIDESK** (este repositório): o programa de desktop com a marca da IZITECH,
   já apontando para o servidor.
3. **Plataforma** (Dashboard IZITECH): o painel de operação e o download público.

## O servidor

- Endereço: `serv-izitech.ddns.net` (portas do RustDesk: 21115-21117 TCP, 21116 UDP).
- Exige a chave pública: `PjFuyhQQAQUPFbsv8sXNVsjZlZ1Fnwe17VUrVxEppoU=`.
- A chave **privada** do servidor fica só na VM e **nunca** entra neste repositório.

A chave pública acima é embutida em todo cliente IZIDESK — ela é pública por natureza.

## Como o cliente é construído

Este repositório **não** guarda uma cópia do RustDesk. A compilação (GitHub Actions):

1. Busca o código do RustDesk numa **versão fixada** (`branding/config.env` → `RUSTDESK_REF`).
2. Aplica a marca IZIDESK: nome, ícone, textos, remoção de referências ao RustDesk e o
   apontamento para o nosso servidor (`branding/` + `scripts/`).
3. Compila o cliente de **Windows x64** (sem assinatura nesta fase).
4. Publica o `IZIDESK.exe` como artefato e a árvore de código já com a marca como fonte
   correspondente (ver Licença).

## A marca aplicada

Pontos trocados (detalhe em [branding/README.md](../branding/README.md)):

- Nome do app (`IZIDESK`) e empresa (`IZITECH`).
- Ícone e logotipo.
- Esquema de link `izidesk://`.
- Servidor e chave embutidos.
- Remoção de textos e links "RustDesk" visíveis (frase "Powered by", tela Sobre, links do site, metadados do `.exe`/MSI).
- O que **permanece** do RustDesk: componentes não modificados mantêm origem e licença
  (por ex. drivers assinados por terceiros, quando incluídos).

## Distribuição

O `IZIDESK.exe` gerado é colocado em `storage/izidesk-client/<versão>/` na Plataforma — o
mesmo lugar que a Central de Downloads, o catálogo e o link público `/izidesk` da landing já
leem. O download na landing continua como hoje.

## Licença (AGPL-3.0)

O IZIDESK é derivado do RustDesk (AGPL-3.0); portanto o IZIDESK também é AGPL-3.0. A fonte
correspondente a cada binário distribuído é garantida por: (1) este repositório; (2) o commit
fixado do RustDesk; (3) a árvore já com a marca aplicada, anexada a cada release. Na tela
"Sobre" do cliente fica o aviso de copyright dos autores do RustDesk, a menção à AGPL e onde
obter o código. A palavra "RustDesk" não precisa aparecer como marca do produto.

> Descreve a engenharia; não é parecer jurídico.

## Assinatura de código (fase futura)

Nesta fase o `IZIDESK.exe` sai **sem assinatura** (o Windows mostra "fornecedor desconhecido").
Quando o projeto firmar, entra um certificado da IZITECH. O certificado do RustDesk/Purslane
**não** é usado.

## Estado e próximos passos

- [x] Servidor próprio no ar e endurecido.
- [x] Repositório criado e organizado.
- [ ] Script de aplicação da marca (`scripts/`).
- [ ] Workflow de compilação (GitHub Actions) — exige permissão `workflow` no acesso.
- [ ] Primeiro `IZIDESK.exe` gerado e testado.
- [ ] Integração do download com a Plataforma.
- [ ] Piloto e frota.
