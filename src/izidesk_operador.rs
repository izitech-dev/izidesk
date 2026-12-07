//! IZIDESK Operador: as duas perguntas que o programa faz à Plataforma.
//!
//! O Operador digita o ID de 9 dígitos da Estação. A senha daquele aparelho mora no cofre da
//! Plataforma, então o programa pergunta a ela, sem navegador, qual é o acesso (o ID do motor
//! e a senha) e conecta. A Plataforma registra cada pedido na auditoria.
//!
//! VERSÃO DE TESTE: quem prova que é o Operador é uma chave embutida na compilação
//! (`IZIDESK_OPERATOR_KEY`, um Segredo do repositório, com validade). A autenticação
//! definitiva ainda vai ser desenhada.
//!
//! Nada daqui escreve a chave nem a senha em registro.

use hbb_common::{
    log,
    serde_json::{self, json, Value},
    tokio,
};

const PLATAFORMA_PADRAO: &str = "https://dashboard.izitech.net.br";
const SEM_RESPOSTA: &str = "A Plataforma não respondeu. Confira a internet e tente de novo.";

fn valor_da_compilacao(valor: Option<&'static str>) -> Option<&'static str> {
    valor.map(str::trim).filter(|v| !v.is_empty())
}

fn plataforma() -> &'static str {
    valor_da_compilacao(option_env!("IZIDESK_PLATFORM_URL")).unwrap_or(PLATAFORMA_PADRAO)
}

/// A versão completa (2.0.0.N), a mesma das Propriedades do arquivo.
fn versao() -> String {
    crate::izidesk::versao_completa()
}

fn chave() -> Option<&'static str> {
    valor_da_compilacao(option_env!("IZIDESK_OPERATOR_KEY"))
}

fn falha(mensagem: &str) -> String {
    json!({ "ok": false, "erro": mensagem }).to_string()
}

/// Uma pergunta à Plataforma com a chave do Operador. Pelo cliente HTTPS ESTRITO: a chave nunca
/// vai para um certificado inválido (uma rede que intercepta o HTTPS não fica com ela).
async fn pergunta(caminho: &str, mut corpo: Value) -> String {
    let Some(chave) = chave() else {
        return falha("Este programa foi compilado sem a chave do Operador.");
    };
    corpo["operatorKey"] = json!(chave);
    let url = format!("{}{}", plataforma(), caminho);
    let cliente = match crate::hbbs_http::create_http_client_async_with_url_strict(&url).await {
        Ok(cliente) => cliente,
        Err(erro) => {
            log::warn!("IZIDESK Operador: sem cliente seguro para {caminho}: {erro}");
            return falha(SEM_RESPOSTA);
        }
    };
    let enviado = cliente
        .post(&url)
        .header("Content-Type", "application/json")
        .header("User-Agent", format!("IZIDESK-Operador/{}", versao()))
        .body(corpo.to_string())
        .send()
        .await;
    match enviado {
        Ok(r) => {
            let estado = r.status().as_u16();
            let texto = r.text().await.unwrap_or_default();
            let resposta = serde_json::from_str::<Value>(&texto).unwrap_or(Value::Null);
            if estado == 200 && resposta["success"].as_bool() == Some(true) {
                let mut dados = resposta["data"].clone();
                if !dados.is_object() {
                    return falha(SEM_RESPOSTA);
                }
                dados["ok"] = json!(true);
                return dados.to_string();
            }
            // A frase de recusa vem pronta da Plataforma (Estação fora do ar, ID desconhecido...).
            match resposta["error"].as_str() {
                Some(frase) if !frase.is_empty() && (400..500).contains(&estado) => falha(frase),
                _ => {
                    log::warn!("IZIDESK Operador: a Plataforma respondeu {estado} em {caminho}");
                    falha(SEM_RESPOSTA)
                }
            }
        }
        Err(erro) => {
            log::warn!("IZIDESK Operador: sem resposta da Plataforma em {caminho}: {erro}");
            falha(SEM_RESPOSTA)
        }
    }
}

fn so_digitos(texto: &str) -> String {
    texto.chars().filter(|c| c.is_ascii_digit()).collect()
}

