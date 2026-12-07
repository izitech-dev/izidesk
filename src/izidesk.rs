//! IZIDESK: apoio à janela da edição Cliente (suporte rápido).
//!
//! A janela consulta estes dados por `main_get_common`:
//! - "izidesk-install-state": andamento da instalação pedida pelo botão Instalar;
//! - "izidesk-session-count": quantas sessões de suporte controlam este computador;
//! - "izidesk-copia": "atualizar" quando esta cópia é mais nova que o IZIDESK instalado;
//! - "izidesk-servico": "rodando" ou "parado" (o serviço do IZIDESK instalado);
//! - "izidesk-reparar-servico": recria o serviço do IZIDESK instalado (pede permissão);
//! - "izidesk-install-origem": "suporte" quando a instalação foi pedida pelo Operador.
//!
//! Instalar pelo Operador (amostra aprovada teste7-v1): o técnico pede a instalação pela barra da
//! sessão; a pessoa autoriza (clica em Sim), ou a instalação roda com a conta de um administrador
//! que o técnico informou (computador de domínio) e a pessoa só clica em Sim. O andamento vai para
//! o Operador (`relato_da_instalacao`), que espera a Estação voltar pela versão instalada.

use hbb_common::{log, tokio};
use std::sync::{
    atomic::{AtomicBool, AtomicU64, Ordering},
    Mutex,
};

lazy_static::lazy_static! {
    static ref INSTALL_STATE: Mutex<String> = Mutex::new(String::new());
    static ref MODO_DA_COPIA: Mutex<String> = Mutex::new(String::new());
    /// "" (pela janela do Cliente) ou "suporte" (pedida pelo Operador).
    static ref ORIGEM_DA_INSTALACAO: Mutex<String> = Mutex::new(String::new());
    /// Por que a instalação pedida pelo suporte não andou: "senha", "nao-admin",
    /// "logon-secundario", "conta" ou "".
    static ref ERRO_DA_INSTALACAO: Mutex<String> = Mutex::new(String::new());
}

/// Cada instalação começada ganha um número: o Operador vê o andamento de novo mesmo quando dois
/// pedidos seguidos dão no mesmo estado.
static GERACAO_DA_INSTALACAO: AtomicU64 = AtomicU64::new(0);

/// A Estação está conferindo a conta do administrador para uma instalação pedida pelo suporte
/// (antes de a janela do Windows aparecer): um segundo pedido nesse meio-tempo é recusado.
static CONFERINDO_A_CONTA: AtomicBool = AtomicBool::new(false);

/// O número da compilação deste programa (o último número da versão 2.0.0.N).
pub fn compilacao() -> u32 {
    option_env!("IZIDESK_BUILD")
        .and_then(|v| v.trim().parse().ok())
        .unwrap_or(0)
}

/// O que fazer com uma cópia do Cliente aberta fora da pasta de instalação.
#[cfg(windows)]
pub enum CopiaSolta {
    /// Não há IZIDESK instalado (ou esta é a instalada): segue normal.
    Normal,
    /// Há um IZIDESK instalado igual ou mais novo: ele é aberto, e esta cópia sai.
    AbreAInstalada(String),
    /// Esta cópia é mais nova: ela não atende (o instalado continua atendendo) e oferece Atualizar.
    Atualizar,
}

/// Uma cópia baixada aberta com o IZIDESK instalado em uso disputava com ele a comunicação
/// interna: a janela ficava em "Iniciando…" e as duas trocavam a senha da Estação na Plataforma.
#[cfg(windows)]
pub fn situacao_da_copia() -> CopiaSolta {
    if !hbb_common::config::is_incoming_only()
        || !crate::platform::is_installed()
        || crate::platform::is_cur_exe_the_installed()
    {
        return CopiaSolta::Normal;
    }
    // Só conta como instalado o que o instalador registrou (arquivo solto que sobrou não conta).
    if crate::platform::get_reg("InstallLocation").is_empty() {
        return CopiaSolta::Normal;
    }
    let instalada: u32 = crate::platform::get_reg("IzideskCompilacao")
        .trim()
        .parse()
        .unwrap_or(0);
    if compilacao() > instalada {
        return CopiaSolta::Atualizar;
    }
    let (_, _, _, exe) = crate::platform::get_install_info();
    CopiaSolta::AbreAInstalada(exe)
}

