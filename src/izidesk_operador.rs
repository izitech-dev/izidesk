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

// ---------------------------------------------------------------- a atualização do Operador
//
// O Operador se atualiza com um clique (amostra operador-atualiza-v1). A janela pergunta, ao
// abrir e a cada hora, qual é a versão Estável do Operador (`versao_nova`). Havendo uma mais nova,
// o cabeçalho mostra o botão Atualizar; o clique do técnico liga `comeca_atualizacao`, que baixa,
// confere (tamanho, SHA-256 e a assinatura da IZITECH, que cobre o número da versão) e troca o
// próprio arquivo (o pacote, no mesmo lugar e com o mesmo nome; o anterior fica ao lado como
// "<nome>.anterior.exe"). A janela acompanha por `situacao_da_atualizacao` e, no fim, chama
// `reabre`: um ajudante espera este programa fechar e abre a versão nova.

/// O caminho do pacote que a pessoa abriu (o empacotador passa o caminho dele ao programa).
const VARIAVEL_DO_PACOTE: &str = "IZIDESK_PACOTE";

fn numero_da_versao(versao: &str) -> u64 {
    versao
        .rsplit('.')
        .next()
        .and_then(|n| n.parse().ok())
        .unwrap_or(0)
}

/// A versão Estável do Operador, comparada com a deste computador. Devolve
/// `{"ok":true,"minha":…,"temNova":…,"estavel":{versao,bytes,notas}|null}` ou `{"ok":false,…}`.
#[tokio::main(flavor = "current_thread")]
pub async fn versao_nova() -> String {
    let minha = versao();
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
    let estavel = dados["estavel"]["versao"].as_str().unwrap_or_default().to_owned();
    let tem_nova = crate::izidesk_atualiza::eh_versao(&estavel)
        && numero_da_versao(&estavel) > numero_da_versao(&minha)
        && dados["estavel"]["sha256"].as_str().map_or(false, |s| s.len() == 64)
        && dados["estavel"]["assinatura"].as_str().map_or(false, |s| !s.is_empty());
    dados["minha"] = json!(minha);
    dados["temNova"] = json!(tem_nova);
    if let Some(oferta) = dados["estavel"].as_object() {
        if tem_nova {
            if let Ok(mut guardada) = OFERTA_DO_OPERADOR.lock() {
                *guardada = Some((
                    estavel.clone(),
                    oferta.get("bytes").and_then(Value::as_u64).unwrap_or(0),
                    oferta.get("sha256").and_then(Value::as_str).unwrap_or_default().to_lowercase(),
                    oferta.get("assinatura").and_then(Value::as_str).unwrap_or_default().to_owned(),
                ));
            }
        }
    }
    // A janela não precisa do SHA-256 nem da assinatura: ficam aqui.
    if let Some(o) = dados["estavel"].as_object_mut() {
        o.remove("sha256");
        o.remove("assinatura");
    }
    dados.to_string()
}

/// A Estável que a janela mostrou: versão, bytes, sha256, assinatura.
static OFERTA_DO_OPERADOR: std::sync::Mutex<Option<(String, u64, String, String)>> =
    std::sync::Mutex::new(None);

/// O andamento: fase ("", "baixando", "conferindo", "pronta", "erro"), baixado, total, erro.
static ANDAMENTO: std::sync::Mutex<(String, u64, u64, String)> =
    std::sync::Mutex::new((String::new(), 0, 0, String::new()));

/// O técnico clicou em Cancelar durante o download: nada é trocado.
static CANCELA: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
const CANCELADA: &str = "cancelada";

/// Cancela o download em andamento (o arquivo pela metade é apagado; o Operador não muda).
pub fn cancela_atualizacao() -> String {
    CANCELA.store(true, std::sync::atomic::Ordering::SeqCst);
    "ok".to_owned()
}

fn anda(fase: &str, baixado: u64, total: u64, erro: &str) {
    if let Ok(mut a) = ANDAMENTO.lock() {
        *a = (fase.to_owned(), baixado, total, erro.to_owned());
    }
}

