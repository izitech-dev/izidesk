//! IZIDESK Operador instalado (07/12/2026, amostras aprovadas operador-instalado-v1 e canal-2.0-v6).
//!
//! O Operador continua abrindo portátil e ganha a opção de ser INSTALADO num lugar fixo,
//! `C:\Program Files\IZIDESK-Operador`, para todos os usuários do computador. Só o instalado se
//! atualiza, e é o lugar fixo que vai deixar a Plataforma abri-lo (pelo agente do operador).
//!
//! - Instalar (o portátil): a janela pede a permissão do Windows (UAC) e abre o PRÓPRIO programa
//!   descompactado como administrador, com `--izidesk-instala-operador`. Esse processo copia a pasta
//!   do programa para `IZIDESK-Operador.novo`, troca pela pasta final (a de antes vira `.anterior`
//!   e sai), registra a desinstalação e o endereço no Windows e cria os atalhos, contando o
//!   andamento num arquivo que a janela acompanha. No fim, a janela (que não é administrador)
//!   abre o instalado e fecha.
//! - Atualizar (o instalado): a janela baixa o pacote novo para a pasta temporária, confere, e o
//!   abre como administrador com `--izidesk-espera <pid> --izidesk-instala-operador ...`. O pacote
//!   espera o Operador fechar, descompacta, e o programa de dentro instala do mesmo jeito; no fim
//!   abre o instalado com a conta do técnico (pelo Explorer) e deixa o resultado numa marca.
//! - Desinstalar (Aplicativos instalados do Windows): tira atalhos, chaves e a pasta. As
//!   configurações de cada técnico ficam.
//! - O portátil aberto num computador que já tem o instalado abre o instalado (uma versão só).
//!
//! Sem serviço do Windows, sem bandeja, sem abrir com o Windows: o Operador só conecta para fora.

use hbb_common::{
    config::Config,
    log,
    serde_json::{self, json, Value},
};
use std::{
    os::windows::process::CommandExt,
    path::{Path, PathBuf},
    time::{Duration, Instant},
};
use winreg::{enums::*, RegKey};

pub const ARG_INSTALA: &str = "--izidesk-instala-operador";
pub const ARG_DESINSTALA: &str = "--izidesk-desinstala-operador";
pub const ARG_ESPERA: &str = "--izidesk-espera";

const NOME_EXIBIDO: &str = "IZIDESK Operador";
const EDITOR: &str = "IZITECH";
const CHAVE_DE_DESINSTALAR: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\IZIDESK-Operador";
const CHAVE_DO_ENDERECO: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\IZIDESK-Operador.exe";
/// O número da instalação, que a Plataforma usa para saber quem é quem (Canal de cada Operador).
const CHAVE_DA_IZITECH: &str = r"SOFTWARE\IZITECH\IZIDESK-Operador";
const NOME_DO_ATALHO: &str = "IZIDESK Operador.lnk";
/// A marca que o Operador lê ao abrir (na conta do técnico): instalado, atualizado ou falhou.
pub const MARCA: &str = "izidesk-operador-atualizado";
const CREATE_NO_WINDOW: u32 = 0x0800_0000;
const DETACHED_PROCESS: u32 = 0x0000_0008;

// ---------------------------------------------------------------- onde fica

/// A pasta e o programa instalados: os mesmos que o motor procura (`get_install_info`).
fn pasta_e_exe() -> (PathBuf, PathBuf) {
    let (_, pasta, _, exe) = crate::platform::get_install_info();
    (PathBuf::from(pasta), PathBuf::from(exe))
}

/// Há um Operador instalado neste computador (registrado pelo instalador, e o arquivo está lá).
pub fn ha_instalado() -> bool {
    hbb_common::config::is_outgoing_only()
        && !crate::platform::get_reg("InstallLocation").is_empty()
        && crate::platform::is_installed()
}

/// Este processo é o Operador instalado.
pub fn este_e_o_instalado() -> bool {
    ha_instalado() && crate::platform::is_cur_exe_the_installed()
}

/// "instalado" ou "portatil", para a janela (o Instalar só no portátil; o Atualizar só no instalado).
pub fn modo() -> &'static str {
    if este_e_o_instalado() {
        "instalado"
    } else {
        "portatil"
    }
}