pub fn set_modo_da_copia(modo: &str) {
    if let Ok(mut m) = MODO_DA_COPIA.lock() {
        *m = modo.to_owned();
    }
}

pub fn modo_da_copia() -> String {
    MODO_DA_COPIA.lock().map(|m| m.clone()).unwrap_or_default()
}

/// "rodando" ou "parado": o serviço do IZIDESK instalado.
#[cfg(windows)]
pub fn situacao_do_servico() -> &'static str {
    if crate::platform::is_self_service_running() {
        "rodando"
    } else {
        "parado"
    }
}

/// Recria o serviço do IZIDESK instalado (o arquivo está lá, o serviço não). Pede a permissão do
/// Windows; dando certo, o programa reabre com o serviço no ar.
#[cfg(windows)]
pub fn reparar_servico() {
    set_install_state("running");
    std::thread::spawn(|| {
        // Volta só quando não deu: dando certo, `install_service` encerra este processo.
        crate::platform::install_service();
        set_install_state("error");
    });
}

/// A versão completa deste programa, a mesma das Propriedades do arquivo: 2.0.0.N, com o número
/// da compilação no fim (o `build.rs` do pacote e o `Runner.rc` montam o mesmo número). É a que
/// vai para a Plataforma no batimento e decide a atualização automática. Compilado sem número
/// (só na máquina de quem programa), fica a versão exibida ("2.0"), que a Plataforma trata como
/// "sem número".
pub fn versao_completa() -> String {
    let n = compilacao();
    if n == 0 {
        return versao_exibida().to_owned();
    }
    let mut partes = versao_exibida()
        .split('.')
        .map(|p| p.trim().parse::<u64>().unwrap_or(0));
    let maior = partes.next().unwrap_or(2);
    let menor = partes.next().unwrap_or(0);
    let correcao = partes.next().unwrap_or(0);
    format!("{maior}.{menor}.{correcao}.{n}")
}

/// A subpasta de registro de cada parte do programa, dentro de "Registros" (pedido do dono em
/// 06/12/2026: as pastas com nome profissional, em português). Cada processo grava na sua: dois
/// processos nunca dividem o mesmo arquivo de registro. [nome_tecnico] é o primeiro argumento
/// sem os "--" ("" na janela).
pub fn pasta_de_registro(nome_tecnico: &str) -> String {
    let instalacao = |etapa: &str| format!("Instalação\\{etapa}");
    match nome_tecnico {
        "" | "flutter_ffi" => "Janela".to_owned(),
        "service" => "Serviço".to_owned(),
        "server" => "Atendimento".to_owned(),
        "cm" => "Cartão".to_owned(),
        "tray" => "Bandeja".to_owned(),
        "install" => instalacao("Instalar"),
        "silent-install" => instalacao("Instalar sem janela"),
        "uninstall" => instalacao("Desinstalar"),
        "update" => instalacao("Atualizar"),
        "izidesk-aplica" => instalacao("Atualização automática"),
        "izidesk-vigia" => instalacao("Vigia da atualização"),
        "izidesk-instala-pelo-suporte" => instalacao("Instalar pelo suporte"),
        "izidesk-instala-operador" => instalacao("Instalar o Operador"),
        "izidesk-aplica-operador" => instalacao("Atualizar o Operador"),
        "izidesk-desinstala-operador" => instalacao("Desinstalar o Operador"),
        "import-config" => instalacao("Importar configuração"),
        "install-service" => instalacao("Instalar o serviço"),
        "uninstall-service" => instalacao("Desinstalar o serviço"),
        "after-install" => instalacao("Depois de instalar"),
        "before-uninstall" => instalacao("Antes de desinstalar"),
        outro => {
            // As técnicas (placa de vídeo, serviço portátil, drivers): o nome dela, sem sinal que
            // o Windows não aceita numa pasta.
            let limpo: String = outro
                .chars()
                .map(|c| if c.is_ascii_alphanumeric() || c == '-' { c } else { '-' })
                .take(40)
                .collect();
            format!("Sistema\\{limpo}")
        }
    }
}

