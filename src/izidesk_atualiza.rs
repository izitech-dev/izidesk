//! IZIDESK: a atualização automática da Estação (Fase 3, 06/12/2026).
//!
//! A Plataforma decide QUAL versão cada Estação deve ter (os Canais e a Situação, no painel) e a
//! oferece no batimento. Este módulo, no IZIDESK INSTALADO (o processo que atende, rodando como o
//! sistema), faz o resto:
//!
//!  1. confere a assinatura da IZITECH na oferta (Ed25519, chave principal ou reserva) antes de
//!     baixar qualquer coisa;
//!  2. baixa a versão com a credencial da Estação e confere o tamanho e o SHA-256;
//!  3. espera não haver atendimento nenhum (nem em outro posto da mesma Estação);
//!  4. guarda uma cópia da instalação atual ("Anterior") e liga o VIGIA: a própria versão
//!     atual, copiada com outro nome, numa tarefa agendada do sistema que sobrevive à troca, ao
//!     logoff e ao reinício;
//!  5. o vigia roda a versão nova com `--izidesk-aplica` (a mesma troca de arquivos do
//!     `--update`, sem aviso na tela da pessoa) e espera 5 minutos pelo sinal de vida dela;
//!  6. sem sinal de vida, o vigia devolve a versão anterior, e ela conta à Plataforma que
//!     "voltou". A Plataforma não oferece de novo essa versão até o dono clicar em Liberar de Novo.
//!
//! O que acontece vai à Plataforma no batimento (`atualizacao`: baixando, esperando, aplicando,
//! feita, voltou, falhou) e ao diário. A pasta de trabalho é `%ProgramData%\IZIDESK\Atualizacao`,
//! só do sistema e dos administradores.
//!
//! Aqui também mora a faxina do IZIDESK 1.x: o 1.23 instalava na mesma pasta e deixava o serviço do
//! VNC na porta 5900, tarefas agendadas e um certificado raiz. Ela roda uma vez por computador e só
//! remove o que é do 1.x.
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
    process::Command,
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
/// O prazo da versão nova para dar sinal de vida, em segundos.
const PRAZO_DA_VERSAO_NOVA: u64 = 300;
/// Um vigia que não fechou o trabalho em uma hora parou no meio (queda de energia, antivírus).
const PRAZO_DO_VIGIA_PARADO: u64 = 3600;
/// De quanto em quanto tempo o atualizador olha a oferta e o atendimento.
const RITMO: Duration = Duration::from_secs(15);
/// Download que caiu (rede, Plataforma fora do ar): tenta de novo depois disto.
const ESPERA_SEM_REDE: Duration = Duration::from_secs(600);
/// Nenhuma versão do IZIDESK passa disto; um anúncio maior é recusado.
const TAMANHO_MAXIMO: u64 = 300 * 1024 * 1024;
const TAMANHO_DO_DETALHE: usize = 300;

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

// ---------------------------------------------------------------- a pasta de trabalho

/// `%ProgramData%\IZIDESK\Atualizacao`: só o sistema e os administradores.
fn pasta() -> PathBuf {
    let base = std::env::var("ProgramData").unwrap_or_else(|_| "C:\\ProgramData".to_owned());
    PathBuf::from(base).join("IZIDESK").join("Atualizacao")
}

fn pasta_anterior() -> PathBuf {
    pasta().join("Anterior")
}

/// A versão baixada fica numa pasta própria e com o nome de sempre (IZIDESK.exe): o pacote roda
/// igual a uma cópia baixada pelo link, sem nome de arquivo diferente.
fn arquivo_da_versao(versao: &str) -> PathBuf {
    pasta().join(versao).join("IZIDESK.exe")
}

fn roda(programa: &str, argumentos: &[&str]) -> Option<std::process::Output> {
    Command::new(programa)
        .args(argumentos)
        .creation_flags(SEM_JANELA)
        .output()
        .ok()
}

