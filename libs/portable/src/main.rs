#![windows_subsystem = "windows"]

use std::{
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

use bin_reader::{normalize_path, BinaryReader};

pub mod bin_reader;
#[cfg(windows)]
mod ui;

#[cfg(windows)]
const APP_METADATA: &[u8] = include_bytes!("../app_metadata.toml");
#[cfg(not(windows))]
const APP_METADATA: &[u8] = &[];
const APP_METADATA_CONFIG: &str = "meta.toml";
const META_LINE_PREFIX_TIMESTAMP: &str = "timestamp = ";
const META_LINE_PREFIX_FILE: &str = "file = ";
const APP_PREFIX: &str = "rustdesk";
#[cfg(windows)]
const VERIFIED_UPDATE_FILE_PREFIX: &str = "rustdesk-verified-";
const APPNAME_RUNTIME_ENV_KEY: &str = "RUSTDESK_APPNAME";
const IZIDESK_PACOTE_ENV_KEY: &str = "IZIDESK_PACOTE";
/// IZIDESK: o Operador portátil que está se atualizando abre o pacote novo com isto e o pid dele.
const ARG_ESPERA: &str = "--izidesk-espera";
/// IZIDESK: só descompactar na pasta dada (o Operador instalado, como administrador, pede).
const ARG_EXTRAI: &str = "--izidesk-extrai";
/// IZIDESK: instalar o Operador a partir deste pacote (o portátil, como administrador, pede).
const ARG_INSTALA_PACOTE: &str = "--izidesk-instala-pacote";
/// IZIDESK: a troca de versão do Cliente instalado (o vigia da atualização automática pede).
#[cfg(windows)]
const ARG_APLICA: &str = "--izidesk-aplica";
#[cfg(windows)]
const SET_FOREGROUND_WINDOW_ENV_KEY: &str = "SET_FOREGROUND_WINDOW";

/// IZIDESK (07/12/2026): a pessoa abriu o programa (ou o Operador se reabriu depois de
/// atualizar). Só então os avisos aparecem: rodando pelo sistema (a atualização da Estação),
/// uma janela de aviso ficaria esperando um clique que ninguém dá.
static INTERATIVO: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// O nome que a pessoa conhece: "IZIDESK Operador" ou "IZIDESK".
fn nome_exibido(exe: &str) -> String {
    app_dir_name(exe).replace('-', " ")
}

// The extraction directory follows whatever executable the payload asks for, so a
// custom client gets its own directory instead of sharing RustDesk's. Falls back to
// APP_PREFIX when no package is injected, which keeps stock builds unchanged.
//
// IZIDESK (06/12/2026): o nome da pasta é o do programa, com a grafia dele ("IZIDESK",
// "IZIDESK-Operador"). Até a 2.0.0.27 ela nascia em minúsculas ("izidesk").
fn app_dir_name(exe: &str) -> String {
    Path::new(&exe.replace('\\', "/"))
        .file_stem()
        .and_then(|stem| stem.to_str())
        .map(|stem| stem.trim().to_owned())
        .filter(|stem| !stem.is_empty())
        .unwrap_or_else(|| APP_PREFIX.to_owned())
}

// IZIDESK: o Windows não muda a grafia de uma pasta que já existe ("izidesk" continua
// "izidesk" mesmo pedindo "IZIDESK"). A que já existe com outra grafia é renomeada aqui,
// antes de descompactar; se alguma coisa estiver segurando arquivos nela, fica para a
// próxima abertura (o caminho vale do mesmo jeito: o Windows não diferencia maiúsculas).
fn acerta_a_grafia(dir: &Path) {
    let (Some(pai), Some(nome)) = (dir.parent(), dir.file_name().and_then(|n| n.to_str())) else {
        return;
    };
    let Ok(entradas) = std::fs::read_dir(pai) else {
        return;
    };
    for entrada in entradas.flatten() {
        let atual = entrada.file_name();
        let Some(atual) = atual.to_str() else {
            continue;
        };
        if atual == nome || !atual.eq_ignore_ascii_case(nome) {
            continue;
        }
        if std::fs::rename(entrada.path(), dir).is_err() {
            // Em dois passos, por um nome de passagem.
            let passagem = pai.join(format!("{nome}.renomeando"));
            if std::fs::rename(entrada.path(), &passagem).is_ok()
                && std::fs::rename(&passagem, dir).is_err()
            {
                let _ = std::fs::rename(&passagem, entrada.path());
            }
        }
        return;
    }
}

fn is_timestamp_matches(dir: &Path, ts: &mut u64) -> bool {
    let Ok(app_metadata) = std::str::from_utf8(APP_METADATA) else {
        return true;
    };
    for line in app_metadata.lines() {
        if line.starts_with(META_LINE_PREFIX_TIMESTAMP) {
            if let Ok(stored_ts) = line.replace(META_LINE_PREFIX_TIMESTAMP, "").parse::<u64>() {
                *ts = stored_ts;
                break;
            }
        }
    }
    if *ts == 0 {
        return true;
    }

    if let Ok(content) = std::fs::read_to_string(dir.join(APP_METADATA_CONFIG)) {
        for line in content.lines() {
            if line.starts_with(META_LINE_PREFIX_TIMESTAMP) {
                if let Ok(stored_ts) = line.replace(META_LINE_PREFIX_TIMESTAMP, "").parse::<u64>() {
                    return *ts == stored_ts;
                }
            }
        }
    }
    false
}

fn write_meta(dir: &Path, ts: u64, package_paths: &[String]) {
    let meta_file = dir.join(APP_METADATA_CONFIG);
    let mut content = format!("{}{}\n", META_LINE_PREFIX_TIMESTAMP, ts);
    for path in package_paths {
        content.push_str(&format!("{}{}\n", META_LINE_PREFIX_FILE, path));
    }
    // Ignore is ok here
    let _ = std::fs::write(meta_file, content);
}

fn previous_package_files(dir: &Path) -> Vec<String> {
    let Ok(content) = std::fs::read_to_string(dir.join(APP_METADATA_CONFIG)) else {
        return Vec::new();
    };
    content
        .lines()
        .filter_map(|line| line.strip_prefix(META_LINE_PREFIX_FILE))
        .map(|path| path.trim().to_owned())
        .collect()
}

// meta.toml is plain text in a user-writable directory, and it now drives deletion,
// so the path is rebuilt from plain components rather than joined as written. A
// prefix, root or parent component would otherwise escape the extraction directory:
// Path::join replaces the base entirely when given an absolute path.
fn resolve_within(dir: &Path, relative: &str) -> Option<PathBuf> {
    use std::path::Component;
    let mut path = dir.to_path_buf();
    let mut any = false;
    for component in Path::new(&relative.replace('\\', "/")).components() {
        match component {
            Component::Normal(part) => {
                // A drive-relative name like "C:x" parses as Normal, and only a
                // Windows host would classify "C:/..." as a Prefix, so the colon is
                // rejected outright rather than relying on the host's parser.
                if part.to_string_lossy().contains(':') {
                    return None;
                }
                path.push(part);
                any = true;
            }
            Component::CurDir => {}
            _ => return None,
        }
    }
    if any {
        Some(path)
    } else {
        None
    }
}

// A customer who drops a branding asset gets a package without it, and the file
// would otherwise linger in an existing extraction and keep being used. The wipe
// cannot cover this: it is keyed on the packer's build timestamp, which is now the
// same for every customer of a release.
fn remove_dropped_package_files_with<F>(
    dir: &Path,
    current: &[String],
    mut remove_file: F,
) -> Vec<String>
where
    F: FnMut(&Path) -> std::io::Result<()>,
{
    let keep: std::collections::HashSet<String> =
        current.iter().map(|p| normalize_path(p)).collect();
    let mut failed = Vec::new();
    for previous in previous_package_files(dir) {
        if keep.contains(&normalize_path(&previous)) {
            continue;
        }
        let Some(path) = resolve_within(dir, &previous) else {
            continue;
        };
        if path.is_file() {
            println!("removing dropped {}", previous);
            if let Err(error) = remove_file(&path) {
                eprintln!("failed to remove dropped {}: {}", previous, error);
                failed.push(previous);
            }
        }
    }
    failed
}

fn remove_dropped_package_files(dir: &Path, current: &[String]) -> Vec<String> {
    remove_dropped_package_files_with(dir, current, |path| std::fs::remove_file(path))
}

/// IZIDESK (07/12/2026): por que o programa não abriu. O motivo é uma frase (vai para a marca que
/// o Operador instalado mostra ao abrir); o que fazer completa o aviso na tela.
struct NaoAbriu {
    motivo: String,
    o_que_fazer: &'static str,
}

/// O arquivo está preso por outro programa (o anterior ainda aberto): vale esperar e tentar de
/// novo. 32 e 33: em uso; 1224: mapeado na memória de um programa; 5: acesso negado num arquivo
/// que já existe (um programa rodando).
fn esta_preso(erro: &std::io::Error, arquivo: &Path) -> bool {
    match erro.raw_os_error() {
        Some(32) | Some(33) | Some(1224) => true,
        Some(5) => arquivo.exists(),
        _ => false,
    }
}

/// A causa de um erro ao gravar, em português (o texto do Windows viria em inglês).
fn causa(erro: &std::io::Error) -> String {
    match erro.raw_os_error() {
        Some(32) | Some(33) => "o arquivo está em uso".to_owned(),
        Some(5) => "acesso negado".to_owned(),
        Some(39) | Some(112) => "o disco está cheio".to_owned(),
        Some(225) | Some(226) => "o antivírus bloqueou o arquivo".to_owned(),
        Some(n) => format!("código {n} do Windows"),
        None if erro.kind() == std::io::ErrorKind::InvalidData => {
            "o arquivo baixado está danificado".to_owned()
        }
        None => "falha ao gravar".to_owned(),
    }
}

fn setup(
    reader: BinaryReader,
    dir: Option<PathBuf>,
    clear: bool,
    _args: &Vec<String>,
    _ui: &mut bool,
) -> Result<PathBuf, NaoAbriu> {
    let nome = nome_exibido(&reader.exe);
    let dir = if let Some(dir) = dir {
        dir
    } else {
        // home dir
        if let Some(dir) = dirs::data_local_dir() {
            let dir = dir.join(app_dir_name(&reader.exe));
            acerta_a_grafia(&dir);
            dir
        } else {
            eprintln!("not found data local dir");
            return Err(NaoAbriu {
                motivo: "Não deu para achar a pasta de dados da conta do Windows.".to_owned(),
                o_que_fazer: "Abra de novo; se repetir, fale com a IZITECH.",
            });
        }
    };

    let mut ts = 0;
    // IZIDESK (07/12/2026): se a limpeza não terminou (um arquivo preso que o pacote novo não
    // traz), a marca vai com o número 0, e a próxima abertura limpa de novo. Antes, o arquivo
    // velho ficava para sempre: a marca já batia com a versão.
    let mut limpeza_incompleta = false;
    if clear || !is_timestamp_matches(&dir, &mut ts) {
        #[cfg(windows)]
        if _args.is_empty() || INTERATIVO.load(std::sync::atomic::Ordering::SeqCst) {
            *_ui = true;
            // IZIDESK: a tela de abertura de cada programa (o Operador tem o nome dele). Também
            // na atualização do Operador instalado, que antes passava sem nada na tela.
            ui::setup(eh_o_operador(&reader.exe));
        }
        limpeza_incompleta = std::fs::remove_dir_all(&dir).is_err() && dir.exists();
    }
    let mut metadata_paths = reader.package_paths.clone();
    metadata_paths.extend(remove_dropped_package_files(&dir, &reader.package_paths));
    // IZIDESK (07/12/2026): cada arquivo tem de ficar certo. Um arquivo preso (o programa anterior
    // ainda aberto) ganha até 10 segundos, tentando de novo só os que faltam; continuando preso,
    // ou com outro erro (antivírus, disco cheio, pacote danificado), nada abre e a marca da versão
    // NÃO é gravada: abrir de novo termina o trabalho. Antes, o erro era ignorado e a marca
    // gravada mesmo assim: a pasta dizia "versão nova" com arquivos da antiga.
    // O prazo conta da primeira falha: numa máquina lenta, só a primeira passada (descompactar
    // tudo) já leva mais que isso.
    let mut primeira_falha: Option<std::time::Instant> = None;
    let mut pendentes: Vec<&bin_reader::BinaryData> = reader.files.iter().collect();
    loop {
        let mut falhas = Vec::new();
        for arquivo in pendentes {
            if let Err(erro) = arquivo.write_to_file(&dir) {
                falhas.push((arquivo, erro));
            }
        }
        if falhas.is_empty() {
            break;
        }
        let desde = *primeira_falha.get_or_insert_with(std::time::Instant::now);
        let todos_presos = falhas
            .iter()
            .all(|(arquivo, erro)| esta_preso(erro, &dir.join(&arquivo.path)));
        if !todos_presos || desde.elapsed() > std::time::Duration::from_secs(10) {
            eprintln!("{} file(s) could not be written; not starting", falhas.len());
            if todos_presos {
                return Err(NaoAbriu {
                    motivo: format!(
                        "O {nome} anterior ainda está aberto e segura os arquivos do programa."
                    ),
                    o_que_fazer: "Feche-o (confira no Gerenciador de Tarefas) e abra de novo.",
                });
            }
            // O primeiro erro que não é de arquivo preso: é ele que explica.
            let (arquivo, erro) = falhas
                .iter()
                .find(|(arquivo, erro)| !esta_preso(erro, &dir.join(&arquivo.path)))
                .unwrap_or(&falhas[0]);
            let nome_do_arquivo = Path::new(&arquivo.path.replace('\\', "/"))
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_else(|| arquivo.path.clone());
            return Err(NaoAbriu {
                motivo: format!(
                    "Não deu para gravar o arquivo {nome_do_arquivo} do {nome} ({}).",
                    causa(erro)
                ),
                o_que_fazer: "Confira o antivírus e o espaço no disco e abra de novo.",
            });
        }
        pendentes = falhas.into_iter().map(|(arquivo, _)| arquivo).collect();
        std::thread::sleep(std::time::Duration::from_millis(500));
    }
    write_meta(
        &dir,
        if limpeza_incompleta { 0 } else { ts },
        &metadata_paths,
    );
    // IZIDESK (07/12/2026, auditoria): o Operador só controla outros computadores; a cópia do
    // RuntimeBroker (o modo de privacidade de quem é controlado) não serve a ele. Rodando como
    // administrador na atualização, o taskkill dela derrubaria o modo de privacidade de um
    // IZIDESK Cliente no mesmo computador.
    #[cfg(windows)]
    if !eh_o_operador(&reader.exe) {
        win::copy_runtime_broker(&dir);
    }
    #[cfg(linux)]
    reader.configure_permission(&dir);
    Ok(dir.join(&reader.exe))
}

/// O pacote é o do IZIDESK Operador (a tela de abertura dele tem o nome dele).
fn eh_o_operador(exe: &str) -> bool {
    exe.to_lowercase().contains("operador")
}

/// IZIDESK (07/12/2026): o programa não abriu. Avisa na tela (se houver alguém para ler) e sai com
/// erro (código diferente de 0). A linha "IZIDESK-MOTIVO" é lida pelo Operador instalado que pediu
/// a descompactação (`--izidesk-extrai`), para contar o motivo ao técnico.
fn nao_abriu(falha: NaoAbriu, avisar: bool) -> Result<(), String> {
    eprintln!("IZIDESK-MOTIVO: {}", falha.motivo);
    #[cfg(windows)]
    if avisar {
        win::avisa(&format!("{} {}", falha.motivo, falha.o_que_fazer));
    }
    #[cfg(not(windows))]
    let _ = avisar;
    Err(falha.motivo)
}

fn use_null_stdio() -> bool {
    #[cfg(windows)]
    {
        // When running in CMD on Windows 7, using Stdio::inherit() with spawn returns an "invalid handle" error.
        // Since using Stdio::null() didn’t cause any issues, and determining whether the program is launched from CMD or by double-clicking would require calling more APIs during startup, we also use Stdio::null() when launched by double-clicking on Windows 7.
        let is_windows_7 = is_windows_7();
        println!("is windows7: {}", is_windows_7);
        return is_windows_7;
    }
    #[cfg(not(windows))]
    false
}

#[cfg(windows)]
fn is_windows_7() -> bool {
    use windows::Wdk::System::SystemServices::RtlGetVersion;
    use windows::Win32::System::SystemInformation::OSVERSIONINFOW;

    unsafe {
        let mut version_info = OSVERSIONINFOW::default();
        version_info.dwOSVersionInfoSize = std::mem::size_of::<OSVERSIONINFOW>() as u32;

        if RtlGetVersion(&mut version_info).is_ok() {
            // Windows 7 is version 6.1
            println!(
                "Windows version: {}.{}",
                version_info.dwMajorVersion, version_info.dwMinorVersion
            );
            return version_info.dwMajorVersion == 6 && version_info.dwMinorVersion == 1;
        }
    }
    false
}

fn execute(path: PathBuf, args: Vec<String>, _ui: bool) {
    println!("executing {}", path.display());
    // setup env
    let exe = std::env::current_exe().unwrap_or_default();
    let exe_name = exe.file_name().unwrap_or_default();
    // run executable
    let mut cmd = Command::new(path);
    cmd.args(args);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(winapi::um::winbase::CREATE_NO_WINDOW);
        if _ui {
            cmd.env(SET_FOREGROUND_WINDOW_ENV_KEY, "1");
        }
    }

    cmd.env(APPNAME_RUNTIME_ENV_KEY, exe_name);
    // IZIDESK: o caminho inteiro deste pacote. O Operador se atualiza trocando este arquivo
    // (amostra operador-atualiza-v1); o programa descompactado não sabe de onde veio sem isto.
    cmd.env(IZIDESK_PACOTE_ENV_KEY, &exe);
    if use_null_stdio() {
        cmd.stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
    } else {
        cmd.stdin(Stdio::inherit())
            .stdout(Stdio::inherit())
            .stderr(Stdio::inherit());
    }
    let _child = cmd.spawn();

    #[cfg(windows)]
    if _ui {
        match _child {
            Ok(child) => unsafe {
                winapi::um::winuser::AllowSetForegroundWindow(child.id() as u32);
            },
            Err(e) => {
                eprintln!("{:?}", e);
            }
        }
    }
}

