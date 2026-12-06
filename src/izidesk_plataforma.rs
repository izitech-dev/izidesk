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
//! No Cliente instalado, o processo que atende recomeça sozinho a cada logoff, troca de sessão
//! (RDP, posto do ASTER) ou reinício rápido do computador. Isso não é uma abertura: a Estação e a
//! senha continuam as mesmas (a "retomada", guardada cifrada na pasta do motor). Sem ela, o
//! Operador que estava conectado voltava e encontrava "Senha incorreta". A retomada só vale se o
//! processo anterior estava vivo até 10 minutos antes; o Cliente portátil não a usa.
//!
//! Até a Plataforma confirmar que recebeu a senha nova, a anterior continua aceita: é na
//! Plataforma que o Operador pega a senha, e ela pode ainda estar com a anterior.
//!
//! Nada daqui escreve senha, credencial ou Token em registro.
//!
//! A janela lê duas opções, que este módulo grava:
//! - "izidesk-estacao-id": o ID de 9 dígitos ("" enquanto a Plataforma não respondeu);
//! - "izidesk-plataforma": "" (iniciando), "ok", "sem-plataforma" ou "atualizar".

use hbb_common::{
    config::{self, Config},
    log,
    password_security::{decrypt_str_or_original, encrypt_str_or_original},
    rand::{distributions::Alphanumeric, rngs::OsRng, Rng},
    serde_json::{self, json, Value},
    sha2::{Digest, Sha256},
    tokio,
};
use std::sync::Mutex;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

pub const OPCAO_ID: &str = "izidesk-estacao-id";
pub const OPCAO_ESTADO: &str = "izidesk-plataforma";

const ESTADO_OK: &str = "ok";
const ESTADO_SEM_PLATAFORMA: &str = "sem-plataforma";
const ESTADO_ATUALIZAR: &str = "atualizar";

const PLATAFORMA_PADRAO: &str = "https://dashboard.izitech.net.br";
const TAMANHO_DA_SENHA: usize = 32;
const BATIMENTO_PADRAO: Duration = Duration::from_secs(20);
const BATIMENTO_MINIMO: u64 = 10;
const BATIMENTO_MAXIMO: u64 = 60;
/// Tempo sem atendimento depois do qual a senha é trocada, em segundos.
const TROCA_DEPOIS_DO_ATENDIMENTO: u64 = 600;
/// A retomada só vale se o processo anterior marcou que estava vivo até este tempo antes.
const RETOMADA_VALE_POR: u64 = 600;
/// De quanto em quanto tempo o processo marca na retomada que segue vivo.
const MARCA_DE_VIDA: Duration = Duration::from_secs(60);
/// O arquivo da retomada, na pasta de configuração do motor (a do serviço, no instalado).
const ARQUIVO_DA_RETOMADA: &str = "izidesk-retomada";
const TAMANHO_DA_RETOMADA: usize = 4096;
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

pub(crate) fn plataforma() -> &'static str {
    valor_da_compilacao(option_env!("IZIDESK_PLATFORM_URL")).unwrap_or(PLATAFORMA_PADRAO)
}