/// O número desta instalação (32 dígitos hexadecimais), gravado na instalação.
pub fn numero_da_instalacao() -> Option<String> {
    let chave = RegKey::predef(HKEY_LOCAL_MACHINE).open_subkey(CHAVE_DA_IZITECH).ok()?;
    let numero: String = chave.get_value("Instalacao").ok()?;
    (numero.len() == 32 && numero.chars().all(|c| c.is_ascii_hexdigit())).then(|| numero.to_lowercase())
}

/// O nome do computador e a conta do Windows, para a Plataforma mostrar quem é.
pub fn computador_e_usuario() -> (String, String) {
    let computador = std::env::var("COMPUTERNAME").unwrap_or_default().trim().to_uppercase();
    let usuario = std::env::var("USERNAME").unwrap_or_default().trim().to_owned();
    (computador, usuario)
}

// ---------------------------------------------------------------- o portátil abre o instalado

/// O portátil aberto num computador que já tem o Operador instalado: abre o instalado e sai
/// (decisão do dono, 07/12/2026: uma versão só por computador). Devolve true se abriu.
pub fn abre_o_instalado_se_houver() -> bool {
    if !hbb_common::config::is_outgoing_only() || !ha_instalado() || crate::platform::is_cur_exe_the_installed() {
        return false;
    }
    let (_, exe) = pasta_e_exe();
    match std::process::Command::new(&exe).spawn() {
        Ok(_) => {
            log::info!("IZIDESK Operador: há um Operador instalado; abrindo o instalado");
            crate::izidesk_diario::operador("o portátil abriu o Operador instalado");
            true
        }
        Err(e) => {
            log::error!("IZIDESK Operador: o instalado não abriu ({e}); segue o portátil");
            false
        }
    }
}

// ---------------------------------------------------------------- esperar um processo fechar

/// Espera o processo `pid` fechar, até `prazo`. Devolve false se ele seguir vivo.
pub fn espera_o_processo(pid: u32, prazo: Duration) -> bool {
    use winapi::um::{handleapi::CloseHandle, processthreadsapi::OpenProcess, synchapi::WaitForSingleObject};
    const SYNCHRONIZE: u32 = 0x0010_0000;
    const WAIT_TIMEOUT: u32 = 0x0000_0102;
    if pid == 0 || pid == std::process::id() {
        return true;
    }
    unsafe {
        let processo = OpenProcess(SYNCHRONIZE, 0, pid);
        if processo.is_null() {
            // não existe mais (ou já não dá para abrir: fechou)
            return true;
        }
        let ms = prazo.as_millis().min(u32::MAX as u128) as u32;
        let resultado = WaitForSingleObject(processo, ms);
        CloseHandle(processo);
        resultado != WAIT_TIMEOUT
    }
}

/// `--izidesk-espera <pid>` no programa de dentro: espera o Operador anterior fechar antes de
/// abrir (o portátil que acabou de instalar, por exemplo). Tira os dois argumentos.
pub fn trata_a_espera(args: &mut Vec<String>) {
    if args.first().map(String::as_str) != Some(ARG_ESPERA) {
        return;
    }
    let pid = args.get(1).and_then(|p| p.trim().parse::<u32>().ok()).unwrap_or(0);
    let fim = args.len().min(2);
    args.drain(..fim);
    if !espera_o_processo(pid, Duration::from_secs(60)) {
        log::warn!("IZIDESK Operador: o Operador anterior ({pid}) não fechou em 60 s");
    }
}

// ---------------------------------------------------------------- o andamento

fn escreve_andamento(arquivo: &Path, passo: u32, fase: &str, erro: &str) {
    let texto = json!({ "passo": passo, "fase": fase, "erro": erro }).to_string();
    let provisorio = arquivo.with_extension("novo");
    if std::fs::write(&provisorio, texto.as_bytes()).is_ok() && std::fs::rename(&provisorio, arquivo).is_err() {
        let _ = std::fs::write(arquivo, texto.as_bytes());
        let _ = std::fs::remove_file(&provisorio);
    }
}

fn marca(caminho: &Path, texto: &str) {
    if let Some(pai) = caminho.parent() {
        let _ = std::fs::create_dir_all(pai);
    }
    let _ = std::fs::write(caminho, texto.as_bytes());
}