fn main() -> Result<(), String> {
    let mut args = Vec::new();
    let mut arg_exe = Default::default();
    let mut i = 0;
    for arg in std::env::args() {
        if i == 0 {
            arg_exe = arg.clone();
        } else {
            args.push(arg);
        }
        i += 1;
    }
    // IZIDESK (07/12/2026, auditoria): as DLLs que o Windows carregar depois, a pedido deste
    // programa, vêm só da pasta do sistema (o pacote pode rodar como administrador da pasta em que
    // foi baixado). As que ele importa já seguem essa regra pela marca do build.rs.
    #[cfg(windows)]
    win::so_dlls_do_sistema();
    // IZIDESK: aberto pela pessoa (sem argumentos), pelo Operador portátil que está se atualizando
    // ou pelo Operador instalado que descompacta a versão nova: há alguém olhando a tela.
    let primeiro = args.first().cloned().unwrap_or_default();
    INTERATIVO.store(
        args.is_empty() || primeiro == ARG_ESPERA || primeiro == ARG_EXTRAI,
        std::sync::atomic::Ordering::SeqCst,
    );
    let reader = BinaryReader::new()?;
    // IZIDESK (07/12/2026, auditoria do Operador instalado): `--izidesk-extrai <pasta>` só
    // descompacta naquela pasta (limpa antes) e sai, sem abrir nada. É o Operador instalado, como
    // administrador, que pede: a pasta é dele (em Arquivos de Programas), e nada roda como
    // administrador a partir de uma pasta que o usuário muda. O motivo de uma falha vai na saída
    // de erro, para o Operador contar ao técnico.
    if primeiro == ARG_EXTRAI {
        let Some(pasta) = args
            .get(1)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
        else {
            return nao_abriu(
                NaoAbriu {
                    motivo: "A pasta da versão nova não foi informada.".to_owned(),
                    o_que_fazer: "",
                },
                false,
            );
        };
        let mut ui = false;
        return match setup(reader, Some(pasta), true, &args, &mut ui) {
            Ok(_) => Ok(()),
            Err(falha) => nao_abriu(falha, false),
        };
    }
    // IZIDESK (07/12/2026, auditoria): `--izidesk-instala-pacote <pid> <pedido> <opções>`. O
    // Operador portátil pede a permissão do Windows para ESTE arquivo (e não para a pasta
    // descompactada, que é do usuário). Ele descompacta direto em
    // `<Arquivos de Programas>\IZIDESK-Operador.atualizacao\programa` (o caminho é calculado aqui,
    // nunca recebido), abre o programa de lá para instalar e espera ele terminar: a janela do
    // portátil acompanha este processo. Uma falha aqui vai para o andamento, no registro.
    #[cfg(windows)]
    if primeiro == ARG_INSTALA_PACOTE {
        let pedido = args
            .get(2)
            .map(|p| p.trim().to_lowercase())
            .filter(|p| p.len() == 32 && p.chars().all(|c| c.is_ascii_hexdigit()));
        let falhou = |motivo: String| {
            if let Some(pedido) = &pedido {
                win::conta_a_falha_da_instalacao(pedido, &motivo);
            }
            nao_abriu(
                NaoAbriu {
                    motivo,
                    o_que_fazer: "",
                },
                false,
            )
        };
        if !eh_o_operador(&reader.exe) {
            return falhou("Este pacote não é o do IZIDESK Operador.".to_owned());
        }
        let Some(pedido_valido) = pedido.clone() else {
            return falhou("O pedido de instalação veio sem número.".to_owned());
        };
        // A pasta de trabalho DESTE pedido (cada instalação mexe só na sua).
        let Some(de_cima) = win::pasta_da_atualizacao_do_operador() else {
            return falhou("Não deu para achar a pasta Arquivos de Programas.".to_owned());
        };
        let area = de_cima.join(&pedido_valido);
        let limpa = || {
            let _ = std::fs::remove_dir_all(&area);
            let _ = std::fs::remove_dir(&de_cima);
        };
        let _ = std::fs::remove_dir_all(&area);
        let mut ui = false;
        let exe = match setup(reader, Some(area.join("programa")), true, &args, &mut ui) {
            Ok(exe) => exe,
            Err(falha) => {
                limpa();
                return falhou(falha.motivo);
            }
        };
        // Só as escolhas de atalho seguem adiante (nada de "atualiza" ou "versao" vindo de fora).
        let escolhas = args
            .get(3)
            .map(|texto| {
                texto
                    .split(';')
                    .filter_map(|par| par.split_once('='))
                    .filter(|(k, _)| matches!(k.trim(), "area" | "menu"))
                    .map(|(k, v)| format!("{}={}", k.trim(), if v.trim() == "0" { "0" } else { "1" }))
                    .collect::<Vec<_>>()
                    .join(";")
            })
            .unwrap_or_default();
        let resultado = Command::new(&exe)
            .arg("--izidesk-instala-operador")
            .arg(args.get(1).cloned().unwrap_or_default())
            .arg(&pedido_valido)
            .arg(escolhas)
            .current_dir(win::pasta_do_sistema())
            .status();
        // O programa de dentro já fechou: a pasta do pedido sai agora (e a de cima, se vazia).
        limpa();
        return match resultado {
            Ok(saida) if saida.success() => Ok(()),
            Ok(saida) => Err(format!("a instalação terminou com o código {:?}", saida.code())),
            Err(erro) => falhou(format!("O programa da versão nova não abriu ({}).", causa(&erro))),
        };
    }
    // IZIDESK (amostras operador-atualiza-v1 e operador-instalado-v1): o Operador portátil que está
    // se atualizando abre esta versão com "--izidesk-espera <pid>" e fecha. Espera ele fechar (até
    // 60 s) antes de descompactar, já com a tela de abertura. Passou do prazo, não abre nada (ele
    // ainda estaria usando os arquivos) e avisa. O argumento não vai adiante.
    #[cfg(windows)]
    if primeiro == ARG_ESPERA {
        let pid = args.get(1).and_then(|p| p.trim().parse::<u32>().ok());
        let fim = args.len().min(2);
        args.drain(..fim);
        if let Some(pid) = pid {
            ui::setup(eh_o_operador(&reader.exe));
            if !win::espera_o_processo(pid, std::time::Duration::from_secs(60)) {
                return nao_abriu(
                    NaoAbriu {
                        motivo: format!("O {} anterior não fechou a tempo.", nome_exibido(&reader.exe)),
                        o_que_fazer: "Feche-o (confira no Gerenciador de Tarefas) e abra de novo.",
                    },
                    true,
                );
            }
        }
    }
    // IZIDESK (09/12/2026, Kaspersky): `--izidesk-aplica` é a troca de versão do Cliente instalado,
    // pedida pelo vigia da atualização automática, rodando como o sistema. Sem pasta dada, o pacote
    // se descompactava no AppData do sistema, e a troca (parar o serviço, fechar o IZIDESK, copiar
    // para Arquivos de Programas) rodava de lá: o Kaspersky barrou isso como
    // "PDM:Trojan.Win32.Generic". Agora ele descompacta em
    // `<Arquivos de Programas>\IZIDESK.atualizacao\programa`, pasta de administrador ao lado do
    // programa instalado (o caminho é calculado aqui, nunca recebido), e a troca roda de lá. Vale
    // também quando quem pede é o vigia das versões 28 e 29, que só sabe pedir `--izidesk-aplica`.
    // Se essa pasta não der (sem permissão, disco cheio, um link no lugar), segue o caminho de
    // antes, com uma leitura nova do pacote: a troca não deixa de acontecer por causa disso.
    #[cfg(windows)]
    let reader = if primeiro == ARG_APLICA && !eh_o_operador(&reader.exe) {
        match win::pasta_da_troca_do_cliente() {
            Some(programa) => {
                let mut ui = false;
                match setup(reader, Some(programa), true, &args, &mut ui) {
                    Ok(exe) => {
                        execute(exe, args, ui);
                        return Ok(());
                    }
                    Err(falha) => {
                        eprintln!("IZIDESK-MOTIVO: {} (segue pela pasta de antes)", falha.motivo);
                        BinaryReader::new()?
                    }
                }
            }
            None => reader,
        }
    } else {
        reader
    };
    let click_setup = args.is_empty() && arg_exe.to_lowercase().ends_with("install.exe");
    #[cfg(windows)]
    let quick_support = args.is_empty() && win::is_quick_support_exe(&arg_exe);
    #[cfg(not(windows))]
    let quick_support = false;

    #[cfg(windows)]
    if args.first().is_some_and(|arg| arg == "--update") {
        if let Err(err) = win::schedule_verified_update_cleanup() {
            eprintln!("Failed to schedule verified update file cleanup: {}", err);
        }
    }

    let mut ui = false;
    match setup(
        reader,
        None,
        click_setup || args.contains(&"--silent-install".to_owned()),
        &args,
        &mut ui,
    ) {
        Ok(exe) => {
            if click_setup {
                args = vec!["--install".to_owned()];
            } else if quick_support {
                args = vec!["--quick_support".to_owned()];
            }
            execute(exe, args, ui);
            Ok(())
        }
        Err(falha) => nao_abriu(falha, true),
    }
}

