//! IZIDESK: o diário.
//!
//! Uma linha por etapa do atendimento, em português, nas duas pontas, para ver o fluxo inteiro
//! (o que deu certo e o que não deu) sem garimpar o registro do motor:
//!
//! ```text
//! 10:36:25.401 | serviço    | troca pedida da sessão 9 para a 10: aceita
//! 10:36:27.139 | operador   | conectado; a Estação está na sessão 10 (a escolhida)
//! ```
//!
//! Fica num arquivo por dia ("diario-AAAA-MM-DD.log"), na pasta "diario" ao lado dos registros
//! do motor. No Cliente instalado, o serviço e o IZIDESK de cada sessão rodam como o sistema e
//! escrevem no mesmo arquivo, numa pasta que só o sistema lê; a janela do Cliente roda como a
//! pessoa e escreve na pasta dela. No Operador, a pasta do usuário. O coletor de registros
//! (`coletar-registros.ps1`) já leva tudo. Guarda 14 dias.
//!
//! Nunca entra no diário: senha, credencial, Token, endereço IP.

use hbb_common::{chrono::Local, config::Config, log};
use std::{
    collections::HashMap,
    io::Write,
    sync::Mutex,
    time::{Duration, Instant},
};

/// Quantos dias de diário ficam guardados.
const DIAS_GUARDADOS: u64 = 14;
/// O que se repete (falha de teclado, de captura) vira uma linha por minuto, com a contagem.
const JANELA_DA_CONTAGEM: Duration = Duration::from_secs(60);

/// Escreve uma linha. [quem] é a ponta ("serviço", "estação s10", "operador", "janela").
pub fn escreve(quem: &str, texto: &str) {
    let texto = texto.replace(['\r', '\n'], " ");
    log::info!("IZIDESK diário | {quem} | {texto}");
    let agora = Local::now();
    // Um posto (dois atendimentos na mesma Estação) escreve no diário do IZIDESK principal.
    let mut pasta = crate::izidesk_posto::pasta_de_registros_principal();
    pasta.push("diario");
    if std::fs::create_dir_all(&pasta).is_err() {
        return;
    }
    limpa_os_antigos(&pasta);
    let arquivo = pasta.join(format!("diario-{}.log", agora.format("%Y-%m-%d")));
    let linha = format!("{} | {:<10} | {}\r\n", agora.format("%H:%M:%S%.3f"), quem, texto);
    if let Ok(mut f) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&arquivo)
    {
        // Uma escrita só por linha: os processos que dividem o arquivo não se misturam.
        f.write_all(linha.as_bytes()).ok();
    }
}

/// Para o que pode se repetir muito: a primeira vez escreve na hora; as seguintes, dentro de um
/// minuto, só contam, e a próxima linha diz quantas foram.
pub fn conta(quem: &str, chave: &str, texto: &str) {
    static VISTAS: Mutex<Option<HashMap<String, (Instant, u32)>>> = Mutex::new(None);
    let escrever = {
        let mut trava = VISTAS.lock().unwrap();
        let mapa = trava.get_or_insert_with(HashMap::new);
        let agora = Instant::now();
        match mapa.get_mut(chave) {
            Some((desde, vezes)) if agora.duration_since(*desde) < JANELA_DA_CONTAGEM => {
                *vezes += 1;
                None
            }
            Some((desde, vezes)) => {
                let antes = *vezes;
                *desde = agora;
                *vezes = 0;
                Some(antes)
            }
            None => {
                mapa.insert(chave.to_owned(), (agora, 0));
                Some(0)
            }
        }
    };
    if let Some(antes) = escrever {
        if antes > 0 {
            escreve(quem, &format!("{texto} (+{antes} vezes no minuto anterior)"));
        } else {
            escreve(quem, texto);
        }
    }
}

/// Uma vez por processo: apaga os diários com mais de [DIAS_GUARDADOS] dias.
fn limpa_os_antigos(pasta: &std::path::Path) {
    static UMA_VEZ: std::sync::Once = std::sync::Once::new();
    UMA_VEZ.call_once(|| {
        let limite = Duration::from_secs(DIAS_GUARDADOS * 24 * 3600);
        let Ok(itens) = std::fs::read_dir(pasta) else {
            return;
        };
        for item in itens.flatten() {
            let nome = item.file_name().to_string_lossy().to_string();
            if !nome.starts_with("diario-") || !nome.ends_with(".log") {
                continue;
            }
            let velho = item
                .metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|m| m.elapsed().ok())
                .map(|idade| idade > limite)
                .unwrap_or(false);
            if velho {
                std::fs::remove_file(item.path()).ok();
            }
        }
    });
}

/// O IZIDESK de uma sessão no Cliente (o processo `--server`): "estação s10".
#[cfg(windows)]
pub fn estacao(texto: &str) {
    let sid = crate::platform::get_current_process_session_id().unwrap_or(u32::MAX);
    match crate::izidesk_posto::numero() {
        0 => escreve(&format!("estação s{sid}"), texto),
        n => escreve(&format!("posto{n} s{sid}"), texto),
    }
}

/// O serviço do Cliente instalado.
pub fn servico(texto: &str) {
    escreve("serviço", texto);
}

/// O Operador.
pub fn operador(texto: &str) {
    escreve("operador", texto);
}