/// As opções que a janela passa ao processo elevado: `area=1;menu=1;atualiza=0;marca=<caminho>`.
fn opcoes(texto: &str) -> std::collections::HashMap<String, String> {
    texto
        .split(';')
        .filter_map(|par| par.split_once('='))
        .map(|(k, v)| (k.trim().to_owned(), v.trim().to_owned()))
        .collect()
}

// ---------------------------------------------------------------- a instalação (o processo elevado)

/// `--izidesk-instala-operador <pid> <andamento> <opções>`: roda como administrador. Instala a
/// partir da pasta deste programa (o descompactado do portátil, ou o do pacote novo).
pub fn instala_pelo_argumento(args: &[String]) {
    let pid = args.get(1).and_then(|p| p.trim().parse::<u32>().ok()).unwrap_or(0);
    let andamento = args.get(2).map(PathBuf::from).filter(|p| p.is_absolute());
    let opcoes = opcoes(args.get(3).map(String::as_str).unwrap_or(""));
    let atualiza = opcoes.get("atualiza").map(String::as_str) == Some("1");
    let area = opcoes.get("area").map(String::as_str) != Some("0");
    let menu = opcoes.get("menu").map(String::as_str) != Some("0");
    let a_marca = opcoes.get("marca").map(PathBuf::from).filter(|p| p.is_absolute());
    let versao = crate::izidesk::versao_completa();
    let anda = |passo: u32, fase: &str, erro: &str| {
        if let Some(a) = &andamento {
            escreve_andamento(a, passo, fase, erro);
        }
    };
    crate::izidesk_diario::operador(&format!(
        "instalação: {} a {versao} em {}",
        if atualiza { "atualizando para" } else { "instalando" },
        pasta_e_exe().0.display()
    ));
    anda(1, "instalando", "");

    let resultado = (|| -> Result<(), String> {
        if !crate::platform::is_elevated(None).unwrap_or(false) {
            return Err("O programa não recebeu a permissão de administrador.".to_owned());
        }
        if atualiza && !espera_o_processo(pid, Duration::from_secs(60)) {
            return Err("O IZIDESK Operador anterior não fechou a tempo.".to_owned());
        }
        let origem = std::env::current_exe()
            .ok()
            .and_then(|e| e.parent().map(Path::to_path_buf))
            .ok_or("Não deu para achar a pasta do programa.")?;
        let (pasta, exe) = pasta_e_exe();
        anda(2, "instalando", "");
        copia_e_troca(&origem, &pasta)?;
        anda(3, "instalando", "");
        registra(&pasta, &exe, &versao)?;
        cria_os_atalhos(&exe, area, menu);
        Ok(())
    })();

    let (_, exe) = pasta_e_exe();
    match resultado {
        Ok(()) => {
            crate::izidesk_diario::operador(&format!("instalação: a {versao} está instalada"));
            if atualiza {
                if let Some(m) = &a_marca {
                    marca(m, &format!("atualizado:{versao}"));
                }
                abre_com_a_conta_do_tecnico(&exe);
            }
            anda(4, "pronto", "");
        }
        Err(motivo) => {
            crate::izidesk_diario::operador(&format!("instalação da {versao}: {motivo}"));
            if atualiza {
                // Nada foi trocado: o instalado de antes abre e conta o que houve.
                if let Some(m) = &a_marca {
                    marca(m, &format!("falhou:{motivo}"));
                }
                if exe.is_file() {
                    abre_com_a_conta_do_tecnico(&exe);
                }
            }
            anda(1, "erro", &motivo);
        }
    }
}

