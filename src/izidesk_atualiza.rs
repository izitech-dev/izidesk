//! IZIDESK: a atualização automática da Estação (Fase 3, 06/12/2026).
//!
//! A Plataforma decide QUAL versão cada Estação deve ter (os Canais e a Situação, no painel) e a
//! oferece no batimento. Este módulo, no IZIDESK INSTALADO (o processo que atende, rodando como o
//! sistema), faz o resto:
//!
//!  1. confere a assinatura da IZITECH na oferta (Ed25519, chave principal ou reserva) antes de
//!     baixar qualquer coisa, e nunca instala compilação anterior à 28 (as de antes não sabem se
//!     atualizar);
//!  2. espera não haver atendimento nenhum (nem em outro posto da mesma Estação);
//!  3. baixa a versão com a credencial da Estação e confere o tamanho e o SHA-256;
//!  4. guarda uma cópia da instalação atual ("Anterior") e liga o VIGIA: a própria versão atual,
//!     copiada com outro nome, numa tarefa agendada do sistema que sobrevive à troca, ao logoff,
//!     à bateria e ao reinício;
//!  5. o vigia confere de novo o arquivo e a assinatura, espera não haver atendimento, roda a
//!     versão nova com `--izidesk-aplica` (a troca de arquivos do `--update`, sem aviso na tela da
//!     pessoa) e espera 5 minutos pelo sinal de vida dela;
//!  6. sem sinal de vida, o vigia devolve a versão anterior (repetindo se preciso, também depois
//!     de um reinício), religa o serviço e confere; ela conta à Plataforma que "voltou", e a
//!     Plataforma não oferece de novo essa versão até o dono clicar em Liberar de Novo.
//!
//! O que acontece vai à Plataforma no batimento (`atualizacao`: baixando, esperando, aplicando,
//! feita, voltou, falhou) e ao diário. Só a assinatura e o SHA-256 que não conferem bloqueiam uma
//! versão nesta Estação; o resto (rede, disco, antivírus segurando um arquivo) tenta de novo.
//!
//! O ESTADO (os .json e .txt) fica no perfil do sistema (`System32\config\systemprofile\AppData\
//! Local\IZIDESK-Atualizacao`), onde só o sistema e os administradores entram. O que RODA (a versão
//! baixada, a cópia da anterior com o vigia e a versão nova descompactada pelo pacote) fica em
//! `<Arquivos de Programas>\IZIDESK.atualizacao`, ao lado do programa instalado, onde também só
//! administrador grava (09/12/2026: o Kaspersky barrou como "Trojan genérico" a troca rodando de
//! dentro do AppData do sistema). Nada do que o vigia roda como o sistema pode ser trocado por um
//! usuário comum. O estado não mudou de lugar: as versões 28 e 29 leem e gravam nele, e o vigia
//! delas conversa com a versão nova por esses arquivos.
//!
//! Aqui também mora a faxina do IZIDESK 1.x: o 1.23 instalava na mesma pasta e deixava o serviço do
//! VNC na porta 5900, tarefas agendadas, um certificado raiz e arquivos com a credencial dele. Ela
//! só remove o que é do 1.x, e repete nas próximas aberturas o que não conseguiu.
//!
//! Nada daqui escreve senha, credencial ou Token em registro.

use hbb_common::{
    config, log,
    serde_json::{self, json, Value},
    sha2::{Digest, Sha256},
    sodiumoxide::crypto::sign,
};
use std::{
    io::{Read, Write},
    os::windows::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        Mutex,
    },
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

/// As chaves públicas da assinatura (Ed25519, 32 bytes em base64): as mesmas do catálogo da
/// Plataforma (`src/lib/izidesk/catalogo.ts`). A privada principal mora só no Segredo
/// `IZIDESK_SIGNING_KEY` do repositório; a reserva fica com o dono, fora do servidor.
pub const CHAVES_PUBLICAS: [&str; 2] = [
    "kaTHRQN6d4AGlYObxJzZhmO5Aov7gmdeOdSfz9JdsGk=", // principal
    "Hg9mLLh9Q7s8jhzDf4z4w4fRR4RUPX49QJ0qm8T1Jlc=", // reserva
];

const SEM_JANELA: u32 = 0x0800_0000; // CREATE_NO_WINDOW
const TAREFA_DO_VIGIA: &str = "IZIDESK Atualizacao";
const VIGIA: &str = "IZIDESK-Vigia.exe";
const CAMINHO_DA_OFERTA: &str = "/api/public/izidesk/v2/atualizacao?versao=";
/// Nenhuma compilação anterior a esta é instalada por aqui. A 28 foi a primeira que sabe se
/// atualizar; a partir da 30 a troca roda de Arquivos de Programas (09/12/2026). Voltar para a 28
/// ou a 29 traria de volta a troca pelo AppData do sistema, que o Kaspersky barra, e elas não
/// limpam a pasta nova. Uma 28 ou 29 só volta instalada na mão.
const PISO_DA_COMPILACAO: u64 = 30;
/// O prazo da versão nova para dar sinal de vida.
const PRAZO_DA_VERSAO_NOVA: Duration = Duration::from_secs(300);
/// Um vigia que não fechou o trabalho em uma hora parou no meio (queda de energia, antivírus).
const PRAZO_DO_VIGIA_PARADO: u64 = 3600;
/// O vigia que acorda e acha a troca ainda por começar depois disto desiste (o dono pode ter
/// pausado; a Estação pode ter ficado dias desligada).
const PRAZO_PARA_COMECAR: u64 = 1800;
/// Quantas vezes o vigia tenta devolver a versão anterior (também em reinícios seguidos).
const TENTATIVAS_DA_VOLTA: u32 = 5;
/// De quanto em quanto tempo o atualizador olha a oferta e o atendimento.
const RITMO: Duration = Duration::from_secs(15);
/// Download que caiu, ou falha local (disco, antivírus, tarefa): tenta de novo depois disto.
const ESPERA_PARA_TENTAR_DE_NOVO: Duration = Duration::from_secs(600);
/// Uma oferta vale enquanto a Plataforma a repete: sem batimento aceito há mais que isto, ela
/// não vale (a pausa e o bloqueio do dono passam a valer na hora).
const IDADE_MAXIMA_DA_OFERTA: Duration = Duration::from_secs(70);
/// Nenhuma versão do IZIDESK passa disto; um anúncio maior é recusado.
const TAMANHO_MAXIMO: u64 = 300 * 1024 * 1024;
const TAMANHO_DO_DETALHE: usize = 300;
/// O certificado raiz que o IZIDESK 1.x confiou no computador e nos perfis (a CA local do Caddy
/// da IZITECH, "Caddy Local Authority - 2026 ECC Root"), pela impressão digital.
const CERTIFICADOS_DO_1X: [&str; 1] = ["0AAC466EBEC67B5683CFE62E050F6E9A84469513"];

fn agora() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// 2.0.0.N: a mesma forma que a Plataforma aceita (`^2\.\d{1,3}\.\d{1,3}\.\d{1,6}$`).
pub fn eh_versao(texto: &str) -> bool {
    let partes: Vec<&str> = texto.split('.').collect();
    if partes.len() != 4 || partes[0] != "2" {
        return false;
    }
    let limites = [3usize, 3, 6];
    partes[1..]
        .iter()
        .zip(limites.iter())
        .all(|(p, n)| !p.is_empty() && p.len() <= *n && p.bytes().all(|b| b.is_ascii_digit()))
}

/// O número da compilação (o último da versão).
fn compilacao_de(versao: &str) -> u64 {
    versao.rsplit('.').next().and_then(|n| n.parse().ok()).unwrap_or(0)
}

fn eh_sha256(texto: &str) -> bool {
    texto.len() == 64 && texto.bytes().all(|b| b.is_ascii_hexdigit())
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{:02x}", b)).collect()
}

/// A assinatura da IZITECH confere com UMA das chaves. A mensagem assinada é a mesma da
/// compilação e da Plataforma: `IZIDESK|<edição>|<versão>|<sha256>`.
pub fn assinatura_confere(edicao: &str, versao: &str, sha256: &str, assinatura_b64: &str) -> bool {
    let Ok(assinatura) = crate::common::decode64(assinatura_b64.trim()) else {
        return false;
    };
    if assinatura.len() != 64 {
        return false;
    }
    let mensagem = format!("IZIDESK|{}|{}|{}", edicao, versao, sha256.to_lowercase());
    for chave in CHAVES_PUBLICAS {
        let Some(publica) = crate::common::get_rs_pk(chave) else {
            continue;
        };
        // A forma "assinada" da libsodium: os 64 bytes da assinatura e, depois, a mensagem.
        let mut assinada = assinatura.clone();
        assinada.extend_from_slice(mensagem.as_bytes());
        if let Ok(conteudo) = sign::verify(&assinada, &publica) {
            if conteudo == mensagem.as_bytes() {
                return true;
            }
        }
    }
    false
}

/// O SHA-256 de um arquivo, lido do disco (vazio se não deu para ler).
pub(crate) fn sha256_do_arquivo(caminho: &Path) -> String {
    let Ok(mut f) = std::fs::File::open(caminho) else {
        return String::new();
    };
    let mut hash = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        match f.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => hash.update(&buf[..n]),
            Err(_) => return String::new(),
        }
    }
    hex(&hash.finalize())
}