#[cfg(windows)]
mod win {
    use std::{fs, os::windows::process::CommandExt, path::Path, process::Command};

    // Used for privacy mode(magnifier impl).
    pub const RUNTIME_BROKER_EXE: &'static str = "C:\\Windows\\System32\\RuntimeBroker.exe";
    pub const WIN_TOPMOST_INJECTED_PROCESS_EXE: &'static str = "RuntimeBroker_rustdesk.exe";

    pub(super) fn schedule_verified_update_cleanup() -> std::io::Result<()> {
        use windows::{
            core::{HSTRING, PCWSTR},
            Win32::Storage::FileSystem::{MoveFileExW, MOVEFILE_DELAY_UNTIL_REBOOT},
        };

        let current_exe = std::env::current_exe()?;
        let is_verified_update = current_exe
            .file_name()
            .and_then(|name| name.to_str())
            .is_some_and(|name| {
                name.starts_with(super::VERIFIED_UPDATE_FILE_PREFIX) && name.ends_with(".exe")
            });
        if !is_verified_update {
            return Ok(());
        }

        unsafe {
            MoveFileExW(
                &HSTRING::from(current_exe.as_path()),
                PCWSTR::null(),
                MOVEFILE_DELAY_UNTIL_REBOOT,
            )
        }
        .map_err(std::io::Error::other)
    }