/// Uma vez por computador: as Estações acessadas antes de a "Escala adaptada" virar o padrão
/// guardaram a "Escala original" no arquivo delas, e o arquivo vale mais que o padrão. Aqui
/// elas passam à adaptada. Depois disso, o que o Operador escolher na barra da sessão fica.
fn adapta_a_escala_das_estacoes_ja_acessadas() {
    use hbb_common::config::{LocalConfig, PeerConfig};
    const MARCA: &str = "izidesk-operador-escala-adaptada";
    static UMA_VEZ: std::sync::Once = std::sync::Once::new();
    UMA_VEZ.call_once(|| {
        if LocalConfig::get_option(MARCA) == "Y" {
            return;
        }
        for (id, _, mut estacao) in PeerConfig::peers(None) {
            if estacao.view_style == "original" {
                estacao.view_style = "adaptive".to_owned();
                estacao.store(&id);
            }
        }
        LocalConfig::set_option(MARCA.to_owned(), "Y".to_owned());
    });
}

/// O acesso de uma Estação, pelo ID de 9 dígitos. Devolve um JSON:
/// `{"ok":true,"engineId":…,"password":…,"name":…}` ou `{"ok":false,"erro":"frase para a tela"}`.
#[tokio::main(flavor = "current_thread")]
pub async fn conectar(id_da_estacao: &str) -> String {
    adapta_a_escala_das_estacoes_ja_acessadas();
    let id = so_digitos(id_da_estacao);
    if id.len() != 9 {
        return falha("O ID tem nove dígitos.");
    }
    let resposta = pergunta(
        "/api/public/izidesk/v2/operator/connect",
        json!({ "stationId": id }),
    )
    .await;
    // Guarda o nome e a ID da Estação de cada motor: a gravação da sessão leva os dois no nome.
    if let Ok(dados) = serde_json::from_str::<Value>(&resposta) {
        if dados["ok"].as_bool() == Some(true) {
            if let Some(motor) = dados["engineId"].as_str().filter(|m| !m.is_empty()) {
                let nome = dados["name"].as_str().unwrap_or("").trim().to_owned();
                crate::izidesk_diario::operador(&format!(
                    "{motor}: a Plataforma liberou o acesso à Estação {id} ({nome})"
                ));
                if let Ok(mut mapa) = ESTACOES.lock() {
                    mapa.insert(motor.to_owned(), (id.clone(), nome));
                }
            }
        } else {
            crate::izidesk_diario::operador(&format!(
                "Estação {id}: a Plataforma não liberou o acesso: {}",
                dados["erro"].as_str().unwrap_or("sem resposta")
            ));
        }
    }
    resposta
}

lazy_static::lazy_static! {
    /// ID do motor → (ID de 9 dígitos da Estação, nome da Estação), das conexões desta abertura.
    static ref ESTACOES: std::sync::Mutex<std::collections::HashMap<String, (String, String)>> =
        Default::default();
    /// IZIDESK, dois atendimentos: os motores dos postos (abertos pela Estação para uma pessoa).
    /// Não vêm da Plataforma: a senha deles é de uso único.
    static ref POSTOS: std::sync::Mutex<std::collections::HashSet<String>> = Default::default();
    /// ID do motor → a pessoa que a aba atende agora (numa Estação com mais de uma pessoa).
    static ref PESSOAS: std::sync::Mutex<std::collections::HashMap<String, String>> =
        Default::default();
}

/// IZIDESK, dois atendimentos: o posto `posto` é da mesma Estação do motor `principal` (o nome
/// e a ID da Estação vão para a gravação).
pub fn registra_posto(posto: &str, principal: &str) {
    if posto.is_empty() {
        return;
    }
    if let Ok(mut postos) = POSTOS.lock() {
        postos.insert(posto.to_owned());
    }
    if let Ok(mut mapa) = ESTACOES.lock() {
        if let Some(estacao) = mapa.get(principal).cloned() {
            mapa.insert(posto.to_owned(), estacao);
        }
    }
}

/// A pessoa que a aba do motor atende agora ("" = uma pessoa só na Estação; o nome não leva).
pub fn registra_pessoa(motor: &str, pessoa: &str) {
    if let Ok(mut mapa) = PESSOAS.lock() {
        if pessoa.is_empty() {
            mapa.remove(motor);
        } else {
            mapa.insert(motor.to_owned(), pessoa.to_owned());
        }
    }
}