/// Copia a pasta do programa para `<pasta>.novo`, confere, e troca pela pasta final de uma vez:
/// a de antes vira `<pasta>.anterior` e sai. Nada fica pela metade na pasta final.
fn copia_e_troca(origem: &Path, pasta: &Path) -> Result<(), String> {
    let nome = pasta
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .ok_or("A pasta de instalação não tem nome.")?;
    let novo = pasta.with_file_name(format!("{nome}.novo"));
    let anterior = pasta.with_file_name(format!("{nome}.anterior"));
    if same_dir(origem, pasta) {
        return Err("O programa já está na pasta de instalação.".to_owned());
    }
    let _ = std::fs::remove_dir_all(&novo);
    if let Err(e) = copia_pasta(origem, &novo) {
        let _ = std::fs::remove_dir_all(&novo);
        return Err(format!("Não deu para copiar os arquivos ({e})."));
    }
    if pasta.exists() {
        let _ = std::fs::remove_dir_all(&anterior);
        let mut guardou = false;
        for tentativa in 0..10 {
            if std::fs::rename(pasta, &anterior).is_ok() {
                guardou = true;
                break;
            }
            if tentativa < 9 {
                std::thread::sleep(Duration::from_secs(1));
            }
        }
        if !guardou {
            let _ = std::fs::remove_dir_all(&novo);
            return Err("Algum arquivo do IZIDESK Operador instalado está em uso: feche o Operador e tente de novo.".to_owned());
        }
    }
    if let Err(e) = std::fs::rename(&novo, pasta) {
        // devolve a de antes ao lugar
        let _ = std::fs::rename(&anterior, pasta);
        let _ = std::fs::remove_dir_all(&novo);
        return Err(format!("Não deu para pôr a versão nova no lugar ({e})."));
    }
    let _ = std::fs::remove_dir_all(&anterior);
    Ok(())
}

fn same_dir(a: &Path, b: &Path) -> bool {
    let a = a.to_string_lossy().trim_end_matches('\\').to_lowercase();
    let b = b.to_string_lossy().trim_end_matches('\\').to_lowercase();
    a == b
}

/// Copia a pasta inteira e confere o tamanho de cada arquivo copiado.
fn copia_pasta(origem: &Path, destino: &Path) -> std::io::Result<()> {
    std::fs::create_dir_all(destino)?;
    for entrada in std::fs::read_dir(origem)? {
        let entrada = entrada?;
        let tipo = entrada.file_type()?;
        let alvo = destino.join(entrada.file_name());
        if tipo.is_symlink() {
            continue;
        }
        if tipo.is_dir() {
            copia_pasta(&entrada.path(), &alvo)?;
        } else {
            let copiados = std::fs::copy(entrada.path(), &alvo)?;
            if copiados != entrada.metadata()?.len() {
                return Err(std::io::Error::new(std::io::ErrorKind::Other, "arquivo copiado pela metade"));
            }
        }
    }
    Ok(())
}

fn tamanho_em_kb(pasta: &Path) -> u32 {
    fn soma(p: &Path) -> u64 {
        std::fs::read_dir(p)
            .map(|lista| {
                lista
                    .flatten()
                    .map(|e| match e.file_type() {
                        Ok(t) if t.is_dir() => soma(&e.path()),
                        _ => e.metadata().map(|m| m.len()).unwrap_or(0),
                    })
                    .sum()
            })
            .unwrap_or(0)
    }
    (soma(pasta) / 1024).min(u32::MAX as u64) as u32
}

/// A desinstalação em Configurações › Aplicativos, o endereço fixo (App Paths, que o agente do
/// operador lê) e o número da instalação (um só, para sempre: reinstalar mantém o Canal).
fn registra(pasta: &Path, exe: &Path, versao: &str) -> Result<(), String> {
    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    let erro = |e: std::io::Error| format!("Não deu para registrar no Windows ({e}).");
    let exe_txt = exe.to_string_lossy().to_string();
    let pasta_txt = pasta.to_string_lossy().to_string();

    let (chave, _) = hklm.create_subkey(CHAVE_DE_DESINSTALAR).map_err(erro)?;
    chave.set_value("DisplayName", &NOME_EXIBIDO).map_err(erro)?;
    chave.set_value("DisplayVersion", &versao).map_err(erro)?;
    chave.set_value("Publisher", &EDITOR).map_err(erro)?;
    chave.set_value("InstallLocation", &pasta_txt).map_err(erro)?;
    chave.set_value("DisplayIcon", &format!("{exe_txt},0")).map_err(erro)?;
    chave
        .set_value("UninstallString", &format!("\"{exe_txt}\" {ARG_DESINSTALA}"))
        .map_err(erro)?;
    chave.set_value("NoModify", &1u32).map_err(erro)?;
    chave.set_value("NoRepair", &1u32).map_err(erro)?;
    chave.set_value("EstimatedSize", &tamanho_em_kb(pasta)).map_err(erro)?;
    chave
        .set_value("IzideskCompilacao", &crate::izidesk::compilacao().to_string())
        .map_err(erro)?;

    let (endereco, _) = hklm.create_subkey(CHAVE_DO_ENDERECO).map_err(erro)?;
    endereco.set_value("", &exe_txt).map_err(erro)?;
    endereco.set_value("Path", &pasta_txt).map_err(erro)?;

    let (izitech, _) = hklm.create_subkey(CHAVE_DA_IZITECH).map_err(erro)?;
    let atual: String = izitech.get_value("Instalacao").unwrap_or_default();
    if atual.len() != 32 || !atual.chars().all(|c| c.is_ascii_hexdigit()) {
        let novo = uuid::Uuid::new_v4().simple().to_string();
        izitech.set_value("Instalacao", &novo).map_err(erro)?;
    }
    izitech.set_value("Pasta", &pasta_txt).map_err(erro)?;
    Ok(())
}