    /// IZIDESK: um aviso na tela, com o nome do programa no título. Só quando há alguém olhando: a
    /// pessoa abriu o programa, e ele não roda pelo sistema (na sessão 0, de serviços, a janela
    /// ficaria esperando um clique que ninguém dá). A tela de abertura sai antes: ela fica por
    /// cima de tudo e esconderia o aviso.
    pub(super) fn avisa(texto: &str) {
        use winapi::um::winuser::{
            MessageBoxW, MB_ICONWARNING, MB_OK, MB_SETFOREGROUND, MB_TOPMOST,
        };
        if !super::INTERATIVO.load(std::sync::atomic::Ordering::SeqCst) || na_sessao_dos_servicos()
        {
            return;
        }
        super::ui::fecha();
        let largo = |s: &str| s.encode_utf16().chain(std::iter::once(0)).collect::<Vec<u16>>();
        let (t, c) = (largo(texto), largo("IZIDESK"));
        unsafe {
            MessageBoxW(
                std::ptr::null_mut(),
                t.as_ptr(),
                c.as_ptr(),
                MB_OK | MB_ICONWARNING | MB_TOPMOST | MB_SETFOREGROUND,
            )
        };
    }

    /// IZIDESK: `SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)`, procurada na hora (no
    /// Windows 7 sem a atualização KB2533623 ela não existe, e nada muda).
    pub(super) fn so_dlls_do_sistema() {
        use winapi::um::libloaderapi::{GetModuleHandleW, GetProcAddress};
        const LOAD_LIBRARY_SEARCH_SYSTEM32: u32 = 0x0000_0800;
        let kernel32: Vec<u16> = "kernel32.dll".encode_utf16().chain(std::iter::once(0)).collect();
        unsafe {
            let modulo = GetModuleHandleW(kernel32.as_ptr());
            if modulo.is_null() {
                return;
            }
            let funcao = GetProcAddress(modulo, b"SetDefaultDllDirectories\0".as_ptr() as _);
            if funcao.is_null() {
                return;
            }
            let funcao: unsafe extern "system" fn(u32) -> i32 = std::mem::transmute(funcao);
            funcao(LOAD_LIBRARY_SEARCH_SYSTEM32);
        }
    }

