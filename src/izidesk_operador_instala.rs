//! IZIDESK Operador instalado (07/12/2026, amostras aprovadas operador-instalado-v1 e canal-2.0-v6).
//!
//! O Operador continua abrindo portátil e ganha a opção de ser INSTALADO num lugar fixo,
//! `C:\Program Files\IZIDESK-Operador`, para todos os usuários do computador. Só o instalado se
//! atualiza, e é o lugar fixo que vai deixar a Plataforma abri-lo (pelo agente do operador).
//!
//! - Instalar (o portátil): a janela pede a permissão do Windows (UAC) para o PACOTE baixado (o
//!   arquivo que o técnico abriu), com `--izidesk-instala-pacote`. Ele descompacta direto em
//!   `IZIDESK-Operador.atualizacao` (pasta de administrador) e abre o programa de lá com
//!   `--izidesk-instala-operador`, que copia a pasta para `IZIDESK-Operador.novo`, troca pela pasta
//!   final (a de antes vira `.anterior` e sai), registra a desinstalação e o endereço no Windows e
//!   cria os atalhos, contando o andamento no registro do Windows (só administrador grava ali). A
//!   janela acompanha o pacote até o fim e, quando ele termina, abre o instalado e fecha.
//! - Atualizar (o instalado): a janela baixa o pacote novo para a pasta temporária e confere. Quem
//!   pede a permissão é o PRÓPRIO Operador instalado (`--izidesk-aplica-operador`), que mora numa
//!   pasta só de administradores: ele espera a janela fechar, copia o pacote para
//!   `IZIDESK-Operador.atualizacao`, confere de novo o SHA-256 e a assinatura ali, descompacta ali
//!   mesmo, e o programa novo instala do mesmo jeito. Nada roda como administrador a partir de uma
//!   pasta que o usuário consegue mudar. No fim, o instalado abre com a conta do técnico (pelo
//!   Explorer) e mostra o resultado, que fica no registro com o número do pedido.
//! - Desinstalar (Aplicativos instalados do Windows): tira atalhos, chaves e a pasta. As
//!   configurações de cada técnico ficam.
//! - O portátil aberto num computador que já tem o instalado abre o instalado (uma versão só),
//!   desde que o instalado seja igual ou mais novo e esteja inteiro. Se não, segue o portátil, e o
//!   Instalar dele atualiza o instalado.
//!
//! Sem serviço do Windows, sem bandeja, sem abrir com o Windows: o Operador só conecta para fora.
//!
//! A auditoria de 07/12/2026 deixou como regra: o processo de administrador nunca grava num
//! caminho que veio de quem não é administrador; as pastas do Windows vêm da API, não do ambiente;
//! a pasta que se renomeia ou apaga é conferida (só a do Operador, direto em Arquivos de Programas);
//! uma instalação por vez; e o motivo de um erro vai em português.

use crate::platform::windows::{
    izidesk_eleva, izidesk_pasta, izidesk_trava_da_instalacao, IzideskElevacao, IzideskPasta,
    IzideskProcesso,
};
use hbb_common::{
    config::Config,
    log,
    serde_json::{self, json, Value},
};
use std::{
    os::windows::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::{Duration, Instant},
};
use winreg::{enums::*, RegKey};

pub const ARG_INSTALA: &str = "--izidesk-instala-operador";
pub const ARG_APLICA: &str = "--izidesk-aplica-operador";
pub const ARG_DESINSTALA: &str = "--izidesk-desinstala-operador";
pub const ARG_ESPERA: &str = "--izidesk-espera";
/// O empacotador só descompacta na pasta dada e sai (código 0: deu certo).
const ARG_EXTRAI: &str = "--izidesk-extrai";
/// O empacotador, como administrador, descompacta na pasta `.atualizacao` (que ele mesmo calcula)
/// e passa a vez para o programa de dentro instalar, esperando-o terminar.
const ARG_INSTALA_PACOTE: &str = "--izidesk-instala-pacote";
/// O caminho do pacote que abriu este programa (o empacotador o passa ao programa de dentro).
const VARIAVEL_DO_PACOTE: &str = "IZIDESK_PACOTE";

const APP: &str = "IZIDESK-Operador";
const NOME_EXIBIDO: &str = "IZIDESK Operador";
const EDITOR: &str = "IZITECH";
const CHAVE_DE_DESINSTALAR: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\IZIDESK-Operador";
const CHAVE_DO_ENDERECO: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\IZIDESK-Operador.exe";
/// O número da instalação (o Canal de cada Operador na Plataforma), as escolhas de atalho, o
/// andamento da instalação e o resultado da atualização.
const CHAVE_DA_IZITECH: &str = r"SOFTWARE\IZITECH\IZIDESK-Operador";
const NOME_DO_ATALHO: &str = "IZIDESK Operador.lnk";
/// A marca que o portátil deixa ao instalar (na conta do técnico): "instalado:<versão>".
pub const MARCA: &str = "izidesk-operador-atualizado";
/// O número do pedido de atualização que este técnico fez: o resultado no registro traz o mesmo.
const PEDIDO: &str = "izidesk-operador-pedido";
/// O pedido vale por este tempo; passou, a atualização não chegou ao fim (e ninguém vai contar).
const VALIDADE_DO_PEDIDO: Duration = Duration::from_secs(15 * 60);
/// Aberto pelo portátil: o instalado nunca devolve para o portátil (sem laço).
const VARIAVEL_DO_PORTATIL: &str = "IZIDESK_DO_PORTATIL";
/// Sem estes, o instalado não abre: o portátil segue (o antivírus pode ter levado um deles).
const ARQUIVOS_ESSENCIAIS: [&str; 3] = ["librustdesk.dll", "flutter_windows.dll", "data"];
/// O mesmo teto da Estação: nenhum Operador chega perto disso.
const TAMANHO_MAXIMO: u64 = 300 * 1024 * 1024;
const CREATE_NO_WINDOW: u32 = 0x0800_0000;
const DETACHED_PROCESS: u32 = 0x0000_0008;
/// Uma pasta de trabalho de pedido (`.atualizacao\<pedido>`) mais velha que isto não está em uso:
/// nenhum pedido dura tanto (a janela desiste em 5 minutos).
const PEDIDO_ESQUECIDO: Duration = Duration::from_secs(60 * 60);

// ---------------------------------------------------------------- o motivo em português

/// A causa de um erro do Windows em português (o texto do sistema viria em inglês, com
/// "(os error N)").
pub(crate) fn causa(erro: &std::io::Error) -> String {
    match erro.raw_os_error() {
        Some(2) | Some(3) => "arquivo não encontrado".to_owned(),
        Some(5) => "acesso negado".to_owned(),
        Some(32) | Some(33) => "arquivo em uso".to_owned(),
        Some(39) | Some(112) => "disco cheio".to_owned(),
        Some(225) | Some(226) => "o antivírus bloqueou um arquivo".to_owned(),
        Some(n) => format!("código {n} do Windows"),
        // os erros que este módulo mesmo cria já vêm em português
        None => erro.to_string(),
    }
}

// ---------------------------------------------------------------- onde fica

fn pasta_do_sistema() -> PathBuf {
    izidesk_pasta(IzideskPasta::Sistema).unwrap_or_else(|_| PathBuf::from(r"C:\Windows\System32"))
}

fn pasta_do_windows() -> PathBuf {
    pasta_do_sistema()
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from(r"C:\Windows"))
}

/// A pasta e o programa instalados: `<Arquivos de Programas>\IZIDESK-Operador`, pela API do
/// Windows. Antes vinham da busca do motor, que também olha a chave do instalador de outro
/// programa (um RustDesk antigo, por exemplo) e poderia apontar para a pasta dele.
fn pasta_e_exe() -> Option<(PathBuf, PathBuf)> {
    let pasta = izidesk_pasta(IzideskPasta::ProgramFiles).ok()?.join(APP);
    let exe = pasta.join(format!("{APP}.exe"));
    Some((pasta, exe))
}

/// As pastas vizinhas da instalação: `IZIDESK-Operador.novo`, `.anterior` e `.atualizacao`.
fn vizinha(pasta: &Path, sufixo: &str) -> PathBuf {
    pasta.with_file_name(format!("{APP}.{sufixo}"))
}

fn texto_do_caminho(p: &Path) -> String {
    p.to_string_lossy().trim_end_matches('\\').to_lowercase()
}

