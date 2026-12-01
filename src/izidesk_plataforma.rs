//! IZIDESK: a ligação do Cliente com a Plataforma.
//!
//! É o que permite o atendimento sem senha na tela. Ao abrir, o Cliente:
//!  1. cria uma senha aleatória só deste computador e a grava no motor;
//!  2. se enrola na Plataforma (impressão digital da máquina + ID do motor + senha) e recebe
//!     o ID de 9 dígitos da Estação, que é o que a janela mostra;
//!  3. bate o ponto a cada 20 segundos.
//!
//! A senha é trocada a cada abertura e 10 minutos depois do fim de um atendimento. O prazo
//! existe para o Operador conseguir reconectar depois de uma queda de rede sem voltar ao
//! Console. A senha nova segue no batimento seguinte, que sai na hora.
//!
//! Nada daqui escreve senha, credencial ou Token em registro.
//!
//! A janela lê duas opções, que este módulo grava:
//! - "izidesk-estacao-id": o ID de 9 dígitos ("" enquanto a Plataforma não respondeu);
//! - "izidesk-plataforma": "" (iniciando), "ok", "sem-plataforma" ou "atualizar".

use hbb_common::{
    config::{self, Config},
    log,
    rand::{distributions::Alphanumeric, rngs::OsRng, Rng},
    serde_json::{self, json, Value},
    sha2::{Digest, Sha256},
    tokio,
};
use std::time::{Duration, Instant};

pub const OPCAO_ID: &str = "izidesk-estacao-id";
pub const OPCAO_ESTADO: &str = "izidesk-plataforma";

const ESTADO_OK: &str = "ok";
const ESTADO_SEM_PLATAFORMA: &str = "sem-plataforma";
const ESTADO_ATUALIZAR: &str = "atualizar";

const PLATAFORMA_PADRAO: &str = "https://dashboard.izitech.net.br";
const VERSAO_PADRAO: &str = "2.0";
const TAMANHO_DA_SENHA: usize = 32;
const BATIMENTO_PADRAO: Duration = Duration::from_secs(20);
const BATIMENTO_MINIMO: u64 = 10;
const BATIMENTO_MAXIMO: u64 = 60;
/// Tempo sem atendimento depois do qual a senha é trocada.
const TROCA_DEPOIS_DO_ATENDIMENTO: Duration = Duration::from_secs(600);
/// Token recusado: a Plataforma não vai aceitar este programa; tenta de novo sem pressa.
const ESPERA_COM_TOKEN_RECUSADO: Duration = Duration::from_secs(300);
/// Quantas falhas seguidas até a janela dizer que está sem conexão.
const FALHAS_ATE_AVISAR: u32 = 2;

/// Liga o módulo. Só a edição Cliente fala com a Plataforma, e só uma vez por processo.
pub fn start() {
    static INICIO: std::sync::Once = std::sync::Once::new();
    INICIO.call_once(|| {
        if !config::is_incoming_only() {
            return;
        }
        limpa_servico_parado();
        std::thread::spawn(laco);
    });
}

/// A marca "stop-service" desliga o registro no servidor de conexão: com ela, o Cliente abre,
/// mostra a ID e fica em "Iniciando…" para sempre. O Cliente não tem botão de parar o serviço;
/// a marca que aparece aqui é resto da desinstalação (que a grava antes de remover o serviço e
/// encerra sem apagar) ou de uma instalação que falhou. Chamado antes de o motor ler a marca.
fn limpa_servico_parado() {
    if crate::platform::installing_service() {
        return;
    }
    if config::option2bool("stop-service", &Config::get_option("stop-service")) {
        log::warn!("IZIDESK: marca de serviço parado encontrada ao abrir; removida");
        Config::set_option("stop-service".into(), "".into());
    }
}

fn valor_da_compilacao(valor: Option<&'static str>) -> Option<&'static str> {
    valor.map(str::trim).filter(|v| !v.is_empty())
}

fn plataforma() -> &'static str {
    valor_da_compilacao(option_env!("IZIDESK_PLATFORM_URL")).unwrap_or(PLATAFORMA_PADRAO)
}

fn versao() -> &'static str {
    valor_da_compilacao(option_env!("IZIDESK_VERSION")).unwrap_or(VERSAO_PADRAO)
}

fn token() -> Option<&'static str> {
    valor_da_compilacao(option_env!("IZIDESK_PROVISIONING_TOKEN"))
}

fn gravar_estado(estado: &str) {
    Config::set_option(OPCAO_ESTADO.to_owned(), estado.to_owned());
}

fn gravar_id(id: &str) {
    Config::set_option(OPCAO_ID.to_owned(), id.to_owned());
}

