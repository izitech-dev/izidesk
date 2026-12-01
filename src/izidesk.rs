//! IZIDESK: apoio à janela da edição Cliente (suporte rápido).
//!
//! A janela consulta estes dados por `main_get_common`:
//! - "izidesk-install-state": andamento da instalação pedida pelo botão Instalar;
//! - "izidesk-session-count": quantas sessões de suporte controlam este computador;
//! - "izidesk-copia": "atualizar" quando esta cópia é mais nova que o IZIDESK instalado;
//! - "izidesk-servico": "rodando" ou "parado" (o serviço do IZIDESK instalado);
//! - "izidesk-reparar-servico": recria o serviço do IZIDESK instalado (pede permissão).

use hbb_common::tokio;
use std::sync::Mutex;

lazy_static::lazy_static! {
    static ref INSTALL_STATE: Mutex<String> = Mutex::new(String::new());
    static ref MODO_DA_COPIA: Mutex<String> = Mutex::new(String::new());
}

/// O número da compilação deste programa (o último número da versão 2.0.0.N).
pub fn compilacao() -> u32 {
    option_env!("IZIDESK_BUILD")
        .and_then(|v| v.trim().parse().ok())
        .unwrap_or(0)
}

/// O que fazer com uma cópia do Cliente aberta fora da pasta de instalação.
#[cfg(windows)]
pub enum CopiaSolta {
    /// Não há IZIDESK instalado (ou esta é a instalada): segue normal.
    Normal,
    /// Há um IZIDESK instalado igual ou mais novo: ele é aberto, e esta cópia sai.
    AbreAInstalada(String),
    /// Esta cópia é mais nova: ela não atende (o instalado continua atendendo) e oferece Atualizar.
    Atualizar,
}

/// Uma cópia baixada aberta com o IZIDESK instalado em uso disputava com ele a comunicação
/// interna: a janela ficava em "Iniciando…" e as duas trocavam a senha da Estação na Plataforma.
#[cfg(windows)]
pub fn situacao_da_copia() -> CopiaSolta {
    if !hbb_common::config::is_incoming_only()
        || !crate::platform::is_installed()
        || crate::platform::is_cur_exe_the_installed()
    {
        return CopiaSolta::Normal;
    }
    // Só conta como instalado o que o instalador registrou (arquivo solto que sobrou não conta).
    if crate::platform::get_reg("InstallLocation").is_empty() {
        return CopiaSolta::Normal;
    }
    let instalada: u32 = crate::platform::get_reg("IzideskCompilacao")
        .trim()
        .parse()
        .unwrap_or(0);
    if compilacao() > instalada {
        return CopiaSolta::Atualizar;
    }
    let (_, _, _, exe) = crate::platform::get_install_info();
    CopiaSolta::AbreAInstalada(exe)
}

pub fn set_modo_da_copia(modo: &str) {
    if let Ok(mut m) = MODO_DA_COPIA.lock() {
        *m = modo.to_owned();
    }
}

pub fn modo_da_copia() -> String {
    MODO_DA_COPIA.lock().map(|m| m.clone()).unwrap_or_default()
}

/// "rodando" ou "parado": o serviço do IZIDESK instalado.
#[cfg(windows)]
pub fn situacao_do_servico() -> &'static str {
    if crate::platform::is_self_service_running() {
        "rodando"
    } else {
        "parado"
    }
}

/// Recria o serviço do IZIDESK instalado (o arquivo está lá, o serviço não). Pede a permissão do
/// Windows; dando certo, o programa reabre com o serviço no ar.
#[cfg(windows)]
pub fn reparar_servico() {
    set_install_state("running");
    std::thread::spawn(|| {
        // Volta só quando não deu: dando certo, `install_service` encerra este processo.
        crate::platform::install_service();
        set_install_state("error");
    });
}

/// A versão do IZIDESK que as pessoas veem: nas Propriedades do arquivo e no Painel de Controle.
/// O motor tem a versão dele (`crate::VERSION`), que os dois programas usam para saber o que o
/// outro lado suporta. Essa não muda, e por isso não é ela que vai para a tela.
pub fn versao_exibida() -> &'static str {
    option_env!("IZIDESK_VERSION")
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .unwrap_or("2.0")
}

/// Estado da instalação: "" (nenhuma), "running", "done", "cancelled" ou "error".
pub fn set_install_state(state: &str) {
    if let Ok(mut s) = INSTALL_STATE.lock() {
        *s = state.to_owned();
    }
}

pub fn install_state() -> String {
    INSTALL_STATE
        .lock()
        .map(|s| s.clone())
        .unwrap_or_default()
}

/// Quantas sessões de suporte estão controlando este computador agora.
/// Pergunta ao processo que atende as conexões, como a bandeja faz.
#[cfg(windows)]
#[tokio::main(flavor = "current_thread")]
pub async fn controlled_session_count() -> usize {
    use crate::ipc::Data;
    let Ok(mut c) = crate::ipc::connect(1000, "").await else {
        return 0;
    };
    if c.send(&Data::ControlledSessionCount(0)).await.is_err() {
        return 0;
    }
    match tokio::time::timeout(std::time::Duration::from_millis(1000), c.next()).await {
        Ok(Ok(Some(Data::ControlledSessionCount(n)))) => n,
        _ => 0,
    }
}
