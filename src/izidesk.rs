//! IZIDESK: apoio à janela da edição Cliente (suporte rápido).
//!
//! A janela consulta estes dados por `main_get_common`:
//! - "izidesk-install-state": andamento da instalação pedida pelo botão Instalar;
//! - "izidesk-session-count": quantas sessões de suporte controlam este computador.

use hbb_common::tokio;
use std::sync::Mutex;

lazy_static::lazy_static! {
    static ref INSTALL_STATE: Mutex<String> = Mutex::new(String::new());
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