    /// IZIDESK: a pasta do sistema (System32), pela API do Windows.
    pub(super) fn pasta_do_sistema() -> std::path::PathBuf {
        use winapi::um::sysinfoapi::GetSystemDirectoryW;
        let mut texto = [0u16; 520];
        let n = unsafe { GetSystemDirectoryW(texto.as_mut_ptr(), texto.len() as u32) } as usize;
        if n == 0 || n >= texto.len() {
            return std::path::PathBuf::from("C:\\Windows\\System32");
        }
        std::path::PathBuf::from(String::from_utf16_lossy(&texto[..n]))
    }

    /// IZIDESK: `<Arquivos de Programas>\IZIDESK-Operador.atualizacao`, pela API do Windows (nunca
    /// pelo ambiente, que o usuário muda): a pasta de administrador em que o pacote descompacta.
    pub(super) fn pasta_da_atualizacao_do_operador() -> Option<std::path::PathBuf> {
        Some(arquivos_de_programas()?.join("IZIDESK-Operador.atualizacao"))
    }

    /// IZIDESK (09/12/2026, Kaspersky): `<Arquivos de Programas>\IZIDESK.atualizacao\programa`, em
    /// que o pacote do Cliente descompacta a versão nova na troca automática. A pasta de cima é a
    /// mesma em que o IZIDESK instalado guarda o que roda na atualização (`izidesk_atualiza.rs`).
    /// Só administrador cria pasta em Arquivos de Programas: sem conseguir criar, ou se ela for um
    /// link ou uma junção, None (e o pacote segue o caminho de antes).
    pub(super) fn pasta_da_troca_do_cliente() -> Option<std::path::PathBuf> {
        use std::os::windows::fs::MetadataExt;
        let area = arquivos_de_programas()?.join("IZIDESK.atualizacao");
        let eh_pasta_de_verdade = |caminho: &Path| {
            fs::symlink_metadata(caminho)
                .map(|m| m.is_dir() && m.file_attributes() & 0x400 == 0)
                .unwrap_or(false)
        };
        if fs::symlink_metadata(&area).is_ok() && !eh_pasta_de_verdade(&area) {
            return None;
        }
        fs::create_dir_all(&area).ok()?;
        if !eh_pasta_de_verdade(&area) {
            return None;
        }
        let programa = area.join("programa");
        if fs::symlink_metadata(&programa).is_ok() && !eh_pasta_de_verdade(&programa) {
            return None;
        }
        Some(programa)
    }

