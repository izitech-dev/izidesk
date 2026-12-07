fn main() {
    #[cfg(windows)]
    {
        use std::io::Write;

        // IZIDESK: os dados que aparecem nas Propriedades do arquivo que a pessoa baixa.
        // O nome do programa, a versão e o número da compilação vêm da compilação
        // (IZIDESK_APP_NAME, IZIDESK_VERSION, IZIDESK_BUILD). A versão do produto é a do
        // IZIDESK, e o quarto campo da versão do arquivo é o número da compilação: é o que
        // diferencia duas compilações, já que o nome do arquivo não leva a versão.
        println!("cargo:rerun-if-env-changed=IZIDESK_APP_NAME");
        println!("cargo:rerun-if-env-changed=IZIDESK_VERSION");
        println!("cargo:rerun-if-env-changed=IZIDESK_BUILD");
        let lido = |nome: &str, padrao: &str| -> String {
            std::env::var(nome)
                .ok()
                .map(|v| v.trim().to_owned())
                .filter(|v| !v.is_empty())
                .unwrap_or_else(|| padrao.to_owned())
        };
        let programa = lido("IZIDESK_APP_NAME", "IZIDESK");
        let versao = lido("IZIDESK_VERSION", "2.0");
        let compilacao: u64 = lido("IZIDESK_BUILD", "0").parse().unwrap_or(0) & 0xFFFF;
        let mut partes = versao.split('.').map(|p| p.trim().parse::<u64>().unwrap_or(0) & 0xFFFF);
        let maior = partes.next().unwrap_or(2);
        let menor = partes.next().unwrap_or(0);
        let correcao = partes.next().unwrap_or(0);
        let numero = (maior << 48) | (menor << 32) | (correcao << 16) | compilacao;
        // "IZIDESK-Operador" é o nome do arquivo; nas Propriedades aparece "IZIDESK Operador".
        let exibido = programa.replace('-', " ");
        let versao_do_arquivo = format!("{maior}.{menor}.{correcao}.{compilacao}");
        let nome_do_arquivo = format!("{programa}.exe");

        let mut res = winres::WindowsResource::new();
        res.set_icon("../../res/icon.ico")
            .set_language(winapi::um::winnt::MAKELANGID(
                winapi::um::winnt::LANG_PORTUGUESE,
                winapi::um::winnt::SUBLANG_PORTUGUESE_BRAZILIAN,
            ))
            .set_manifest_file("../../res/manifest.xml")
            .set_version_info(winres::VersionInfo::FILEVERSION, numero)
            .set_version_info(winres::VersionInfo::PRODUCTVERSION, numero)
            .set("FileVersion", &versao_do_arquivo)
            .set("ProductVersion", &versao)
            .set("ProductName", &exibido)
            .set("FileDescription", &exibido)
            .set("OriginalFilename", &nome_do_arquivo);
        match res.compile() {
            Err(e) => {
                write!(std::io::stderr(), "{}", e).unwrap();
                std::process::exit(1);
            }
            Ok(_) => {}
        }
        // IZIDESK (07/12/2026, auditoria do Operador instalado): o pacote roda como administrador
        // direto da pasta em que foi baixado (Downloads, por exemplo). As DLLs de que ele depende
        // vêm só da pasta do sistema: uma DLL posta ao lado dele não é carregada. Vale do
        // Windows 10 1607 em diante (antes, o Windows ignora a marca).
        if matches!(std::env::var("CARGO_CFG_TARGET_ENV").as_deref(), Ok("msvc")) {
            println!("cargo:rustc-link-arg-bins=/DEPENDENTLOADFLAG:0x800");
        }
    }
}
