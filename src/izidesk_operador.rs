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
// O Operador se atualiza com um clique (amostra operador-atualiza-v1). A janela pergunta, ao
// abrir e a cada hora, qual é a versão Estável do Operador (`versao_nova`). Havendo uma mais nova,
// o cabeçalho mostra o botão Atualizar; o clique do técnico liga `comeca_atualizacao`, que baixa,
// confere (tamanho, SHA-256 e a assinatura da IZITECH, que cobre o número da versão) e troca o
// próprio arquivo (o pacote, no mesmo lugar e com o mesmo nome; uma cópia do atual fica ao lado
// como "<nome>.anterior.exe"). A janela acompanha por `situacao_da_atualizacao` e, no fim, chama
// `reabre`: o pacote novo abre com "--izidesk-espera <pid>", espera este programa fechar e só
// então se descompacta (libs/portable).
//
// O que a auditoria de 06/12/2026 deixou como regra:
// - o Cancelar do técnico e cada passo do trabalho passam pela mesma trava (ANDAMENTO): ou o
//   passo vê o Cancelar, ou o Cancelar chega tarde ("tarde") e a troca segue até o fim;
// - um trabalho por vez (VEZ): o segundo espera o primeiro apagar o que deixou pela metade;
// - a janela manda a versão que mostrou, e só ela é baixada;
// - o arquivo é conferido de novo, do disco, antes da troca;
// - o pacote atual só sai do lugar quando o novo toma o lugar dele, de uma vez: o caminho do
//   atalho nunca fica sem arquivo;
// - a frase do erro é só o motivo; a janela completa ("Nada foi trocado...") quando `intacto`.

/// O caminho do pacote que a pessoa abriu (o empacotador passa o caminho dele ao programa).
const VARIAVEL_DO_PACOTE: &str = "IZIDESK_PACOTE";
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

/// A Estável que a janela mostrou por último. O SHA-256 e a assinatura ficam aqui: a janela não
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
    /// "", "baixando", "conferindo", "trocando", "pronta" ou "erro".
    fase: &'static str,
    versao: String,
    baixado: u64,
    total: u64,
    erro: String,
    /// A troca pode ter deixado o arquivo do Operador diferente do que era: a janela não diz
    /// "Nada foi trocado".
    mexeu: bool,
}

