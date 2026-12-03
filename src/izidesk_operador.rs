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
const VERSAO_PADRAO: &str = "2.0";
const SEM_RESPOSTA: &str = "A Plataforma não respondeu. Confira a internet e tente de novo.";

fn valor_da_compilacao(valor: Option<&'static str>) -> Option<&'static str> {
    valor.map(str::trim).filter(|v| !v.is_empty())
}

fn plataforma() -> &'static str {
    valor_da_compilacao(option_env!("IZIDESK_PLATFORM_URL")).unwrap_or(PLATAFORMA_PADRAO)
}

fn versao() -> &'static str {
    valor_da_compilacao(option_env!("IZIDESK_VERSION")).unwrap_or(VERSAO_PADRAO)
}

fn chave() -> Option<&'static str> {
    valor_da_compilacao(option_env!("IZIDESK_OPERATOR_KEY"))
}

fn falha(mensagem: &str) -> String {
    json!({ "ok": false, "erro": mensagem }).to_string()
}

async fn pergunta(caminho: &str, mut corpo: Value) -> String {
    let Some(chave) = chave() else {
        return falha("Este programa foi compilado sem a chave do Operador.");
    };
    corpo["operatorKey"] = json!(chave);
    let url = format!("{}{}", plataforma(), caminho);
    let cabecalho = format!("User-Agent: IZIDESK-Operador/{}", versao());
    match crate::common::post_request_with_status(url, corpo.to_string(), &cabecalho).await {
        Ok((estado, texto)) => {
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