fn atalho_da_area() -> Option<PathBuf> {
    std::env::var_os("PUBLIC").map(|p| PathBuf::from(p).join("Desktop").join(NOME_DO_ATALHO))
}

fn atalho_do_menu() -> Option<PathBuf> {
    std::env::var_os("ProgramData").map(|p| {
        PathBuf::from(p)
            .join(r"Microsoft\Windows\Start Menu\Programs")
            .join(NOME_DO_ATALHO)
    })
}

/// Os atalhos "IZIDESK Operador" na Área de Trabalho e no menu Iniciar de todos os usuários. Um
/// atalho que não deu certo não desfaz a instalação: o programa já está no lugar.
fn cria_os_atalhos(exe: &Path, area: bool, menu: bool) {
    let exe_txt = exe.to_string_lossy().to_string();
    let bytes = match crate::platform::windows::izidesk_atalho_em_bytes(&exe_txt, None, Some(exe_txt.as_str())) {
        Ok(b) => b,
        Err(e) => {
            log::warn!("IZIDESK Operador: o atalho não foi montado: {e}");
            return;
        }
    };
    for (quer, lugar) in [(area, atalho_da_area()), (menu, atalho_do_menu())] {
        let Some(lugar) = lugar else { continue };
        if quer {
            if let Err(e) = std::fs::write(&lugar, &bytes) {
                log::warn!("IZIDESK Operador: o atalho {} não foi criado: {e}", lugar.display());
            }
        } else {
            let _ = std::fs::remove_file(&lugar);
        }
    }
}

/// Abre o instalado com a conta de quem está no computador, nunca como administrador: pelo
/// Explorer, que roda com a conta do técnico.
fn abre_com_a_conta_do_tecnico(exe: &Path) {
    let raiz = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
    let explorer = Path::new(&raiz).join("explorer.exe");
    if let Err(e) = std::process::Command::new(explorer).arg(exe).spawn() {
        log::error!("IZIDESK Operador: o instalado não abriu depois da instalação: {e}");
    }
}

// ---------------------------------------------------------------- pela janela (sem ser administrador)

lazy_static::lazy_static! {
    /// O arquivo de andamento da instalação que a janela pediu, e quando pediu.
    static ref INSTALACAO: std::sync::Mutex<Option<(PathBuf, Instant)>> = Default::default();
}

/// O prazo para o processo elevado dar sinal; sem ele, a janela diz que parou.
const PRAZO_SEM_ANDAMENTO: Duration = Duration::from_secs(120);

/// Instalar (o portátil): pede a permissão do Windows e abre este programa como administrador.
/// Devolve "ok", "recusada" (o técnico não deu a permissão) ou o motivo de não começar.
pub fn comeca_instalacao(area: bool, menu: bool) -> String {
    if !hbb_common::config::is_outgoing_only() || este_e_o_instalado() {
        return "Este IZIDESK Operador já é o instalado.".to_owned();
    }
    let Ok(exe) = std::env::current_exe() else {
        return "Não deu para achar o programa.".to_owned();
    };
    let andamento = std::env::temp_dir().join(format!("IZIDESK-Operador-instalacao-{}.json", std::process::id()));
    let _ = std::fs::remove_file(&andamento);
    let argumentos = format!(
        "{ARG_INSTALA} {} \"{}\" \"area={};menu={}\"",
        std::process::id(),
        andamento.display(),
        u8::from(area),
        u8::from(menu)
    );
    crate::izidesk_diario::operador("instalação: o técnico pediu; o Windows pede a permissão");
    match crate::platform::run_uac(&exe.to_string_lossy(), &argumentos) {
        Ok(true) => {
            if let Ok(mut i) = INSTALACAO.lock() {
                *i = Some((andamento, Instant::now()));
            }
            "ok".to_owned()
        }
        _ => {
            crate::izidesk_diario::operador("instalação: o Windows não deu a permissão");
            "recusada".to_owned()
        }
    }
}