    /// IZIDESK: a pasta Arquivos de Programas, pela API do Windows.
    fn arquivos_de_programas() -> Option<std::path::PathBuf> {
        use winapi::um::{
            combaseapi::CoTaskMemFree, knownfolders::FOLDERID_ProgramFiles,
            shlobj::SHGetKnownFolderPath,
        };
        let mut texto: *mut u16 = std::ptr::null_mut();
        let resultado = unsafe {
            SHGetKnownFolderPath(&FOLDERID_ProgramFiles, 0, std::ptr::null_mut(), &mut texto)
        };
        if resultado < 0 || texto.is_null() {
            if !texto.is_null() {
                unsafe { CoTaskMemFree(texto as _) };
            }
            return None;
        }
        let pasta = unsafe {
            let mut n = 0usize;
            while *texto.add(n) != 0 {
                n += 1;
            }
            String::from_utf16_lossy(std::slice::from_raw_parts(texto, n))
        };
        unsafe { CoTaskMemFree(texto as _) };
        if pasta.trim().is_empty() {
            return None;
        }
        Some(std::path::PathBuf::from(pasta))
    }

    /// IZIDESK: a instalação pelo pacote não deu certo antes de o programa de dentro começar: o
    /// motivo vai para o andamento no registro (o mesmo lugar e formato que a janela do portátil
    /// acompanha, com o número do pedido dela).
    pub(super) fn conta_a_falha_da_instalacao(pedido: &str, motivo: &str) {
        use winapi::{
            shared::minwindef::HKEY,
            um::{
                winnt::{KEY_SET_VALUE, KEY_WOW64_64KEY, REG_OPTION_NON_VOLATILE, REG_SZ},
                winreg::{RegCloseKey, RegCreateKeyExW, RegSetValueExW, HKEY_LOCAL_MACHINE},
            },
        };
        let json = |s: &str| {
            let mut saida = String::new();
            for c in s.chars() {
                match c {
                    '"' => saida.push_str("\\\""),
                    '\\' => saida.push_str("\\\\"),
                    c if (c as u32) < 0x20 => saida.push(' '),
                    c => saida.push(c),
                }
            }
            saida
        };
        let texto = format!(
            "{{\"pedido\":\"{}\",\"passo\":1,\"fase\":\"erro\",\"erro\":\"{}\"}}",
            json(pedido),
            json(motivo)
        );
        let largo = |s: &str| s.encode_utf16().chain(std::iter::once(0)).collect::<Vec<u16>>();
        let chave = largo("SOFTWARE\\IZITECH\\IZIDESK-Operador");
        let nome = largo("Andamento");
        let valor = largo(&texto);
        unsafe {
            let mut aberta: HKEY = std::ptr::null_mut();
            if RegCreateKeyExW(
                HKEY_LOCAL_MACHINE,
                chave.as_ptr(),
                0,
                std::ptr::null_mut(),
                REG_OPTION_NON_VOLATILE,
                KEY_SET_VALUE | KEY_WOW64_64KEY,
                std::ptr::null_mut(),
                &mut aberta,
                std::ptr::null_mut(),
            ) != 0
            {
                return;
            }
            RegSetValueExW(
                aberta,
                nome.as_ptr(),
                0,
                REG_SZ,
                valor.as_ptr() as *const u8,
                (valor.len() * 2) as u32,
            );
            RegCloseKey(aberta);
        }
    }