/// A mesma impressão digital que o IZIDESK 1.23 calcula: assim a Estação que já existe na
/// Plataforma continua sendo a mesma (mesmo ID de 9 dígitos, nome, favorito e Empresa).
fn impressao_digital() -> String {
    use winreg::{
        enums::{HKEY_LOCAL_MACHINE, KEY_READ, KEY_WOW64_64KEY},
        RegKey,
    };
    let guid: String = RegKey::predef(HKEY_LOCAL_MACHINE)
        .open_subkey_with_flags(
            "SOFTWARE\\Microsoft\\Cryptography",
            KEY_READ | KEY_WOW64_64KEY,
        )
        .and_then(|chave| chave.get_value("MachineGuid"))
        .unwrap_or_default();
    let base = if guid.is_empty() {
        crate::common::hostname()
    } else {
        guid
    };
    let resumo = Sha256::digest(base.as_bytes());
    let hex: String = resumo.iter().map(|b| format!("{:02x}", b)).collect();
    format!("izc-{}", &hex[..32])
}

/// Instalado só quando este processo roda da pasta de instalação.
fn modo() -> &'static str {
    let (_, _, _, instalado) = crate::platform::get_install_info();
    let atual = std::env::current_exe()
        .map(|p| p.to_string_lossy().to_lowercase())
        .unwrap_or_default();
    if !atual.is_empty() && atual == instalado.to_lowercase() {
        "INSTALLED"
    } else {
        "PORTABLE"
    }
}

fn dados_do_sistema() -> Value {
    let sistema = hbb_common::sysinfo::System::new();
    json!({
        "osVersion": sistema.long_os_version().unwrap_or_default(),
        "hostName": crate::common::hostname(),
    })
}

fn nova_senha() -> String {
    OsRng
        .sample_iter(&Alphanumeric)
        .take(TAMANHO_DA_SENHA)
        .map(char::from)
        .collect()
}

/// Cria uma senha e a grava no motor. `None` = o motor recusou; a anterior continua valendo.
fn trocar_senha() -> Option<String> {
    let senha = nova_senha();
    if Config::set_permanent_password(&senha) {
        Some(senha)
    } else {
        log::error!("IZIDESK: o motor recusou a senha nova do aparelho");
        None
    }
}

enum Resposta {
    Ok(Value),
    Recusado(u16),
    Falhou,
}

async fn enviar(caminho: &str, corpo: Value) -> Resposta {
    let url = format!("{}{}", plataforma(), caminho);
    let cabecalho = format!("User-Agent: IZIDESK/{}", versao());
    match crate::common::post_request_with_status(url, corpo.to_string(), &cabecalho).await {
        Ok((200, texto)) => match serde_json::from_str::<Value>(&texto) {
            Ok(v) if v["success"].as_bool() == Some(true) => Resposta::Ok(v["data"].clone()),
            _ => Resposta::Falhou,
        },
        Ok((estado, _)) if (400..500).contains(&estado) => Resposta::Recusado(estado),
        Ok((estado, _)) => {
            log::warn!("IZIDESK: a Plataforma respondeu {estado} em {caminho}");
            Resposta::Falhou
        }
        Err(erro) => {
            log::warn!("IZIDESK: sem resposta da Plataforma em {caminho}: {erro}");
            Resposta::Falhou
        }
    }
}

fn batimento_pedido(dados: &Value) -> Duration {
    dados["heartbeatSeconds"]
        .as_u64()
        .map(|s| Duration::from_secs(s.clamp(BATIMENTO_MINIMO, BATIMENTO_MAXIMO)))
        .unwrap_or(BATIMENTO_PADRAO)
}

struct Estacao {
    id: String,
    credencial: String,
}