fn roda_ok(programa: &str, argumentos: &[&str]) -> bool {
    roda(programa, argumentos).map_or(false, |s| s.status.success())
}

/// Cria a pasta e tira dela a herança de permissões: só o sistema e os administradores leem e
/// gravam (o `%ProgramData%` deixa qualquer usuário criar arquivos).
fn prepara_pasta() -> bool {
    static FEITO: AtomicBool = AtomicBool::new(false);
    let p = pasta();
    if std::fs::create_dir_all(&p).is_err() {
        return false;
    }
    if !FEITO.swap(true, Ordering::SeqCst) {
        let caminho = p.to_string_lossy().to_string();
        if !roda_ok(
            "icacls",
            &[
                caminho.as_str(),
                "/inheritance:r",
                "/grant:r",
                "*S-1-5-18:(OI)(CI)F",
                "*S-1-5-32-544:(OI)(CI)F",
            ],
        ) {
            log::warn!("IZIDESK: não deu para restringir a pasta da atualização");
        }
    }
    true
}

fn grava_no_lugar(caminho: &Path, conteudo: &str) {
    let provisorio = caminho.with_extension("novo");
    if std::fs::write(&provisorio, conteudo).is_ok() {
        if std::fs::rename(&provisorio, caminho).is_err() {
            std::fs::remove_file(&provisorio).ok();
        }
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
    /// quando o prazo do vigia começou a contar
    desde: u64,
    /// o vigia já rodou a versão nova
    iniciada: bool,
    detalhe: String,
    /// versões que voltaram ou falharam aqui: não são tentadas de novo até o dono liberar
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
            desde: v["desde"].as_u64().unwrap_or(0),
            iniciada: v["iniciada"].as_bool().unwrap_or(false),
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
            "desde": self.desde,
            "iniciada": self.iniciada,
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
}

fn arquivo_relatado() -> PathBuf {
    pasta().join("relatado.txt")
}

fn arquivo_da_saude() -> PathBuf {
    pasta().join("saude.txt")
}

fn ja_relatado(estado: &str, versao: &str) -> bool {
    std::fs::read_to_string(arquivo_relatado())
        .map(|t| t.trim() == format!("{estado}|{versao}"))
        .unwrap_or(false)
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

/// A oferta de agora e a credencial da Estação (para o download). Vem do último batimento.
static OFERTA: Mutex<Option<(Oferta, String, String)>> = Mutex::new(None);
/// O que está acontecendo agora (baixando, esperando, aplicando): estado, versão, detalhe.
static RELATO: Mutex<Option<(String, String, String)>> = Mutex::new(None);
/// O atualizador está ligado neste processo.
static LIGADO: AtomicBool = AtomicBool::new(false);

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
                _ => return None,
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
        }
    }
    let oferta = oferta_de(dados);
    if let Ok(mut o) = OFERTA.lock() {
        *o = oferta.map(|x| (x, estacao.to_owned(), credencial.to_owned()));
    }
}

/// A versão nova está viva (o processo que atende subiu e já falou, ou tentou falar, com a
/// Plataforma): o vigia lê isto e encerra o prazo dela.
pub fn sinal_de_vida() {
    static DADO: AtomicBool = AtomicBool::new(false);
    if !LIGADO.load(Ordering::SeqCst) || DADO.swap(true, Ordering::SeqCst) {
        return;
    }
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
    std::thread::spawn(|| {
        faxina_do_1x();
        laco_do_atualizador();
    });
}

// ---------------------------------------------------------------- o atualizador

enum Falha {
    /// passageira (rede, Plataforma fora do ar): tenta de novo depois
    Rede(String),
    /// o arquivo não confere: a versão é bloqueada aqui até o dono liberar
    Arquivo(String),
}

fn falhou(versao: &str, detalhe: &str) {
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
    crate::izidesk_diario::estacao(&format!("atualização: a {versao} falhou: {detalhe}"));
}