    /// Este processo roda na sessão 0 (a dos serviços e do sistema), onde ninguém vê a tela.
    fn na_sessao_dos_servicos() -> bool {
        use winapi::um::processthreadsapi::{GetCurrentProcessId, ProcessIdToSessionId};
        let mut sessao: u32 = 0;
        unsafe { ProcessIdToSessionId(GetCurrentProcessId(), &mut sessao) != 0 && sessao == 0 }
    }

    /// IZIDESK: espera o processo [pid] fechar, até [prazo]. Devolve false se ele seguir vivo.
    /// Pergunta ao `tasklist` (pelo caminho inteiro) com a saída em CSV: o número aparece entre
    /// aspas enquanto o processo existe, em qualquer idioma do Windows.
    pub(super) fn espera_o_processo(pid: u32, prazo: std::time::Duration) -> bool {
        let raiz = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
        let tasklist = Path::new(&raiz).join("System32").join("tasklist.exe");
        let procura = format!("\"{pid}\"");
        let inicio = std::time::Instant::now();
        loop {
            let vivo = Command::new(&tasklist)
                .arg("/FI")
                .arg(format!("PID eq {pid}"))
                .arg("/NH")
                .arg("/FO")
                .arg("CSV")
                .creation_flags(winapi::um::winbase::CREATE_NO_WINDOW)
                .output()
                .map(|s| String::from_utf8_lossy(&s.stdout).contains(&procura))
                .unwrap_or(false);
            if !vivo {
                return true;
            }
            if inicio.elapsed() > prazo {
                return false;
            }
            std::thread::sleep(std::time::Duration::from_millis(500));
        }
    }

