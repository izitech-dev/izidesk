# IZIDESK

Acesso remoto de suporte da **IZITECH**. Cliente de desktop com marca própria,
baseado no [RustDesk](https://github.com/rustdesk/rustdesk) (AGPL-3.0) e conectado
ao servidor próprio da IZITECH.

> **Estado:** em construção. Servidor próprio no ar; cliente com a marca IZIDESK em montagem.

## O que é

Ferramenta de acesso remoto usada pela IZITECH para dar suporte às máquinas dos
clientes, no lugar de soluções de terceiros. O motor vem do RustDesk; a marca, a
configuração e o servidor são da IZITECH.

- **Servidor:** próprio (`hbbs`/`hbbr` do RustDesk), **exige chave** — só o cliente IZIDESK o usa.
- **Cliente:** nasce com nome, ícone e textos da IZITECH, já apontando para o servidor.
- **Plataforma:** o painel de operação e o download ficam no Dashboard IZITECH.

## Como é construído

Este repositório **não** contém uma cópia do código do RustDesk. A compilação (no
GitHub Actions) busca o código do RustDesk numa **versão fixada**, aplica a marca
IZIDESK (`branding/` + `scripts/`) e gera o `IZIDESK.exe` para Windows. O trabalho
pesado roda nos servidores do GitHub, não na nossa infraestrutura.

Detalhes em [docs/ARQUITETURA.md](docs/ARQUITETURA.md).

## Estrutura

| pasta/arquivo | o quê |
|---|---|
| `branding/` | o que transforma o RustDesk no IZIDESK (nome, servidor, chave pública, ícone, textos) |
| `scripts/` | a receita que a compilação executa |
| `docs/` | arquitetura e decisões |
| `.github/workflows/` | a compilação automática (em construção) |
| `LICENSE` · `NOTICE.md` | licença AGPL-3.0 e atribuição ao RustDesk |

## Licença

Derivado do RustDesk, distribuído sob **AGPL-3.0** (ver [LICENSE](LICENSE)).
Atribuição e origem em [NOTICE.md](NOTICE.md). A marca "RustDesk" é de terceiros e
não aparece no produto final; "IZIDESK" e "IZITECH" são da IZITECH.