fn mesmo_caminho(a: &Path, b: &Path) -> bool {
    if texto_do_caminho(a) == texto_do_caminho(b) {
        return true;
    }
    match (std::fs::canonicalize(a), std::fs::canonicalize(b)) {
        (Ok(x), Ok(y)) => texto_do_caminho(&x) == texto_do_caminho(&y),
        _ => false,
    }
}

/// Uma pasta que vai ser renomeada, esvaziada ou apagada: só a do Operador (ou uma vizinha dela),
/// direto em Arquivos de Programas.
fn confere_a_pasta(pasta: &Path) -> Result<(), String> {
    let programas = izidesk_pasta(IzideskPasta::ProgramFiles)
        .map_err(|_| "Não deu para achar a pasta Arquivos de Programas.".to_owned())?;
    let pai_certo = pasta.parent().map_or(false, |pai| mesmo_caminho(pai, &programas));
    let nome_certo = pasta
        .file_name()
        .map(|n| n.to_string_lossy().to_lowercase())
        .map_or(false, |n| n == APP.to_lowercase() || n.starts_with(&format!("{}.", APP.to_lowercase())));
    if pai_certo && nome_certo {
        Ok(())
    } else {
        Err("A pasta de instalação do IZIDESK Operador não é a esperada.".to_owned())
    }
}

/// A chave de desinstalação do Operador (só a dele).
fn chave_de_desinstalar() -> Option<RegKey> {
    RegKey::predef(HKEY_LOCAL_MACHINE)
        .open_subkey_with_flags(CHAVE_DE_DESINSTALAR, KEY_READ | KEY_WOW64_64KEY)
        .ok()
}

fn chave_da_izitech() -> Option<RegKey> {
    RegKey::predef(HKEY_LOCAL_MACHINE)
        .open_subkey_with_flags(CHAVE_DA_IZITECH, KEY_READ | KEY_WOW64_64KEY)
        .ok()
}

/// Para gravar (só o processo de administrador).
fn chave_da_izitech_para_gravar() -> std::io::Result<RegKey> {
    RegKey::predef(HKEY_LOCAL_MACHINE)
        .create_subkey_with_flags(CHAVE_DA_IZITECH, KEY_ALL_ACCESS | KEY_WOW64_64KEY)
        .map(|(chave, _)| chave)
}

/// Há um Operador instalado neste computador: registrado pelo instalador na pasta certa, e o
/// programa está lá.
pub fn ha_instalado() -> bool {
    if !hbb_common::config::is_outgoing_only() {
        return false;
    }
    let Some((pasta, exe)) = pasta_e_exe() else {
        return false;
    };
    let registrada: String = chave_de_desinstalar()
        .and_then(|c| c.get_value("InstallLocation").ok())
        .unwrap_or_default();
    !registrada.trim().is_empty() && mesmo_caminho(Path::new(registrada.trim()), &pasta) && exe.is_file()
}

/// Este processo é o Operador instalado.
pub fn este_e_o_instalado() -> bool {
    let Some((_, exe)) = pasta_e_exe() else {
        return false;
    };
    ha_instalado()
        && std::env::current_exe()
            .map(|atual| mesmo_caminho(&atual, &exe))
            .unwrap_or(false)
}

/// "instalado" ou "portatil", para a janela (o Instalar só no portátil; o Atualizar só no instalado).
pub fn modo() -> &'static str {
    if este_e_o_instalado() {
        "instalado"
    } else {
        "portatil"
    }
}

/// A compilação e a versão do instalado, gravadas pelo instalador.
fn compilacao_instalada() -> u32 {
    chave_de_desinstalar()
        .and_then(|c| c.get_value::<String, _>("IzideskCompilacao").ok())
        .and_then(|t| t.trim().parse().ok())
        .unwrap_or(0)
}

fn versao_instalada() -> String {
    chave_de_desinstalar()
        .and_then(|c| c.get_value::<String, _>("DisplayVersion").ok())
        .unwrap_or_default()
}

/// O número desta instalação (32 dígitos hexadecimais), gravado na instalação.
pub fn numero_da_instalacao() -> Option<String> {
    let numero: String = chave_da_izitech()?.get_value("Instalacao").ok()?;
    eh_numero(&numero).then(|| numero.to_lowercase())
}

/// 32 dígitos hexadecimais (o número da instalação, o número de um pedido).
fn eh_numero(texto: &str) -> bool {
    texto.len() == 32 && texto.chars().all(|c| c.is_ascii_hexdigit())
}

fn numero_novo() -> String {
    uuid::Uuid::new_v4().simple().to_string()
}

/// O nome do computador e a conta do Windows, para a Plataforma mostrar quem é.
pub fn computador_e_usuario() -> (String, String) {
    let computador = std::env::var("COMPUTERNAME").unwrap_or_default().trim().to_uppercase();
    let usuario = std::env::var("USERNAME").unwrap_or_default().trim().to_owned();
    (computador, usuario)
}

// ---------------------------------------------------------------- o portátil abre o instalado

/// O portátil aberto num computador que já tem o Operador instalado: abre o instalado e sai
/// (decisão do dono, 07/12/2026: uma versão só por computador). Devolve true se abriu.
///
/// Auditoria (07/12/2026): sem saída, um instalado quebrado (o antivírus levou um arquivo) ou
/// parado no tempo (a chave do Operador venceu, o endereço da Plataforma mudou) deixaria o técnico
/// sem Operador. Por isso só abre o instalado igual ou mais novo e inteiro, e confere se ele subiu;
/// se não, segue o portátil (e o Instalar do portátil atualiza o instalado).
pub fn abre_o_instalado_se_houver() -> bool {
    if !hbb_common::config::is_outgoing_only()
        || std::env::var_os(VARIAVEL_DO_PORTATIL).is_some()
        || !ha_instalado()
        || este_e_o_instalado()
    {
        return false;
    }
    let Some((pasta, exe)) = pasta_e_exe() else {
        return false;
    };
    let minha = crate::izidesk::compilacao();
    let instalada = compilacao_instalada();
    if instalada < minha {
        crate::izidesk_diario::operador(&format!(
            "o portátil ({}) é mais novo que o instalado ({}): segue o portátil",
            crate::izidesk::versao_completa(),
            versao_instalada()
        ));
        return false;
    }
    if let Some(falta) = ARQUIVOS_ESSENCIAIS.iter().find(|a| !pasta.join(a).exists()) {
        crate::izidesk_diario::operador(&format!("o instalado está sem o {falta}: segue o portátil"));
        return false;
    }
    let mut filho = match Command::new(&exe)
        .env(VARIAVEL_DO_PORTATIL, "1")
        .current_dir(&pasta)
        .spawn()
    {
        Ok(f) => f,
        Err(e) => {
            crate::izidesk_diario::operador(&format!("o instalado não abriu ({}): segue o portátil", causa(&e)));
            return false;
        }
    };
    // Um instalado quebrado fecha na hora: três segundos bastam para saber. Quando já há um
    // Operador aberto, o runner do instalado o traz para a frente e sai com 1: isso não é quebra.
    let inicio = Instant::now();
    while inicio.elapsed() < Duration::from_secs(3) {
        match filho.try_wait() {
            Ok(Some(saida))
                if !saida.success() && !crate::platform::windows::izidesk_janela_do_programa_aberta() =>
            {
                crate::izidesk_diario::operador(&format!(
                    "o instalado fechou sozinho ao abrir (código {}): segue o portátil",
                    saida.code().unwrap_or(-1)
                ));
                return false;
            }
            // fechou e há um Operador aberto: ele veio para a frente
            Ok(Some(_)) => break,
            Ok(None) => std::thread::sleep(Duration::from_millis(100)),
            Err(_) => break,
        }
    }
    log::info!("IZIDESK Operador: há um Operador instalado; abrindo o instalado");
    crate::izidesk_diario::operador("o portátil abriu o Operador instalado");
    true
}

// ---------------------------------------------------------------- esperar um processo fechar