// ---------------------------------------------------------------- o Windows

fn sistema() -> PathBuf {
    let raiz = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
    PathBuf::from(raiz).join("System32")
}

/// As ferramentas do Windows pelo caminho inteiro: nada de achar um "schtasks.exe" plantado ao
/// lado do programa.
fn ferramenta(nome: &str) -> PathBuf {
    if nome == "powershell.exe" {
        return sistema().join("WindowsPowerShell").join("v1.0").join(nome);
    }
    sistema().join(nome)
}

/// Roda uma ferramenta com prazo: estourou, ela é encerrada e o resultado é None.
fn roda(nome: &str, argumentos: &[&str], prazo: Duration) -> Option<std::process::Output> {
    let mut filho = Command::new(ferramenta(nome))
        .args(argumentos)
        .creation_flags(SEM_JANELA)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let inicio = Instant::now();
    loop {
        match filho.try_wait() {
            Ok(Some(_)) => return filho.wait_with_output().ok(),
            Ok(None) if inicio.elapsed() < prazo => std::thread::sleep(Duration::from_millis(100)),
            _ => {
                let _ = filho.kill();
                let _ = filho.wait();
                return None;
            }
        }
    }
}

fn roda_ok(nome: &str, argumentos: &[&str]) -> bool {
    roda(nome, argumentos, Duration::from_secs(60)).map_or(false, |s| s.status.success())
}

/// Um comando do PowerShell sem problema de aspas: vai codificado (UTF-16LE em base64), com prazo.
fn powershell(script: &str) -> String {
    let utf16: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
    let codificado = crate::common::encode64(utf16);
    roda(
        "powershell.exe",
        &[
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-EncodedCommand",
            codificado.as_str(),
        ],
        Duration::from_secs(60),
    )
    .map(|s| String::from_utf8_lossy(&s.stdout).to_string())
    .unwrap_or_default()
}

/// O caminho é um link ou uma junção (ponto de nova análise): nada é apagado nem gravado por ele.
fn eh_link(caminho: &Path) -> bool {
    use std::os::windows::fs::MetadataExt;
    std::fs::symlink_metadata(caminho)
        .map(|m| m.file_attributes() & 0x400 != 0)
        .unwrap_or(false)
}

// ---------------------------------------------------------------- a pasta de trabalho

/// No perfil do sistema: `System32\config` só deixa entrar o sistema e os administradores.
fn pasta() -> PathBuf {
    sistema()
        .join("config")
        .join("systemprofile")
        .join("AppData")
        .join("Local")
        .join("IZIDESK-Atualizacao")
}

/// Onde fica o que RODA na atualização: `<Arquivos de Programas>\IZIDESK.atualizacao` (a mesma
/// pasta em que o pacote descompacta a versão nova, em `programa`). Pela API do Windows, nunca pelo
/// ambiente. Sem ela (nunca visto), a pasta do estado, como até a 29.
fn area() -> PathBuf {
    static AREA: std::sync::OnceLock<Option<PathBuf>> = std::sync::OnceLock::new();
    AREA.get_or_init(|| {
        crate::platform::windows::izidesk_pasta(crate::platform::windows::IzideskPasta::ProgramFiles)
            .ok()
            .map(|p| p.join(format!("{}.atualizacao", crate::get_app_name())))
    })
    .clone()
    .unwrap_or_else(pasta)
}

fn pasta_anterior() -> PathBuf {
    area().join("Anterior")
}

/// A versão baixada fica numa pasta própria e com o nome de sempre (IZIDESK.exe): o pacote roda
/// igual a uma cópia baixada pelo link.
fn arquivo_da_versao(versao: &str) -> PathBuf {
    area().join(versao).join("IZIDESK.exe")
}

fn prepara_pasta() -> bool {
    let p = pasta();
    if eh_link(&p) {
        log::error!("IZIDESK: a pasta da atualização é um link; nada é feito");
        return false;
    }
    std::fs::create_dir_all(&p).is_ok()
}

/// A pasta do que roda, pronta (e nunca um link ou uma junção).
fn prepara_area() -> bool {
    let a = area();
    if eh_link(&a) {
        log::error!("IZIDESK: a pasta do que roda na atualização é um link; nada é feito");
        return false;
    }
    std::fs::create_dir_all(&a).is_ok() && !eh_link(&a)
}

/// Um vigia (desta versão ou de uma anterior, que tem o mesmo nome) está rodando agora.
fn vigia_rodando() -> bool {
    !crate::platform::get_pids_of_process_with_first_arg(VIGIA, "--izidesk-vigia").is_empty()
}

/// A tarefa do vigia existe: um trabalho dele em andamento, ou esperando o próximo início do
/// Windows para tentar de novo a volta.
fn tarefa_do_vigia_existe() -> bool {
    roda_ok("schtasks.exe", &["/query", "/tn", TAREFA_DO_VIGIA])
}

/// A última versão oferecida pela Plataforma: a baixada dela fica, mesmo num batimento que falhou
/// (sem ela, a faxina apagaria um download inteiro que seria feito de novo logo depois).
static ULTIMA_OFERTA: Mutex<Option<String>> = Mutex::new(None);

/// O que ficou de uma troca já encerrada sai, sem pressa: a versão nova descompactada pelo pacote
/// (`programa`), as versões baixadas que não são a oferta de agora nem a última, e a cópia da
/// anterior com o vigia (`Anterior`), esta só depois de uma troca que deu certo (depois de uma
/// volta, ela pode ser a única cópia boa do programa). A pasta de cima sai se ficar vazia. Também,
/// uma vez, as sobras do caminho de até a 29: a cópia da anterior e as versões baixadas no perfil
/// do sistema (o estado fica) e a pasta em que o pacote se descompactava como o sistema (a do
/// alerta do Kaspersky), esta só se tiver a marca do pacote (`meta.toml`).
///
/// Nada sai com a fase em "aplicando" ou "voltando" (quem chama confere), com um vigia rodando ou
/// com a tarefa dele existindo: a fase gravada pode ter sido encerrada pelo `resolve_travado`
/// enquanto um vigia ainda trabalha (revisão de 09/12/2026). O que estiver preso (um processo
/// ainda fechando) sai numa das próximas voltas.
fn faxina_da_troca(fase: &str, manter: Option<&str>) {
    static SOBRAS_ANTIGAS_FORA: AtomicBool = AtomicBool::new(false);
    let a = area();
    if a == pasta() {
        return;
    }
    let ultima = ULTIMA_OFERTA.lock().ok().and_then(|u| u.clone());
    let fica = |nome: &str| Some(nome) == manter || Some(nome) == ultima.as_deref();
    let anterior_sai = matches!(fase, "" | "feita");

    let mut na_area: Vec<PathBuf> = Vec::new();
    let area_de_verdade = a.is_dir() && !eh_link(&a);
    if area_de_verdade {
        if let Ok(lista) = std::fs::read_dir(&a) {
            for item in lista.flatten() {
                let nome = item.file_name().to_string_lossy().to_string();
                let caminho = item.path();
                let sai = nome == "programa" || (nome == "Anterior" && anterior_sai) || (eh_versao(&nome) && !fica(&nome));
                if sai && caminho.is_dir() && !eh_link(&caminho) {
                    na_area.push(caminho);
                }
            }
        }
    }
    let mut antigas: Vec<PathBuf> = Vec::new();
    if !SOBRAS_ANTIGAS_FORA.load(Ordering::SeqCst) {
        if let Ok(lista) = std::fs::read_dir(pasta()) {
            for item in lista.flatten() {
                let nome = item.file_name().to_string_lossy().to_string();
                let caminho = item.path();
                if (nome == "Anterior" || eh_versao(&nome)) && caminho.is_dir() && !eh_link(&caminho) {
                    antigas.push(caminho);
                }
            }
        }
        if let Some(local) = pasta().parent() {
            let do_pacote = local.join(crate::get_app_name());
            if !eh_link(&do_pacote) && do_pacote.join("meta.toml").is_file() {
                antigas.push(do_pacote);
            }
        }
        if antigas.is_empty() {
            SOBRAS_ANTIGAS_FORA.store(true, Ordering::SeqCst);
        }
    }
    if na_area.is_empty() && antigas.is_empty() {
        if area_de_verdade {
            std::fs::remove_dir(&a).ok(); // só sai vazia
        }
        return;
    }
    if vigia_rodando() || tarefa_do_vigia_existe() {
        return;
    }
    for caminho in &na_area {
        std::fs::remove_dir_all(caminho).ok();
    }
    if area_de_verdade {
        std::fs::remove_dir(&a).ok(); // só sai vazia
    }
    let mut todas_sairam = !antigas.is_empty();
    for caminho in &antigas {
        if std::fs::remove_dir_all(caminho).is_err() {
            todas_sairam = false;
        }
    }
    if todas_sairam {
        SOBRAS_ANTIGAS_FORA.store(true, Ordering::SeqCst);
        crate::izidesk_diario::estacao(
            "atualização: saíram as sobras do caminho antigo (a cópia da anterior e a versão descompactada no perfil do sistema)",
        );
    }
}