/// De novo o acesso de uma Estação já aberta nesta execução, pelo ID do motor: a Estação pode ter
/// trocado a senha (um logoff, uma troca de sessão, um reinício). Mesmo JSON de [conectar];
/// recusa se a Plataforma devolver outro motor, para não entrar em outro computador.
pub fn senha_de_novo(id_do_motor: &str) -> String {
    // Um posto não tem a senha na Plataforma: a dele é de uso único e vale enquanto ele existe.
    if POSTOS
        .lock()
        .map(|postos| postos.contains(id_do_motor))
        .unwrap_or(false)
    {
        return falha("A senha deste posto não vale mais. Abra a pessoa de novo pela lista.");
    }
    let estacao = ESTACOES
        .lock()
        .ok()
        .and_then(|mapa| mapa.get(id_do_motor).map(|(id, _)| id.clone()));
    let Some(estacao) = estacao else {
        return falha("Esta sessão não foi aberta pelo ID da Estação.");
    };
    let resposta = conectar(&estacao);
    match serde_json::from_str::<Value>(&resposta) {
        Ok(dados)
            if dados["ok"].as_bool() == Some(true)
                && dados["engineId"].as_str() != Some(id_do_motor) =>
        {
            falha("A Estação mudou de identificação. Conecte de novo pelo ID.")
        }
        _ => resposta,
    }
}

/// "nome (269 412 961)": como a Estação aparece no nome do arquivo de uma gravação.
pub fn rotulo_da_estacao(id_do_motor: &str) -> Option<String> {
    let mapa = ESTACOES.lock().ok()?;
    let (id, nome) = mapa.get(id_do_motor)?;
    let id = if id.len() == 9 {
        format!("{} {} {}", &id[0..3], &id[3..6], &id[6..9])
    } else {
        id.clone()
    };
    let nome = if nome.is_empty() { "Estação" } else { nome.as_str() };
    // Com mais de uma pessoa na Estação, a pessoa vai junto (amostra atendimentos-v1). O Windows
    // não aceita estes sinais no nome de um arquivo.
    let pessoa = PESSOAS
        .lock()
        .ok()
        .and_then(|p| p.get(id_do_motor).cloned())
        .map(|p| p.replace(['\\', '/', ':', '*', '?', '"', '<', '>', '|'], "-"))
        .filter(|p| !p.trim().is_empty());
    match pessoa {
        Some(pessoa) => Some(format!("{nome} · {pessoa} ({id})")),
        None => Some(format!("{nome} ({id})")),
    }
}

// ---------------------------------------------------------------- a atualização do Operador
//
// Desde 07/12/2026 (amostras operador-instalado-v1 e canal-2.0-v6) SÓ O OPERADOR INSTALADO SE
// ATUALIZA. A janela pergunta, ao abrir e a cada hora, qual versão ele deve ter (`versao_nova`):
// ele se apresenta (o número da instalação, o nome do computador e a conta do Windows) e recebe a
// versão do Canal dele, Estável ou Homologação. Havendo uma mais nova, o cabeçalho mostra o botão
// Atualizar; o clique do técnico liga `comeca_atualizacao`, que baixa o pacote para a pasta
// temporária e confere (tamanho, SHA-256 e a assinatura da IZITECH, que cobre o número da versão).
// A janela acompanha por `situacao_da_atualizacao` e, no fim, chama `instala_a_versao_nova`: o
// pacote, conferido de novo do disco, abre como administrador (o Windows pede a permissão), espera
// este programa fechar e instala (`izidesk_operador_instala`). O portátil não se atualiza: ele
// oferece o Instalar.
//
// O que a auditoria de 06/12/2026 deixou como regra, e continua valendo:
// - o Cancelar do técnico e cada passo do trabalho passam pela mesma trava (ANDAMENTO): ou o
//   passo vê o Cancelar, ou o Cancelar chega tarde ("tarde");
// - um trabalho por vez (VEZ): o segundo espera o primeiro apagar o que deixou pela metade;
// - a janela manda a versão que mostrou, e só ela é baixada;
// - o arquivo é conferido de novo, do disco, antes de abrir como administrador;
// - a frase do erro é só o motivo; a janela completa ("Nada foi trocado...").