/// Espera o processo `pid` fechar, até `prazo`. Devolve false se ele seguir vivo.
pub fn espera_o_processo(pid: u32, prazo: Duration) -> bool {
    use winapi::um::{handleapi::CloseHandle, processthreadsapi::OpenProcess, synchapi::WaitForSingleObject};
    const SYNCHRONIZE: u32 = 0x0010_0000;
    const WAIT_TIMEOUT: u32 = 0x0000_0102;
    if pid == 0 || pid == std::process::id() {
        return true;
    }
    unsafe {
        let processo = OpenProcess(SYNCHRONIZE, 0, pid);
        if processo.is_null() {
            const ERROR_INVALID_PARAMETER: i32 = 87;
            if std::io::Error::last_os_error().raw_os_error() == Some(ERROR_INVALID_PARAMETER) {
                // não existe mais
                return true;
            }
            // Existe, mas não deixa abrir (é de outra conta: o administrador que deu a
            // permissão não é o técnico). Espera pela lista de processos.
            let inicio = Instant::now();
            while crate::platform::windows::izidesk_processo_existe(pid) {
                if inicio.elapsed() > prazo {
                    return false;
                }
                std::thread::sleep(Duration::from_millis(300));
            }
            return true;
        }
        let ms = prazo.as_millis().min(u32::MAX as u128) as u32;
        let resultado = WaitForSingleObject(processo, ms);
        CloseHandle(processo);
        resultado != WAIT_TIMEOUT
    }
}

/// `--izidesk-espera <pid>` no programa de dentro: espera o Operador anterior fechar antes de
/// abrir (o portátil que acabou de instalar, por exemplo). Tira os dois argumentos.
pub fn trata_a_espera(args: &mut Vec<String>) {
    if args.first().map(String::as_str) != Some(ARG_ESPERA) {
        return;
    }
    let pid = args.get(1).and_then(|p| p.trim().parse::<u32>().ok()).unwrap_or(0);
    let fim = args.len().min(2);
    args.drain(..fim);
    if !espera_o_processo(pid, Duration::from_secs(60)) {
        log::warn!("IZIDESK Operador: o Operador anterior ({pid}) não fechou em 60 s");
    }
}

// ---------------------------------------------------------------- o que o processo elevado conta

// O processo de administrador conta o andamento e o resultado no registro (HKLM, que só
// administrador grava e todos leem), com o número do pedido que a janela gerou. Antes, gravava em
// caminhos que vinham na linha de comando: quem não é administrador poderia apontar para um
// arquivo do sistema e fazê-lo ser sobrescrito.

fn escreve_andamento(pedido: &str, passo: u32, fase: &str, erro: &str) {
    if let Ok(chave) = chave_da_izitech_para_gravar() {
        let texto = json!({ "pedido": pedido, "passo": passo, "fase": fase, "erro": erro }).to_string();
        let _ = chave.set_value("Andamento", &texto);
    }
}

fn le_andamento(pedido: &str) -> Option<Value> {
    let texto: String = chave_da_izitech()?.get_value("Andamento").ok()?;
    let valor: Value = serde_json::from_str(&texto).ok()?;
    (valor["pedido"] == pedido).then_some(valor)
}

fn grava_resultado(pedido: &str, tipo: &str, versao: &str, motivo: &str) {
    if let Ok(chave) = chave_da_izitech_para_gravar() {
        let texto = json!({ "pedido": pedido, "tipo": tipo, "versao": versao, "motivo": motivo }).to_string();
        let _ = chave.set_value("Resultado", &texto);
    }
}

/// A marca na conta do técnico (gravada por ele mesmo, nunca pelo processo de administrador).
fn marca(caminho: &Path, texto: &str) {
    if let Some(pai) = caminho.parent() {
        let _ = std::fs::create_dir_all(pai);
    }
    let _ = std::fs::write(caminho, texto.as_bytes());
}

/// As opções que a janela passa ao processo elevado: `area=1;menu=1;atualiza=0`.
fn opcoes(texto: &str) -> std::collections::HashMap<String, String> {
    texto
        .split(';')
        .filter_map(|par| par.split_once('='))
        .map(|(k, v)| (k.trim().to_owned(), v.trim().to_owned()))
        .collect()
}

/// O processo de administrador trabalha a partir da pasta do sistema: a pasta de trabalho herdada
/// (a do programa instalado, quando ele foi aberto pelo atalho) seguraria a pasta que vai ser trocada.
fn vai_para_a_pasta_do_sistema() {
    let _ = std::env::set_current_dir(pasta_do_sistema());
}

fn eh_administrador() -> bool {
    crate::platform::is_elevated(None).unwrap_or(false)
}

// ---------------------------------------------------------------- a instalação (o processo elevado)

/// `--izidesk-instala-operador <pid> <pedido> <opções>`: roda como administrador. Instala a partir
/// da pasta deste programa (a `.atualizacao`, onde o pacote descompactou: na instalação pelo
/// portátil e na atualização).
pub fn instala_pelo_argumento(args: &[String]) {
    vai_para_a_pasta_do_sistema();
    let pid = args.get(1).and_then(|p| p.trim().parse::<u32>().ok()).unwrap_or(0);
    let pedido = args.get(2).map(|p| p.trim().to_lowercase()).filter(|p| eh_numero(p));
    let opcoes = opcoes(args.get(3).map(String::as_str).unwrap_or(""));
    let atualiza = opcoes.get("atualiza").map(String::as_str) == Some("1");
    let versao = crate::izidesk::versao_completa();
    let origem = std::env::current_exe()
        .ok()
        .and_then(|e| e.parent().map(Path::to_path_buf));
    let anda = |passo: u32, fase: &str, erro: &str| {
        if let Some(p) = &pedido {
            escreve_andamento(p, passo, fase, erro);
        }
    };
    crate::izidesk_diario::operador(&format!(
        "instalação: {} a {versao}",
        if atualiza { "atualizando para" } else { "instalando" }
    ));
    anda(1, "instalando", "");

    let resultado = (|| -> Result<(), String> {
        if !eh_administrador() {
            return Err("O programa não recebeu a permissão de administrador.".to_owned());
        }
        let _vez = izidesk_trava_da_instalacao(120_000).ok_or_else(|| {
            "Outra instalação do IZIDESK Operador está em andamento neste computador.".to_owned()
        })?;
        tira_pedidos_esquecidos(origem.as_deref().and_then(pasta_do_pedido).as_deref());
        // Na atualização, espera quem preparou a versão nova fechar (ele roda da pasta instalada).
        // Na instalação pelo portátil, não: a janela que pediu continua aberta, acompanhando.
        if atualiza && !espera_o_processo(pid, Duration::from_secs(60)) {
            return Err("O IZIDESK Operador anterior não fechou a tempo.".to_owned());
        }
        // A versão que veio é a que foi pedida e conferida pela assinatura (nunca outra no lugar).
        if let Some(pedida) = opcoes.get("versao").filter(|v| !v.is_empty()) {
            if numero_da_versao(pedida) != crate::izidesk::compilacao() {
                return Err(format!(
                    "O pacote trouxe a versão {versao}, e não a {pedida} que foi pedida."
                ));
            }
        }
        // Um pacote mais velho não troca o instalado mais novo (a mesma versão pode: conserta).
        if !atualiza && ha_instalado() && compilacao_instalada() > crate::izidesk::compilacao() {
            return Err(format!(
                "O IZIDESK Operador instalado já está na versão {}, mais nova que esta.",
                versao_instalada()
            ));
        }
        let (pasta, exe) = pasta_e_exe().ok_or("Não deu para achar a pasta Arquivos de Programas.")?;
        confere_a_pasta(&pasta)?;
        devolve_a_anterior_se_faltar(&pasta);
        let origem = origem.clone().ok_or("Não deu para achar a pasta do programa.")?;
        // A origem é a pasta de administrador em que o pacote descompactou, a deste pedido
        // (`.atualizacao\<pedido>\programa`, com o meta.toml): nunca uma pasta que o usuário
        // consegue mudar, nem a de outro pedido.
        if pasta_do_pedido(&origem).is_none() || !origem.join("meta.toml").is_file() {
            return Err("A instalação só copia a versão descompactada pelo pacote baixado. Abra o IZIDESK Operador pelo arquivo baixado e tente de novo.".to_owned());
        }
        // Na atualização, os atalhos seguem a escolha da instalação (quem tirou um, não ganha de volta).
        let (area, menu) = if atualiza {
            atalhos_escolhidos()
        } else {
            (
                opcoes.get("area").map(String::as_str) != Some("0"),
                opcoes.get("menu").map(String::as_str) != Some("0"),
            )
        };
        anda(2, "instalando", "");
        copia_e_troca(&origem, &pasta)?;
        anda(3, "instalando", "");
        // Daqui em diante a versão nova já está no lugar: uma falha no registro não desfaz nada.
        if let Err(motivo) = registra(&pasta, &exe, &versao, area, menu) {
            crate::izidesk_diario::operador(&format!("instalação: {motivo}"));
        }
        cria_os_atalhos(&exe, area, menu);
        Ok(())
    })();

    let exe = pasta_e_exe().map(|(_, exe)| exe).filter(|e| e.is_file());
    match resultado {
        Ok(()) => {
            crate::izidesk_diario::operador(&format!("instalação: a {versao} está instalada"));
            if atualiza {
                if let Some(p) = &pedido {
                    grava_resultado(p, "atualizado", &versao, "");
                }
                if let Some(exe) = &exe {
                    abre_com_a_conta_do_tecnico(exe);
                }
            }
            anda(4, "pronto", "");
        }
        Err(motivo) => {
            crate::izidesk_diario::operador(&format!("instalação da {versao}: {motivo}"));
            if atualiza {
                // Nada foi trocado: o instalado de antes abre e conta o que houve.
                if let Some(p) = &pedido {
                    grava_resultado(p, "falhou", &versao, &motivo);
                }
                if let Some(exe) = &exe {
                    abre_com_a_conta_do_tecnico(exe);
                }
            }
            anda(1, "erro", &motivo);
        }
    }
    // Descompactado na pasta do pedido (a atualização, e a instalação pelo pacote), este programa
    // roda de lá: ela sai depois que ele fechar, e a `.atualizacao` também, se ficar vazia.
    if let Some(do_pedido) = origem.as_deref().and_then(pasta_do_pedido) {
        let de_cima: Vec<PathBuf> = do_pedido.parent().map(Path::to_path_buf).into_iter().collect();
        apaga_depois_que_eu_fechar(&[do_pedido], &de_cima, false);
    }
}