fn grava_no_lugar(caminho: &Path, conteudo: &str) {
    let provisorio = caminho.with_extension("novo");
    std::fs::remove_file(&provisorio).ok();
    if std::fs::write(&provisorio, conteudo).is_ok() && std::fs::rename(&provisorio, caminho).is_err() {
        std::fs::remove_file(&provisorio).ok();
    }
}

// ---------------------------------------------------------------- o estado (em disco)

/// O que sobrevive à troca de versão e ao reinício. Quem grava: o atualizador da versão atual
/// (antes da troca) e o vigia (depois). Nunca os dois ao mesmo tempo.
#[derive(Clone, Default)]
struct Estado {
    /// "", "aplicando", "voltando", "feita", "voltou" ou "falhou"
    fase: String,
    /// a versão nova (o alvo)
    versao: String,
    /// a versão que estava instalada
    de: String,
    sha256: String,
    assinatura: String,
    bytes: u64,
    /// quando o prazo começou a contar (segundos desde 1970; só para ver se o vigia parou)
    desde: u64,
    /// o vigia já rodou a versão nova
    iniciada: bool,
    tentativas_da_volta: u32,
    detalhe: String,
    /// versões que voltaram ou não conferiram aqui: não são tentadas de novo até o dono liberar
    bloqueadas: Vec<String>,
}

impl Estado {
    fn arquivo() -> PathBuf {
        pasta().join("estado.json")
    }

    fn le() -> Estado {
        let Ok(texto) = std::fs::read_to_string(Self::arquivo()) else {
            return Estado::default();
        };
        let Ok(v) = serde_json::from_str::<Value>(&texto) else {
            return Estado::default();
        };
        let texto_de = |chave: &str| v[chave].as_str().unwrap_or_default().to_owned();
        Estado {
            fase: texto_de("fase"),
            versao: texto_de("versao"),
            de: texto_de("de"),
            sha256: texto_de("sha256"),
            assinatura: texto_de("assinatura"),
            bytes: v["bytes"].as_u64().unwrap_or(0),
            desde: v["desde"].as_u64().unwrap_or(0),
            iniciada: v["iniciada"].as_bool().unwrap_or(false),
            tentativas_da_volta: v["tentativasDaVolta"].as_u64().unwrap_or(0) as u32,
            detalhe: texto_de("detalhe"),
            bloqueadas: v["bloqueadas"]
                .as_array()
                .map(|l| {
                    l.iter()
                        .filter_map(|x| x.as_str())
                        .filter(|x| eh_versao(x))
                        .map(str::to_owned)
                        .collect()
                })
                .unwrap_or_default(),
        }
    }

    fn grava(&self) {
        if !prepara_pasta() {
            return;
        }
        let corpo = json!({
            "fase": self.fase,
            "versao": self.versao,
            "de": self.de,
            "sha256": self.sha256,
            "assinatura": self.assinatura,
            "bytes": self.bytes,
            "desde": self.desde,
            "iniciada": self.iniciada,
            "tentativasDaVolta": self.tentativas_da_volta,
            "detalhe": self.detalhe,
            "bloqueadas": self.bloqueadas,
        });
        grava_no_lugar(&Self::arquivo(), &corpo.to_string());
    }

    fn bloqueia(&mut self, versao: &str) {
        if !self.bloqueadas.iter().any(|v| v == versao) {
            self.bloqueadas.push(versao.to_owned());
        }
        // Só as últimas 20: a lista não cresce para sempre.
        let sobra = self.bloqueadas.len().saturating_sub(20);
        self.bloqueadas.drain(..sobra);
    }

    fn bloqueada(&self, versao: &str) -> bool {
        self.bloqueadas.iter().any(|v| v == versao)
    }
}

fn arquivo_relatado() -> PathBuf {
    pasta().join("relatado.txt")
}

fn arquivo_da_saude() -> PathBuf {
    pasta().join("saude.txt")
}

fn arquivo_do_vigia_vivo() -> PathBuf {
    pasta().join("vigia-vivo.txt")
}

fn ja_relatado(estado: &str, versao: &str) -> bool {
    std::fs::read_to_string(arquivo_relatado())
        .map(|t| t.trim() == format!("{estado}|{versao}"))
        .unwrap_or(false)
}

/// A compilação que o Painel de Controle diz estar instalada (gravada por `update_me`).
fn compilacao_instalada() -> u64 {
    crate::platform::get_reg("IzideskCompilacao")
        .trim()
        .parse()
        .unwrap_or(0)
}

// ---------------------------------------------------------------- a oferta e o relato

#[derive(Clone, PartialEq, Debug)]
pub struct Oferta {
    pub versao: String,
    pub bytes: u64,
    pub sha256: String,
    pub assinatura: String,
    pub caminho: String,
    /// o dono liberou de novo uma versão que tinha voltado: o bloqueio dela é esquecido
    pub de_novo: bool,
}

/// A oferta que veio no batimento (`data.atualizacao`), só se vier inteira e na forma certa.
pub fn oferta_de(dados: &Value) -> Option<Oferta> {
    let o = &dados["atualizacao"];
    if !o.is_object() {
        return None;
    }
    let versao = o["versao"].as_str().unwrap_or_default().to_owned();
    let bytes = o["bytes"].as_u64().unwrap_or(0);
    let sha256 = o["sha256"].as_str().unwrap_or_default().to_lowercase();
    let assinatura = o["assinatura"].as_str().unwrap_or_default().to_owned();
    let caminho = o["caminho"].as_str().unwrap_or_default().to_owned();
    if !eh_versao(&versao)
        || bytes == 0
        || bytes > TAMANHO_MAXIMO
        || !eh_sha256(&sha256)
        || caminho != format!("{CAMINHO_DA_OFERTA}{versao}")
    {
        return None;
    }
    Some(Oferta {
        versao,
        bytes,
        sha256,
        assinatura,
        caminho,
        de_novo: o["deNovo"].as_bool().unwrap_or(false),
    })
}

/// A oferta do último batimento aceito, a credencial da Estação (para o download) e quando chegou.
struct OfertaAtual {
    oferta: Oferta,
    estacao: String,
    credencial: String,
    quando: Instant,
}

static OFERTA: Mutex<Option<OfertaAtual>> = Mutex::new(None);
/// O que está acontecendo agora (baixando, esperando, aplicando): estado, versão, detalhe.
static RELATO: Mutex<Option<(String, String, String)>> = Mutex::new(None);
/// Uma oferta pulada por estar bloqueada aqui: vai à Plataforma UMA vez, para o painel mostrar o
/// "Liberar de Novo" (sem isso ele mostraria "Vai atualizar" para sempre).
static BLOQUEIO_A_RELATAR: Mutex<Option<(String, String)>> = Mutex::new(None);
/// O atualizador está ligado neste processo.
static LIGADO: AtomicBool = AtomicBool::new(false);

/// A oferta de agora, se o último batimento aceito foi há pouco.
fn oferta_atual() -> Option<(Oferta, String, String)> {
    let guardada = OFERTA.lock().ok()?;
    let atual = guardada.as_ref()?;
    if atual.quando.elapsed() > IDADE_MAXIMA_DA_OFERTA {
        return None;
    }
    Some((atual.oferta.clone(), atual.estacao.clone(), atual.credencial.clone()))
}

/// O batimento foi recusado ou não teve resposta: nenhuma oferta vale até o próximo aceito.
pub fn sem_oferta() {
    if let Ok(mut o) = OFERTA.lock() {
        *o = None;
    }
}

fn relata(estado: &str, versao: &str, detalhe: &str) {
    if let Ok(mut r) = RELATO.lock() {
        let novo = (estado.to_owned(), versao.to_owned(), detalhe.to_owned());
        if r.as_ref() != Some(&novo) {
            crate::izidesk_diario::estacao(&format!(
                "atualização: {estado} {versao}{}",
                if detalhe.is_empty() { String::new() } else { format!(" ({detalhe})") }
            ));
        }
        *r = Some(novo);
    }
}

fn limpa_relato() {
    if let Ok(mut r) = RELATO.lock() {
        *r = None;
    }
}

/// O relato que vai no batimento, quando há o que contar. Os finais (feita, voltou, falhou) vão
/// até a Plataforma confirmar UMA vez; depois param, senão o "voltou" repetido apagaria o
/// "Liberar de Novo" do dono.
pub fn relato_para_o_batimento() -> Option<Value> {
    if !LIGADO.load(Ordering::SeqCst) {
        return None;
    }
    let agora_mesmo = RELATO.lock().ok().and_then(|r| r.clone());
    let (estado, versao, detalhe) = match agora_mesmo {
        Some(r) => r,
        None => {
            let e = Estado::le();
            let minha = crate::izidesk::versao_completa();
            let fase = e.fase.clone();
            let par = match fase.as_str() {
                // A versão nova já está rodando (é esta): deu certo.
                "aplicando" if e.versao == minha => ("feita".to_owned(), e.versao.clone(), String::new()),
                "aplicando" | "voltando" => ("aplicando".to_owned(), e.versao.clone(), String::new()),
                "feita" | "voltou" | "falhou" => (fase.clone(), e.versao.clone(), e.detalhe.clone()),
                _ => {
                    let bloqueio = BLOQUEIO_A_RELATAR.lock().ok().and_then(|b| b.clone());
                    match bloqueio {
                        Some((versao, detalhe)) => ("falhou".to_owned(), versao, detalhe),
                        None => return None,
                    }
                }
            };
            if matches!(par.0.as_str(), "feita" | "voltou" | "falhou") && ja_relatado(&par.0, &par.1) {
                return None;
            }
            par
        }
    };
    if !eh_versao(&versao) {
        return None;
    }
    let detalhe: String = detalhe.chars().take(TAMANHO_DO_DETALHE).collect();
    let mut v = json!({ "estado": estado, "versao": versao });
    if !detalhe.is_empty() {
        v["detalhe"] = json!(detalhe);
    }
    Some(v)
}