/// O mesmo teto da Estação: nenhum Operador chega perto disso.
const TAMANHO_MAXIMO: u64 = 300 * 1024 * 1024;
const CANCELADA: &str = "cancelada";
/// Um download sem receber nenhum byte por este tempo cai.
const PRAZO_SEM_DADOS: std::time::Duration = std::time::Duration::from_secs(60);

fn numero_da_versao(versao: &str) -> u64 {
    versao
        .rsplit('.')
        .next()
        .and_then(|n| n.parse().ok())
        .unwrap_or(0)
}

/// A versão que a janela mostrou por último. O SHA-256 e a assinatura ficam aqui: a janela não
/// precisa deles.
#[derive(Clone)]
struct Oferta {
    versao: String,
    bytes: u64,
    sha256: String,
    assinatura: String,
}

static OFERTA_DO_OPERADOR: std::sync::Mutex<Option<Oferta>> = std::sync::Mutex::new(None);

struct Andamento {
    /// "", "baixando", "conferindo", "pronta" ou "erro".
    fase: &'static str,
    versao: String,
    baixado: u64,
    total: u64,
    erro: String,
    /// o SHA-256 do pacote baixado e conferido, para conferir de novo antes de instalar
    sha256: String,
    /// a assinatura da IZITECH: o Operador instalado, como administrador, confere de novo
    assinatura: String,
}

impl Andamento {
    const PARADO: Andamento = Andamento {
        fase: "",
        versao: String::new(),
        baixado: 0,
        total: 0,
        erro: String::new(),
        sha256: String::new(),
        assinatura: String::new(),
    };
}

static ANDAMENTO: std::sync::Mutex<Andamento> = std::sync::Mutex::new(Andamento::PARADO);
/// Um trabalho de cada vez.
static VEZ: std::sync::Mutex<()> = std::sync::Mutex::new(());
/// O técnico clicou em Cancelar: o próximo passo do trabalho para e apaga o que baixou.
static CANCELA: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

fn andamento() -> std::sync::MutexGuard<'static, Andamento> {
    ANDAMENTO.lock().unwrap_or_else(|e| e.into_inner())
}

/// Sob a trava do andamento: segue para a fase (e o quanto já baixou), ou para se o técnico
/// cancelou. O Cancelar e a decisão de seguir nunca se cruzam.
fn segue(fase: &'static str, baixado: u64) -> Result<(), String> {
    let mut a = andamento();
    if CANCELA.load(std::sync::atomic::Ordering::SeqCst) {
        *a = Andamento::PARADO;
        return Err(CANCELADA.to_owned());
    }
    a.fase = fase;
    a.baixado = baixado;
    Ok(())
}

/// A pasta das atualizações baixadas, na pasta temporária do técnico.
fn pasta_das_atualizacoes() -> std::path::PathBuf {
    std::env::temp_dir().join("IZIDESK-Operador-Atualizacao")
}

/// O pacote de uma versão. O nome tem de ser o do programa: o empacotador escolhe a pasta pelo nome.
fn pacote_baixado(versao: &str) -> std::path::PathBuf {
    pasta_das_atualizacoes()
        .join(versao)
        .join(format!("{}.exe", crate::get_app_name()))
}