/// A pasta de trabalho de um pedido: `<Arquivos de Programas>\IZIDESK-Operador.atualizacao\<pedido>`.
/// Cada instalação ou atualização mexe só na sua: duas ao mesmo tempo (dois técnicos) não se
/// apagam uma à outra.
fn pasta_de_trabalho(pedido: &str) -> Option<PathBuf> {
    let (pasta, _) = pasta_e_exe()?;
    let area = vizinha(&pasta, "atualizacao");
    (eh_numero(pedido) && confere_a_pasta(&area).is_ok()).then(|| area.join(pedido.to_lowercase()))
}

/// As pastas de trabalho de pedidos antigos, que uma limpeza anterior não tirou (o 2.0.0.33
/// deixava a da atualização inteira: o PowerShell da limpeza não subia). Saem com a vez da
/// instalação. A deste pedido [meu] e as recentes (outro pedido em andamento) ficam.
fn tira_pedidos_esquecidos(meu: Option<&Path>) {
    let Some((pasta, _)) = pasta_e_exe() else {
        return;
    };
    let area = vizinha(&pasta, "atualizacao");
    if confere_a_pasta(&area).is_err() {
        return;
    }
    let Ok(lista) = std::fs::read_dir(&area) else {
        return;
    };
    for item in lista.flatten() {
        let caminho = item.path();
        if !eh_numero(&item.file_name().to_string_lossy()) || meu.is_some_and(|m| mesmo_caminho(m, &caminho)) {
            continue;
        }
        // Só pasta de verdade (nunca um atalho de pasta, que levaria a outro lugar).
        let Ok(dados) = std::fs::symlink_metadata(&caminho) else {
            continue;
        };
        if !dados.is_dir() || dados.file_type().is_symlink() {
            continue;
        }
        let idade = dados
            .created()
            .or_else(|_| dados.modified())
            .ok()
            .and_then(|quando| quando.elapsed().ok());
        if idade.is_some_and(|i| i > PEDIDO_ESQUECIDO) && std::fs::remove_dir_all(&caminho).is_ok() {
            crate::izidesk_diario::operador("instalação: saiu a pasta de trabalho de uma atualização anterior");
        }
    }
}

/// A pasta do pedido de onde este programa roda, se ele roda de `.atualizacao\<pedido>\programa`.
fn pasta_do_pedido(origem: &Path) -> Option<PathBuf> {
    let do_pedido = origem.parent()?;
    let pedido = do_pedido.file_name()?.to_string_lossy().to_lowercase();
    let esperada = pasta_de_trabalho(&pedido)?;
    let nome = origem.file_name()?.to_string_lossy().to_lowercase();
    (nome == "programa" && mesmo_caminho(do_pedido, &esperada)).then_some(esperada)
}

/// O último número de uma versão 2.0.0.N (a compilação).
fn numero_da_versao(versao: &str) -> u32 {
    versao
        .trim()
        .rsplit('.')
        .next()
        .and_then(|n| n.parse().ok())
        .unwrap_or(0)
}

/// `--izidesk-aplica-operador <pid> <pedido> <versão> <sha256> <assinatura> <pacote>`: roda como
/// administrador, a partir do Operador INSTALADO (uma pasta que só administrador muda). Espera a
/// janela fechar, traz o pacote baixado para a pasta `.atualizacao`, confere ali o SHA-256 e a
/// assinatura da IZITECH, descompacta ali mesmo e passa a vez para o programa novo, que instala.
/// Uma falha aqui deixa o resultado (para o instalado de antes mostrar) e reabre o instalado.
pub fn aplica_pelo_argumento(args: &[String]) {
    vai_para_a_pasta_do_sistema();
    let pid = args.get(1).and_then(|p| p.trim().parse::<u32>().ok()).unwrap_or(0);
    let Some(pedido) = args.get(2).map(|p| p.trim().to_lowercase()).filter(|p| eh_numero(p)) else {
        return;
    };
    let versao = args.get(3).map(|v| v.trim().to_owned()).unwrap_or_default();
    let sha = args.get(4).map(|v| v.trim().to_lowercase()).unwrap_or_default();
    let assinatura = args.get(5).map(|v| v.trim().to_owned()).unwrap_or_default();
    let pacote = args.get(6).map(PathBuf::from).filter(|p| p.is_absolute());
    let minha = crate::izidesk::versao_completa();
    crate::izidesk_diario::operador(&format!("atualização: o Windows deu a permissão; preparando a {versao}"));

    let resultado = (|| -> Result<(), String> {
        // Antes de tudo, a janela fecha: reaberto com ela ainda aberta, o instalado só a traria
        // para a frente, e ela se fecharia logo depois, deixando o técnico sem Operador.
        if !espera_o_processo(pid, Duration::from_secs(60)) {
            return Err("O IZIDESK Operador não fechou a tempo.".to_owned());
        }
        if !eh_administrador() {
            return Err("O programa não recebeu a permissão de administrador.".to_owned());
        }
        if !este_e_o_instalado() {
            return Err("A atualização só roda a partir do IZIDESK Operador instalado.".to_owned());
        }
        let _vez = izidesk_trava_da_instalacao(120_000).ok_or_else(|| {
            "Outra instalação do IZIDESK Operador está em andamento neste computador.".to_owned()
        })?;
        // O Operador só sobe de versão (uma versão velha, mesmo assinada, não entra no lugar).
        if numero_da_versao(&versao) <= crate::izidesk::compilacao() {
            return Err(format!("A versão {versao} não é mais nova que a instalada ({minha})."));
        }
        let confere = crate::izidesk_atualiza::eh_versao(&versao)
            && sha.len() == 64
            && sha.chars().all(|c| c.is_ascii_hexdigit())
            && crate::izidesk_atualiza::assinatura_confere("operador", &versao, &sha, &assinatura);
        if !confere {
            return Err("A assinatura da versão nova não confere.".to_owned());
        }
        let pacote = pacote.ok_or("O pacote da versão nova não foi encontrado.")?;
        let tamanho = std::fs::metadata(&pacote)
            .map(|m| m.len())
            .map_err(|_| "O pacote da versão nova não foi encontrado.".to_owned())?;
        if tamanho == 0 || tamanho > TAMANHO_MAXIMO {
            return Err("O pacote da versão nova tem um tamanho inválido.".to_owned());
        }
        // A pasta de trabalho deste pedido: só ela é criada e apagada aqui.
        let area = pasta_de_trabalho(&pedido).ok_or("Não deu para achar a pasta Arquivos de Programas.")?;
        let _ = std::fs::remove_dir_all(&area);
        let copia = area.join("pacote").join(format!("{APP}.exe"));
        if let Some(pai) = copia.parent() {
            std::fs::create_dir_all(pai)
                .map_err(|e| format!("Não deu para preparar a pasta da atualização ({}).", causa(&e)))?;
        }
        std::fs::copy(&pacote, &copia)
            .map_err(|e| format!("Não deu para copiar o pacote da versão nova ({}).", causa(&e)))?;
        // Conferido de novo, já na pasta de administrador: daqui ninguém mais troca o arquivo.
        if crate::izidesk_atualiza::sha256_do_arquivo(&copia) != sha {
            return Err("O pacote da versão nova mudou antes da instalação. Clique em Atualizar de novo.".to_owned());
        }
        let programa = area.join("programa");
        let saida = Command::new(&copia)
            .arg(ARG_EXTRAI)
            .arg(&programa)
            .current_dir(pasta_do_sistema())
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .output()
            .map_err(|e| format!("O pacote da versão nova não abriu ({}).", causa(&e)))?;
        if !saida.status.success() {
            let texto = String::from_utf8_lossy(&saida.stderr);
            let motivo = texto
                .lines()
                .find_map(|linha| linha.strip_prefix("IZIDESK-MOTIVO: "))
                .map(|m| m.trim().to_owned())
                .filter(|m| !m.is_empty());
            return Err(motivo.unwrap_or_else(|| {
                format!(
                    "A versão nova não foi descompactada (código {}).",
                    saida.status.code().unwrap_or(-1)
                )
            }));
        }
        let novo = programa.join(format!("{APP}.exe"));
        if !novo.is_file() {
            return Err("A versão nova não foi descompactada por inteiro.".to_owned());
        }
        Command::new(&novo)
            .arg(ARG_INSTALA)
            .arg(std::process::id().to_string())
            .arg(&pedido)
            .arg(format!("atualiza=1;versao={versao}"))
            .current_dir(pasta_do_sistema())
            .creation_flags(DETACHED_PROCESS)
            .spawn()
            .map_err(|e| format!("A versão nova não abriu ({}).", causa(&e)))?;
        Ok(())
    })();

    match resultado {
        Ok(()) => crate::izidesk_diario::operador(&format!(
            "atualização: a {versao} foi conferida e descompactada; ela se instala agora"
        )),
        Err(motivo) => {
            crate::izidesk_diario::operador(&format!("atualização para a {versao}: {motivo}"));
            grava_resultado(&pedido, "falhou", &minha, &motivo);
            // O que ficou pela metade na pasta deste pedido sai (o pacote e o descompactado), e a
            // `.atualizacao` também, se ficar vazia. As de outros pedidos não são tocadas.
            if let Some(area) = pasta_de_trabalho(&pedido) {
                let _ = std::fs::remove_dir_all(&area);
                if let Some(de_cima) = area.parent() {
                    let _ = std::fs::remove_dir(de_cima);
                }
            }
            if let Some((_, exe)) = pasta_e_exe().filter(|(_, exe)| exe.is_file()) {
                abre_com_a_conta_do_tecnico(&exe);
            }
        }
    }
}

