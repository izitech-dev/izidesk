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

/// O acesso de uma Estação, pelo ID de 9 dígitos. Devolve um JSON:
/// `{"ok":true,"engineId":…,"password":…,"name":…}` ou `{"ok":false,"erro":"frase para a tela"}`.
#[tokio::main(flavor = "current_thread")]
pub async fn conectar(id_da_estacao: &str) -> String {
    let id = so_digitos(id_da_estacao);
    if id.len() != 9 {
        return falha("O ID tem nove dígitos.");
    }
    pergunta(
        "/api/public/izidesk/v2/operator/connect",
        json!({ "stationId": id }),
    )
    .await
}

/// Quem está on-line agora, entre as Estações da lista deste computador (IDs separados por vírgula).
/// Devolve `{"ok":true,"stations":[{"stationId":…,"online":…,"name":…}]}` ou `{"ok":false,…}`.
#[tokio::main(flavor = "current_thread")]
pub async fn situacao(ids: &str) -> String {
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