/// A versão que este Operador deve ter, comparada com a dele. Devolve
/// `{"ok":true,"modo":…,"minha":…,"temNova":…,"canal":…,"estavel":{versao,bytes,notas}|null}` ou
/// `{"ok":false,…}`. O portátil não pergunta: `modo` "portatil", sem versão nova.
#[tokio::main(flavor = "current_thread")]
pub async fn versao_nova() -> String {
    let minha = versao();
    let modo = crate::izidesk_operador_instala::modo();
    if modo != "instalado" {
        if let Ok(mut guardada) = OFERTA_DO_OPERADOR.lock() {
            *guardada = None;
        }
        return json!({ "ok": true, "modo": modo, "minha": minha, "temNova": false, "estavel": null })
            .to_string();
    }
    let (computador, usuario) = crate::izidesk_operador_instala::computador_e_usuario();
    let mut corpo = json!({ "computador": computador, "usuario": usuario });
    if crate::izidesk_atualiza::eh_versao(&minha) {
        corpo["versao"] = json!(minha);
    }
    match crate::izidesk_operador_instala::numero_da_instalacao() {
        Some(numero) => corpo["instalacao"] = json!(numero),
        None => log::warn!("IZIDESK Operador: instalado sem o número da instalação; pergunta pela Estável"),
    }
    let resposta = pergunta("/api/public/izidesk/v2/operator/versao", corpo).await;
    let Ok(dados) = serde_json::from_str::<Value>(&resposta) else {
        return falha(SEM_RESPOSTA);
    };
    if dados["ok"].as_bool() != Some(true) {
        return resposta;
    }
    // O alvo deste Operador (a Plataforma de antes de 07/12/2026 só manda `estavel`).
    let mut alvo = if dados["alvo"].is_object() { dados["alvo"].clone() } else { dados["estavel"].clone() };
    let oferta = Oferta {
        versao: alvo["versao"].as_str().unwrap_or_default().trim().to_owned(),
        bytes: alvo["bytes"].as_u64().unwrap_or(0),
        sha256: alvo["sha256"].as_str().unwrap_or_default().trim().to_lowercase(),
        assinatura: alvo["assinatura"].as_str().unwrap_or_default().trim().to_owned(),
    };
    let tem_nova = crate::izidesk_atualiza::eh_versao(&oferta.versao)
        && numero_da_versao(&oferta.versao) > numero_da_versao(&minha)
        && oferta.bytes > 0
        && oferta.bytes <= TAMANHO_MAXIMO
        && oferta.sha256.len() == 64
        && oferta.sha256.chars().all(|c| c.is_ascii_hexdigit())
        && !oferta.assinatura.is_empty();
    // Sem versão nova, nada fica guardado: um clique atrasado não baixa uma oferta velha.
    if let Ok(mut guardada) = OFERTA_DO_OPERADOR.lock() {
        *guardada = if tem_nova { Some(oferta) } else { None };
    }
    if let Some(o) = alvo.as_object_mut() {
        o.remove("sha256");
        o.remove("assinatura");
    }
    let canal = dados["canal"].as_str().unwrap_or("STABLE").to_owned();
    json!({
        "ok": true,
        "modo": modo,
        "minha": minha,
        "temNova": tem_nova,
        "canal": canal,
        "estavel": alvo,
    })
    .to_string()
}

/// Cancela o download em andamento (o arquivo pela metade é apagado; o Operador não muda).
/// Devolve "tarde" quando o pacote já está pronto.
pub fn cancela_atualizacao() -> String {
    let a = andamento();
    match a.fase {
        "baixando" | "conferindo" => {
            CANCELA.store(true, std::sync::atomic::Ordering::SeqCst);
            "ok".to_owned()
        }
        "pronta" => "tarde".to_owned(),
        _ => "ok".to_owned(),
    }
}

/// `{"fase","versao","baixado","total","erro","intacto"}`, para a janela acompanhar. Até a
/// permissão do Windows, nada é trocado: `intacto` é sempre verdadeiro aqui.
pub fn situacao_da_atualizacao() -> String {
    let a = andamento();
    json!({
        "fase": a.fase,
        "versao": a.versao,
        "baixado": a.baixado,
        "total": a.total,
        "erro": a.erro,
        "intacto": true,
    })
    .to_string()
}