/// Renomeia com paciência: o antivírus examina os arquivos recém-copiados e os segura por uns
/// segundos.
fn renomeia(de: &Path, para: &Path) -> std::io::Result<()> {
    let mut ultimo = None;
    for tentativa in 0..10 {
        match std::fs::rename(de, para) {
            Ok(()) => return Ok(()),
            Err(e) => ultimo = Some(e),
        }
        if tentativa < 9 {
            std::thread::sleep(Duration::from_secs(1));
        }
    }
    Err(ultimo.unwrap_or_else(|| std::io::Error::new(std::io::ErrorKind::Other, "falha ao renomear")))
}

/// Uma troca que parou no meio (o computador desligou, por exemplo) deixou só a `.anterior`: ela
/// volta ao lugar antes de qualquer coisa.
fn devolve_a_anterior_se_faltar(pasta: &Path) {
    let anterior = vizinha(pasta, "anterior");
    if !pasta.exists() && anterior.exists() {
        match renomeia(&anterior, pasta) {
            Ok(()) => crate::izidesk_diario::operador("instalação: a pasta anterior voltou ao lugar"),
            Err(e) => crate::izidesk_diario::operador(&format!(
                "instalação: a pasta anterior não voltou ao lugar ({})",
                causa(&e)
            )),
        }
    }
}

/// Copia a pasta do programa para `<pasta>.novo` e troca pela pasta final de uma vez: a de antes
/// vira `<pasta>.anterior` e sai. Nada fica pela metade na pasta final.
fn copia_e_troca(origem: &Path, pasta: &Path) -> Result<(), String> {
    let novo = vizinha(pasta, "novo");
    let anterior = vizinha(pasta, "anterior");
    if mesmo_caminho(origem, pasta) {
        return Err("O programa já está na pasta de instalação.".to_owned());
    }
    let _ = std::fs::remove_dir_all(&novo);
    if let Err(e) = copia_pasta(origem, &novo) {
        let _ = std::fs::remove_dir_all(&novo);
        return Err(format!("Não deu para copiar os arquivos ({}).", causa(&e)));
    }
    if pasta.exists() {
        let _ = std::fs::remove_dir_all(&anterior);
        if renomeia(pasta, &anterior).is_err() {
            let _ = std::fs::remove_dir_all(&novo);
            return Err("Algum arquivo do IZIDESK Operador instalado está em uso (ele pode estar aberto em outra conta do Windows neste computador). Feche-o e tente de novo.".to_owned());
        }
    }
    if let Err(e) = renomeia(&novo, pasta) {
        // devolve a de antes ao lugar
        let _ = renomeia(&anterior, pasta);
        let _ = std::fs::remove_dir_all(&novo);
        return Err(format!("Não deu para pôr a versão nova no lugar ({}).", causa(&e)));
    }
    let _ = std::fs::remove_dir_all(&anterior);
    Ok(())
}

/// Copia a pasta inteira e confere o tamanho de cada arquivo copiado. Atalhos de pasta (junções e
/// links) ficam de fora: nada de fora da pasta entra em Arquivos de Programas.
fn copia_pasta(origem: &Path, destino: &Path) -> std::io::Result<()> {
    std::fs::create_dir_all(destino)?;
    for entrada in std::fs::read_dir(origem)? {
        let entrada = entrada?;
        let tipo = entrada.file_type()?;
        let alvo = destino.join(entrada.file_name());
        if tipo.is_symlink() {
            continue;
        }
        if tipo.is_dir() {
            copia_pasta(&entrada.path(), &alvo)?;
        } else {
            let copiados = std::fs::copy(entrada.path(), &alvo)?;
            if copiados != entrada.metadata()?.len() {
                return Err(std::io::Error::new(std::io::ErrorKind::Other, "arquivo copiado pela metade"));
            }
        }
    }
    Ok(())
}

fn tamanho_em_kb(pasta: &Path) -> u32 {
    fn soma(p: &Path) -> u64 {
        std::fs::read_dir(p)
            .map(|lista| {
                lista
                    .flatten()
                    .map(|e| match e.file_type() {
                        Ok(t) if t.is_dir() => soma(&e.path()),
                        _ => e.metadata().map(|m| m.len()).unwrap_or(0),
                    })
                    .sum()
            })
            .unwrap_or(0)
    }
    (soma(pasta) / 1024).min(u32::MAX as u64) as u32
}

/// A desinstalação em Configurações › Aplicativos, o endereço fixo (App Paths, que o agente do
/// operador lê, na visão de 64 bits do registro), o número da instalação (um só, para sempre:
/// reinstalar mantém o Canal) e a escolha dos atalhos.
fn registra(pasta: &Path, exe: &Path, versao: &str, area: bool, menu: bool) -> Result<(), String> {
    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    let erro = |e: std::io::Error| format!("Não deu para registrar no Windows ({}).", causa(&e));
    let exe_txt = exe.to_string_lossy().to_string();
    let pasta_txt = pasta.to_string_lossy().to_string();
    let flags = KEY_ALL_ACCESS | KEY_WOW64_64KEY;

    let (chave, _) = hklm.create_subkey_with_flags(CHAVE_DE_DESINSTALAR, flags).map_err(erro)?;
    chave.set_value("DisplayName", &NOME_EXIBIDO).map_err(erro)?;
    chave.set_value("DisplayVersion", &versao).map_err(erro)?;
    chave.set_value("Publisher", &EDITOR).map_err(erro)?;
    chave.set_value("InstallLocation", &pasta_txt).map_err(erro)?;
    chave.set_value("DisplayIcon", &format!("{exe_txt},0")).map_err(erro)?;
    chave
        .set_value("UninstallString", &format!("\"{exe_txt}\" {ARG_DESINSTALA}"))
        .map_err(erro)?;
    chave.set_value("NoModify", &1u32).map_err(erro)?;
    chave.set_value("NoRepair", &1u32).map_err(erro)?;
    chave.set_value("EstimatedSize", &tamanho_em_kb(pasta)).map_err(erro)?;
    chave
        .set_value("IzideskCompilacao", &crate::izidesk::compilacao().to_string())
        .map_err(erro)?;

    let (endereco, _) = hklm.create_subkey_with_flags(CHAVE_DO_ENDERECO, flags).map_err(erro)?;
    endereco.set_value("", &exe_txt).map_err(erro)?;
    endereco.set_value("Path", &pasta_txt).map_err(erro)?;

    let izitech = chave_da_izitech_para_gravar().map_err(erro)?;
    let atual: String = izitech.get_value("Instalacao").unwrap_or_default();
    if !eh_numero(&atual) {
        izitech.set_value("Instalacao", &numero_novo()).map_err(erro)?;
    }
    izitech.set_value("Pasta", &pasta_txt).map_err(erro)?;
    izitech.set_value("AtalhoArea", &u32::from(area)).map_err(erro)?;
    izitech.set_value("AtalhoMenu", &u32::from(menu)).map_err(erro)?;
    Ok(())
}