/// `{"passo":1..4,"fase":"instalando"|"pronto"|"erro","erro":…}`, para a janela acompanhar.
pub fn situacao_da_instalacao() -> String {
    let Some((arquivo, desde)) = INSTALACAO.lock().ok().and_then(|i| i.clone()) else {
        return json!({ "passo": 0, "fase": "", "erro": "" }).to_string();
    };
    let lido = std::fs::read_to_string(&arquivo)
        .ok()
        .and_then(|t| serde_json::from_str::<Value>(&t).ok());
    match lido {
        Some(v) => {
            if v["fase"] == "pronto" || v["fase"] == "erro" {
                let _ = std::fs::remove_file(&arquivo);
                if let Ok(mut i) = INSTALACAO.lock() {
                    *i = None;
                }
            }
            v.to_string()
        }
        None if desde.elapsed() > PRAZO_SEM_ANDAMENTO => {
            if let Ok(mut i) = INSTALACAO.lock() {
                *i = None;
            }
            json!({ "passo": 1, "fase": "erro", "erro": "A instalação parou sem responder." }).to_string()
        }
        None => json!({ "passo": 1, "fase": "instalando", "erro": "" }).to_string(),
    }
}

/// Depois de instalar: deixa a marca para o instalado mostrar "IZIDESK Operador instalado" e o
/// abre (ele espera este portátil fechar). A janela fecha logo depois.
pub fn abre_o_instalado_depois_de_instalar() -> String {
    let (_, exe) = pasta_e_exe();
    if !exe.is_file() {
        return "O IZIDESK Operador instalado não foi encontrado.".to_owned();
    }
    marca(&Config::path(MARCA), &format!("instalado:{}", crate::izidesk::versao_completa()));
    match std::process::Command::new(&exe)
        .arg(ARG_ESPERA)
        .arg(std::process::id().to_string())
        .creation_flags(DETACHED_PROCESS)
        .spawn()
    {
        Ok(_) => {
            crate::izidesk_diario::operador("instalação: abrindo o Operador instalado; o portátil fecha");
            "ok".to_owned()
        }
        Err(e) => format!("O IZIDESK Operador instalado não abriu ({e}). Abra pelo atalho da Área de Trabalho."),
    }
}

/// Atualizar (o instalado): abre o pacote novo, já conferido, como administrador. Ele espera este
/// programa fechar e instala. Devolve "ok", "recusada" ou o motivo.
pub fn instala_o_pacote_baixado(pacote: &Path) -> String {
    let andamento = std::env::temp_dir().join(format!("IZIDESK-Operador-atualizacao-{}.json", std::process::id()));
    let argumentos = format!(
        "{ARG_ESPERA} {pid} {ARG_INSTALA} {pid} \"{}\" \"atualiza=1;marca={}\"",
        andamento.display(),
        Config::path(MARCA).display(),
        pid = std::process::id()
    );
    match crate::platform::run_uac(&pacote.to_string_lossy(), &argumentos) {
        Ok(true) => "ok".to_owned(),
        _ => {
            crate::izidesk_diario::operador("atualização: o Windows não deu a permissão");
            "recusada".to_owned()
        }
    }
}

/// O Operador fecha de vez (depois de abrir o instalado ou o pacote novo): sem esperar nada que
/// possa segurar os arquivos dele.
pub fn encerra() -> ! {
    unsafe {
        winapi::um::processthreadsapi::TerminateProcess(winapi::um::processthreadsapi::GetCurrentProcess(), 0);
    }
    std::process::exit(0)
}