/// Nenhum atendimento em lugar nenhum desta Estação: nem neste processo, nem em outro posto (cada
/// atendimento tem a janela do cartão, o `--cm`), nem uma instalação pedida pelo suporte.
fn sem_atendimento() -> bool {
    if crate::Connection::authed_conn_count() > 0 || crate::izidesk::instalacao_em_andamento() {
        return false;
    }
    let exe = format!("{}.exe", crate::get_app_name());
    crate::platform::get_pids_of_process_with_first_arg(&exe, "--cm").is_empty()
}

fn arquivo_confere(caminho: &Path, bytes: u64, sha256: &str) -> bool {
    let Ok(info) = std::fs::metadata(caminho) else {
        return false;
    };
    if !info.is_file() || info.len() != bytes {
        return false;
    }
    let Ok(mut f) = std::fs::File::open(caminho) else {
        return false;
    };
    let mut hash = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        match f.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => hash.update(&buf[..n]),
            Err(_) => return false,
        }
    }
    hex(&hash.finalize()) == sha256.to_lowercase()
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
    let resultado = (|| -> Result<(), Falha> {
        let mut arquivo = std::fs::File::create(&provisorio)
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
    roda_ok("schtasks", &["/delete", "/tn", TAREFA_DO_VIGIA, "/f"]);
}

/// Guarda a instalação atual, marca "aplicando" e liga o vigia numa tarefa do sistema (que
/// também roda no próximo início do Windows, se ele reiniciar no meio).
fn liga_o_vigia(oferta: &Oferta) -> Result<(), String> {
    let (_, instalada, _, _) = crate::platform::get_install_info();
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
    e.desde = agora();
    e.iniciada = false;
    e.detalhe = String::new();
    e.grava();
    std::fs::remove_file(arquivo_da_saude()).ok();
    std::fs::remove_file(arquivo_relatado()).ok();

    let exe = anterior.join(VIGIA).to_string_lossy().to_string();
    let comando = if exe.contains(' ') {
        format!("\"{exe}\" --izidesk-vigia")
    } else {
        format!("{exe} --izidesk-vigia")
    };
    let criou = roda_ok(
        "schtasks",
        &[
            "/create", "/tn", TAREFA_DO_VIGIA, "/tr", comando.as_str(), "/sc", "onstart", "/ru", "SYSTEM",
            "/rl", "HIGHEST", "/f",
        ],
    );
    if !criou || !roda_ok("schtasks", &["/run", "/tn", TAREFA_DO_VIGIA]) {
        tira_a_tarefa_do_vigia();
        let mut e = Estado::le();
        e.fase = String::new();
        e.grava();
        return Err("não deu para ligar o vigia (tarefa agendada)".to_owned());
    }
    crate::izidesk_diario::estacao(&format!(
        "atualização: cópia da {} guardada ({} MB); o vigia vai instalar a {}",
        e.de,
        bytes / (1024 * 1024),
        oferta.versao
    ));
    Ok(())
}

fn laco_do_atualizador() {
    let mut tentar_depois: Option<(String, Instant)> = None;
    loop {
        std::thread::sleep(RITMO);
        let atual = OFERTA.lock().ok().and_then(|o| o.clone());
        let Some((oferta, estacao, credencial)) = atual else {
            // A Plataforma parou de oferecer (pausa, canal trocado, já em dia).
            limpa_relato();
            continue;
        };
        let mut estado = Estado::le();
        if matches!(estado.fase.as_str(), "aplicando" | "voltando") {
            if agora() < estado.desde + PRAZO_DO_VIGIA_PARADO {
                // O vigia está trabalhando (ou esta já é a versão nova, esperando o prazo fechar).
                continue;
            }
            // O vigia parou no meio (uma hora sem fechar o trabalho): quem está rodando decide.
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
            crate::izidesk_diario::estacao(&format!("atualização: {}", if estado.fase == "feita" {
                "o vigia parou no meio, mas a versão nova está no ar".to_owned()
            } else {
                estado.detalhe.clone()
            }));
            continue;
        }
        if oferta.versao == crate::izidesk::versao_completa() {
            limpa_relato();
            continue;
        }
        if oferta.de_novo && estado.bloqueadas.iter().any(|v| v == &oferta.versao) {
            estado.bloqueadas.retain(|v| v != &oferta.versao);
            if estado.versao == oferta.versao {
                estado.fase = String::new();
            }
            estado.grava();
            crate::izidesk_diario::estacao(&format!(
                "atualização: a {} foi liberada de novo pelo dono",
                oferta.versao
            ));
        }
        if estado.bloqueadas.iter().any(|v| v == &oferta.versao) {
            continue;
        }
        if let Some((versao, quando)) = &tentar_depois {
            if versao == &oferta.versao && Instant::now() < *quando {
                continue;
            }
        }

        // 1. A assinatura, antes de baixar qualquer coisa.
        if !assinatura_confere("cliente", &oferta.versao, &oferta.sha256, &oferta.assinatura) {
            falhou(&oferta.versao, "a assinatura da versão não confere");
            continue;
        }

        // 2. O arquivo (o que já está na pasta e confere não é baixado de novo).
        if !prepara_pasta() {
            continue;
        }
        let destino = arquivo_da_versao(&oferta.versao);
        if !arquivo_confere(&destino, oferta.bytes, &oferta.sha256) {
            relata("baixando", &oferta.versao, "");
            match baixa(&oferta, &estacao, &credencial, &destino) {
                Ok(()) => {}
                Err(Falha::Arquivo(motivo)) => {
                    falhou(&oferta.versao, &motivo);
                    continue;
                }
                Err(Falha::Rede(motivo)) => {
                    log::warn!("IZIDESK: download da atualização: {motivo}");
                    relata("baixando", &oferta.versao, "o download não terminou; tenta de novo em 10 minutos");
                    tentar_depois = Some((oferta.versao.clone(), Instant::now() + ESPERA_SEM_REDE));
                    continue;
                }
            }
        }
        tentar_depois = None;

        // 3. Ninguém em atendimento.
        if !sem_atendimento() {
            relata("esperando", &oferta.versao, "");
            continue;
        }

        // 4. A oferta ainda é esta? (o dono pode ter pausado enquanto baixava)
        let ainda = OFERTA
            .lock()
            .ok()
            .and_then(|o| o.as_ref().map(|(x, _, _)| x.versao.clone()));
        if ainda.as_deref() != Some(oferta.versao.as_str()) {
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
            Err(motivo) => falhou(&oferta.versao, &motivo),
        }
    }
}

// ---------------------------------------------------------------- a troca (versão nova)

/// `--izidesk-aplica`: esta versão (a nova, rodada pelo vigia, como o sistema) se instala por
/// cima da atual. É a troca de arquivos do `--update` do motor, sem o aviso na tela da pessoa:
/// para o serviço, fecha os IZIDESK abertos, copia, grava a versão no Painel de Controle e
/// religa o serviço e a bandeja.
pub fn aplica() -> i32 {
    if !config::is_incoming_only() || !crate::platform::is_root() {
        return 1;
    }
    match crate::platform::prepare_custom_client_update() {
        Ok(true) => {}
        _ => return 1,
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

/// `--izidesk-vigia`: a versão ANTERIOR, copiada com outro nome em "Anterior" (a troca fecha os
/// processos IZIDESK.exe, não este). Roda a versão nova, espera 5 minutos pelo sinal de vida dela e,
/// sem ele, devolve a instalação anterior.
pub fn vigia() -> i32 {
    if !config::is_incoming_only() || !crate::platform::is_root() {
        return 1;
    }
    let mut e = Estado::le();
    if e.fase != "aplicando" || !eh_versao(&e.versao) {
        tira_a_tarefa_do_vigia();
        return 0;
    }
    let nova = arquivo_da_versao(&e.versao);
    if !e.iniciada {
        if !eh_sha256(&e.sha256) || !arquivo_confere(&nova, std::fs::metadata(&nova).map(|m| m.len()).unwrap_or(0), &e.sha256) {
            e.fase = "falhou".to_owned();
            e.detalhe = "o arquivo da versão nova sumiu ou mudou antes da troca".to_owned();
            let versao = e.versao.clone();
            e.bloqueia(&versao);
            e.grava();
            tira_a_tarefa_do_vigia();
            crate::izidesk_diario::servico(&format!("vigia: {}", e.detalhe));
            return 1;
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
            crate::izidesk_diario::servico(&format!("vigia: a versão nova não abriu: {erro}"));
        }
    } else {
        // O computador reiniciou no meio: a versão nova ganha o prazo inteiro de novo.
        e.desde = agora();
        e.grava();
        crate::izidesk_diario::servico(&format!("vigia: voltou depois de um reinício; esperando a {}", e.versao));
    }

    while agora() < e.desde + PRAZO_DA_VERSAO_NOVA {
        std::thread::sleep(Duration::from_secs(5));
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

    // Sem sinal de vida: a versão anterior (este programa) volta para a pasta do IZIDESK.
    let mut voltando = Estado::le();
    voltando.fase = "voltando".to_owned();
    voltando.grava();
    crate::izidesk_diario::servico(&format!(
        "vigia: a {} não deu sinal de vida em 5 minutos; voltando a {}",
        e.versao, e.de
    ));
    let resultado = crate::platform::update_me(false);
    let mut fim = Estado::le();
    fim.fase = "voltou".to_owned();
    fim.detalhe = match &resultado {
        Ok(()) => format!("a {} não deu sinal de vida em 5 minutos; voltou a {}", e.versao, e.de),
        Err(erro) => format!(
            "a {} não deu sinal de vida em 5 minutos; a volta a {} falhou: {erro}",
            e.versao, e.de
        ),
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

/// Um comando do PowerShell sem problema de aspas: vai codificado (UTF-16LE em base64).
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
    )
    .map(|s| String::from_utf8_lossy(&s.stdout).to_string())
    .unwrap_or_default()
}

/// O IZIDESK 1.23 instalava na MESMA pasta do 2.0 (`Arquivos de Programas\IZIDESK`) e deixava, além
/// do programa: o serviço `uvnc_service` (VNC na 5900, senha fixa), a pasta `engine`, as tarefas
/// "IZIDESK Agent" (que hoje abriria o 2.0 com um comando do 1.x a cada início do Windows),
/// "IZIDESK Update" e "IZIDESK Rollback", a entrada "IZIDESK" do Run (a bandeja do 1.x; o 2.0 usa o
/// atalho "IZIDESK Tray"), o certificado raiz da CA local dele, a senha do VNC e exclusões no
/// Defender. Só sai o que é dele: o serviço só se apontar para a pasta do IZIDESK, o certificado só
/// o do arquivo que ele instalou. Roda uma vez por computador.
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

    // 1. As tarefas agendadas do 1.x.
    for tarefa in ["IZIDESK Agent", "IZIDESK Update", "IZIDESK Rollback"] {
        if roda_ok("schtasks", &["/query", "/tn", tarefa]) {
            roda_ok("schtasks", &["/end", "/tn", tarefa]);
            if roda_ok("schtasks", &["/delete", "/tn", tarefa, "/f"]) {
                feito.push(format!("tarefa \"{tarefa}\""));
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
        roda_ok("sc", &["stop", "uvnc_service"]);
        std::thread::sleep(Duration::from_secs(3));
        if roda_ok("sc", &["delete", "uvnc_service"]) {
            feito.push("serviço uvnc_service (VNC na porta 5900)".to_owned());
        }
    }

    // 3. O certificado raiz que o 1.x confiou no computador (antes de apagar a pasta engine).
    let certificado = engine.join("caddy-local-root.crt");
    if certificado.is_file() {
        let caminho = certificado.to_string_lossy().replace('\'', "''");
        let saida = powershell(&format!(
            "$c = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2('{caminho}'); \
             $p = 'Cert:\\LocalMachine\\Root\\' + $c.Thumbprint; \
             if (Test-Path $p) {{ Remove-Item $p -Force; 'removido' }}"
        ));
        if saida.contains("removido") {
            feito.push("certificado raiz da CA antiga".to_owned());
        }
    }

    // 4. Pastas e arquivos do 1.x.
    if engine.is_dir() && std::fs::remove_dir_all(&engine).is_ok() {
        feito.push(format!("pasta {}", engine.display()));
    }
    for nome in ["IZIDESK.old.exe", "IZIDESK.upd.exe"] {
        let f = instalada.join(nome);
        if f.is_file() && std::fs::remove_file(&f).is_ok() {
            feito.push(nome.to_owned());
        }
    }
    let dados = pasta().parent().map(Path::to_path_buf).unwrap_or_default();
    for nome in ["vnc.dat", "exclusions.stamp"] {
        let f = dados.join(nome);
        if f.is_file() && std::fs::remove_file(&f).is_ok() {
            feito.push(format!("{} (1.x)", f.display()));
        }
    }
    for nome in ["engine", "update"] {
        let d = dados.join(nome);
        if d.is_dir() && std::fs::remove_dir_all(&d).is_ok() {
            feito.push(format!("pasta {} (1.x)", d.display()));
        }
    }
    if vnc_era_do_izidesk {
        let base = std::env::var("ProgramData").unwrap_or_else(|_| "C:\\ProgramData".to_owned());
        let ini = PathBuf::from(base).join("UltraVNC").join("ultravnc.ini");
        if ini.is_file() && std::fs::remove_file(&ini).is_ok() {
            feito.push("ultravnc.ini (senha do VNC)".to_owned());
            if let Some(p) = ini.parent() {
                std::fs::remove_dir(p).ok(); // só sai se ficou vazia
            }
        }
    }

    // 5. A bandeja do 1.x no Run (o 2.0 abre a dele pelo atalho "IZIDESK Tray").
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

    // 6. Defender: as exclusões das ferramentas de VNC e da pasta de dados do 1.x (que qualquer
    //    usuário consegue gravar). A da pasta do programa e a do IZIDESK.exe ficam.
    let saida = powershell(
        "if (Get-Command Get-MpPreference -ErrorAction SilentlyContinue) { \
           $p = Get-MpPreference; \
           foreach ($x in @('winvnc.exe','jetsocat.exe','setpasswd.exe','createpassword.exe','uvnckeyboardhelper.exe')) { \
             if ($p.ExclusionProcess -contains $x) { Remove-MpPreference -ExclusionProcess $x -ErrorAction SilentlyContinue; 'exclusao ' + $x } }; \
           $d = Join-Path $env:ProgramData 'IZIDESK'; \
           if ($p.ExclusionPath -contains $d) { Remove-MpPreference -ExclusionPath $d -ErrorAction SilentlyContinue; 'exclusao ' + $d } }",
    );
    for linha in saida.lines().map(str::trim).filter(|l| l.starts_with("exclusao ")) {
        feito.push(format!("Defender: {}", linha.trim_start_matches("exclusao ")));
    }

    let resumo = if feito.is_empty() {
        "nada do IZIDESK 1.x encontrado".to_owned()
    } else {
        format!("removido do IZIDESK 1.x: {}", feito.join("; "))
    };
    crate::izidesk_diario::estacao(&format!("faxina: {resumo}"));
    grava_no_lugar(&marca, &format!("{}\r\n{}\r\n", agora(), resumo));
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