fn atalho_da_area() -> Option<PathBuf> {
    izidesk_pasta(IzideskPasta::AreaDeTrabalhoPublica)
        .ok()
        .map(|p| p.join(NOME_DO_ATALHO))
}

fn atalho_do_menu() -> Option<PathBuf> {
    izidesk_pasta(IzideskPasta::MenuIniciarComum)
        .ok()
        .map(|p| p.join(NOME_DO_ATALHO))
}

/// A escolha dos atalhos feita na instalação. Sem ela (instalado antes de guardar a escolha), vale
/// o que existe hoje.
fn atalhos_escolhidos() -> (bool, bool) {
    let chave = chave_da_izitech();
    let le = |nome: &str, atalho: Option<PathBuf>| {
        chave
            .as_ref()
            .and_then(|c| c.get_value::<u32, _>(nome).ok())
            .map(|v| v != 0)
            .unwrap_or_else(|| atalho.map_or(true, |a| a.exists()))
    };
    (le("AtalhoArea", atalho_da_area()), le("AtalhoMenu", atalho_do_menu()))
}

/// Os atalhos "IZIDESK Operador" na Área de Trabalho e no menu Iniciar de todos os usuários. Um
/// atalho que não deu certo não desfaz a instalação: o programa já está no lugar.
fn cria_os_atalhos(exe: &Path, area: bool, menu: bool) {
    let exe_txt = exe.to_string_lossy().to_string();
    let bytes = match crate::platform::windows::izidesk_atalho_em_bytes(&exe_txt, None, Some(exe_txt.as_str())) {
        Ok(b) => b,
        Err(e) => {
            log::warn!("IZIDESK Operador: o atalho não foi montado: {e}");
            return;
        }
    };
    for (quer, lugar) in [(area, atalho_da_area()), (menu, atalho_do_menu())] {
        let Some(lugar) = lugar else { continue };
        if quer {
            if let Err(e) = std::fs::write(&lugar, &bytes) {
                log::warn!("IZIDESK Operador: o atalho {} não foi criado: {e}", lugar.display());
            }
        } else {
            let _ = std::fs::remove_file(&lugar);
        }
    }
}

/// Abre o instalado com a conta de quem está no computador, nunca como administrador: pelo
/// Explorer (o da pasta do Windows), que roda com a conta do técnico.
fn abre_com_a_conta_do_tecnico(exe: &Path) {
    if let Err(e) = Command::new(pasta_do_windows().join("explorer.exe"))
        .arg(exe)
        .current_dir(pasta_do_sistema())
        .spawn()
    {
        log::error!("IZIDESK Operador: o instalado não abriu depois da instalação: {e}");
    }
}

/// Um comando do PowerShell do sistema (pelo caminho inteiro), sem janela. [espera]: espera ele
/// terminar. Sem espera, ele continua depois que este programa fecha (é para isso que serve).
///
/// NUNCA `DETACHED_PROCESS` aqui (Teste 10, 07/12/2026): o PowerShell aberto sem console sai na
/// hora, com código 0 e sem rodar nada. Medido num Windows Server; foi por isso que a atualização
/// deixou a `.atualizacao` inteira. Só `CREATE_NO_WINDOW`: um console escondido, e o processo
/// segue vivo depois que o pai fecha (também medido).
fn roda_powershell(script: &str, espera: bool) {
    let utf16: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
    let mut comando = Command::new(pasta_do_sistema().join(r"WindowsPowerShell\v1.0\powershell.exe"));
    comando
        .args(["-NoProfile", "-NonInteractive", "-EncodedCommand"])
        .arg(crate::common::encode64(utf16))
        .current_dir(pasta_do_sistema())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .creation_flags(CREATE_NO_WINDOW);
    if espera {
        let _ = comando.status();
    } else if let Err(e) = comando.spawn() {
        crate::izidesk_diario::operador(&format!("limpeza: o PowerShell não abriu ({})", causa(&e)));
    }
}

fn entre_aspas_simples(p: &Path) -> String {
    format!("'{}'", p.to_string_lossy().replace('\'', "''"))
}

/// As pastas saem depois que este processo fechar (ele roda de dentro de uma delas); as [vazias]
/// saem só se ficarem vazias. [desinstalando]: a pasta do Operador sai com a vez da instalação
/// (o arquivo da trava) e só se ele continuar desinstalado, para não apagar uma instalação nova
/// feita nesses segundos.
fn apaga_depois_que_eu_fechar(pastas: &[PathBuf], vazias: &[PathBuf], desinstalando: bool) {
    if pastas.is_empty() {
        return;
    }
    let lista = pastas.iter().map(|p| entre_aspas_simples(p)).collect::<Vec<_>>().join(",");
    let mut apaga = format!("Remove-Item -LiteralPath {lista} -Recurse -Force -ErrorAction SilentlyContinue");
    for vazia in vazias {
        // a exclusão sem "recursiva" do .NET falha numa pasta com algo dentro
        apaga.push_str(&format!(
            "; try {{ [IO.Directory]::Delete({}, $false) }} catch {{}}",
            entre_aspas_simples(vazia)
        ));
    }
    if desinstalando {
        let trava = crate::platform::windows::izidesk_arquivo_da_trava();
        let continua = format!(
            "-not (Test-Path -LiteralPath 'HKLM:\\{}')",
            CHAVE_DE_DESINSTALAR.replace('\'', "''")
        );
        apaga = match trava {
            Some(trava) => format!(
                "$f = $null; $fim = (Get-Date).AddSeconds(120); \
                 while (-not $f -and (Get-Date) -lt $fim) {{ try {{ $f = New-Object IO.FileStream({}, 'OpenOrCreate', 'ReadWrite', 'None', 1, 'DeleteOnClose') }} catch {{ Start-Sleep -Milliseconds 300 }} }}; \
                 if ($f) {{ try {{ if ({continua}) {{ {apaga} }} }} finally {{ $f.Close() }} }}",
                entre_aspas_simples(&trava)
            ),
            None => format!("if ({continua}) {{ {apaga} }}"),
        };
    }
    roda_powershell(
        &format!(
            "Wait-Process -Id {} -Timeout 120 -ErrorAction SilentlyContinue; {apaga}",
            std::process::id()
        ),
        false,
    );
}

// ---------------------------------------------------------------- pela janela (sem ser administrador)

/// A instalação que a janela pediu: o número do pedido, o processo de administrador e quando.
struct Pedido {
    numero: String,
    processo: IzideskProcesso,
    desde: Instant,
    venceu: bool,
}

lazy_static::lazy_static! {
    static ref INSTALACAO: std::sync::Mutex<Option<Pedido>> = Default::default();
}

/// O tempo inteiro de uma instalação. Passou, a janela diz que parou (e não deixa começar outra
/// enquanto o processo de antes continuar vivo).
const PRAZO_DA_INSTALACAO: Duration = Duration::from_secs(5 * 60);

fn erro_do_windows(codigo: u32) -> String {
    causa(&std::io::Error::from_raw_os_error(codigo as i32))
}