/// Até a 2.0.0.27 os registros ficavam em "log", com os nomes técnicos do motor. Na primeira
/// abertura da versão nova, a pasta antiga passa inteira para "Registros\Antigos"; ela sai sozinha
/// 14 dias depois da mudança. Se algum programa ainda segurar arquivos nela, fica para a próxima
/// abertura.
///
/// A data da mudança fica escrita num arquivo dentro dela: a data da própria pasta é a do último
/// registro antigo (mudar a pasta de lugar não muda a data), e ela sairia na hora.
#[cfg(windows)]
pub fn muda_registros_antigos() {
    const DIAS: u64 = 14;
    const MARCA: &str = "Data da mudança.txt";
    let nova = hbb_common::config::Config::log_path();
    // Sem a pasta nova (compilado sem a marca), não há o que mudar.
    if nova.file_name().map_or(true, |n| n == "log") {
        return;
    }
    let Some(app) = nova.parent() else {
        return;
    };
    let antiga = app.join("log");
    let antigos = nova.join("Antigos");
    let agora = hbb_common::chrono::Local::now();
    let marca = antigos.join(MARCA);
    let escreve_a_marca = || {
        let _ = std::fs::write(
            &marca,
            format!(
                "{}\r\nRegistros das versões anteriores do IZIDESK, mudados para cá em {}. Esta pasta sai sozinha {DIAS} dias depois.\r\n",
                agora.timestamp(),
                agora.format("%d/%m/%Y %H:%M")
            ),
        );
    };
    if antiga.is_dir()
        && !antigos.exists()
        && std::fs::create_dir_all(&nova).is_ok()
        && std::fs::rename(&antiga, &antigos).is_ok()
    {
        escreve_a_marca();
        return;
    }
    if !antigos.is_dir() {
        return;
    }
    let desde = std::fs::read_to_string(&marca)
        .ok()
        .and_then(|texto| texto.lines().next().and_then(|l| l.trim().parse::<i64>().ok()));
    let Some(desde) = desde else {
        // Sem a marca (a gravação falhou, ou outro processo mudou a pasta agora): conta de hoje.
        escreve_a_marca();
        return;
    };
    if agora.timestamp() - desde > (DIAS * 24 * 3600) as i64 {
        let _ = std::fs::remove_dir_all(&antigos);
    }
}

/// O Windows não muda a grafia de uma pasta que já existe: pedir "IZIDESK-Posto1" acha a
/// "IZIDESK-posto1" e a deixa como está. A que existe com outra grafia é renomeada aqui; se algum
/// programa segurar arquivos nela, fica para a próxima (o caminho vale do mesmo jeito).
#[cfg(windows)]
pub fn acerta_a_grafia(pasta: &std::path::Path) {
    let (Some(pai), Some(nome)) = (pasta.parent(), pasta.file_name().and_then(|n| n.to_str())) else {
        return;
    };
    let Ok(entradas) = std::fs::read_dir(pai) else {
        return;
    };
    for entrada in entradas.flatten() {
        let atual = entrada.file_name();
        let Some(atual) = atual.to_str() else {
            continue;
        };
        if atual != nome && atual.eq_ignore_ascii_case(nome) {
            if std::fs::rename(entrada.path(), pasta).is_err() {
                let passagem = pai.join(format!("{nome}.renomeando"));
                if std::fs::rename(entrada.path(), &passagem).is_ok()
                    && std::fs::rename(&passagem, pasta).is_err()
                {
                    let _ = std::fs::rename(&passagem, entrada.path());
                }
            }
            return;
        }
    }
}

/// A versão do IZIDESK que as pessoas veem: nas Propriedades do arquivo e no Painel de Controle.
/// O motor tem a versão dele (`crate::VERSION`), que os dois programas usam para saber o que o
/// outro lado suporta. Essa não muda, e por isso não é ela que vai para a tela.
pub fn versao_exibida() -> &'static str {
    option_env!("IZIDESK_VERSION")
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .unwrap_or("2.0")
}

