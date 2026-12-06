//! IZIDESK: dois atendimentos na mesma Estação (amostra aprovada atendimentos-v1).
//!
//! O motor atende uma sessão do Windows por processo: o `--server` vive dentro de uma sessão e
//! dali mostra a tela e digita. Para atender mais uma pessoa ao mesmo tempo (outro posto do
//! ASTER, outra sessão de acesso remoto), o serviço abre mais um `--server`, só dentro da sessão
//! dela: um "posto". Até [MAXIMO_DE_POSTOS] postos, além do IZIDESK principal: 10 atendimentos.
//!
//! Cada posto é um motor completo, com identidade própria (ID, chaves, senha), canal interno
//! próprio e pasta própria. Isso sai trocando o nome de programa do motor dentro do processo
//! ("IZIDESK-posto3"): a pasta de configuração, os arquivos e o nome do canal interno vêm desse
//! nome. O nome do programa de verdade (serviço, instalação, registro) continua o mesmo:
//! `crate::get_app_name()` devolve o nome base.
//!
//! O posto:
//!  - nasce com uma ID aleatória (a automática do motor sai da placa de rede e seria a mesma do
//!    principal) e com as opções do principal;
//!  - recebe do serviço uma senha nova a cada abertura, num arquivo da pasta dele, apagado na
//!    leitura (o serviço só a entrega ao próprio IZIDESK da Estação, que roda como SYSTEM);
//!  - não fala com a Plataforma e não troca a senha da Estação;
//!  - avisa, num arquivo de estado na pasta do principal, a ID, a sessão, quantas conexões tem e
//!    se já está registrado no servidor do IZIDESK (todos os motores da Estação gravam o seu);
//!  - fecha sozinho 60 s depois do último atendimento, ou 2 min depois de abrir sem nenhum.
//!
//! Nada daqui escreve a senha em registro ou no diário.

#[cfg(windows)]
use hbb_common::tokio;
use hbb_common::{
    config::{self, Config},
    log,
};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::RwLock;

/// Quantos postos o serviço abre numa Estação, além do IZIDESK principal.
pub const MAXIMO_DE_POSTOS: u8 = 9;
/// O argumento que faz um processo do IZIDESK ser o posto N (`--server` e `--cm`).
pub const ARGUMENTO: &str = "--izidesk-posto";
/// O estado de um motor mais velho que isso não vale (cada motor regrava a cada 10 s no máximo).
const ESTADO_VALE_POR: u64 = 15;
const ARQUIVO_DA_SENHA: &str = "izidesk-senha-do-posto";
const ARQUIVO_DO_ESTADO: &str = "izidesk-atendimento-";

static POSTO: AtomicU8 = AtomicU8::new(0);
static NOME_BASE: RwLock<Option<String>> = RwLock::new(None);
static PASTA_BASE: RwLock<Option<PathBuf>> = RwLock::new(None);

/// O número deste posto; 0 no IZIDESK principal (e em todo processo que não é de posto).
pub fn numero() -> u8 {
    POSTO.load(Ordering::SeqCst)
}

pub fn eh_posto() -> bool {
    numero() > 0
}

/// O nome do programa, sem o "-postoN"; `None` fora de um posto.
pub fn nome_base() -> Option<String> {
    NOME_BASE.read().ok().and_then(|n| n.clone())
}

fn nome_do_posto(base: &str, n: u8) -> String {
    // "IZIDESK-Posto1" (até a 2.0.0.27, "IZIDESK-posto1"; o Windows acha uma pela outra, e a pasta
    // antiga é renomeada em `prepara`).
    format!("{base}-Posto{n}")
}

/// A pasta de configuração do motor deste processo (no Cliente instalado, a do sistema).
fn pasta_de_configuracao() -> Option<PathBuf> {
    Config::path("x").parent().map(|p| p.to_path_buf())
}

/// A pasta de configuração do IZIDESK principal: a dos arquivos que todos os motores da Estação
/// leem (a lista de sessões do serviço, o estado de cada motor).
pub fn pasta_principal() -> Option<PathBuf> {
    if let Some(p) = PASTA_BASE.read().ok().and_then(|p| p.clone()) {
        return Some(p);
    }
    pasta_de_configuracao()
}

/// Um arquivo da pasta do IZIDESK principal.
pub fn caminho_principal(nome: &str) -> PathBuf {
    match pasta_principal() {
        Some(p) => p.join(nome),
        None => Config::path(nome),
    }
}