/// Instalar (o portátil): pede a permissão do Windows e abre este programa como administrador.
/// Devolve "ok", "recusada" (o técnico não deu a permissão) ou o motivo de não começar.
pub fn comeca_instalacao(area: bool, menu: bool) -> String {
    if !hbb_common::config::is_outgoing_only() || este_e_o_instalado() {
        return "Este IZIDESK Operador já é o instalado.".to_owned();
    }
    // Um portátil mais velho não troca o instalado mais novo. A mesma versão pode: é assim que se
    // conserta um instalado quebrado (o antivírus levou um arquivo, por exemplo).
    let minha = crate::izidesk::compilacao();
    if ha_instalado() && minha != 0 && compilacao_instalada() > minha {
        return format!(
            "O IZIDESK Operador instalado neste computador já está na versão {}, mais nova que esta. Abra-o pelo menu Iniciar.",
            versao_instalada()
        );
    }
    let mut instalacao = INSTALACAO.lock().unwrap_or_else(|e| e.into_inner());
    if instalacao.as_ref().is_some_and(|p| p.processo.terminou().is_none()) {
        return "A instalação anterior ainda está rodando. Espere ela terminar e tente de novo.".to_owned();
    }
    // Quem roda como administrador é o PACOTE baixado (um arquivo só, que confere o que traz por
    // dentro), e não este programa descompactado: a pasta dele é do usuário, e qualquer programa
    // na conta dele poderia trocar uma DLL ali antes da permissão (auditoria, 07/12/2026). O
    // pacote descompacta direto numa pasta de administrador e o programa de lá instala.
    let Some(pacote) = std::env::var_os(VARIAVEL_DO_PACOTE)
        .map(PathBuf::from)
        .filter(|p| p.is_absolute() && p.is_file())
    else {
        return "O arquivo do IZIDESK Operador baixado não foi encontrado. Abra o Operador pelo arquivo baixado e tente de novo.".to_owned();
    };
    if !fora_de_unidade_de_rede(&pacote) {
        return "O arquivo do IZIDESK Operador está numa unidade de rede, que o Windows não mostra para o administrador. Copie o arquivo para este computador (a Área de Trabalho, por exemplo), abra-o de lá e instale.".to_owned();
    }
    let numero = numero_novo();
    let argumentos = format!(
        "{ARG_INSTALA_PACOTE} {} {numero} \"area={};menu={}\"",
        std::process::id(),
        u8::from(area),
        u8::from(menu)
    );
    crate::izidesk_diario::operador("instalação: o técnico pediu; o Windows pede a permissão");
    match izidesk_eleva(&pacote, &argumentos, &pasta_do_sistema()) {
        Ok(processo) => {
            *instalacao = Some(Pedido {
                numero,
                processo,
                desde: Instant::now(),
                venceu: false,
            });
            "ok".to_owned()
        }
        Err(IzideskElevacao::Recusada) => {
            crate::izidesk_diario::operador("instalação: o Windows não deu a permissão");
            "recusada".to_owned()
        }
        Err(IzideskElevacao::Falhou(codigo)) => {
            let motivo = format!("O Windows não abriu o instalador ({}).", erro_do_windows(codigo));
            crate::izidesk_diario::operador(&format!("instalação: {motivo}"));
            motivo
        }
    }
}

/// O pacote não está numa letra de unidade de rede (Z:, por exemplo). Ela existe só na sessão do
/// técnico: o processo de administrador não a enxerga, e a instalação falharia sempre.
fn fora_de_unidade_de_rede(caminho: &Path) -> bool {
    const DRIVE_REMOTE: u32 = 4;
    let texto = caminho.to_string_lossy().to_string();
    let mut letras = texto.chars();
    let (Some(letra), Some(':')) = (letras.next(), letras.next()) else {
        // sem letra de unidade (\\servidor\pasta): o processo de administrador alcança o caminho
        return true;
    };
    if !letra.is_ascii_alphabetic() {
        return true;
    }
    let raiz: Vec<u16> = format!("{letra}:\\").encode_utf16().chain(std::iter::once(0)).collect();
    unsafe { winapi::um::fileapi::GetDriveTypeW(raiz.as_ptr()) != DRIVE_REMOTE }
}

fn fase_final(valor: &Value) -> bool {
    valor["fase"] == "pronto" || valor["fase"] == "erro"
}

/// `{"passo":1..4,"fase":"instalando"|"pronto"|"erro","erro":…}`, para a janela acompanhar. Sem
/// instalação pedida, a fase vem vazia.
pub fn situacao_da_instalacao() -> String {
    let mut instalacao = INSTALACAO.lock().unwrap_or_else(|e| e.into_inner());
    let Some(pedido) = instalacao.as_mut() else {
        return json!({ "passo": 0, "fase": "", "erro": "" }).to_string();
    };
    let erro = |texto: String| json!({ "passo": 1, "fase": "erro", "erro": texto }).to_string();
    if pedido.venceu {
        return erro("A instalação passou do tempo sem terminar.".to_owned());
    }
    if let Some(valor) = le_andamento(&pedido.numero).filter(fase_final) {
        *instalacao = None;
        return valor.to_string();
    }
    if let Some(codigo) = pedido.processo.terminou() {
        // Pode ter contado o fim logo depois da leitura de cima: lê mais uma vez.
        let final_ = le_andamento(&pedido.numero).filter(fase_final);
        *instalacao = None;
        return match final_ {
            Some(valor) => valor.to_string(),
            None => erro(format!("O instalador fechou sem terminar (código {codigo}).")),
        };
    }
    if pedido.desde.elapsed() > PRAZO_DA_INSTALACAO {
        // O processo continua vivo: fica guardado, e outra instalação não começa por cima dele.
        pedido.venceu = true;
        return erro("A instalação passou do tempo sem terminar.".to_owned());
    }
    le_andamento(&pedido.numero)
        .map(|valor| valor.to_string())
        .unwrap_or_else(|| json!({ "passo": 1, "fase": "instalando", "erro": "" }).to_string())
}

/// Depois de instalar: abre o instalado (ele espera este portátil fechar) e deixa a marca para
/// ele mostrar "IZIDESK Operador instalado". A janela fecha logo depois.
pub fn abre_o_instalado_depois_de_instalar() -> String {
    let Some((pasta, exe)) = pasta_e_exe().filter(|(_, exe)| exe.is_file()) else {
        return "O IZIDESK Operador instalado não foi encontrado. Abra-o pelo menu Iniciar.".to_owned();
    };
    match Command::new(&exe)
        .arg(ARG_ESPERA)
        .arg(std::process::id().to_string())
        .env(VARIAVEL_DO_PORTATIL, "1")
        .current_dir(&pasta)
        .creation_flags(DETACHED_PROCESS)
        .spawn()
    {
        Ok(_) => {
            // Depois de abrir: se não abrisse, a marca faria este portátil dizer "instalado".
            marca(&Config::path(MARCA), &format!("instalado:{}", crate::izidesk::versao_completa()));
            crate::izidesk_diario::operador("instalação: abrindo o Operador instalado; o portátil fecha");
            "ok".to_owned()
        }
        Err(e) => format!(
            "O IZIDESK Operador foi instalado, mas não abriu agora ({}). Abra-o pelo menu Iniciar.",
            causa(&e)
        ),
    }
}

/// Atualizar (o instalado): abre ESTE Operador instalado como administrador, com o pacote novo já
/// conferido. Ele espera esta janela fechar, confere de novo e instala. Devolve "ok", "recusada"
/// ou o motivo.
pub fn instala_o_pacote_baixado(pacote: &Path, versao: &str, sha256: &str, assinatura: &str) -> String {
    if !este_e_o_instalado() {
        return "Só o IZIDESK Operador instalado se atualiza.".to_owned();
    }
    let Some((_, exe)) = pasta_e_exe() else {
        return "Não deu para achar a pasta Arquivos de Programas.".to_owned();
    };
    let numero = numero_novo();
    let arquivo_do_pedido = Config::path(PEDIDO);
    // O pedido fica na conta do técnico: o instalado que abrir depois mostra o resultado dele.
    marca(&arquivo_do_pedido, &numero);
    let argumentos = format!(
        "{ARG_APLICA} {} {numero} {versao} {sha256} \"{assinatura}\" \"{}\"",
        std::process::id(),
        pacote.display()
    );
    match izidesk_eleva(&exe, &argumentos, &pasta_do_sistema()) {
        // o processo segue sozinho; a janela fecha este Operador em seguida
        Ok(_processo) => "ok".to_owned(),
        Err(IzideskElevacao::Recusada) => {
            let _ = std::fs::remove_file(&arquivo_do_pedido);
            crate::izidesk_diario::operador("atualização: o Windows não deu a permissão");
            "recusada".to_owned()
        }
        Err(IzideskElevacao::Falhou(codigo)) => {
            let _ = std::fs::remove_file(&arquivo_do_pedido);
            let motivo = format!("O Windows não abriu a atualização ({}).", erro_do_windows(codigo));
            crate::izidesk_diario::operador(&format!("atualização: {motivo}"));
            motivo
        }
    }
}