/// Estado da instalação: "" (nenhuma), "esperando-sim" (a janela do Windows pedindo permissão),
/// "running", "done", "cancelled" ou "error".
pub fn set_install_state(state: &str) {
    if let Ok(mut s) = INSTALL_STATE.lock() {
        *s = state.to_owned();
    }
}

pub fn install_state() -> String {
    INSTALL_STATE
        .lock()
        .map(|s| s.clone())
        .unwrap_or_default()
}

fn set_texto(m: &Mutex<String>, texto: &str) {
    if let Ok(mut s) = m.lock() {
        *s = texto.to_owned();
    }
}

fn texto(m: &Mutex<String>) -> String {
    m.lock().map(|s| s.clone()).unwrap_or_default()
}

/// "suporte" quando a instalação em andamento foi pedida pelo Operador.
pub fn origem_da_instalacao() -> String {
    texto(&ORIGEM_DA_INSTALACAO)
}

/// Uma instalação em andamento (ou terminada, com o programa saindo).
pub fn instalacao_em_andamento() -> bool {
    CONFERINDO_A_CONTA.load(Ordering::SeqCst) || instalacao_na_janela_do_windows()
}

/// A instalação já chegou à janela do Windows (esperando o Sim, instalando, ou terminada).
pub fn instalacao_na_janela_do_windows() -> bool {
    matches!(install_state().as_str(), "esperando-sim" | "running" | "done")
}

/// Começa uma instalação: a janela do Windows vai pedir permissão. [origem]: "" (janela do
/// Cliente) ou "suporte".
pub fn comeca_instalacao(origem: &str) {
    GERACAO_DA_INSTALACAO.fetch_add(1, Ordering::SeqCst);
    set_texto(&ORIGEM_DA_INSTALACAO, origem);
    set_texto(&ERRO_DA_INSTALACAO, "");
    set_install_state("esperando-sim");
}

/// A pessoa clicou em Sim na janela do Windows: a instalação começou.
pub fn autorizado() {
    if let Ok(mut s) = INSTALL_STATE.lock() {
        if s.as_str() == "esperando-sim" {
            *s = "running".to_owned();
        }
    }
}

/// O andamento para o Operador: (estado, erro, geração), no vocabulário de `IzideskInstalacao`.
/// None quando não há nada a contar. Só conta instalação de verdade (geração > 0): o "reparar o
/// serviço" da versão instalada também usa o estado, e não é instalação.
pub fn relato_da_instalacao() -> Option<(String, String, u64)> {
    let geracao = GERACAO_DA_INSTALACAO.load(Ordering::SeqCst);
    if geracao == 0 {
        return None;
    }
    let estado = match install_state().as_str() {
        "esperando-sim" => "esperando-sim",
        "running" => "instalando",
        "done" => "feito",
        "cancelled" => "cancelada",
        "error" => "erro",
        _ => "",
    };
    if estado.is_empty() {
        return None;
    }
    Some((estado.to_owned(), texto(&ERRO_DA_INSTALACAO), geracao))
}

/// A instalação pedida pelo suporte não andou antes de começar (a conta não serve): o Operador
/// recebe o motivo; a janela do Cliente nem chega a mostrar a instalação.
#[cfg(windows)]
fn nao_andou(erro: &str) {
    GERACAO_DA_INSTALACAO.fetch_add(1, Ordering::SeqCst);
    set_texto(&ORIGEM_DA_INSTALACAO, "suporte");
    set_texto(&ERRO_DA_INSTALACAO, erro);
    set_install_state("error");
}