/// `{"fase":…,"baixado":…,"total":…,"erro":…}`, para a janela acompanhar.
pub fn situacao_da_atualizacao() -> String {
    let (fase, baixado, total, erro) = ANDAMENTO
        .lock()
        .map(|a| a.clone())
        .unwrap_or_default();
    json!({ "fase": fase, "baixado": baixado, "total": total, "erro": erro }).to_string()
}

fn pacote() -> Option<std::path::PathBuf> {
    let caminho = std::path::PathBuf::from(std::env::var(VARIAVEL_DO_PACOTE).ok()?);
    let nome = caminho.file_name()?.to_string_lossy().to_lowercase();
    if caminho.is_file() && nome.ends_with(".exe") {
        Some(caminho)
    } else {
        None
    }
}

/// Começa a atualização (o clique do técnico). Devolve "ok" ou a frase do erro.
pub fn comeca_atualizacao() -> String {
    let fase = ANDAMENTO.lock().map(|a| a.0.clone()).unwrap_or_default();
    // Em andamento, ou já trocado (falta só reabrir): não começa outra.
    if fase == "baixando" || fase == "conferindo" || fase == "pronta" {
        return "ok".to_owned();
    }
    let Some(oferta) = OFERTA_DO_OPERADOR.lock().ok().and_then(|o| o.clone()) else {
        return "Não há versão nova do IZIDESK Operador agora.".to_owned();
    };
    CANCELA.store(false, std::sync::atomic::Ordering::SeqCst);
    anda("baixando", 0, oferta.1, "");
    std::thread::spawn(move || {
        if let Err(erro) = baixa_e_troca(&oferta.0, oferta.1, &oferta.2, &oferta.3) {
            if erro == CANCELADA {
                crate::izidesk_diario::operador(&format!(
                    "atualização para a {}: cancelada pelo técnico",
                    oferta.0
                ));
                anda("", 0, 0, "");
            } else {
                crate::izidesk_diario::operador(&format!("atualização para a {}: {erro}", oferta.0));
                anda("erro", 0, oferta.1, &erro);
            }
        }
    });
    "ok".to_owned()
}

