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

fn setup(
    reader: BinaryReader,
    dir: Option<PathBuf>,
    clear: bool,
    _args: &Vec<String>,
    _ui: &mut bool,
) -> Option<PathBuf> {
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
            return None;
        }
    };

    let mut ts = 0;
    if clear || !is_timestamp_matches(&dir, &mut ts) {
        #[cfg(windows)]
        if _args.is_empty() {
            *_ui = true;
            // IZIDESK: a tela de abertura de cada programa (o Operador tem o nome dele).
            ui::setup(reader.exe.to_lowercase().contains("operador"));
        }
        std::fs::remove_dir_all(&dir).ok();
    }
    let mut metadata_paths = reader.package_paths.clone();
    metadata_paths.extend(remove_dropped_package_files(&dir, &reader.package_paths));
    // IZIDESK (07/12/2026): cada arquivo tem de ficar certo. Um arquivo preso (o programa anterior
    // ainda aberto) ganha até 10 segundos; continuando preso, nada abre e a marca da versão NÃO é
    // gravada: abrir de novo, com o anterior fechado, termina o trabalho. Antes, o erro era
    // ignorado e a marca gravada mesmo assim: a pasta dizia "versão nova" com arquivos da antiga.
    let inicio = std::time::Instant::now();
    loop {
        let certos = reader
            .files
            .iter()
            .fold(true, |certos, file| file.write_to_file(&dir) && certos);
        if certos {
            break;
        }
        if inicio.elapsed() > std::time::Duration::from_secs(10) {
            eprintln!("some files are still locked; not starting");
            #[cfg(windows)]
            if INTERATIVO.load(std::sync::atomic::Ordering::SeqCst) {
                win::avisa(&format!(
                    "O {} anterior ainda está aberto e segura os arquivos do programa. Feche-o (confira no Gerenciador de Tarefas) e abra de novo.",
                    nome_exibido(&reader.exe)
                ));
            }
            return None;
        }
        std::thread::sleep(std::time::Duration::from_millis(500));
    }
    write_meta(&dir, ts, &metadata_paths);
    #[cfg(windows)]
    win::copy_runtime_broker(&dir);
    #[cfg(linux)]
    reader.configure_permission(&dir);
    Some(dir.join(&reader.exe))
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
    // IZIDESK: aberto pela pessoa (sem argumentos) ou pelo Operador que está se atualizando: os
    // avisos podem aparecer na tela.
    INTERATIVO.store(
        args.is_empty() || args.first().map_or(false, |a| a == "--izidesk-espera"),
        std::sync::atomic::Ordering::SeqCst,
    );
    // IZIDESK (amostras operador-atualiza-v1 e operador-instalado-v1): o Operador que está se
    // atualizando abre esta versão com "--izidesk-espera <pid>" e fecha. Espera ele fechar (até
    // 60 s) antes de descompactar. Passou do prazo, não abre nada (ele ainda estaria usando os
    // arquivos) e avisa. O argumento não vai adiante.
    #[cfg(windows)]
    if args.first().map_or(false, |a| a == "--izidesk-espera") {
        let pid = args.get(1).and_then(|p| p.trim().parse::<u32>().ok());
        let fim = args.len().min(2);
        args.drain(..fim);
        if let Some(pid) = pid {
            if !win::espera_o_processo(pid, std::time::Duration::from_secs(60)) {
                win::avisa(&format!(
                    "O {} anterior não fechou a tempo. Feche-o (confira no Gerenciador de Tarefas) e abra de novo.",
                    nome_exibido(&arg_exe)
                ));
                return Ok(());
            }
        }
    }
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
    let reader = BinaryReader::new()?;
    if let Some(exe) = setup(
        reader,
        None,
        click_setup || args.contains(&"--silent-install".to_owned()),
        &args,
        &mut ui,
    ) {
        if click_setup {
            args = vec!["--install".to_owned()];
        } else if quick_support {
            args = vec!["--quick_support".to_owned()];
        }
        execute(exe, args, ui);
    }
    Ok(())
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

    /// IZIDESK: um aviso na tela, com o nome do programa no título.
    pub(super) fn avisa(texto: &str) {
        use winapi::um::winuser::{MessageBoxW, MB_ICONWARNING, MB_OK};
        let largo = |s: &str| s.encode_utf16().chain(std::iter::once(0)).collect::<Vec<u16>>();
        let (t, c) = (largo(texto), largo("IZIDESK"));
        unsafe { MessageBoxW(std::ptr::null_mut(), t.as_ptr(), c.as_ptr(), MB_OK | MB_ICONWARNING) };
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
        let _allow_err = Command::new("taskkill")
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