/// A pasta de registros do IZIDESK principal (o diário de todos os motores fica junto).
pub fn pasta_de_registros_principal() -> PathBuf {
    let propria = Config::log_path();
    if eh_posto() {
        if let Some(app) = pasta_principal().and_then(|p| p.parent().map(|a| a.to_path_buf())) {
            // O mesmo nome da pasta de registros deste processo ("Registros").
            let nome = propria
                .file_name()
                .map(|n| n.to_os_string())
                .unwrap_or_else(|| "Registros".into());
            return app.join(nome);
        }
    }
    propria
}

/// A pasta de configuração do posto N, vista de fora dele (pelo serviço). A pasta de um motor é
/// `<AppData>\<nome do programa>\config`; a do posto fica ao lado da do principal.
pub fn pasta_do_posto(n: u8) -> Option<PathBuf> {
    let base = nome_base().unwrap_or_else(|| config::APP_NAME.read().unwrap().clone());
    let principal = pasta_principal()?;
    let raiz = principal.parent()?.parent()?;
    Some(raiz.join(nome_do_posto(&base, n)).join("config"))
}

/// O caminho do canal interno: o do serviço é sempre o do IZIDESK principal; os outros são os
/// deste processo.
pub fn caminho_do_canal(postfix: &str) -> String {
    if let Some(base) = nome_base() {
        if config::is_service_ipc_postfix(postfix) {
            return format!("\\\\.\\pipe\\{base}\\query{postfix}");
        }
    }
    Config::ipc_path(postfix)
}

/// Chamado no começo do processo, antes de qualquer leitura da configuração: com
/// `--izidesk-posto N`, este processo é o posto N.
pub fn prepara_pelos_argumentos() {
    let args: Vec<String> = std::env::args().collect();
    let Some(i) = args.iter().position(|a| a == ARGUMENTO) else {
        return;
    };
    let Some(n) = args.get(i + 1).and_then(|v| v.trim().parse::<u8>().ok()) else {
        return;
    };
    if n == 0 || n > MAXIMO_DE_POSTOS {
        return;
    }
    // Só o processo que atende (`--server`) tem identidade; a janela do atendimento (`--cm`)
    // roda como a pessoa e só precisa do canal interno do posto.
    prepara(n, args.iter().any(|a| a == "--server"));
}

fn prepara(n: u8, atende: bool) {
    let base = config::APP_NAME.read().unwrap().clone();
    let pasta_base = pasta_de_configuracao();
    let opcoes_do_principal = config::Config2::file();
    // O resultado da conferência da placa de vídeo do principal (a do posto nunca chega: o
    // processo que confere fala com o canal do principal). Sem ele, o posto só codifica por
    // software.
    let placa_de_video_do_principal = Config::path(format!("{base}_hwcodec.toml"));
    if let Ok(mut nome) = NOME_BASE.write() {
        *nome = Some(base.clone());
    }
    if let Ok(mut pasta) = PASTA_BASE.write() {
        *pasta = pasta_base;
    }
    POSTO.store(n, Ordering::SeqCst);
    *config::APP_NAME.write().unwrap() = nome_do_posto(&base, n);
    // A pasta do posto com a grafia certa ("IZIDESK-Posto1"), também a que já existia.
    #[cfg(windows)]
    if let Some(app) = Config::path("x").parent().and_then(|p| p.parent()) {
        crate::izidesk::acerta_a_grafia(app);
    }
    if !atende {
        return;
    }

    // A identidade do posto: uma ID aleatória na primeira vez (o motor gera a dele pela placa de
    // rede, que daria a mesma ID do principal e as duas brigariam no servidor do IZIDESK).
    let identidade = Config::file();
    if let Some(pasta) = identidade.parent() {
        std::fs::create_dir_all(pasta).ok();
    }
    if !identidade.exists() {
        use hbb_common::rand::Rng;
        let id: u64 = hbb_common::rand::thread_rng().gen_range(1_000_000_000..2_000_000_000);
        std::fs::write(&identidade, format!("id = '{id}'\n")).ok();
    }
    // As opções do principal, a cada abertura: o posto se comporta como ele.
    if opcoes_do_principal.exists() {
        std::fs::copy(&opcoes_do_principal, config::Config2::file()).ok();
    }
    if placa_de_video_do_principal.exists() {
        std::fs::copy(
            &placa_de_video_do_principal,
            Config::path(format!("{}_hwcodec.toml", nome_do_posto(&base, n))),
        )
        .ok();
    }
}

/// Os argumentos que um processo do posto passa adiante (a janela do atendimento, `--cm`).
pub fn argumentos() -> Vec<String> {
    match numero() {
        0 => vec![],
        n => vec![ARGUMENTO.to_owned(), n.to_string()],
    }
}

/// A senha de uma abertura de posto: 16 letras e números.
pub fn nova_senha() -> String {
    use hbb_common::rand::{distributions::Alphanumeric, rngs::OsRng, Rng};
    OsRng
        .sample_iter(&Alphanumeric)
        .take(16)
        .map(char::from)
        .collect()
}