fn baixa_e_troca(versao_nova: &str, bytes: u64, sha256: &str, assinatura: &str) -> Result<(), String> {
    use hbb_common::sha2::{Digest, Sha256};
    use std::io::{Read, Write};
    let Some(pacote) = pacote() else {
        return Err("Não deu para achar o arquivo do Operador. Baixe a versão nova pela Plataforma.".to_owned());
    };
    let Some(pasta) = pacote.parent().map(|p| p.to_path_buf()) else {
        return Err("Não deu para achar a pasta do Operador.".to_owned());
    };
    // A pasta deixa gravar? (Arquivos de Programas sem permissão, por exemplo, não deixa.)
    let teste = pasta.join(".izidesk-operador-teste");
    if std::fs::write(&teste, b"ok").is_err() {
        return Err(format!(
            "A pasta do Operador não deixa gravar ({}). Nada foi trocado.",
            pasta.display()
        ));
    }
    std::fs::remove_file(&teste).ok();
    let Some(chave) = chave() else {
        return Err("Este programa foi compilado sem a chave do Operador.".to_owned());
    };
    if !crate::izidesk_atualiza::assinatura_confere("operador", versao_nova, sha256, assinatura) {
        return Err("A assinatura da versão nova não confere. Nada foi trocado.".to_owned());
    }

    // Baixa ao lado do pacote, com outro nome.
    let stem = pacote
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "IZIDESK-Operador".to_owned());
    let novo = pasta.join(format!("{stem}.novo"));
    let url = format!("{}/api/public/izidesk/v2/operator/baixar", plataforma());
    let cliente = crate::hbbs_http::create_http_client_with_url_strict(&url)
        .map_err(|_| SEM_RESPOSTA.to_owned())?;
    let mut resposta = cliente
        .post(&url)
        .header("Content-Type", "application/json")
        .header("User-Agent", format!("IZIDESK-Operador/{}", versao()))
        .body(json!({ "operatorKey": chave, "versao": versao_nova }).to_string())
        .send()
        .map_err(|_| SEM_RESPOSTA.to_owned())?;
    if resposta.status().as_u16() != 200 {
        return Err(format!(
            "A Plataforma recusou o download ({}). Nada foi trocado.",
            resposta.status().as_u16()
        ));
    }
    let resultado = (|| -> Result<(), String> {
        let mut arquivo = std::fs::File::create(&novo)
            .map_err(|e| format!("Não deu para gravar na pasta do Operador: {e}"))?;
        let mut hash = Sha256::new();
        let mut total: u64 = 0;
        let mut buf = vec![0u8; 64 * 1024];
        loop {
            if CANCELA.load(std::sync::atomic::Ordering::SeqCst) {
                return Err(CANCELADA.to_owned());
            }
            let n = resposta
                .read(&mut buf)
                .map_err(|_| "O download caiu. Tente de novo.".to_owned())?;
            if n == 0 {
                break;
            }
            total += n as u64;
            if total > bytes {
                return Err("O arquivo baixado é maior que o anunciado. Nada foi trocado.".to_owned());
            }
            hash.update(&buf[..n]);
            arquivo
                .write_all(&buf[..n])
                .map_err(|e| format!("Não deu para gravar na pasta do Operador: {e}"))?;
            anda("baixando", total, bytes, "");
        }
        arquivo.flush().ok();
        drop(arquivo);
        anda("conferindo", total, bytes, "");
        if total != bytes {
            return Err("O download parou no meio. Tente de novo.".to_owned());
        }
        let obtido: String = hash
            .finalize()
            .iter()
            .map(|b| format!("{:02x}", b))
            .collect();
        if obtido != sha256 {
            return Err("O arquivo baixado não conferiu com o que está na Plataforma. Nada foi trocado.".to_owned());
        }
        Ok(())
    })();
    if let Err(erro) = resultado {
        std::fs::remove_file(&novo).ok();
        return Err(erro);
    }

    // A troca: o atual vira "<nome>.anterior.exe" e o novo toma o lugar (mesmo nome, mesmo atalho).
    let anterior = pasta.join(format!("{stem}.anterior.exe"));
    std::fs::remove_file(&anterior).ok();
    if let Err(e) = std::fs::rename(&pacote, &anterior) {
        std::fs::remove_file(&novo).ok();
        return Err(format!("Não deu para trocar o arquivo do Operador: {e}. Nada foi trocado."));
    }
    if let Err(e) = std::fs::rename(&novo, &pacote) {
        std::fs::rename(&anterior, &pacote).ok();
        std::fs::remove_file(&novo).ok();
        return Err(format!("Não deu para trocar o arquivo do Operador: {e}. Nada foi trocado."));
    }
    // A versão nova mostra "Operador atualizado" quando abrir.
    let marca = hbb_common::config::Config::path("izidesk-operador-atualizado");
    std::fs::write(&marca, versao_nova).ok();
    crate::izidesk_diario::operador(&format!(
        "atualização: a {versao_nova} tomou o lugar da {} (a anterior ficou em {})",
        versao(),
        anterior.display()
    ));
    anda("pronta", bytes, bytes, "");
    Ok(())
}

/// Depois da troca: um ajudante espera este programa fechar e abre a versão nova. A janela fecha
/// logo depois de chamar (é ela que encerra as sessões abertas).
pub fn reabre() -> String {
    use std::os::windows::process::CommandExt;
    let Some(pacote) = pacote() else {
        return "Não deu para achar o arquivo do Operador.".to_owned();
    };
    let caminho = pacote.to_string_lossy().replace('\'', "''");
    let script = format!(
        "Wait-Process -Id {} -Timeout 60 -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500; Start-Process -FilePath '{caminho}'",
        std::process::id()
    );
    let utf16: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
    let codificado = crate::common::encode64(utf16);
    match std::process::Command::new("powershell.exe")
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-WindowStyle",
            "Hidden",
            "-EncodedCommand",
            codificado.as_str(),
        ])
        .creation_flags(0x0800_0000 | 0x0000_0008) // CREATE_NO_WINDOW | DETACHED_PROCESS
        .spawn()
    {
        Ok(_) => "ok".to_owned(),
        Err(e) => format!("Não deu para abrir a versão nova: {e}"),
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