/// Começa a atualização para a versão que a janela mostrou (o clique do técnico). Devolve "ok"
/// ou o motivo de não começar.
pub fn comeca_atualizacao(versao_mostrada: &str) -> String {
    if !crate::izidesk_operador_instala::este_e_o_instalado() {
        return "Só o IZIDESK Operador instalado se atualiza.".to_owned();
    }
    let versao_mostrada = versao_mostrada.trim();
    let guardada = OFERTA_DO_OPERADOR.lock().ok().and_then(|o| o.clone());
    let oferta = {
        let mut a = andamento();
        if a.versao == versao_mostrada && matches!(a.fase, "baixando" | "conferindo" | "pronta") {
            // A mesma: segue. Um Cancelar que o trabalho ainda não viu deixa de valer.
            CANCELA.store(false, std::sync::atomic::Ordering::SeqCst);
            return "ok".to_owned();
        }
        // Auditoria (07/12/2026): só um download em curso de outra versão impede. Uma versão
        // pronta ou com erro de antes (a permissão foi recusada e o Canal mudou depois) sai, e a
        // nova começa; antes, ela travava a nova até reiniciar o Operador.
        if matches!(a.fase, "baixando" | "conferindo") {
            return format!("Já há uma atualização para a {} em andamento.", a.versao);
        }
        let oferta = match guardada {
            Some(o) if o.versao == versao_mostrada => o,
            Some(o) => {
                return format!(
                    "A versão do Canal mudou na Plataforma (agora é a {}). Feche esta janela e clique em Atualizar de novo.",
                    o.versao
                )
            }
            None => return "Não há versão nova do IZIDESK Operador agora.".to_owned(),
        };
        CANCELA.store(false, std::sync::atomic::Ordering::SeqCst);
        *a = Andamento {
            fase: "baixando",
            versao: oferta.versao.clone(),
            total: oferta.bytes,
            ..Andamento::PARADO
        };
        oferta
    };
    std::thread::spawn(move || {
        let _vez = VEZ.lock().unwrap_or_else(|e| e.into_inner());
        match baixa_e_confere(&oferta) {
            Ok(()) => {}
            Err(erro) if erro == CANCELADA => {
                crate::izidesk_diario::operador(&format!(
                    "atualização para a {}: cancelada pelo técnico",
                    oferta.versao
                ));
            }
            Err(erro) => {
                crate::izidesk_diario::operador(&format!(
                    "atualização para a {}: {erro}",
                    oferta.versao
                ));
                let mut a = andamento();
                a.fase = "erro";
                a.erro = erro;
            }
        }
    });
    "ok".to_owned()
}

/// Baixa o pacote para a pasta temporária e confere: a assinatura da oferta, o tamanho e o
/// SHA-256 no caminho, e o SHA-256 de novo, do disco.
fn baixa_e_confere(oferta: &Oferta) -> Result<(), String> {
    if !crate::izidesk_atualiza::assinatura_confere(
        "operador",
        &oferta.versao,
        &oferta.sha256,
        &oferta.assinatura,
    ) {
        return Err("A assinatura da versão nova não confere.".to_owned());
    }
    // As sobras de outras tentativas saem; a pasta fica só com esta versão.
    let _ = std::fs::remove_dir_all(pasta_das_atualizacoes());
    let final_ = pacote_baixado(&oferta.versao);
    let Some(pasta) = final_.parent().map(|p| p.to_path_buf()) else {
        return Err("Não deu para achar a pasta temporária.".to_owned());
    };
    std::fs::create_dir_all(&pasta).map_err(|e| {
        format!(
            "Não deu para gravar na pasta temporária ({}).",
            crate::izidesk_operador_instala::causa(&e)
        )
    })?;
    let novo = final_.with_extension("novo");
    let conferido = baixa(oferta, &novo).and_then(|()| {
        if crate::izidesk_atualiza::sha256_do_arquivo(&novo) != oferta.sha256 {
            return Err("O arquivo baixado mudou no disco depois de conferido.".to_owned());
        }
        std::fs::rename(&novo, &final_).map_err(|e| {
            format!(
                "Não deu para guardar o pacote baixado ({}).",
                crate::izidesk_operador_instala::causa(&e)
            )
        })
    });
    if let Err(erro) = conferido {
        let _ = std::fs::remove_file(&novo);
        return Err(erro);
    }
    let mut a = andamento();
    // Auditoria (07/12/2026): um Cancelar que chegou durante a conferência vale (antes, ele
    // respondia "ok" e o pacote ficava pronto mesmo assim).
    if CANCELA.load(std::sync::atomic::Ordering::SeqCst) {
        *a = Andamento::PARADO;
        drop(a);
        let _ = std::fs::remove_dir_all(pasta_das_atualizacoes());
        return Err(CANCELADA.to_owned());
    }
    a.fase = "pronta";
    a.baixado = a.total;
    a.sha256 = oferta.sha256.clone();
    a.assinatura = oferta.assinatura.clone();
    crate::izidesk_diario::operador(&format!("atualização: a {} foi baixada e conferida", oferta.versao));
    Ok(())
}