/// A versão completa (2.0.0.N), a mesma das Propriedades do arquivo: é por ela que a Plataforma
/// sabe se a Estação está em dia e qual versão oferecer.
fn versao() -> String {
    crate::izidesk::versao_completa()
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

/// IZIDESK: a ID da Estação num arquivo que qualquer sessão lê (`C:\ProgramData\IZIDESK\
/// estacao.txt`). A janela do IZIDESK aberta numa sessão de acesso remoto não fala com o IZIDESK
/// instalado (o IPC do motor só atende a sessão em que ele está) e mostra a ID por aqui (amostra
/// aprovada repaginacao-v1, item 10). Só a ID, a sessão atendida e a hora; nunca a senha.
fn gravar_estacao_publica(id: &str) {
    let Ok(base) = std::env::var("ProgramData") else {
        return;
    };
    let pasta = std::path::Path::new(&base).join("IZIDESK");
    if std::fs::create_dir_all(&pasta).is_err() {
        return;
    }
    let sessao = crate::platform::get_current_process_session_id().unwrap_or(0);
    let corpo = format!("{id}\n{sessao}\n{}\n", agora());
    // A pasta pode ter sido criada por um usuário comum (o %ProgramData% deixa): o processo do
    // sistema não escreve através de um link que ele tenha deixado ali. Apaga o que houver com o
    // nome de passagem (apagar um link apaga só o link) e cria o arquivo NOVO; se alguém plantar
    // outro no meio-tempo, a criação falha e fica para o próximo batimento.
    let ao_lado = pasta.join("estacao.novo");
    let _ = std::fs::remove_file(&ao_lado);
    let gravou = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&ao_lado)
        .and_then(|mut f| std::io::Write::write_all(&mut f, corpo.as_bytes()));
    if gravou.is_ok() {
        let _ = std::fs::rename(&ao_lado, pasta.join("estacao.txt"));
    }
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

/// A senha que valia antes da troca, no formato em que o motor a guarda (hash cifrado, sal).
/// Vale junto com a nova até a Plataforma confirmar a nova.
static SENHA_ANTERIOR: Mutex<Option<(String, String)>> = Mutex::new(None);

/// A senha anterior que ainda vale, se houver. Quem confere a senha de uma conexão também
/// aceita esta.
pub fn senha_anterior() -> Option<(String, String)> {
    SENHA_ANTERIOR.lock().ok().and_then(|guardada| guardada.clone())
}

fn guardar_anterior(valor: Option<(String, String)>) {
    if let Ok(mut guardada) = SENHA_ANTERIOR.lock() {
        *guardada = valor;
    }
}

/// Cria uma senha e a grava no motor. `None` = o motor recusou; a anterior continua valendo.
/// A que valia continua aceita até a Plataforma confirmar a nova; se já havia uma troca sem
/// confirmação, a aceita continua sendo a última confirmada.
fn trocar_senha() -> Option<String> {
    let (guardada, sal) = Config::get_local_permanent_password_storage_and_salt();
    let senha = nova_senha();
    if !Config::set_permanent_password(&senha) {
        log::error!("IZIDESK: o motor recusou a senha nova do aparelho");
        return None;
    }
    if senha_anterior().is_none() && !guardada.is_empty() {
        guardar_anterior(Some((guardada, sal)));
    }
    Some(senha)
}

fn agora() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// O que deixa o processo continuar a mesma Estação e a mesma senha quando recomeça.
struct Retomada {
    id: String,
    credencial: String,
    /// A Plataforma confirmou a senha que está no motor.
    confirmada: bool,
    /// Enquanto não confirmada: a última senha confirmada (formato do motor) e o sal.
    anterior: Option<(String, String)>,
    em_atendimento: bool,
    /// Quando trocar a senha (segundos desde 1970): o fim do último atendimento + 10 minutos.
    trocar_em: Option<u64>,
    /// A última vez que o processo marcou que estava vivo.
    vivo_em: u64,
}

fn ler_retomada() -> Option<Retomada> {
    let texto = std::fs::read_to_string(Config::path(ARQUIVO_DA_RETOMADA)).ok()?;
    let (claro, decifrou, _) = decrypt_str_or_original(texto.trim(), "00");
    if !decifrou {
        return None;
    }
    let v: Value = serde_json::from_str(&claro).ok()?;
    let texto_de = |chave: &str| v[chave].as_str().unwrap_or_default().to_owned();
    let anterior = match (v["anterior"].as_str(), v["anteriorSal"].as_str()) {
        (Some(guardada), Some(sal)) if !guardada.is_empty() => {
            Some((guardada.to_owned(), sal.to_owned()))
        }
        _ => None,
    };
    Some(Retomada {
        id: texto_de("id"),
        credencial: texto_de("credencial"),
        confirmada: v["confirmada"].as_bool().unwrap_or(false),
        anterior,
        em_atendimento: v["emAtendimento"].as_bool().unwrap_or(false),
        trocar_em: v["trocarEm"].as_u64(),
        vivo_em: v["vivoEm"].as_u64().unwrap_or(0),
    })
}

/// Grava a retomada cifrada (com a chave do próprio computador, como o motor faz com as dele).
fn gravar_retomada(r: &Retomada) {
    let (anterior, sal) = r.anterior.clone().unwrap_or_default();
    let claro = json!({
        "id": r.id,
        "credencial": r.credencial,
        "confirmada": r.confirmada,
        "anterior": anterior,
        "anteriorSal": sal,
        "emAtendimento": r.em_atendimento,
        "trocarEm": r.trocar_em,
        "vivoEm": r.vivo_em,
    })
    .to_string();
    let cifrado = encrypt_str_or_original(&claro, "00", TAMANHO_DA_RETOMADA);
    if !cifrado.starts_with("00") || cifrado == claro {
        log::warn!("IZIDESK: a retomada não pôde ser cifrada; não foi gravada");
        return;
    }
    let caminho = Config::path(ARQUIVO_DA_RETOMADA);
    if let Some(pasta) = caminho.parent() {
        std::fs::create_dir_all(pasta).ok();
    }
    if let Err(erro) = std::fs::write(&caminho, cifrado) {
        log::warn!("IZIDESK: a retomada não foi gravada: {erro}");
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
    let instalado = modo() == "INSTALLED";
    // A atualização automática e a faxina do 1.x: só no instalado, rodando como o sistema.
    crate::izidesk_atualiza::liga(instalado);

    let mut estacao: Option<Estacao> = None;
    // A senha em claro, quando este processo a conhece (numa retomada, não conhece: o motor
    // guarda só o hash, e a Plataforma já tem a senha).
    let mut senha: Option<String> = None;
    // A senha que está no motor ainda não foi confirmada pela Plataforma.
    let mut senha_a_enviar = false;
    let mut trocar_agora = true;
    let mut em_atendimento = false;
    let mut trocar_em: Option<u64> = None;

    // O processo recomeçou sem ser uma abertura (logoff, troca de sessão, posto do ASTER,
    // reinício rápido): a mesma Estação e a mesma senha.
    let retomada = if instalado {
        ler_retomada().filter(|r| {
            !r.id.is_empty()
                && !r.credencial.is_empty()
                && agora().saturating_sub(r.vivo_em) <= RETOMADA_VALE_POR
        })
    } else {
        None
    };
    if let Some(r) = retomada {
        log::info!("IZIDESK: o processo recomeçou; a Estação {} segue com a mesma senha", r.id);
        crate::izidesk_diario::estacao(&format!(
            "Plataforma: o processo recomeçou; a Estação {} segue com a mesma senha{}",
            r.id,
            if r.confirmada { "" } else { " (a última troca não foi confirmada: troca de novo)" }
        ));
        if r.confirmada {
            trocar_agora = false;
            // Se havia atendimento, ele acabou agora; o Operador reconectando zera o prazo.
            trocar_em = if r.em_atendimento {
                Some(agora() + TROCA_DEPOIS_DO_ATENDIMENTO)
            } else {
                r.trocar_em
            };
        } else {
            // A última troca não chegou a ser confirmada: a senha confirmada continua aceita e
            // a troca é refeita (a senha em claro daquela não foi guardada).
            guardar_anterior(r.anterior);
        }
        estacao = Some(Estacao {
            id: r.id,
            credencial: r.credencial,
        });
    }

    let mut falhas: u32 = 0;
    let mut batimento = BATIMENTO_PADRAO;
    let mut proxima_chamada = Instant::now();
    let mut id_na_janela = false;
    let mut retomada_mudou = true;
    let mut ultima_marca: Option<Instant> = None;

    loop {
        tokio::time::sleep(Duration::from_secs(1)).await;

        // Só as sessões autenticadas: quem bate à porta com a senha errada não é atendimento.
        let sessoes = crate::Connection::authed_conn_count();
        if sessoes > 0 {
            if !em_atendimento {
                em_atendimento = true;
                trocar_em = None;
                retomada_mudou = true;
                crate::izidesk_diario::estacao("Plataforma: atendimento começou");
            }
        } else if em_atendimento {
            em_atendimento = false;
            trocar_em = Some(agora() + TROCA_DEPOIS_DO_ATENDIMENTO);
            retomada_mudou = true;
            crate::izidesk_diario::estacao(
                "Plataforma: atendimento acabou; a senha troca daqui a 10 minutos se ninguém voltar",
            );
        }
        if sessoes == 0 && trocar_em.map(|t| agora() >= t).unwrap_or(false) {
            trocar_em = None;
            trocar_agora = true;
        }
        if trocar_agora {
            // Se o motor recusar, tenta de novo no segundo seguinte; a anterior segue valendo.
            if let Some(nova) = trocar_senha() {
                crate::izidesk_diario::estacao(
                    "Plataforma: senha nova criada; a anterior vale até a Plataforma confirmar",
                );
                senha = Some(nova);
                senha_a_enviar = true;
                trocar_agora = false;
                proxima_chamada = Instant::now();
                retomada_mudou = true;
            }
        }

        // A retomada é gravada quando algo muda e, a cada minuto, para marcar que o processo
        // segue vivo. Só no instalado, e só depois de a Estação existir.
        if instalado
            && (retomada_mudou || ultima_marca.map_or(true, |m| m.elapsed() >= MARCA_DE_VIDA))
        {
            if let Some(e) = &estacao {
                gravar_retomada(&Retomada {
                    id: e.id.clone(),
                    credencial: e.credencial.clone(),
                    confirmada: !senha_a_enviar,
                    anterior: if senha_a_enviar { senha_anterior() } else { None },
                    em_atendimento,
                    trocar_em,
                    vivo_em: agora(),
                });
                gravar_estacao_publica(&e.id);
                retomada_mudou = false;
                ultima_marca = Some(Instant::now());
            }
        }

        if Instant::now() < proxima_chamada {
            continue;
        }
        let id_do_motor = Config::get_id();
        if id_do_motor.is_empty() {
            continue;
        }

        // A senha vai junto no enrolamento (sempre) e no batimento enquanto não confirmada.
        let enviou_senha = senha.is_some() && (estacao.is_none() || senha_a_enviar);
        // O relato da atualização (quando há o que contar) vai no batimento.
        let mut relato_enviado: Option<Value> = None;
        let resposta = match &estacao {
            None => {
                // O enrolamento precisa da senha em claro: sem ela, troca primeiro.
                let Some(senha_atual) = senha.as_deref() else {
                    trocar_agora = true;
                    continue;
                };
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
                // O nome do computador vai em todo batimento (antes, só no enrolamento): o painel
                // mostra o da máquina embaixo do nome dado na Plataforma, sempre em dia.
                let mut corpo = json!({
                    "stationId": e.id,
                    "credential": e.credencial,
                    "engineId": id_do_motor,
                    "mode": modo(),
                    "appVersion": versao(),
                    "sessions": sessoes,
                    "osInfo": dados_do_sistema(),
                });
                if enviou_senha {
                    corpo["enginePassword"] = json!(senha.as_deref().unwrap_or_default());
                }
                relato_enviado = crate::izidesk_atualiza::relato_para_o_batimento();
                if let Some(relato) = &relato_enviado {
                    corpo["atualizacao"] = relato.clone();
                }
                enviar("/api/public/izidesk/v2/heartbeat", corpo).await
            }
        };

        // Recusado ou sem resposta: a oferta de atualização deixa de valer até o próximo batimento
        // aceito (a pausa e o bloqueio do dono passam a valer na hora).
        if !matches!(resposta, Resposta::Ok(_)) {
            crate::izidesk_atualiza::sem_oferta();
        }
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
                    crate::izidesk_diario::estacao(&format!(
                        "Plataforma: enrolada como Estação {id}"
                    ));
                    estacao = Some(Estacao { id, credencial });
                    id_na_janela = false;
                    retomada_mudou = true;
                }
                if !id_na_janela {
                    if let Some(e) = &estacao {
                        gravar_id(&e.id);
                        id_na_janela = true;
                    }
                }
                if enviou_senha {
                    // A Plataforma tem a senha nova: a anterior deixa de valer.
                    senha_a_enviar = false;
                    guardar_anterior(None);
                    retomada_mudou = true;
                    crate::izidesk_diario::estacao(
                        "Plataforma: confirmou a senha nova; a anterior deixa de valer",
                    );
                }
                if falhas >= FALHAS_ATE_AVISAR {
                    crate::izidesk_diario::estacao(&format!(
                        "Plataforma: voltou a responder depois de {falhas} falhas"
                    ));
                }
                falhas = 0;
                batimento = batimento_pedido(&dados);
                gravar_estado(ESTADO_OK);
                proxima_chamada = Instant::now() + batimento;
                // A oferta de atualização (ou a falta dela) e o relato entregue.
                if let Some(e) = &estacao {
                    crate::izidesk_atualiza::depois_do_batimento(
                        &e.id,
                        &e.credencial,
                        &dados,
                        relato_enviado.as_ref(),
                    );
                }
            }
            Resposta::Recusado(401) if estacao.is_some() => {
                // A credencial deixou de valer (a Estação foi revogada ou reenrolada):
                // enrola de novo, com a senha atual (numa retomada ela não é conhecida: troca).
                log::info!("IZIDESK: credencial recusada; enrolando de novo");
                crate::izidesk_diario::estacao("Plataforma: credencial recusada; enrolando de novo");
                estacao = None;
                if senha.is_none() {
                    trocar_agora = true;
                } else {
                    senha_a_enviar = true;
                }
                proxima_chamada = Instant::now();
            }
            Resposta::Recusado(401) => {
                // O Token deste programa não vale mais: só uma versão nova resolve.
                log::warn!("IZIDESK: Token de Provisionamento recusado");
                crate::izidesk_diario::estacao(
                    "Plataforma: este programa foi recusado (Token de Provisionamento); precisa de versão nova",
                );
                gravar_id("");
                gravar_estado(ESTADO_ATUALIZAR);
                proxima_chamada = Instant::now() + ESPERA_COM_TOKEN_RECUSADO;
            }
            Resposta::Recusado(estado) => {
                log::warn!("IZIDESK: a Plataforma recusou o pedido ({estado})");
                crate::izidesk_diario::conta(
                    "plataforma",
                    "recusou",
                    &format!("a Plataforma recusou o pedido ({estado})"),
                );
                falhas += 1;
                if falhas >= FALHAS_ATE_AVISAR {
                    gravar_estado(ESTADO_SEM_PLATAFORMA);
                }
                proxima_chamada = Instant::now() + batimento;
            }
            Resposta::Falhou => {
                crate::izidesk_diario::conta(
                    "plataforma",
                    "sem-resposta",
                    "a Plataforma não respondeu (fica tentando no ritmo do batimento)",
                );
                falhas += 1;
                if falhas >= FALHAS_ATE_AVISAR {
                    gravar_estado(ESTADO_SEM_PLATAFORMA);
                }
                proxima_chamada = Instant::now() + batimento;
            }
        }
    }
}