/// No serviço: deixa a senha desta abertura na pasta do posto, antes de abri-lo.
pub fn grava_senha_para_o_posto(n: u8, senha: &str) -> bool {
    let Some(pasta) = pasta_do_posto(n) else {
        return false;
    };
    if std::fs::create_dir_all(&pasta).is_err() {
        return false;
    }
    std::fs::write(pasta.join(ARQUIVO_DA_SENHA), senha).is_ok()
}

/// No serviço: o posto não abriu ou fechou; a senha não fica no disco.
pub fn apaga_senha_do_posto(n: u8) {
    if let Some(pasta) = pasta_do_posto(n) {
        std::fs::remove_file(pasta.join(ARQUIVO_DA_SENHA)).ok();
    }
}

/// No posto: lê a senha deixada pelo serviço (e apaga o arquivo) e a grava no motor.
pub fn aplica_senha() -> bool {
    let arquivo = Config::path(ARQUIVO_DA_SENHA);
    let Ok(senha) = std::fs::read_to_string(&arquivo) else {
        log::error!("IZIDESK: o posto {} abriu sem a senha do serviço", numero());
        return false;
    };
    if let Err(err) = std::fs::remove_file(&arquivo) {
        log::warn!("IZIDESK: o posto {} não apagou o arquivo da senha: {err}", numero());
    }
    let senha = senha.trim();
    if senha.is_empty() || !Config::set_permanent_password(senha) {
        log::error!("IZIDESK: o motor recusou a senha do posto {}", numero());
        return false;
    }
    true
}

// ---------------------------------------------------------------- o estado de cada motor

/// O que um motor da Estação conta de si no arquivo de estado.
#[derive(Debug, Clone, Default)]
pub struct Estado {
    pub posto: u8,
    pub id: String,
    pub sid: u32,
    pub conexoes: u32,
    pub pronto: bool,
}

fn agora() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn arquivo_do_estado(n: u8) -> PathBuf {
    caminho_principal(&format!("{ARQUIVO_DO_ESTADO}{n}"))
}

fn grava_estado(n: u8, corpo: &str) -> bool {
    let caminho = arquivo_do_estado(n);
    if let Some(pasta) = caminho.parent() {
        std::fs::create_dir_all(pasta).ok();
    }
    // Ao lado e troca: quem lê nunca pega o estado pela metade.
    let ao_lado = caminho.with_extension("novo");
    std::fs::write(&ao_lado, format!("{}|{corpo}", agora())).is_ok()
        && std::fs::rename(&ao_lado, &caminho).is_ok()
}

/// No serviço: o posto N fechou; o estado dele sai.
pub fn apaga_estado(n: u8) {
    std::fs::remove_file(arquivo_do_estado(n)).ok();
}

/// O estado de todos os motores da Estação que estão vivos (o principal e os postos).
pub fn le_estados() -> Vec<Estado> {
    let mut lista = vec![];
    for n in 0..=MAXIMO_DE_POSTOS {
        let Ok(texto) = std::fs::read_to_string(arquivo_do_estado(n)) else {
            continue;
        };
        let partes: Vec<&str> = texto.trim().split('|').collect();
        if partes.len() < 6 {
            continue;
        }
        let quando: u64 = partes[0].parse().unwrap_or(0);
        if agora().saturating_sub(quando) > ESTADO_VALE_POR {
            continue;
        }
        lista.push(Estado {
            posto: partes[1].parse().unwrap_or(n),
            id: partes[2].to_owned(),
            sid: partes[3].parse().unwrap_or(u32::MAX),
            conexoes: partes[4].parse().unwrap_or(0),
            pronto: partes[5] == "1",
        });
    }
    lista
}

/// Liga o estado deste motor (o principal ou um posto). Só no Cliente instalado, uma vez por
/// processo. No posto, também o fecha quando ninguém mais está sendo atendido.
#[cfg(windows)]
pub fn start() {
    static INICIO: std::sync::Once = std::sync::Once::new();
    INICIO.call_once(|| {
        if !config::is_incoming_only() || !crate::platform::is_installed() {
            return;
        }
        std::thread::spawn(laco_do_estado);
    });
}