/// Baixa a versão para `novo`, conferindo o tamanho e o SHA-256 no caminho.
#[tokio::main(flavor = "current_thread")]
async fn baixa(oferta: &Oferta, novo: &std::path::Path) -> Result<(), String> {
    use hbb_common::sha2::{Digest, Sha256};
    use std::io::Write;
    let Some(chave) = chave() else {
        return Err("Este programa foi compilado sem a chave do Operador.".to_owned());
    };
    let url = format!("{}/api/public/izidesk/v2/operator/baixar", plataforma());
    // HTTPS estrito: a chave nunca vai para um certificado inválido.
    let cliente = crate::hbbs_http::create_http_client_async_with_url_strict(&url)
        .await
        .map_err(|_| SEM_RESPOSTA.to_owned())?;
    // O número da instalação diz à Plataforma o Canal deste Operador (Estável ou Homologação).
    let mut corpo = json!({ "operatorKey": chave, "versao": oferta.versao });
    if let Some(numero) = crate::izidesk_operador_instala::numero_da_instalacao() {
        corpo["instalacao"] = json!(numero);
    }
    let envio = cliente
        .post(&url)
        .header("Content-Type", "application/json")
        .header("User-Agent", format!("IZIDESK-Operador/{}", versao()))
        .body(corpo.to_string())
        .send();
    let mut resposta = match tokio::time::timeout(PRAZO_SEM_DADOS, envio).await {
        Ok(Ok(r)) => r,
        _ => return Err(SEM_RESPOSTA.to_owned()),
    };
    let estado = resposta.status().as_u16();
    if estado != 200 {
        // A frase de recusa vem pronta da Plataforma (chave vencida, versão que saiu do Canal...).
        let texto = tokio::time::timeout(PRAZO_SEM_DADOS, resposta.text())
            .await
            .ok()
            .and_then(Result::ok)
            .unwrap_or_default();
        let frase = serde_json::from_str::<Value>(&texto)
            .ok()
            .and_then(|v| v["error"].as_str().map(|f| f.trim().to_owned()))
            .filter(|f| !f.is_empty());
        return Err(match frase {
            Some(frase) if (400..500).contains(&estado) => frase,
            _ => format!("A Plataforma recusou o download (código {estado})."),
        });
    }
    let gravar = |e: std::io::Error| {
        format!(
            "Não deu para gravar na pasta temporária ({}).",
            crate::izidesk_operador_instala::causa(&e)
        )
    };
    let mut arquivo = std::fs::File::create(novo).map_err(gravar)?;
    let mut hash = Sha256::new();
    let mut total: u64 = 0;
    loop {
        segue("baixando", total)?;
        let pedaco = match tokio::time::timeout(PRAZO_SEM_DADOS, resposta.chunk()).await {
            Ok(Ok(Some(pedaco))) => pedaco,
            Ok(Ok(None)) => break,
            Ok(Err(_)) => return Err("O download caiu. Tente de novo.".to_owned()),
            Err(_) => return Err("O download parou de receber dados. Tente de novo.".to_owned()),
        };
        total += pedaco.len() as u64;
        if total > oferta.bytes {
            return Err("O arquivo baixado é maior que o anunciado.".to_owned());
        }
        hash.update(&pedaco[..]);
        arquivo.write_all(&pedaco[..]).map_err(gravar)?;
    }
    arquivo.sync_all().map_err(gravar)?;
    drop(arquivo);
    segue("conferindo", total)?;
    if total != oferta.bytes {
        return Err("O download parou no meio. Tente de novo.".to_owned());
    }
    let obtido: String = hash
        .finalize()
        .iter()
        .map(|b| format!("{:02x}", b))
        .collect();
    if obtido != oferta.sha256 {
        return Err("O arquivo baixado não conferiu com o que está na Plataforma.".to_owned());
    }
    Ok(())
}