/// Depois de um batimento aceito: o relato final que foi junto fica marcado como entregue, e a
/// oferta de agora (ou a falta dela) passa ao atualizador.
pub fn depois_do_batimento(estacao: &str, credencial: &str, dados: &Value, enviado: Option<&Value>) {
    if !LIGADO.load(Ordering::SeqCst) {
        return;
    }
    if let Some(r) = enviado {
        let estado = r["estado"].as_str().unwrap_or_default();
        let versao = r["versao"].as_str().unwrap_or_default();
        if matches!(estado, "feita" | "voltou" | "falhou") && prepara_pasta() {
            grava_no_lugar(&arquivo_relatado(), &format!("{estado}|{versao}"));
            if let Ok(mut b) = BLOQUEIO_A_RELATAR.lock() {
                if b.as_ref().map(|(v, _)| v.as_str()) == Some(versao) {
                    *b = None;
                }
            }
        }
    }
    let oferta = oferta_de(dados);
    if let Some(nova) = &oferta {
        if let Ok(mut u) = ULTIMA_OFERTA.lock() {
            *u = Some(nova.versao.clone());
        }
    }
    if let Ok(mut o) = OFERTA.lock() {
        *o = oferta.map(|x| OfertaAtual {
            oferta: x,
            estacao: estacao.to_owned(),
            credencial: credencial.to_owned(),
            quando: Instant::now(),
        });
    }
}

/// A versão nova está viva: o processo que atende subiu e é o dono da comunicação interna. O
/// vigia lê isto e encerra o prazo dela. Não depende da resposta da Plataforma (uma manutenção
/// dela não faz uma versão boa voltar).
fn sinal_de_vida() {
    let e = Estado::le();
    let minha = crate::izidesk::versao_completa();
    if e.fase == "aplicando" && e.versao == minha && prepara_pasta() {
        grava_no_lugar(&arquivo_da_saude(), &minha);
        crate::izidesk_diario::estacao(&format!("atualização: a {minha} subiu e deu sinal de vida"));
    }
}

// ---------------------------------------------------------------- ligar

/// Só no IZIDESK instalado, na edição Cliente, rodando como o sistema e com número de versão.
fn elegivel(instalado: bool) -> bool {
    instalado
        && config::is_incoming_only()
        && crate::platform::is_root()
        && crate::izidesk::compilacao() > 0
}

/// Liga o atualizador e a faxina do 1.x (uma vez por processo). Chamado pelo processo que atende,
/// depois de ele ser o dono da comunicação interna.
pub fn liga(instalado: bool) {
    if !elegivel(instalado) || LIGADO.swap(true, Ordering::SeqCst) {
        return;
    }
    sinal_de_vida();
    std::thread::spawn(laco_do_atualizador);
    // A faxina em linha própria: uma ferramenta lenta dela não segura a atualização.
    std::thread::spawn(|| {
        std::thread::sleep(Duration::from_secs(20));
        faxina_do_1x();
    });
}

// ---------------------------------------------------------------- o atualizador

enum Falha {
    /// passageira (rede, Plataforma fora do ar): tenta de novo depois
    Rede(String),
    /// o arquivo não confere: a versão é bloqueada aqui até o dono liberar
    Arquivo(String),
}

/// A assinatura ou o arquivo não conferiram: bloqueia a versão nesta Estação e conta "falhou".
fn falhou_e_bloqueia(versao: &str, detalhe: &str) {
    let mut e = Estado::le();
    e.fase = "falhou".to_owned();
    e.versao = versao.to_owned();
    e.de = crate::izidesk::versao_completa();
    e.detalhe = detalhe.to_owned();
    e.iniciada = false;
    e.bloqueia(versao);
    e.grava();
    std::fs::remove_file(arquivo_relatado()).ok();
    limpa_relato();
    crate::izidesk_diario::estacao(&format!("atualização: a {versao} foi recusada: {detalhe}"));
}

/// Nenhum atendimento em lugar nenhum desta Estação: nem neste processo, nem em outro posto (cada
/// atendimento tem a janela do cartão, o `--cm`), nem uma instalação pedida pelo suporte.
fn sem_atendimento() -> bool {
    if crate::Connection::authed_conn_count() > 0 || crate::izidesk::instalacao_em_andamento() {
        return false;
    }
    nenhum_cartao_aberto()
}

fn nenhum_cartao_aberto() -> bool {
    let exe = format!("{}.exe", crate::get_app_name());
    crate::platform::get_pids_of_process_with_first_arg(&exe, "--cm").is_empty()
}

/// O arquivo existe, tem o tamanho e o SHA-256 certos. O resultado fica guardado enquanto o
/// arquivo não muda (o SHA-256 de 25 MB não é refeito a cada volta do laço).
fn arquivo_confere(caminho: &Path, bytes: u64, sha256: &str) -> bool {
    static CONFERIDO: Mutex<Option<(PathBuf, u64, SystemTime, String)>> = Mutex::new(None);
    let Ok(info) = std::fs::metadata(caminho) else {
        return false;
    };
    if !info.is_file() || info.len() != bytes {
        return false;
    }
    let quando = info.modified().unwrap_or(UNIX_EPOCH);
    if let Ok(c) = CONFERIDO.lock() {
        if let Some((p, n, m, s)) = c.as_ref() {
            if p == caminho && *n == bytes && *m == quando {
                return s == &sha256.to_lowercase();
            }
        }
    }
    let calculado = sha256_do_arquivo(caminho);
    if let Ok(mut c) = CONFERIDO.lock() {
        *c = Some((caminho.to_path_buf(), bytes, quando, calculado.clone()));
    }
    !calculado.is_empty() && calculado == sha256.to_lowercase()
}

fn baixa(oferta: &Oferta, estacao: &str, credencial: &str, destino: &Path) -> Result<(), Falha> {
    let url = format!("{}{}", crate::izidesk_plataforma::plataforma(), oferta.caminho);
    let cliente = crate::hbbs_http::create_http_client_with_url_strict(&url)
        .map_err(|e| Falha::Rede(format!("sem conexão: {e}")))?;
    let mut resposta = cliente
        .get(&url)
        .header("X-Izidesk-Estacao", estacao)
        .header("Authorization", format!("Bearer {credencial}"))
        .header(
            "User-Agent",
            format!("IZIDESK/{}", crate::izidesk::versao_completa()),
        )
        .send()
        .map_err(|e| Falha::Rede(format!("sem conexão: {e}")))?;
    let status = resposta.status().as_u16();
    if status != 200 {
        return Err(Falha::Rede(format!("a Plataforma respondeu {status}")));
    }
    let Some(pasta_da_versao) = destino.parent() else {
        return Err(Falha::Rede("caminho sem pasta".to_owned()));
    };
    std::fs::create_dir_all(pasta_da_versao)
        .map_err(|e| Falha::Rede(format!("não deu para criar a pasta: {e}")))?;
    let provisorio = destino.with_extension("baixando");
    std::fs::remove_file(&provisorio).ok();
    let resultado = (|| -> Result<(), Falha> {
        let mut arquivo = std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&provisorio)
            .map_err(|e| Falha::Rede(format!("não deu para gravar: {e}")))?;
        let mut hash = Sha256::new();
        let mut total: u64 = 0;
        let mut buf = vec![0u8; 64 * 1024];
        loop {
            let n = resposta
                .read(&mut buf)
                .map_err(|e| Falha::Rede(format!("o download caiu: {e}")))?;
            if n == 0 {
                break;
            }
            total += n as u64;
            if total > oferta.bytes {
                return Err(Falha::Arquivo("o arquivo é maior que o anunciado".to_owned()));
            }
            hash.update(&buf[..n]);
            arquivo
                .write_all(&buf[..n])
                .map_err(|e| Falha::Rede(format!("não deu para gravar: {e}")))?;
        }
        arquivo.flush().ok();
        if total != oferta.bytes {
            return Err(Falha::Rede("o download parou no meio".to_owned()));
        }
        if hex(&hash.finalize()) != oferta.sha256 {
            return Err(Falha::Arquivo("o SHA-256 do arquivo não confere".to_owned()));
        }
        Ok(())
    })();
    match resultado {
        Ok(()) => std::fs::rename(&provisorio, destino).map_err(|e| {
            std::fs::remove_file(&provisorio).ok();
            Falha::Rede(format!("não deu para gravar: {e}"))
        }),
        Err(e) => {
            std::fs::remove_file(&provisorio).ok();
            Err(e)
        }
    }
}