/// O Operador pediu a instalação do IZIDESK (amostra aprovada teste7-v1). Sem [usuario], a pessoa
/// autoriza na janela do Windows; com usuário e senha, a instalação roda com a conta desse
/// administrador e a pessoa só clica em Sim. A senha não é gravada nem vai para o diário.
#[cfg(windows)]
pub fn instalar_pelo_suporte(conexao: i32, usuario: String, senha: String) {
    if instalacao_em_andamento() || crate::platform::is_installed() {
        crate::izidesk_diario::estacao(&format!(
            "conexão #{conexao}: o suporte pediu a instalação, mas {}",
            if crate::platform::is_installed() {
                "o IZIDESK já está instalado"
            } else {
                "já há uma instalação em andamento"
            }
        ));
        return;
    }
    if usuario.is_empty() {
        crate::izidesk_diario::estacao(&format!(
            "conexão #{conexao}: o suporte pediu a instalação do IZIDESK (a pessoa autoriza)"
        ));
        comeca_instalacao("suporte");
        crate::ui_interface::install_me(
            " startmenu desktopicon".to_owned(),
            crate::ui_interface::install_path(),
            false,
            false,
        );
        return;
    }
    // Reserva a instalação já aqui: conferir a conta pode levar segundos (o controlador do
    // domínio), e um segundo pedido nesse meio-tempo abriria outra instalação.
    if CONFERINDO_A_CONTA
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        crate::izidesk_diario::estacao(&format!(
            "conexão #{conexao}: o suporte pediu a instalação, mas a Estação ainda confere a conta do pedido anterior"
        ));
        return;
    }
    crate::izidesk_diario::estacao(&format!(
        "conexão #{conexao}: o suporte pediu a instalação do IZIDESK com a conta de administrador {usuario}"
    ));
    std::thread::spawn(move || instala_com_a_conta(usuario, senha));
}

/// Os processos que este IZIDESK abriu: no Windows, a janela do atendimento (`--cm`).
#[cfg(windows)]
pub fn processos_filhos() -> Vec<u32> {
    crate::server::CHILD_PROCESS
        .lock()
        .map(|filhos| filhos.iter().map(|c| c.id()).collect())
        .unwrap_or_default()
}

/// Antes de o portátil sair depois de instalar: fecha a janela do atendimento que ele abriu (o
/// lote da instalação a poupou para o atendimento não cair no Sim). Aberta, a versão instalada
/// falaria com ela no lugar de abrir a sua.
#[cfg(windows)]
pub fn fecha_processos_filhos() {
    if let Ok(mut filhos) = crate::server::CHILD_PROCESS.lock() {
        for filho in filhos.iter_mut() {
            filho.kill().ok();
        }
    }
}

/// Desliga a reserva de `CONFERINDO_A_CONTA` em qualquer saída de `instala_com_a_conta`.
#[cfg(windows)]
struct FimDaConferencia;

#[cfg(windows)]
impl Drop for FimDaConferencia {
    fn drop(&mut self) {
        CONFERINDO_A_CONTA.store(false, Ordering::SeqCst);
    }
}

