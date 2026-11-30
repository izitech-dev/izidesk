# Scripts de compilação

Aqui fica a receita que a compilação (GitHub Actions) executa:

1. Buscar o RustDesk na versão de [`../branding/config.env`](../branding/config.env) (`RUSTDESK_REF`).
2. Aplicar a marca (`../branding/`): nome, servidor, chave, ícone, textos.
3. Compilar o cliente de Windows x64.
4. Empacotar o `IZIDESK.exe` + a fonte correspondente (AGPL).

> Em construção. O script de aplicação da marca e o workflow de compilação entram na próxima etapa.