impl Andamento {
    const PARADO: Andamento = Andamento {
        fase: "",
        versao: String::new(),
        baixado: 0,
        total: 0,
        erro: String::new(),
        mexeu: false,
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

fn pacote() -> Option<std::path::PathBuf> {
    let caminho = std::path::PathBuf::from(std::env::var_os(VARIAVEL_DO_PACOTE)?);
    let nome = caminho.file_name()?.to_string_lossy().to_lowercase();
    (caminho.is_absolute() && caminho.is_file() && nome.ends_with(".exe")).then_some(caminho)
}

/// A versão Estável do Operador, comparada com a deste computador. Devolve
/// `{"ok":true,"minha":…,"temNova":…,"estavel":{versao,bytes,notas}|null}` ou `{"ok":false,…}`.
#[tokio::main(flavor = "current_thread")]
pub async fn versao_nova() -> String {
    let minha = versao();
    // Aberto sem o pacote (o programa descompactado, direto): não há arquivo para trocar.
    if pacote().is_none() {
        static AVISO: std::sync::Once = std::sync::Once::new();
        AVISO.call_once(|| {
            log::info!(
                "IZIDESK Operador: aberto sem o pacote; a atualização com um clique fica desligada"
            );
        });
        if let Ok(mut guardada) = OFERTA_DO_OPERADOR.lock() {
            *guardada = None;
        }
        return json!({ "ok": true, "minha": minha, "temNova": false, "estavel": null })
            .to_string();
    }
    let resposta = pergunta(
        "/api/public/izidesk/v2/operator/versao",
        if crate::izidesk_atualiza::eh_versao(&minha) {
            json!({ "versao": minha })
        } else {
            json!({})
        },
    )
    .await;
    let Ok(mut dados) = serde_json::from_str::<Value>(&resposta) else {
        return falha(SEM_RESPOSTA);
    };
    if dados["ok"].as_bool() != Some(true) {
        return resposta;
    }
    let oferta = Oferta {
        versao: dados["estavel"]["versao"].as_str().unwrap_or_default().trim().to_owned(),
        bytes: dados["estavel"]["bytes"].as_u64().unwrap_or(0),
        sha256: dados["estavel"]["sha256"]
            .as_str()
            .unwrap_or_default()
            .trim()
            .to_lowercase(),
        assinatura: dados["estavel"]["assinatura"]
            .as_str()
            .unwrap_or_default()
            .trim()
            .to_owned(),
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
    dados["minha"] = json!(minha);
    dados["temNova"] = json!(tem_nova);
    if let Some(o) = dados["estavel"].as_object_mut() {
        o.remove("sha256");
        o.remove("assinatura");
    }
    dados.to_string()
}

/// Cancela o download em andamento (o arquivo pela metade é apagado; o Operador não muda).
/// Devolve "tarde" quando a troca já começou: ela segue até o fim.
pub fn cancela_atualizacao() -> String {
    let a = andamento();
    match a.fase {
        "baixando" | "conferindo" => {
            CANCELA.store(true, std::sync::atomic::Ordering::SeqCst);
            "ok".to_owned()
        }
        "trocando" | "pronta" => "tarde".to_owned(),
        _ => "ok".to_owned(),
    }
}

/// `{"fase","versao","baixado","total","erro","intacto"}`, para a janela acompanhar.
pub fn situacao_da_atualizacao() -> String {
    let a = andamento();
    // A janela não separa a troca da conferência.
    let fase = if a.fase == "trocando" { "conferindo" } else { a.fase };
    json!({
        "fase": fase,
        "versao": a.versao,
        "baixado": a.baixado,
        "total": a.total,
        "erro": a.erro,
        "intacto": !a.mexeu,
    })
    .to_string()
}

/// Começa a atualização para a versão que a janela mostrou (o clique do técnico). Devolve "ok"
/// ou o motivo de não começar.
pub fn comeca_atualizacao(versao_mostrada: &str) -> String {
    let versao_mostrada = versao_mostrada.trim();
    let guardada = OFERTA_DO_OPERADOR.lock().ok().and_then(|o| o.clone());
    let oferta = {
        let mut a = andamento();
        if matches!(a.fase, "baixando" | "conferindo" | "trocando" | "pronta") {
            if a.versao != versao_mostrada {
                return format!("Já há uma atualização para a {} em andamento.", a.versao);
            }
            // A mesma: segue. Um Cancelar que o trabalho ainda não viu deixa de valer.
            CANCELA.store(false, std::sync::atomic::Ordering::SeqCst);
            return "ok".to_owned();
        }
        let oferta = match guardada {
            Some(o) if o.versao == versao_mostrada => o,
            Some(o) => {
                return format!(
                    "A versão Estável mudou na Plataforma (agora é a {}). Feche esta janela e clique em Atualizar de novo.",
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
        match baixa_e_troca(&oferta) {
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

fn baixa_e_troca(oferta: &Oferta) -> Result<(), String> {
    let Some(pacote) = pacote() else {
        return Err("Não deu para achar o arquivo do Operador.".to_owned());
    };
    let Some(pasta) = pacote.parent().map(|p| p.to_path_buf()) else {
        return Err("Não deu para achar a pasta do Operador.".to_owned());
    };
    if !crate::izidesk_atualiza::assinatura_confere(
        "operador",
        &oferta.versao,
        &oferta.sha256,
        &oferta.assinatura,
    ) {
        return Err("A assinatura da versão nova não confere.".to_owned());
    }
    // A pasta deixa gravar? (Arquivos de Programas sem permissão, por exemplo, não deixa.)
    let teste = pasta.join(format!(".izidesk-operador-teste-{}", std::process::id()));
    if std::fs::write(&teste, b"ok").is_err() {
        return Err(
            "A pasta onde o Operador está não deixa gravar. Mova o arquivo para uma pasta sua (a Área de Trabalho, por exemplo)."
                .to_owned(),
        );
    }
    std::fs::remove_file(&teste).ok();

    let stem = pacote
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "IZIDESK-Operador".to_owned());
    let novo = pasta.join(format!("{stem}.novo"));
    // A sobra de uma tentativa que caiu no meio.
    std::fs::remove_file(&novo).ok();
    let conferido = baixa(oferta, &novo).and_then(|()| {
        // De novo, do disco: o que vai tomar o lugar é exatamente o que foi conferido.
        if crate::izidesk_atualiza::sha256_do_arquivo(&novo) != oferta.sha256 {
            return Err("O arquivo baixado mudou no disco antes da troca.".to_owned());
        }
        // Daqui em diante o Cancelar chega tarde.
        segue("trocando", oferta.bytes)
    });
    if let Err(erro) = conferido {
        std::fs::remove_file(&novo).ok();
        return Err(erro);
    }
    troca(&pacote, &pasta, &stem, &novo, oferta)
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
    let envio = cliente
        .post(&url)
        .header("Content-Type", "application/json")
        .header("User-Agent", format!("IZIDESK-Operador/{}", versao()))
        .body(json!({ "operatorKey": chave, "versao": oferta.versao }).to_string())
        .send();
    let mut resposta = match tokio::time::timeout(PRAZO_SEM_DADOS, envio).await {
        Ok(Ok(r)) => r,
        _ => return Err(SEM_RESPOSTA.to_owned()),
    };
    let estado = resposta.status().as_u16();
    if estado != 200 {
        // A frase de recusa vem pronta da Plataforma (chave vencida, versão que saiu da Estável...).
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
    let mut arquivo = std::fs::File::create(novo)
        .map_err(|e| format!("Não deu para gravar na pasta do Operador ({e})."))?;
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
        arquivo
            .write_all(&pedaco[..])
            .map_err(|e| format!("Não deu para gravar na pasta do Operador ({e})."))?;
    }
    arquivo
        .sync_all()
        .map_err(|e| format!("Não deu para gravar na pasta do Operador ({e})."))?;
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

/// A troca: uma cópia do atual fica ao lado ("<nome>.anterior.exe") e o novo toma o lugar do
/// pacote de uma vez (o Windows troca o arquivo inteiro ou nada). O empacotador não fica aberto
/// depois de descompactar, então o pacote está livre.
fn troca(
    pacote: &std::path::Path,
    pasta: &std::path::Path,
    stem: &str,
    novo: &std::path::Path,
    oferta: &Oferta,
) -> Result<(), String> {
    use crate::izidesk_atualiza::sha256_do_arquivo;
    let anterior = pasta.join(format!("{stem}.anterior.exe"));
    std::fs::remove_file(&anterior).ok();
    if let Err(e) = std::fs::copy(pacote, &anterior) {
        std::fs::remove_file(novo).ok();
        return Err(format!("Não deu para guardar uma cópia da versão atual ({e})."));
    }
    let digital_de_antes = sha256_do_arquivo(&anterior);
    if digital_de_antes.is_empty() || sha256_do_arquivo(pacote) != digital_de_antes {
        std::fs::remove_file(novo).ok();
        return Err("A cópia da versão atual não conferiu.".to_owned());
    }
    // Um antivírus lendo o pacote segura a troca por instantes: até 5 tentativas.
    let mut falhou = None;
    for tentativa in 0..5 {
        match std::fs::rename(novo, pacote) {
            Ok(()) => {
                falhou = None;
                break;
            }
            Err(e) => {
                falhou = Some(e);
                if tentativa < 4 {
                    std::thread::sleep(std::time::Duration::from_secs(1));
                }
            }
        }
    }
    if let Some(e) = falhou {
        std::fs::remove_file(novo).ok();
        // A troca não aconteceu: o pacote tem de ser o de antes. Confere pela impressão digital.
        if sha256_do_arquivo(pacote) == digital_de_antes {
            return Err(format!("Não deu para trocar o arquivo do Operador ({e})."));
        }
        return Err(volta(pacote, &anterior, &digital_de_antes, "A troca do arquivo não deu certo"));
    }
    if sha256_do_arquivo(pacote) != oferta.sha256 {
        return Err(volta(pacote, &anterior, &digital_de_antes, "O arquivo trocado não conferiu"));
    }
    // A versão nova mostra "Operador atualizado" quando abrir.
    let marca = hbb_common::config::Config::path("izidesk-operador-atualizado");
    std::fs::write(&marca, &oferta.versao).ok();
    crate::izidesk_diario::operador(&format!(
        "atualização: a {} tomou o lugar da {} (a cópia da anterior ficou ao lado, {stem}.anterior.exe)",
        oferta.versao,
        versao()
    ));
    let mut a = andamento();
    a.fase = "pronta";
    a.baixado = a.total;
    Ok(())
}

/// Devolve a cópia da versão de antes ao lugar do pacote e confere. Devolve a frase do erro e,
/// se nem a volta conferiu, marca que o arquivo pode ter mudado.
fn volta(
    pacote: &std::path::Path,
    anterior: &std::path::Path,
    digital_de_antes: &str,
    motivo: &str,
) -> String {
    use crate::izidesk_atualiza::sha256_do_arquivo;
    let mut voltou = false;
    for tentativa in 0..3 {
        if std::fs::copy(anterior, pacote).is_ok() && sha256_do_arquivo(pacote) == digital_de_antes {
            voltou = true;
            break;
        }
        if tentativa < 2 {
            std::thread::sleep(std::time::Duration::from_secs(1));
        }
    }
    if voltou {
        return format!("{motivo}; a versão de antes voltou ao lugar.");
    }
    andamento().mexeu = true;
    let nome = anterior
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_default();
    format!(
        "{motivo} e a versão de antes não voltou sozinha. Abra o Operador pela cópia {nome}, na mesma pasta, e fale com a IZITECH."
    )
}

/// Depois da troca: abre o pacote novo com "--izidesk-espera <pid>". Ele espera este programa
/// fechar (até 60 s) e só então se descompacta e abre. A janela fecha logo depois de chamar (é ela
/// que encerra as sessões abertas).
pub fn reabre() -> String {
    use std::os::windows::process::CommandExt;
    if andamento().fase != "pronta" {
        return "A versão nova ainda não está pronta.".to_owned();
    }
    let Some(pacote) = pacote() else {
        return "Não deu para achar o arquivo do Operador. A versão nova já está no lugar: feche o Operador e abra de novo pelo atalho.".to_owned();
    };
    match std::process::Command::new(&pacote)
        .arg("--izidesk-espera")
        .arg(std::process::id().to_string())
        // O pacote novo diz de novo quem ele é ao programa que abrir.
        .env_remove(VARIAVEL_DO_PACOTE)
        .creation_flags(0x0000_0008) // DETACHED_PROCESS: segue vivo depois que este fecha
        .spawn()
    {
        Ok(_) => {
            crate::izidesk_diario::operador("atualização: o pacote novo abriu e espera este fechar");
            "ok".to_owned()
        }
        Err(e) => format!(
            "Não deu para abrir a versão nova ({e}). Ela já está no lugar: feche o Operador e abra de novo pelo atalho."
        ),
    }
}

/// A versão nova acabou de abrir depois da atualização: devolve o número uma vez (para o aviso
/// "Operador atualizado") e apaga a marca.
pub fn acabou_de_atualizar() -> String {
    let marca = hbb_common::config::Config::path("izidesk-operador-atualizado");
    let lida = std::fs::read_to_string(&marca).unwrap_or_default();
    if lida.is_empty() {
        return String::new();
    }
    std::fs::remove_file(&marca).ok();
    let minha = versao();
    if lida.trim() == minha {
        minha
    } else {
        String::new()
    }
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