/// A instalação com a conta do administrador: confere a conta, roda este programa com ela
/// (`--izidesk-instala-pelo-suporte`) e espera. A pessoa clica em Sim na janela do Windows.
#[cfg(windows)]
fn instala_com_a_conta(usuario: String, senha: String) {
    use crate::platform::windows as w;
    let mut conferindo = Some(FimDaConferencia);
    let conta = match w::izidesk_confere_conta(&usuario, &senha) {
        Ok(conta) => conta,
        Err(e) => {
            crate::izidesk_diario::estacao(&format!(
                "a instalação com a conta {usuario} não começou: {}",
                e.texto()
            ));
            nao_andou(e.codigo());
            return;
        }
    };
    // Enquanto a conta era conferida, a pessoa pode ter clicado em Instalar na janela do Cliente.
    if instalacao_na_janela_do_windows() {
        crate::izidesk_diario::estacao(
            "a instalação com a conta não seguiu: já há uma instalação em andamento",
        );
        return;
    }
    let (Ok(exe), config) = (std::env::current_exe(), hbb_common::config::Config::file()) else {
        nao_andou("");
        return;
    };
    if let Err(e) = w::izidesk_libera_a_pasta_do_programa() {
        log::warn!("IZIDESK: não liberou a pasta do programa para a conta do administrador: {e}");
    }
    comeca_instalacao("suporte");
    // Daqui em diante o estado ("esperando-sim") já segura um segundo pedido.
    drop(conferindo.take());
    // A janela do Windows aparece para a conta do administrador, em outro processo: a instalação
    // começou quando o programa instalado aparece na pasta.
    std::thread::spawn(|| {
        let (_, _, _, instalado) = crate::platform::get_install_info();
        while install_state() == "esperando-sim" {
            if std::path::Path::new(&instalado).exists() {
                autorizado();
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(500));
        }
    });
    // Os números deste processo e da janela do atendimento vão junto: o lote da instalação fecha
    // os IZIDESK abertos, menos o auxiliar e estes dois, que seguram o atendimento.
    let mut poupados = vec![std::process::id()];
    poupados.extend(processos_filhos());
    let arg = format!(
        "--izidesk-instala-pelo-suporte \"{}\" {}",
        config.to_string_lossy(),
        poupados
            .iter()
            .map(|p| p.to_string())
            .collect::<Vec<_>>()
            .join(",")
    );
    // A senha é entregue e zerada na hora: não fica na memória durante a espera.
    match w::izidesk_roda_com_a_conta(&conta, senha, &exe.to_string_lossy(), &arg, true) {
        Ok(0) => {
            crate::izidesk_diario::estacao(&format!(
                "IZIDESK instalado com a conta de administrador {usuario}; abrindo a versão instalada"
            ));
            set_install_state("done");
            // A mesma ordem do Instalar da janela do Cliente: a versão instalada e a bandeja já
            // (a janela abre ~2 s depois, com este portátil já fechado), e a saída 1,5 s depois.
            // Abrir só no fim arriscaria não abrir nada: a versão instalada que sobe pelo serviço
            // fecha este portátil logo que acha o canal dele ocupado.
            w::izidesk_abre_a_instalada();
            std::thread::sleep(std::time::Duration::from_millis(1200));
            fecha_processos_filhos();
            std::process::exit(0);
        }
        Ok(2) => {
            crate::izidesk_diario::estacao("a instalação não foi autorizada na janela do Windows");
            set_install_state("cancelled");
        }
        Ok(codigo) => {
            crate::izidesk_diario::estacao(&format!(
                "a instalação com a conta {usuario} não terminou (código {codigo})"
            ));
            set_install_state("error");
        }
        Err(e) => {
            crate::izidesk_diario::estacao(&format!(
                "a instalação com a conta {usuario} não começou: {}",
                e.texto()
            ));
            nao_andou(e.codigo());
        }
    }
}

/// `--izidesk-instala-pelo-suporte <configuração> <processo do portátil>`: este programa, rodando
/// com a conta do administrador, instala o IZIDESK importando a configuração do usuário do
/// portátil, sem fechar o portátil (é ele que segura o atendimento). Sai com 0 (instalou), 2 (a
/// janela do Windows foi recusada) ou 1 (não deu).
#[cfg(windows)]
pub fn instala_como_administrador(config: &str, processos_do_portatil: &str) -> i32 {
    if !hbb_common::config::is_incoming_only() {
        return 1;
    }
    let processos = processos_do_portatil
        .split(',')
        .filter_map(|p| p.trim().parse::<u32>().ok())
        .collect::<Vec<_>>();
    if let Err(e) =
        crate::platform::windows::izidesk_prepara_instalacao_pelo_suporte(config, processos)
    {
        log::error!("IZIDESK: instalação pelo suporte: {e}");
        return 1;
    }
    match crate::platform::windows::install_me(" startmenu desktopicon", "".to_owned(), true, false) {
        Ok(()) => 0,
        Err(err) => {
            log::error!("IZIDESK: instalação pelo suporte: {err:#}");
            let recusada = err
                .downcast_ref::<::windows::core::Error>()
                .is_some_and(|e| e.code() == ::windows::Win32::Foundation::ERROR_CANCELLED.to_hresult());
            if recusada {
                2
            } else {
                1
            }
        }
    }
}

/// Quantas sessões de suporte estão controlando este computador agora.
/// Pergunta ao processo que atende as conexões, como a bandeja faz.
#[cfg(windows)]
#[tokio::main(flavor = "current_thread")]
pub async fn controlled_session_count() -> usize {
    use crate::ipc::Data;
    let Ok(mut c) = crate::ipc::connect(1000, "").await else {
        return 0;
    };
    if c.send(&Data::ControlledSessionCount(0)).await.is_err() {
        return 0;
    }
    match tokio::time::timeout(std::time::Duration::from_millis(1000), c.next()).await {
        Ok(Ok(Some(Data::ControlledSessionCount(n)))) => n,
        _ => 0,
    }
}