/// A marca deixada na instalação ou na atualização, lida uma vez (e apagada):
/// `{"tipo":"instalado"|"atualizado"|"falhou","versao":…,"motivo":…}` ou "".
pub fn le_a_marca() -> String {
    let caminho = Config::path(MARCA);
    let lida = std::fs::read_to_string(&caminho).unwrap_or_default();
    if lida.trim().is_empty() {
        return String::new();
    }
    let _ = std::fs::remove_file(&caminho);
    let minha = crate::izidesk::versao_completa();
    let (tipo, resto) = lida.trim().split_once(':').unwrap_or(("atualizado", lida.trim()));
    match tipo {
        "instalado" | "atualizado" if resto.trim() == minha => json!({ "tipo": tipo, "versao": minha }).to_string(),
        "falhou" => json!({ "tipo": "falhou", "versao": minha, "motivo": resto.trim() }).to_string(),
        _ => String::new(),
    }
}

// ---------------------------------------------------------------- desinstalar

/// `--izidesk-desinstala-operador` (Configurações › Aplicativos): pede a permissão, fecha os
/// Operadores instalados abertos, tira os atalhos, as chaves e a pasta. As configurações de cada
/// técnico ficam; o número da instalação também (reinstalar mantém o Canal na Plataforma).
pub fn desinstala() {
    if !crate::platform::is_elevated(None).unwrap_or(false) {
        if let Ok(exe) = std::env::current_exe() {
            let _ = crate::platform::run_uac(&exe.to_string_lossy(), ARG_DESINSTALA);
        }
        return;
    }
    let (pasta, _) = pasta_e_exe();
    fecha_os_da_pasta(&pasta);
    for lugar in [atalho_da_area(), atalho_do_menu()].into_iter().flatten() {
        let _ = std::fs::remove_file(lugar);
    }
    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    let _ = hklm.delete_subkey_all(CHAVE_DE_DESINSTALAR);
    let _ = hklm.delete_subkey_all(CHAVE_DO_ENDERECO);
    crate::izidesk_diario::operador("desinstalação: atalhos e chaves fora; a pasta sai em seguida");
    // Este programa roda de dentro da pasta: ela sai depois que ele fechar.
    let raiz = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
    let cmd = Path::new(&raiz).join("System32").join("cmd.exe");
    // A linha vai crua: o cmd.exe não entende as aspas escapadas do jeito do Rust.
    let _ = std::process::Command::new(cmd)
        .raw_arg(format!(
            "/c ping 127.0.0.1 -n 4 > nul & rmdir /s /q \"{}\"",
            pasta.display()
        ))
        .creation_flags(CREATE_NO_WINDOW | DETACHED_PROCESS)
        .spawn();
    mensagem(
        "O IZIDESK Operador foi desinstalado deste computador. As Estações, os favoritos e as configurações de cada técnico continuam guardados.",
    );
}

/// Fecha os Operadores que rodam da pasta instalada (nunca um portátil): pelo caminho do programa.
fn fecha_os_da_pasta(pasta: &Path) {
    let alvo = pasta.to_string_lossy().replace('\'', "''");
    let eu = std::process::id();
    let script = format!(
        "Get-CimInstance Win32_Process | Where-Object {{ $_.ExecutablePath -and $_.ExecutablePath.StartsWith('{alvo}\\', 'OrdinalIgnoreCase') -and $_.ProcessId -ne {eu} }} | ForEach-Object {{ Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }}"
    );
    let utf16: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
    let raiz = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
    let powershell = Path::new(&raiz).join(r"System32\WindowsPowerShell\v1.0\powershell.exe");
    let _ = std::process::Command::new(powershell)
        .args(["-NoProfile", "-NonInteractive", "-EncodedCommand"])
        .arg(crate::common::encode64(utf16))
        .creation_flags(CREATE_NO_WINDOW)
        .status();
}

fn mensagem(texto: &str) {
    use winapi::um::winuser::{MessageBoxW, MB_ICONINFORMATION, MB_OK};
    let largo = |s: &str| s.encode_utf16().chain(std::iter::once(0)).collect::<Vec<u16>>();
    let (t, c) = (largo(texto), largo(NOME_EXIBIDO));
    unsafe { MessageBoxW(std::ptr::null_mut(), t.as_ptr(), c.as_ptr(), MB_OK | MB_ICONINFORMATION) };
}