/// O Operador fecha de vez (depois de abrir o instalado ou a atualização): sem esperar nada que
/// possa segurar os arquivos dele.
pub fn encerra() -> ! {
    unsafe {
        winapi::um::processthreadsapi::TerminateProcess(winapi::um::processthreadsapi::GetCurrentProcess(), 0);
    }
    std::process::exit(0)
}

/// Há um pedido de atualização deste técnico ainda sem resultado.
pub fn ha_pedido_pendente() -> bool {
    Config::path(PEDIDO).is_file()
}

/// O que houve na instalação ou na atualização, lido uma vez:
/// `{"tipo":"instalado"|"atualizado"|"falhou","versao":…,"motivo":…}` ou "".
pub fn le_a_marca() -> String {
    let minha = crate::izidesk::versao_completa();
    // 1) A instalação a partir do portátil: o próprio portátil deixou a marca, nesta conta.
    let caminho = Config::path(MARCA);
    let lida = std::fs::read_to_string(&caminho).unwrap_or_default();
    if !lida.trim().is_empty() {
        let _ = std::fs::remove_file(&caminho);
        let (tipo, resto) = lida.trim().split_once(':').unwrap_or(("atualizado", lida.trim()));
        let texto = match tipo {
            "instalado" | "atualizado" if resto.trim() == minha => json!({ "tipo": tipo, "versao": minha }).to_string(),
            "falhou" => json!({ "tipo": "falhou", "versao": minha, "motivo": resto.trim() }).to_string(),
            _ => String::new(),
        };
        if !texto.is_empty() {
            return texto;
        }
    }
    // 2) A atualização: o resultado do pedido deste técnico, no registro.
    let arquivo_do_pedido = Config::path(PEDIDO);
    let pedido = std::fs::read_to_string(&arquivo_do_pedido).unwrap_or_default().trim().to_lowercase();
    if pedido.is_empty() {
        return String::new();
    }
    let resultado = chave_da_izitech()
        .and_then(|c| c.get_value::<String, _>("Resultado").ok())
        .and_then(|t| serde_json::from_str::<Value>(&t).ok())
        .filter(|v| v["pedido"] == pedido.as_str());
    let Some(resultado) = resultado else {
        // Sem resultado ainda: a atualização pode estar no meio. Velho demais, o pedido sai.
        let velho = std::fs::metadata(&arquivo_do_pedido)
            .and_then(|m| m.modified())
            .ok()
            .and_then(|quando| quando.elapsed().ok())
            .map_or(true, |idade| idade > VALIDADE_DO_PEDIDO);
        if velho || !eh_numero(&pedido) {
            let _ = std::fs::remove_file(&arquivo_do_pedido);
        }
        return String::new();
    };
    let _ = std::fs::remove_file(&arquivo_do_pedido);
    match resultado["tipo"].as_str() {
        Some("atualizado") if resultado["versao"] == minha.as_str() => {
            json!({ "tipo": "atualizado", "versao": minha }).to_string()
        }
        Some("falhou") => json!({
            "tipo": "falhou",
            "versao": minha,
            "motivo": resultado["motivo"].as_str().unwrap_or_default(),
        })
        .to_string(),
        _ => String::new(),
    }
}

// ---------------------------------------------------------------- desinstalar

/// `--izidesk-desinstala-operador [elevado]` (Configurações › Aplicativos): pede a permissão, fecha
/// os Operadores instalados abertos, tira os atalhos, as chaves e a pasta. As configurações de
/// cada técnico ficam; o número da instalação também (reinstalar mantém o Canal na Plataforma).
pub fn desinstala(args: &[String]) {
    vai_para_a_pasta_do_sistema();
    if !eh_administrador() {
        // Com o UAC desligado, o pedido de permissão não eleva: a cópia aberta de novo para aqui,
        // em vez de se abrir de novo para sempre.
        if args.get(1).map(String::as_str) == Some("elevado") {
            mensagem("Para desinstalar o IZIDESK Operador, é preciso a permissão de um administrador deste computador.");
            return;
        }
        if let Ok(exe) = std::env::current_exe() {
            if let Err(IzideskElevacao::Falhou(codigo)) =
                izidesk_eleva(&exe, &format!("{ARG_DESINSTALA} elevado"), &pasta_do_sistema())
            {
                mensagem(&format!(
                    "O Windows não abriu a desinstalação ({}).",
                    erro_do_windows(codigo)
                ));
            }
        }
        return;
    }
    let Some(_vez) = izidesk_trava_da_instalacao(120_000) else {
        mensagem("Outra instalação do IZIDESK Operador está em andamento neste computador. Tente de novo daqui a pouco.");
        return;
    };
    let Some((pasta, _)) = pasta_e_exe() else {
        mensagem("Não deu para achar a pasta Arquivos de Programas.");
        return;
    };
    if let Err(motivo) = confere_a_pasta(&pasta) {
        mensagem(&motivo);
        return;
    }
    fecha_os_da_pasta(&pasta);
    for lugar in [atalho_da_area(), atalho_do_menu()].into_iter().flatten() {
        let _ = std::fs::remove_file(lugar);
    }
    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    for chave in [CHAVE_DE_DESINSTALAR, CHAVE_DO_ENDERECO] {
        if let Ok(pai) = hklm.open_subkey_with_flags(
            chave.rsplit_once('\\').map_or("", |(pai, _)| pai),
            KEY_ALL_ACCESS | KEY_WOW64_64KEY,
        ) {
            let _ = pai.delete_subkey_all(chave.rsplit_once('\\').map_or(chave, |(_, nome)| nome));
        }
    }
    if let Ok(izitech) = chave_da_izitech_para_gravar() {
        for valor in ["Pasta", "AtalhoArea", "AtalhoMenu", "Andamento", "Resultado"] {
            let _ = izitech.delete_value(valor);
        }
    }
    // As vizinhas não estão em uso: saem agora, ainda com a vez da instalação.
    for sufixo in ["anterior", "novo", "atualizacao"] {
        let _ = std::fs::remove_dir_all(vizinha(&pasta, sufixo));
    }
    crate::izidesk_diario::operador("desinstalação: atalhos e chaves fora; a pasta sai em seguida");
    // A vez da instalação se solta antes da mensagem (com ela aberta, quem fosse instalar
    // esperaria à toa). A pasta sai depois que este programa fechar, pegando a vez de novo, e só
    // se o Operador continuar desinstalado (uma instalação nova feita nesses segundos fica).
    drop(_vez);
    apaga_depois_que_eu_fechar(&[pasta.clone()], &[], true);
    mensagem(
        "O IZIDESK Operador foi desinstalado deste computador. As Estações, os favoritos e as configurações de cada técnico continuam guardados.",
    );
}

/// Fecha os Operadores que rodam da pasta instalada (nunca um portátil): pelo caminho do programa.
fn fecha_os_da_pasta(pasta: &Path) {
    let alvo = pasta.to_string_lossy().replace('\'', "''");
    let eu = std::process::id();
    roda_powershell(
        &format!(
            "Get-CimInstance Win32_Process | Where-Object {{ $_.ExecutablePath -and $_.ExecutablePath.StartsWith('{alvo}\\', 'OrdinalIgnoreCase') -and $_.ProcessId -ne {eu} }} | ForEach-Object {{ Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }}"
        ),
        true,
    );
}

fn mensagem(texto: &str) {
    use winapi::um::winuser::{MessageBoxW, MB_ICONINFORMATION, MB_OK, MB_SETFOREGROUND, MB_TOPMOST};
    let largo = |s: &str| s.encode_utf16().chain(std::iter::once(0)).collect::<Vec<u16>>();
    let (t, c) = (largo(texto), largo(NOME_EXIBIDO));
    unsafe {
        MessageBoxW(
            std::ptr::null_mut(),
            t.as_ptr(),
            c.as_ptr(),
            MB_OK | MB_ICONINFORMATION | MB_TOPMOST | MB_SETFOREGROUND,
        )
    };
}