#[cfg(windows)]
fn laco_do_estado() {
    use std::time::{Duration, Instant};
    let n = numero();
    let mut gravado = String::new();
    let mut gravado_em: Option<Instant> = None;
    let mut ja_atendeu = false;
    let mut sem_ninguem_desde = Instant::now();
    loop {
        let conexoes = crate::Connection::authed_conn_count();
        let sid = crate::platform::get_current_process_session_id().unwrap_or(u32::MAX);
        // Pronto = registrado agora no servidor do IZIDESK (a ID confirmada e uma resposta dele
        // neste processo).
        let pronto = Config::get_key_confirmed() && config::get_online_state() > 0;
        let corpo = format!(
            "{n}|{}|{sid}|{conexoes}|{}",
            Config::get_id(),
            if pronto { 1 } else { 0 }
        );
        let vencido = gravado_em.map_or(true, |t| t.elapsed() >= Duration::from_secs(10));
        if (corpo != gravado || vencido) && grava_estado(n, &corpo) {
            if n > 0 && pronto && !gravado.ends_with("|1") {
                crate::izidesk_diario::estacao(&format!(
                    "o posto {n} está registrado no servidor do IZIDESK e pronto para o atendimento"
                ));
            }
            gravado = corpo;
            gravado_em = Some(Instant::now());
        }
        if n > 0 {
            if conexoes > 0 {
                ja_atendeu = true;
                sem_ninguem_desde = Instant::now();
            } else {
                let limite = Duration::from_secs(if ja_atendeu { 60 } else { 120 });
                if sem_ninguem_desde.elapsed() >= limite {
                    crate::izidesk_diario::estacao(&format!(
                        "o posto {n} fechou: {}",
                        if ja_atendeu {
                            "1 minuto sem atendimento"
                        } else {
                            "2 minutos sem nenhuma conexão"
                        }
                    ));
                    apaga_estado(n);
                    std::process::exit(0);
                }
            }
        }
        std::thread::sleep(Duration::from_secs(2));
    }
}

// ---------------------------------------------------------------- o pedido ao serviço

#[cfg(windows)]
#[tokio::main(flavor = "current_thread")]
async fn pergunta_ao_servico(
    pedido: crate::ipc::Data,
) -> hbb_common::ResultType<Option<crate::ipc::Data>> {
    let mut canal = crate::ipc::connect(1000, crate::POSTFIX_SERVICE).await?;
    canal.send(&pedido).await?;
    canal.next_timeout(5000).await
}

/// Pede ao serviço o motor que atende a sessão `sid` (ele abre um posto se não houver) e espera
/// esse motor ficar pronto. Bloqueia até 30 s: chamar fora do laço da conexão.
#[cfg(windows)]
pub fn pede_posto(sid: u32, troca: bool) -> base::message_proto::IzideskPosto {
    use std::time::{Duration, Instant};
    let mut resposta = base::message_proto::IzideskPosto {
        sid,
        troca,
        ..Default::default()
    };
    let (n, senha, erro) = match pergunta_ao_servico(crate::ipc::Data::IzideskPosto(sid)) {
        Ok(Some(crate::ipc::Data::IzideskPostoResposta(r))) => r,
        Ok(_) => (0, String::new(), "servico".to_owned()),
        Err(err) => {
            log::error!("IZIDESK: o serviço não respondeu ao pedido do posto: {err}");
            (0, String::new(), "servico".to_owned())
        }
    };
    if !erro.is_empty() {
        resposta.erro = erro;
        return resposta;
    }
    let ate = Instant::now() + Duration::from_secs(30);
    loop {
        let pronto = le_estados()
            .into_iter()
            .find(|e| e.posto == n && e.sid == sid && e.pronto && !e.id.is_empty());
        if let Some(e) = pronto {
            resposta.posto = n as u32;
            resposta.id = e.id;
            resposta.senha = senha;
            resposta.conexoes = e.conexoes;
            return resposta;
        }
        if Instant::now() >= ate {
            resposta.erro = "nao-respondeu".to_owned();
            return resposta;
        }
        std::thread::sleep(Duration::from_millis(500));
    }
}

/// Num posto: pede ao serviço para levar este posto à sessão `sid` ("Trocar para cá" numa aba
/// de posto). O serviço reabre o posto lá; a conexão cai e o Operador volta, como no principal.
#[cfg(windows)]
pub fn pede_troca(sid: u32) {
    let n = numero();
    if n == 0 {
        return;
    }
    if let Err(err) = pergunta_ao_servico_sem_resposta(crate::ipc::Data::IzideskPostoTroca((n, sid)))
    {
        log::error!("IZIDESK: o serviço não recebeu a troca do posto {n}: {err}");
    }
}

#[cfg(windows)]
#[tokio::main(flavor = "current_thread")]
async fn pergunta_ao_servico_sem_resposta(pedido: crate::ipc::Data) -> hbb_common::ResultType<()> {
    let mut canal = crate::ipc::connect(1000, crate::POSTFIX_SERVICE).await?;
    canal.send(&pedido).await?;
    Ok(())
}