/// Depois de baixar e conferir: confere o pacote de novo, do disco, e o abre como administrador
/// (o Windows pede a permissão). Ele espera este programa fechar e instala. Devolve "ok",
/// "recusada" (o técnico não deu a permissão; o pacote continua pronto) ou o motivo.
pub fn instala_a_versao_nova() -> String {
    let (fase, versao, sha, assinatura) = {
        let a = andamento();
        (a.fase, a.versao.clone(), a.sha256.clone(), a.assinatura.clone())
    };
    if fase != "pronta" {
        return "A versão nova ainda não está pronta.".to_owned();
    }
    let pacote = pacote_baixado(&versao);
    if sha.is_empty() || crate::izidesk_atualiza::sha256_do_arquivo(&pacote) != sha {
        *andamento() = Andamento::PARADO;
        return "O pacote baixado mudou na pasta temporária. Clique em Atualizar de novo.".to_owned();
    }
    let resultado =
        crate::izidesk_operador_instala::instala_o_pacote_baixado(&pacote, &versao, &sha, &assinatura);
    if resultado == "ok" {
        crate::izidesk_diario::operador(&format!(
            "atualização: o Windows deu a permissão; o Operador instalado confere e instala a {versao}"
        ));
    }
    resultado
}

/// A marca da instalação ou da atualização, lida uma vez (o instalado mostra o aviso do canto, ou
/// o erro do que não deu certo). Sem atualização em curso, o pacote que ficou na pasta temporária
/// sai.
pub fn acabou_de_atualizar() -> String {
    let marca = crate::izidesk_operador_instala::le_a_marca();
    if andamento().fase.is_empty() && !crate::izidesk_operador_instala::ha_pedido_pendente() {
        let _ = std::fs::remove_dir_all(pasta_das_atualizacoes());
    }
    marca
}

/// O nome de uma sessão no aviso da atualização: o nome da Estação (e a pessoa, numa Estação com
/// mais de uma), ou o ID quando a Estação não veio pela Plataforma.
fn nome_da_sessao(motor: &str) -> String {
    let estacao = ESTACOES.lock().ok().and_then(|m| m.get(motor).cloned());
    let pessoa = PESSOAS
        .lock()
        .ok()
        .and_then(|p| p.get(motor).cloned())
        .filter(|p| !p.trim().is_empty());
    let nome = match estacao {
        Some((_, nome)) if !nome.trim().is_empty() => nome,
        Some((id, _)) if id.len() == 9 => {
            format!("Estação {} {} {}", &id[0..3], &id[3..6], &id[6..9])
        }
        _ => format!("Estação {motor}"),
    };
    match pessoa {
        Some(pessoa) => format!("{nome} · {pessoa}"),
        None => nome,
    }
}

/// As sessões abertas no programa inteiro (todas as janelas: controle, transferência de arquivos,
/// câmera, terminal), para o aviso da atualização. `{"sessoes":[{"nome","tipo","gravando"}]}`.
pub fn sessoes_abertas() -> String {
    #[cfg(feature = "flutter")]
    let lista: Vec<Value> = crate::flutter::sessions::izidesk_abertas()
        .into_iter()
        .map(|(motor, tipo, gravando)| {
            json!({ "nome": nome_da_sessao(&motor), "tipo": tipo, "gravando": gravando })
        })
        .collect();
    #[cfg(not(feature = "flutter"))]
    let lista: Vec<Value> = Vec::new();
    json!({ "sessoes": lista }).to_string()
}

/// Quem está on-line agora, entre as Estações da lista deste computador (IDs separados por vírgula).
/// Devolve `{"ok":true,"stations":[{"stationId":…,"online":…,"name":…}]}` ou `{"ok":false,…}`.
#[tokio::main(flavor = "current_thread")]
pub async fn situacao(ids: &str) -> String {
    adapta_a_escala_das_estacoes_ja_acessadas();
    let lista: Vec<String> = ids
        .split(',')
        .map(so_digitos)
        .filter(|id| id.len() == 9)
        .take(60)
        .collect();
    if lista.is_empty() {
        return json!({ "ok": true, "stations": [] }).to_string();
    }
    pergunta(
        "/api/public/izidesk/v2/operator/status",
        json!({ "stationIds": lista }),
    )
    .await
}