#[tokio::main(flavor = "current_thread")]
async fn laco() {
    // Só o processo que atende as conexões fala com a Plataforma, e ele é o dono da comunicação
    // interna principal. Um processo que perdeu essa disputa (uma segunda cópia, ou o serviço
    // recém-instalado enquanto a cópia portátil ainda não saiu) encerra em instantes; se
    // chegasse a trocar a senha e a se enrolar, a Plataforma ficaria com a senha dele, e o
    // Operador não conseguiria entrar no que de fato atende.
    while !crate::ipc::izidesk_ipc_principal_ligado() {
        tokio::time::sleep(Duration::from_millis(500)).await;
    }

    // Um ID de uma abertura anterior não vale: só aparece depois que a Plataforma responde.
    gravar_id("");
    gravar_estado("");

    let Some(token) = token() else {
        log::error!("IZIDESK: este programa foi compilado sem o Token de Provisionamento");
        gravar_estado(ESTADO_ATUALIZAR);
        return;
    };
    let impressao = impressao_digital();

    // Senha nova a cada abertura.
    let mut senha = trocar_senha();
    let mut senha_a_enviar = true;

    let mut estacao: Option<Estacao> = None;
    let mut falhas: u32 = 0;
    let mut batimento = BATIMENTO_PADRAO;
    let mut proxima_chamada = Instant::now();
    let mut em_atendimento = false;
    let mut fim_do_atendimento: Option<Instant> = None;

    loop {
        tokio::time::sleep(Duration::from_secs(1)).await;

        // Só as sessões autenticadas: quem bate à porta com a senha errada não é atendimento.
        let sessoes = crate::Connection::authed_conn_count();
        if sessoes > 0 {
            em_atendimento = true;
            fim_do_atendimento = None;
        } else if em_atendimento {
            em_atendimento = false;
            fim_do_atendimento = Some(Instant::now());
        }
        let hora_de_trocar = fim_do_atendimento
            .map(|fim| fim.elapsed() >= TROCA_DEPOIS_DO_ATENDIMENTO)
            .unwrap_or(false);
        if hora_de_trocar || senha.is_none() {
            fim_do_atendimento = None;
            if let Some(nova) = trocar_senha() {
                senha = Some(nova);
                senha_a_enviar = true;
                proxima_chamada = Instant::now();
            }
        }

        if Instant::now() < proxima_chamada {
            continue;
        }
        let id_do_motor = Config::get_id();
        let Some(senha_atual) = senha.as_deref() else {
            continue;
        };
        if id_do_motor.is_empty() {
            continue;
        }

        let resposta = match &estacao {
            None => {
                enviar(
                    "/api/public/izidesk/v2/enroll",
                    json!({
                        "provisioningToken": token,
                        "machineFingerprint": impressao,
                        "engineId": id_do_motor,
                        "enginePassword": senha_atual,
                        "mode": modo(),
                        "appVersion": versao(),
                        "osInfo": dados_do_sistema(),
                    }),
                )
                .await
            }
            Some(e) => {
                let mut corpo = json!({
                    "stationId": e.id,
                    "credential": e.credencial,
                    "engineId": id_do_motor,
                    "mode": modo(),
                    "appVersion": versao(),
                    "sessions": sessoes,
                });
                if senha_a_enviar {
                    corpo["enginePassword"] = json!(senha_atual);
                }
                enviar("/api/public/izidesk/v2/heartbeat", corpo).await
            }
        };

        match resposta {
            Resposta::Ok(dados) => {
                if estacao.is_none() {
                    let id = dados["stationId"].as_str().unwrap_or_default().to_owned();
                    let credencial = dados["credential"].as_str().unwrap_or_default().to_owned();
                    if id.is_empty() || credencial.is_empty() {
                        log::warn!("IZIDESK: enrolamento sem ID ou sem credencial");
                        falhas += 1;
                        proxima_chamada = Instant::now() + BATIMENTO_PADRAO;
                        continue;
                    }
                    log::info!("IZIDESK: Estação {id} enrolada na Plataforma");
                    gravar_id(&id);
                    estacao = Some(Estacao { id, credencial });
                }
                senha_a_enviar = false;
                falhas = 0;
                batimento = batimento_pedido(&dados);
                gravar_estado(ESTADO_OK);
                proxima_chamada = Instant::now() + batimento;
            }
            Resposta::Recusado(401) if estacao.is_some() => {
                // A credencial deixou de valer (a Estação foi revogada ou reenrolada):
                // enrola de novo, já com a senha atual.
                log::info!("IZIDESK: credencial recusada; enrolando de novo");
                estacao = None;
                senha_a_enviar = true;
                proxima_chamada = Instant::now();
            }
            Resposta::Recusado(401) => {
                // O Token deste programa não vale mais: só uma versão nova resolve.
                log::warn!("IZIDESK: Token de Provisionamento recusado");
                gravar_id("");
                gravar_estado(ESTADO_ATUALIZAR);
                proxima_chamada = Instant::now() + ESPERA_COM_TOKEN_RECUSADO;
            }
            Resposta::Recusado(estado) => {
                log::warn!("IZIDESK: a Plataforma recusou o pedido ({estado})");
                falhas += 1;
                if falhas >= FALHAS_ATE_AVISAR {
                    gravar_estado(ESTADO_SEM_PLATAFORMA);
                }
                proxima_chamada = Instant::now() + batimento;
            }
            Resposta::Falhou => {
                falhas += 1;
                if falhas >= FALHAS_ATE_AVISAR {
                    gravar_estado(ESTADO_SEM_PLATAFORMA);
                }
                proxima_chamada = Instant::now() + batimento;
            }
        }
    }
}