    pub(super) fn copy_runtime_broker(dir: &Path) {
        let src = RUNTIME_BROKER_EXE;
        let tgt = WIN_TOPMOST_INJECTED_PROCESS_EXE;
        let target_file = dir.join(tgt);
        if target_file.exists() {
            if let (Ok(src_file), Ok(tgt_file)) = (fs::read(src), fs::read(&target_file)) {
                let src_md5 = format!("{:x}", md5::compute(&src_file));
                let tgt_md5 = format!("{:x}", md5::compute(&tgt_file));
                if src_md5 == tgt_md5 {
                    return;
                }
            }
        }
        // IZIDESK: pelo caminho inteiro (sem caminho, o Windows procuraria primeiro na pasta deste
        // programa, onde outro "taskkill.exe" poderia ter sido posto).
        let raiz = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
        let _allow_err = Command::new(Path::new(&raiz).join("System32").join("taskkill.exe"))
            .args(&["/F", "/IM", "RuntimeBroker_rustdesk.exe"])
            .creation_flags(winapi::um::winbase::CREATE_NO_WINDOW)
            .output();
        let _allow_err = std::fs::copy(src, &format!("{}\\{}", dir.to_string_lossy(), tgt));
    }

    /// Check if the executable is a Quick Support version.
    /// Note: This function must be kept in sync with `src/core_main.rs`.
    #[inline]
    pub(super) fn is_quick_support_exe(exe: &str) -> bool {
        let exe = exe.to_lowercase();
        exe.contains("-qs-") || exe.contains("-qs.exe") || exe.contains("_qs.exe")
    }
}

#[cfg(test)]
mod meta_tests {
    use super::*;

    #[test]
    fn resolve_within_rejects_paths_that_escape() {
        let base = Path::new("/base");
        assert_eq!(
            resolve_within(base, "./data/logo.png"),
            Some(base.join("data").join("logo.png"))
        );
        assert_eq!(
            resolve_within(base, ".\\data\\logo.png"),
            Some(base.join("data").join("logo.png"))
        );
        // meta.toml is user-writable, so these must not reach remove_file.
        assert_eq!(resolve_within(base, "../../etc/passwd"), None);
        assert_eq!(resolve_within(base, "/etc/passwd"), None);
        assert_eq!(resolve_within(base, "C:\\Windows\\System32\\x.dll"), None);
        assert_eq!(resolve_within(base, "."), None);
        assert_eq!(resolve_within(base, ""), None);
    }
}