fn copia_pasta(origem: &Path, destino: &Path) -> std::io::Result<u64> {
    std::fs::create_dir_all(destino)?;
    let mut total = 0;
    for entrada in std::fs::read_dir(origem)? {
        let entrada = entrada?;
        let tipo = entrada.file_type()?;
        let alvo = destino.join(entrada.file_name());
        if tipo.is_dir() {
            total += copia_pasta(&entrada.path(), &alvo)?;
        } else if tipo.is_file() {
            total += std::fs::copy(entrada.path(), &alvo)?;
        }
    }
    Ok(total)
}

fn tira_a_tarefa_do_vigia() {
    roda_ok("schtasks.exe", &["/delete", "/tn", TAREFA_DO_VIGIA, "/f"]);
}

fn escapa_xml(texto: &str) -> String {
    texto
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

/// A tarefa do vigia, por XML: o sistema roda, no início do Windows e agora, sem as regras de
/// bateria do padrão (um notebook na bateria não pode deixar de vigiar nem parar no meio da troca).
fn cria_a_tarefa_do_vigia(exe: &Path) -> bool {
    let xml = format!(
        "<?xml version=\"1.0\" encoding=\"UTF-16\"?>\r\n\
<Task version=\"1.2\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">\r\n\
  <RegistrationInfo><Author>IZITECH</Author><Description>IZIDESK: vigia da atualizacao automatica.</Description></RegistrationInfo>\r\n\
  <Triggers><BootTrigger><Enabled>true</Enabled></BootTrigger></Triggers>\r\n\
  <Principals><Principal id=\"Author\"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>\r\n\
  <Settings>\r\n\
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>\r\n\
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>\r\n\
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>\r\n\
    <AllowHardTerminate>true</AllowHardTerminate>\r\n\
    <StartWhenAvailable>true</StartWhenAvailable>\r\n\
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>\r\n\
    <IdleSettings><StopOnIdleEnd>false</StopOnIdleEnd><RestartOnIdle>false</RestartOnIdle></IdleSettings>\r\n\
    <AllowStartOnDemand>true</AllowStartOnDemand>\r\n\
    <Enabled>true</Enabled>\r\n\
    <Hidden>false</Hidden>\r\n\
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>\r\n\
    <Priority>7</Priority>\r\n\
  </Settings>\r\n\
  <Actions Context=\"Author\"><Exec><Command>{}</Command><Arguments>--izidesk-vigia</Arguments></Exec></Actions>\r\n\
</Task>\r\n",
        escapa_xml(&exe.to_string_lossy())
    );
    let arquivo = pasta().join("vigia.xml");
    let mut bytes: Vec<u8> = vec![0xFF, 0xFE];
    bytes.extend(xml.encode_utf16().flat_map(|u| u.to_le_bytes()));
    if std::fs::write(&arquivo, bytes).is_err() {
        return false;
    }
    let caminho = arquivo.to_string_lossy().to_string();
    let criou = roda_ok(
        "schtasks.exe",
        &["/create", "/tn", TAREFA_DO_VIGIA, "/xml", caminho.as_str(), "/f"],
    );
    std::fs::remove_file(&arquivo).ok();
    criou
}

/// Guarda a instalação atual, marca "aplicando" e liga o vigia. Volta Ok só depois de o vigia
/// dizer que começou; sem isso, nada muda (a tentativa é refeita mais tarde, sem bloquear).
fn liga_o_vigia(oferta: &Oferta) -> Result<(), String> {
    let (_, instalada, _, _) = crate::platform::get_install_info();
    if !prepara_pasta() || !prepara_area() {
        return Err("não deu para preparar a pasta da atualização".to_owned());
    }
    let anterior = pasta_anterior();
    if anterior.exists() {
        std::fs::remove_dir_all(&anterior)
            .map_err(|e| format!("não deu para limpar a cópia anterior: {e}"))?;
    }
    let bytes = copia_pasta(Path::new(&instalada), &anterior)
        .map_err(|e| format!("não deu para copiar a instalação atual: {e}"))?;
    let app = format!("{}.exe", crate::get_app_name());
    std::fs::copy(anterior.join(&app), anterior.join(VIGIA))
        .map_err(|e| format!("não deu para preparar o vigia: {e}"))?;

    let mut e = Estado::le();
    e.fase = "aplicando".to_owned();
    e.versao = oferta.versao.clone();
    e.de = crate::izidesk::versao_completa();
    e.sha256 = oferta.sha256.clone();
    e.assinatura = oferta.assinatura.clone();
    e.bytes = oferta.bytes;
    e.desde = agora();
    e.iniciada = false;
    e.tentativas_da_volta = 0;
    e.detalhe = String::new();
    e.grava();
    for f in [arquivo_da_saude(), arquivo_relatado(), arquivo_do_vigia_vivo()] {
        std::fs::remove_file(f).ok();
    }

    let desfaz = |motivo: &str| {
        tira_a_tarefa_do_vigia();
        let mut e = Estado::le();
        e.fase = String::new();
        e.grava();
        Err(motivo.to_owned())
    };
    if !cria_a_tarefa_do_vigia(&anterior.join(VIGIA)) {
        return desfaz("não deu para criar a tarefa do vigia");
    }
    if !roda_ok("schtasks.exe", &["/run", "/tn", TAREFA_DO_VIGIA]) {
        return desfaz("não deu para rodar a tarefa do vigia");
    }
    // O vigia marca que começou; sem a marca em 60 segundos, ele não está de pé.
    let inicio = Instant::now();
    while !arquivo_do_vigia_vivo().exists() {
        if inicio.elapsed() > Duration::from_secs(60) {
            return desfaz("o vigia não começou");
        }
        std::thread::sleep(Duration::from_secs(1));
    }
    crate::izidesk_diario::estacao(&format!(
        "atualização: cópia da {} guardada ({} MB); o vigia vai instalar a {}",
        e.de,
        bytes / (1024 * 1024),
        oferta.versao
    ));
    Ok(())
}

/// Um trabalho do vigia que ficou parado (uma hora sem fechar): quem está rodando decide.
fn resolve_travado(estado: &mut Estado) {
    let minha = crate::izidesk::versao_completa();
    if estado.versao == minha {
        estado.fase = "feita".to_owned();
        estado.detalhe = String::new();
    } else {
        estado.fase = "voltou".to_owned();
        estado.detalhe = format!("o vigia parou no meio; a {minha} continua instalada");
        let versao = estado.versao.clone();
        estado.bloqueia(&versao);
    }
    estado.grava();
    tira_a_tarefa_do_vigia();
    crate::izidesk_diario::estacao(&format!(
        "atualização: {}",
        if estado.fase == "feita" {
            "o vigia parou no meio, mas a versão nova está no ar".to_owned()
        } else {
            estado.detalhe.clone()
        }
    ));
}

fn laco_do_atualizador() {
    let mut tentar_depois: Option<(String, Instant)> = None;
    let desde_que_subiu = Instant::now();
    loop {
        std::thread::sleep(RITMO);

        // 0. Um trabalho do vigia em andamento (ou parado): antes de olhar a oferta. Parado é
        //    passar de uma hora SEM um vigia rodando; depois de um início do Windows, o vigia
        //    (tarefa de início) ganha 3 minutos para aparecer antes de o trabalho dele ser dado
        //    como parado (revisão de 09/12/2026: o `desde` de uma volta repetida não anda).
        let mut estado = Estado::le();
        if matches!(estado.fase.as_str(), "aplicando" | "voltando") {
            if agora() >= estado.desde + PRAZO_DO_VIGIA_PARADO
                && desde_que_subiu.elapsed() > Duration::from_secs(180)
                && !vigia_rodando()
            {
                resolve_travado(&mut estado);
            }
            continue;
        }

        // Fora de um trabalho do vigia: o que ficou da troca anterior sai (a versão baixada da
        // oferta de agora fica, para não ser baixada de novo).
        let oferta_de_agora = oferta_atual();
        faxina_da_troca(&estado.fase, oferta_de_agora.as_ref().map(|(o, _, _)| o.versao.as_str()));

        let Some((oferta, estacao, credencial)) = oferta_de_agora else {
            // A Plataforma parou de oferecer (pausa, canal trocado, já em dia) ou está sem resposta.
            limpa_relato();
            continue;
        };
        if oferta.versao == crate::izidesk::versao_completa() {
            limpa_relato();
            continue;
        }
        if compilacao_de(&oferta.versao) < PISO_DA_COMPILACAO {
            continue;
        }
        if oferta.de_novo && estado.bloqueada(&oferta.versao) {
            estado.bloqueadas.retain(|v| v != &oferta.versao);
            if estado.versao == oferta.versao {
                estado.fase = String::new();
            }
            estado.grava();
            std::fs::remove_file(arquivo_relatado()).ok();
            if let Ok(mut b) = BLOQUEIO_A_RELATAR.lock() {
                *b = None;
            }
            crate::izidesk_diario::estacao(&format!(
                "atualização: a {} foi liberada de novo pelo dono",
                oferta.versao
            ));
        }
        if estado.bloqueada(&oferta.versao) {
            // Contar à Plataforma UMA vez (o painel mostra o Liberar de Novo).
            if !ja_relatado("falhou", &oferta.versao) && !ja_relatado("voltou", &oferta.versao) {
                if let Ok(mut b) = BLOQUEIO_A_RELATAR.lock() {
                    *b = Some((
                        oferta.versao.clone(),
                        "esta versão já voltou ou não conferiu nesta Estação; libere de novo no painel"
                            .to_owned(),
                    ));
                }
            }
            continue;
        }
        if let Some((versao, quando)) = &tentar_depois {
            if versao == &oferta.versao && Instant::now() < *quando {
                continue;
            }
        }

        // 1. A assinatura, antes de qualquer coisa.
        if !assinatura_confere("cliente", &oferta.versao, &oferta.sha256, &oferta.assinatura) {
            falhou_e_bloqueia(&oferta.versao, "a assinatura da versão não confere");
            continue;
        }

        // 2. Ninguém em atendimento (antes de baixar e de conferir: nada pesa durante o suporte).
        if !sem_atendimento() {
            relata("esperando", &oferta.versao, "");
            continue;
        }

        // 3. O arquivo (o que já está na pasta e confere não é baixado de novo).
        if !prepara_pasta() || !prepara_area() {
            continue;
        }
        let destino = arquivo_da_versao(&oferta.versao);
        if !arquivo_confere(&destino, oferta.bytes, &oferta.sha256) {
            relata("baixando", &oferta.versao, "");
            match baixa(&oferta, &estacao, &credencial, &destino) {
                Ok(()) => {}
                Err(Falha::Arquivo(motivo)) => {
                    falhou_e_bloqueia(&oferta.versao, &motivo);
                    continue;
                }
                Err(Falha::Rede(motivo)) => {
                    log::warn!("IZIDESK: download da atualização: {motivo}");
                    relata("baixando", &oferta.versao, "o download não terminou; tenta de novo em 10 minutos");
                    tentar_depois = Some((oferta.versao.clone(), Instant::now() + ESPERA_PARA_TENTAR_DE_NOVO));
                    continue;
                }
            }
            if !arquivo_confere(&destino, oferta.bytes, &oferta.sha256) {
                falhou_e_bloqueia(&oferta.versao, "o arquivo gravado não confere com o baixado");
                continue;
            }
        }
        tentar_depois = None;

        // 4. A oferta ainda é esta, e ninguém entrou em atendimento enquanto baixava?
        if oferta_atual().map(|(o, _, _)| o.versao) != Some(oferta.versao.clone()) {
            continue;
        }
        if !sem_atendimento() {
            relata("esperando", &oferta.versao, "");
            continue;
        }

        // 5. A cópia, o estado e o vigia. Daqui em diante, quem segue é o vigia.
        relata("aplicando", &oferta.versao, "");
        match liga_o_vigia(&oferta) {
            Ok(()) => {
                limpa_relato();
                // O vigia vai trocar a instalação: este processo é encerrado por ela.
                std::thread::sleep(Duration::from_secs(120));
            }
            Err(motivo) => {
                // Falha local (disco, antivírus, tarefa): tenta de novo, sem bloquear a versão.
                crate::izidesk_diario::estacao(&format!("atualização: {motivo}"));
                relata(
                    "esperando",
                    &oferta.versao,
                    &format!("{motivo}; tenta de novo em 10 minutos"),
                );
                tentar_depois = Some((oferta.versao.clone(), Instant::now() + ESPERA_PARA_TENTAR_DE_NOVO));
            }
        }
    }
}

// ---------------------------------------------------------------- a troca (versão nova)

/// `--izidesk-aplica`: esta versão (a nova, rodada pelo vigia, como o sistema) se instala por
/// cima da atual. É a troca de arquivos do `--update` do motor, sem o aviso na tela da pessoa:
/// para o serviço, fecha os IZIDESK abertos, copia, grava a versão no Painel de Controle e
/// religa o serviço e a bandeja. (O IZIDESK não usa o `custom.txt` do motor, e a preparação dele
/// é deixada de fora: uma junção plantada nela bastaria para recusar toda atualização.)
pub fn aplica() -> i32 {
    if !config::is_incoming_only() || !crate::platform::is_root() {
        return 1;
    }
    crate::izidesk_diario::servico(&format!(
        "atualização: a {} está se instalando",
        crate::izidesk::versao_completa()
    ));
    match crate::platform::update_me(false) {
        Ok(()) => 0,
        Err(e) => {
            log::error!("IZIDESK: a versão nova não se instalou: {e}");
            crate::izidesk_diario::servico(&format!("atualização: a instalação da versão nova falhou: {e}"));
            1
        }
    }
}

// ---------------------------------------------------------------- o vigia

/// Religa o serviço do IZIDESK (ele pode ter ficado parado) e diz se está rodando.
fn religa_o_servico() -> bool {
    let nome = crate::get_app_name();
    roda_ok("sc.exe", &["start", nome.as_str()]);
    for _ in 0..15 {
        if crate::platform::is_self_service_running() {
            return true;
        }
        std::thread::sleep(Duration::from_secs(2));
    }
    false
}

/// `--izidesk-vigia`: a versão ANTERIOR, copiada com outro nome em "Anterior" (a troca fecha os
/// processos IZIDESK.exe, não este). Roda a versão nova, espera 5 minutos pelo sinal de vida dela
/// e, sem ele, devolve a instalação anterior.
pub fn vigia() -> i32 {
    if !config::is_incoming_only() || !crate::platform::is_root() || !prepara_pasta() {
        return 1;
    }
    grava_no_lugar(&arquivo_do_vigia_vivo(), &agora().to_string());
    let mut e = Estado::le();
    if !eh_versao(&e.versao) || !matches!(e.fase.as_str(), "aplicando" | "voltando") {
        tira_a_tarefa_do_vigia();
        return 0;
    }
    let nova = arquivo_da_versao(&e.versao);

    if e.fase == "aplicando" {
        if !e.iniciada {
            // Acordou tarde (a Estação ficou desligada, o dono pode ter pausado): desiste.
            if agora() > e.desde + PRAZO_PARA_COMECAR {
                e.fase = String::new();
                e.grava();
                tira_a_tarefa_do_vigia();
                crate::izidesk_diario::servico("vigia: a troca não começou a tempo; fica para a próxima oferta");
                return 0;
            }
            // O arquivo e a assinatura de novo, logo antes de rodar.
            if !assinatura_confere("cliente", &e.versao, &e.sha256, &e.assinatura)
                || sha256_do_arquivo(&nova) != e.sha256
            {
                e.fase = "falhou".to_owned();
                e.detalhe = "o arquivo da versão nova não conferiu antes da troca".to_owned();
                let versao = e.versao.clone();
                e.bloqueia(&versao);
                e.grava();
                tira_a_tarefa_do_vigia();
                crate::izidesk_diario::servico(&format!("vigia: {}", e.detalhe));
                return 1;
            }
            // Ninguém em atendimento (um técnico pode ter entrado enquanto a cópia era feita).
            let espera = Instant::now();
            while !nenhum_cartao_aberto() {
                if espera.elapsed() > Duration::from_secs(1800) {
                    e.fase = String::new();
                    e.grava();
                    tira_a_tarefa_do_vigia();
                    crate::izidesk_diario::servico("vigia: atendimento em andamento; a troca fica para depois");
                    return 0;
                }
                std::thread::sleep(Duration::from_secs(10));
            }
            e.iniciada = true;
            e.desde = agora();
            e.grava();
            crate::izidesk_diario::servico(&format!("vigia: instalando a {} no lugar da {}", e.versao, e.de));
            if let Err(erro) = Command::new(&nova)
                .arg("--izidesk-aplica")
                .creation_flags(SEM_JANELA)
                .spawn()
            {
                // Nada foi trocado: falha local, sem bloquear a versão.
                e.fase = String::new();
                e.grava();
                tira_a_tarefa_do_vigia();
                crate::izidesk_diario::servico(&format!("vigia: a versão nova não abriu: {erro}"));
                return 1;
            }
        } else {
            crate::izidesk_diario::servico(&format!("vigia: voltou depois de um reinício; esperando a {}", e.versao));
        }

        // O sinal de vida, com prazo em relógio de máquina (não muda com o ajuste da hora; uma
        // suspensão no meio estende o prazo pelo tempo parado).
        let mut prazo = Instant::now() + PRAZO_DA_VERSAO_NOVA;
        while Instant::now() < prazo {
            let antes = Instant::now();
            std::thread::sleep(Duration::from_secs(5));
            let gasto = antes.elapsed();
            if gasto > Duration::from_secs(15) {
                prazo += gasto - Duration::from_secs(5);
            }
            let saude = std::fs::read_to_string(arquivo_da_saude()).unwrap_or_default();
            if saude.trim() == e.versao {
                let mut feito = Estado::le();
                feito.fase = "feita".to_owned();
                feito.detalhe = String::new();
                feito.grava();
                if let Some(p) = nova.parent() {
                    std::fs::remove_dir_all(p).ok();
                }
                tira_a_tarefa_do_vigia();
                crate::izidesk_diario::servico(&format!("vigia: a {} está no ar; trabalho encerrado", e.versao));
                return 0;
            }
        }

        // Sem sinal de vida. A troca chegou a acontecer?
        let de = compilacao_de(&e.de);
        if compilacao_instalada() == de && crate::platform::is_self_service_running() {
            let mut fim = Estado::le();
            fim.fase = "falhou".to_owned();
            fim.detalhe = format!("a {} não chegou a se instalar; a {} continua", e.versao, e.de);
            let versao = e.versao.clone();
            fim.bloqueia(&versao);
            fim.grava();
            tira_a_tarefa_do_vigia();
            crate::izidesk_diario::servico(&format!("vigia: {}", fim.detalhe));
            return 0;
        }
        e = Estado::le();
        e.fase = "voltando".to_owned();
        e.grava();
        crate::izidesk_diario::servico(&format!(
            "vigia: a {} não deu sinal de vida em 5 minutos; voltando a {}",
            e.versao, e.de
        ));
    }

    // A volta (também a que um reinício interrompeu): a versão anterior (este programa) volta
    // para a pasta do IZIDESK. Repete até 3 vezes aqui e até 5 aberturas no total.
    e.tentativas_da_volta += 1;
    e.grava();
    let mut erro_da_volta = String::new();
    for tentativa in 0..3 {
        match crate::platform::update_me(false) {
            Ok(()) => {
                erro_da_volta.clear();
                break;
            }
            Err(erro) => {
                erro_da_volta = erro.to_string();
                crate::izidesk_diario::servico(&format!("vigia: a volta falhou (vez {}): {erro}", tentativa + 1));
                std::thread::sleep(Duration::from_secs(10));
            }
        }
    }
    let servico = religa_o_servico();
    let confirmada = compilacao_instalada() == compilacao_de(&e.de) && servico;
    if !confirmada && e.tentativas_da_volta < TENTATIVAS_DA_VOLTA {
        // A tarefa fica: no próximo início do Windows, o vigia tenta de novo.
        crate::izidesk_diario::servico("vigia: a volta não se confirmou; tenta de novo no próximo início");
        return 1;
    }
    let mut fim = Estado::le();
    fim.fase = "voltou".to_owned();
    fim.detalhe = if confirmada {
        format!("a {} não deu sinal de vida em 5 minutos; voltou a {}", e.versao, e.de)
    } else {
        format!(
            "a {} não deu sinal de vida e a volta a {} não se confirmou ({}); confira a Estação",
            e.versao,
            e.de,
            if erro_da_volta.is_empty() { "serviço parado".to_owned() } else { erro_da_volta }
        )
    };
    let versao = e.versao.clone();
    fim.bloqueia(&versao);
    fim.grava();
    if let Some(p) = nova.parent() {
        std::fs::remove_dir_all(p).ok();
    }
    tira_a_tarefa_do_vigia();
    crate::izidesk_diario::servico(&format!("vigia: {}", fim.detalhe));
    0
}

// ---------------------------------------------------------------- a faxina do IZIDESK 1.x

/// O computador é o servidor da Plataforma (o Caddy dela emite com a CA que o 1.x confiou): o
/// certificado fica.
fn eh_o_servidor_da_plataforma() -> bool {
    Path::new("C:\\DASHBOARD-IZITECH").exists()
        || Path::new("C:\\DASHBOARD-IZITECH-2.0").exists()
        || !crate::platform::get_pids_of_process_with_first_arg("caddy.exe", "run").is_empty()
}

/// Tira o certificado raiz do 1.x do computador e dos perfis carregados, pelo registro (sem a
/// janela de confirmação do Windows). Devolve (tirados, sobraram).
fn tira_os_certificados_do_1x() -> (usize, usize) {
    use winreg::{
        enums::{HKEY_LOCAL_MACHINE, HKEY_USERS, KEY_ALL_ACCESS, KEY_READ, KEY_WOW64_64KEY},
        RegKey,
    };
    let mut lugares: Vec<(RegKey, String)> = vec![(
        RegKey::predef(HKEY_LOCAL_MACHINE),
        "SOFTWARE\\Microsoft\\SystemCertificates\\ROOT\\Certificates".to_owned(),
    )];
    let usuarios = RegKey::predef(HKEY_USERS);
    for sid in usuarios.enum_keys().flatten() {
        if sid.ends_with("_Classes") {
            continue;
        }
        lugares.push((
            RegKey::predef(HKEY_USERS),
            format!("{sid}\\Software\\Microsoft\\SystemCertificates\\Root\\Certificates"),
        ));
    }
    let (mut tirados, mut sobraram) = (0, 0);
    for (raiz, caminho) in lugares {
        let Ok(certificados) = raiz.open_subkey_with_flags(&caminho, KEY_ALL_ACCESS | KEY_WOW64_64KEY) else {
            continue;
        };
        for impressao in CERTIFICADOS_DO_1X {
            if certificados.open_subkey_with_flags(impressao, KEY_READ).is_err() {
                continue;
            }
            let _ = certificados.delete_subkey_all(impressao);
            if certificados.open_subkey_with_flags(impressao, KEY_READ).is_err() {
                tirados += 1;
            } else {
                sobraram += 1;
            }
        }
    }
    (tirados, sobraram)
}

/// O IZIDESK 1.23 instalava na MESMA pasta do 2.0 (`Arquivos de Programas\IZIDESK`) e deixava, além
/// do programa: o serviço `uvnc_service` (VNC na 5900, senha fixa), a pasta `engine`, as tarefas
/// "IZIDESK Agent" (que hoje abriria o 2.0 com um comando do 1.x a cada início do Windows),
/// "IZIDESK Update" e "IZIDESK Rollback", a entrada "IZIDESK" do Run (a bandeja do 1.x; o 2.0 usa o
/// atalho "IZIDESK Tray"), o certificado raiz da CA local dele (na máquina e nos perfis), arquivos
/// em `%ProgramData%\IZIDESK` (um deles com a credencial do 1.x), o atalho solto no Menu Iniciar e
/// exclusões no Defender. Só sai o que é dele. O que não sair (serviço, tarefas, certificado, a
/// pasta engine) fica para a próxima abertura: a marca de pronto só é gravada sem pendência.
fn faxina_do_1x() {
    if !prepara_pasta() {
        return;
    }
    let marca = pasta().join("faxina-1x.txt");
    if marca.exists() {
        return;
    }
    use winreg::{
        enums::{HKEY_LOCAL_MACHINE, KEY_READ, KEY_WRITE, KEY_WOW64_64KEY},
        RegKey,
    };
    let (_, instalada, _, _) = crate::platform::get_install_info();
    let instalada = PathBuf::from(instalada);
    let mut feito: Vec<String> = Vec::new();
    let mut pendente: Vec<String> = Vec::new();

    // 1. As tarefas agendadas do 1.x (nomes que o 2.0 não usa: a dele é "IZIDESK Atualizacao").
    for tarefa in ["IZIDESK Agent", "IZIDESK Update", "IZIDESK Rollback"] {
        if roda_ok("schtasks.exe", &["/query", "/tn", tarefa]) {
            roda_ok("schtasks.exe", &["/end", "/tn", tarefa]);
            if roda_ok("schtasks.exe", &["/delete", "/tn", tarefa, "/f"]) {
                feito.push(format!("tarefa \"{tarefa}\""));
            } else {
                pendente.push(format!("tarefa \"{tarefa}\""));
            }
        }
    }

    // 2. O serviço do VNC, só se for o do IZIDESK (o executável dentro da pasta engine dele).
    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    let imagem: String = hklm
        .open_subkey_with_flags(
            "SYSTEM\\CurrentControlSet\\Services\\uvnc_service",
            KEY_READ | KEY_WOW64_64KEY,
        )
        .and_then(|k| k.get_value("ImagePath"))
        .unwrap_or_default();
    let engine = instalada.join("engine");
    let engine_texto = engine.to_string_lossy().to_lowercase();
    let vnc_era_do_izidesk = !imagem.is_empty() && imagem.to_lowercase().contains(&engine_texto);
    if vnc_era_do_izidesk {
        roda_ok("sc.exe", &["stop", "uvnc_service"]);
        for _ in 0..30 {
            let saida = roda("sc.exe", &["query", "uvnc_service"], Duration::from_secs(15))
                .map(|s| String::from_utf8_lossy(&s.stdout).to_uppercase())
                .unwrap_or_default();
            if saida.contains("STOPPED") || saida.contains("1060") || saida.is_empty() {
                break;
            }
            std::thread::sleep(Duration::from_secs(1));
        }
        if roda_ok("sc.exe", &["delete", "uvnc_service"]) {
            feito.push("serviço uvnc_service (VNC na porta 5900)".to_owned());
        } else {
            pendente.push("serviço uvnc_service".to_owned());
        }
    }

    // 3. O certificado raiz (por impressão digital: o arquivo dele já costuma ter sumido).
    if eh_o_servidor_da_plataforma() {
        crate::izidesk_diario::estacao("faxina: este computador é o servidor da Plataforma; o certificado raiz fica");
    } else {
        let (tirados, sobraram) = tira_os_certificados_do_1x();
        if tirados > 0 {
            feito.push(format!("certificado raiz da CA antiga ({tirados})"));
        }
        if sobraram > 0 {
            pendente.push(format!("certificado raiz da CA antiga ({sobraram})"));
        }
    }

    // 4. A pasta engine: antes, os programas que rodam de dentro dela.
    if engine.is_dir() && !eh_link(&engine) {
        let caminho = format!("{}\\", engine.to_string_lossy()).replace('\'', "''");
        powershell(&format!(
            "Get-Process -ErrorAction SilentlyContinue | Where-Object {{ $_.Path -and \
             $_.Path.StartsWith('{caminho}', [System.StringComparison]::OrdinalIgnoreCase) }} | \
             Stop-Process -Force -ErrorAction SilentlyContinue"
        ));
        std::thread::sleep(Duration::from_secs(2));
        if std::fs::remove_dir_all(&engine).is_ok() {
            feito.push(format!("pasta {}", engine.display()));
        } else {
            pendente.push(format!("pasta {}", engine.display()));
        }
    }
    for nome in ["IZIDESK.old.exe", "IZIDESK.upd.exe"] {
        let f = instalada.join(nome);
        if f.is_file() && std::fs::remove_file(&f).is_ok() {
            feito.push(nome.to_owned());
        }
    }

    // 5. Os dados do 1.x em %ProgramData%\IZIDESK (sem seguir link: a pasta pode ter sido criada
    //    por um usuário comum). A estacao.txt é do 2.0 e fica.
    let base_de_dados = std::env::var("ProgramData").unwrap_or_else(|_| "C:\\ProgramData".to_owned());
    let dados = PathBuf::from(&base_de_dados).join("IZIDESK");
    let mut havia_1x = vnc_era_do_izidesk;
    if dados.is_dir() && !eh_link(&dados) {
        for nome in [
            "vnc.dat",
            "exclusions.stamp",
            "endpoint.json",
            "platform.json",
            "state.json",
            "client.log",
            "tray-stop.flag",
            "tray-stop-reason.flag",
        ] {
            let f = dados.join(nome);
            if f.is_file() && !eh_link(&f) {
                havia_1x = true;
                if std::fs::remove_file(&f).is_ok() {
                    feito.push(format!("{} (1.x)", f.display()));
                }
            }
        }
        for nome in ["engine", "update", "svc-diag"] {
            let d = dados.join(nome);
            if d.is_dir() && !eh_link(&d) {
                havia_1x = true;
                if std::fs::remove_dir_all(&d).is_ok() {
                    feito.push(format!("pasta {} (1.x)", d.display()));
                }
            }
        }
    }
    // A senha do VNC: do serviço do IZIDESK, ou de um 1.x já desinstalado (sem UltraVNC do cliente).
    let ultravnc = PathBuf::from(&base_de_dados).join("UltraVNC");
    let ultravnc_do_cliente = Path::new("C:\\Program Files\\uvnc bvba").exists() || (!vnc_era_do_izidesk && !imagem.is_empty());
    if ultravnc.is_dir() && !eh_link(&ultravnc) && (vnc_era_do_izidesk || (havia_1x && !ultravnc_do_cliente)) {
        for nome in ["ultravnc.ini", "WinVNC.log"] {
            let f = ultravnc.join(nome);
            if f.is_file() && std::fs::remove_file(&f).is_ok() {
                feito.push(format!("{} (VNC do 1.x)", f.display()));
            }
        }
        std::fs::remove_dir(&ultravnc).ok(); // só sai se ficou vazia
    }
    // O atalho solto do 1.x no Menu Iniciar (o do 2.0 fica em "Programs\IZIDESK\").
    let atalho = PathBuf::from(&base_de_dados)
        .join("Microsoft\\Windows\\Start Menu\\Programs\\IZIDESK.lnk");
    if atalho.is_file() && std::fs::remove_file(&atalho).is_ok() {
        feito.push("atalho IZIDESK do Menu Iniciar (1.x)".to_owned());
    }

    // 6. A bandeja do 1.x no Run (o 2.0 abre a dele pelo atalho "IZIDESK Tray").
    if let Ok(run) = hklm.open_subkey_with_flags(
        "SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run",
        KEY_READ | KEY_WRITE | KEY_WOW64_64KEY,
    ) {
        let valor: String = run.get_value("IZIDESK").unwrap_or_default();
        let v = valor.to_lowercase();
        if v.contains("izidesk.exe") && v.contains("--tray") && run.delete_value("IZIDESK").is_ok() {
            feito.push("entrada IZIDESK do Run (bandeja do 1.x)".to_owned());
        }
    }

    // 7. Defender (sem bloquear a marca: com a Proteção contra Adulteração ele pode recusar): as
    //    exclusões das ferramentas de VNC e da pasta de dados do 1.x saem; a do "IZIDESK.exe" em
    //    qualquer pasta vira a do executável instalado. Conferido depois.
    let exe = instalada.join("IZIDESK.exe").to_string_lossy().replace('\'', "''");
    let saida = powershell(&format!(
        "if (Get-Command Get-MpPreference -ErrorAction SilentlyContinue) {{ \
           $p = Get-MpPreference; \
           $ferramentas = @('winvnc.exe','jetsocat.exe','setpasswd.exe','createpassword.exe','uvnckeyboardhelper.exe'); \
           foreach ($x in $ferramentas) {{ if ($p.ExclusionProcess -contains $x) {{ Remove-MpPreference -ExclusionProcess $x -ErrorAction SilentlyContinue }} }}; \
           $d = Join-Path $env:ProgramData 'IZIDESK'; \
           if ($p.ExclusionPath -contains $d) {{ Remove-MpPreference -ExclusionPath $d -ErrorAction SilentlyContinue }}; \
           if ($p.ExclusionProcess -contains 'IZIDESK.exe') {{ Add-MpPreference -ExclusionProcess '{exe}' -ErrorAction SilentlyContinue; Remove-MpPreference -ExclusionProcess 'IZIDESK.exe' -ErrorAction SilentlyContinue }}; \
           $q = Get-MpPreference; \
           foreach ($x in ($ferramentas + @('IZIDESK.exe'))) {{ if (($p.ExclusionProcess -contains $x) -and -not ($q.ExclusionProcess -contains $x)) {{ 'saiu ' + $x }} }}; \
           if (($p.ExclusionPath -contains $d) -and -not ($q.ExclusionPath -contains $d)) {{ 'saiu ' + $d }} }}"
    ));
    for linha in saida.lines().map(str::trim).filter(|l| l.starts_with("saiu ")) {
        feito.push(format!("Defender: exclusão {}", linha.trim_start_matches("saiu ")));
    }

    let resumo = if feito.is_empty() {
        "nada do IZIDESK 1.x encontrado".to_owned()
    } else {
        format!("removido do IZIDESK 1.x: {}", feito.join("; "))
    };
    if pendente.is_empty() {
        crate::izidesk_diario::estacao(&format!("faxina: {resumo}"));
        grava_no_lugar(&marca, &format!("{}\r\n{}\r\n", agora(), resumo));
    } else {
        crate::izidesk_diario::estacao(&format!(
            "faxina: {resumo}; ficou para a próxima abertura: {}",
            pendente.join("; ")
        ));
    }
}

#[cfg(test)]
mod testes {
    use super::*;

    #[test]
    fn so_aceita_a_forma_2_0_0_n() {
        assert!(eh_versao("2.0.0.28"));
        assert!(eh_versao("2.0.0.123456"));
        for ruim in ["2.0", "2.0.0", "1.0.0.5", "2.0.0.1234567", "2.0.0.x", "2.0.0.", "../2.0.0.1"] {
            assert!(!eh_versao(ruim), "{ruim}");
        }
        assert_eq!(compilacao_de("2.0.0.28"), 28);
    }

    #[test]
    fn a_oferta_precisa_vir_inteira() {
        let boa = json!({ "atualizacao": {
            "versao": "2.0.0.30", "bytes": 1000, "sha256": "a".repeat(64),
            "assinatura": "x", "caminho": "/api/public/izidesk/v2/atualizacao?versao=2.0.0.30", "deNovo": false
        }});
        assert!(oferta_de(&boa).is_some());
        let mut torta = boa.clone();
        torta["atualizacao"]["caminho"] = json!("https://outro.lugar/IZIDESK.exe");
        assert!(oferta_de(&torta).is_none());
        let mut sem_sha = boa.clone();
        sem_sha["atualizacao"]["sha256"] = json!(null);
        assert!(oferta_de(&sem_sha).is_none());
        assert!(oferta_de(&json!({ "atualizacao": null })).is_none());
    }

    #[test]
    fn assinatura_inventada_nao_passa() {
        let lixo = crate::common::encode64([7u8; 64]);
        assert!(!assinatura_confere("cliente", "2.0.0.30", &"a".repeat(64), &lixo));
        assert!(!assinatura_confere("cliente", "2.0.0.30", &"a".repeat(64), "nem-base64"));
    }
}
