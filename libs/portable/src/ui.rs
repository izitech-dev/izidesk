//! IZIDESK: a tela de abertura do programa portátil (amostra aprovada repaginacao-v1, item 1).
//!
//! Um cartão branco de cantos arredondados, com sombra suave, desenhado como imagem com
//! transparência (janela em camadas do Windows): igual no Windows 10 e no 11. O cartão vem pronto
//! (o brasão, o nome do programa e "Abrindo o …", desenhados a partir da amostra nas escalas de
//! 100, 125, 150 e 200%, guardados em BGRA pré-multiplicado e comprimidos com brotli); o círculo
//! que gira é desenhado aqui, por cima, no ciano do IZIDESK. Antes era a caixa cinza do motor com
//! "Loading...", em inglês.

use std::io::{Cursor, Read};
use std::mem::{size_of, zeroed};
use std::ptr::{null, null_mut};
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};

use winapi::shared::minwindef::{DWORD, FALSE};
use winapi::shared::windef::{HWND, POINT, RECT, SIZE};
use winapi::um::libloaderapi::GetModuleHandleW;
use winapi::um::wingdi::{
    CreateCompatibleDC, CreateDIBSection, GetDeviceCaps, SelectObject, AC_SRC_ALPHA, AC_SRC_OVER,
    BITMAPINFO, BITMAPINFOHEADER, BI_RGB, BLENDFUNCTION, DIB_RGB_COLORS, LOGPIXELSX,
};
use winapi::um::winuser::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetDC, GetMessageW, LoadCursorW,
    RegisterClassW, SetProcessDPIAware, SetTimer, ShowWindow, SystemParametersInfoW,
    TranslateMessage, UpdateLayeredWindow, IDC_APPSTARTING, MSG, SPI_GETWORKAREA,
    SW_SHOWNOACTIVATE, ULW_ALPHA, WM_TIMER, WNDCLASSW, WS_EX_LAYERED, WS_EX_TOOLWINDOW,
    WS_EX_TOPMOST, WS_POPUP,
};

/// Os cartões prontos de cada programa, por escala.
const CLIENTE: [(&[u8], f64); 4] = [
    (include_bytes!("./res/abertura-cliente-100.br"), 1.0),
    (include_bytes!("./res/abertura-cliente-125.br"), 1.25),
    (include_bytes!("./res/abertura-cliente-150.br"), 1.5),
    (include_bytes!("./res/abertura-cliente-200.br"), 2.0),
];
const OPERADOR: [(&[u8], f64); 4] = [
    (include_bytes!("./res/abertura-operador-100.br"), 1.0),
    (include_bytes!("./res/abertura-operador-125.br"), 1.25),
    (include_bytes!("./res/abertura-operador-150.br"), 1.5),
    (include_bytes!("./res/abertura-operador-200.br"), 2.0),
];

/// O cartão na escala 100%: 360 × 96, com a folga da sombra em volta (40 dos lados, 24 em cima,
/// 56 embaixo).
const LARGURA: f64 = 440.0;
const ALTURA: f64 = 176.0;
/// O círculo que gira, na escala 100%: o centro, o raio de fora e a espessura (o da amostra:
/// 22 px, borda de 3 px, um quarto em ciano e o resto em ciano a 18%).
const CENTRO_X: f64 = 366.0;
const CENTRO_Y: f64 = 72.0;
const RAIO: f64 = 11.0;
const ESPESSURA: f64 = 3.0;
const CIANO: [f64; 3] = [14.0, 116.0, 144.0]; // R, G, B
const TRILHO: f64 = 0.18;
/// Uma volta a cada 0,8 s (a amostra), a cada 30 ms.
const INTERVALO_MS: u32 = 30;
const PASSO: f64 = std::f64::consts::TAU * 0.030 / 0.8;

fn limita(v: f64) -> f64 {
    v.clamp(0.0, 1.0)
}

/// Desenha o círculo na fase dada, por cima do cartão (que é branco ali): copia a área do
/// original e pinta o anel com as bordas suavizadas.
fn desenha_circulo(pixels: &mut [u8], original: &[u8], largura: i32, escala: f64, fase: f64) {
    let cx = CENTRO_X * escala;
    let cy = CENTRO_Y * escala;
    let r = RAIO * escala;
    let e = ESPESSURA * escala;
    let x0 = (cx - r - 2.0).floor().max(0.0) as i32;
    let x1 = (cx + r + 2.0).ceil() as i32;
    let y0 = (cy - r - 2.0).floor().max(0.0) as i32;
    let y1 = (cy + r + 2.0).ceil() as i32;
    let quarto = std::f64::consts::FRAC_PI_2;
    for y in y0..y1 {
        for x in x0..x1.min(largura) {
            let i = ((y * largura + x) * 4) as usize;
            if i + 3 >= pixels.len() {
                continue;
            }
            pixels[i..i + 4].copy_from_slice(&original[i..i + 4]);
            let dx = x as f64 + 0.5 - cx;
            let dy = y as f64 + 0.5 - cy;
            let d = (dx * dx + dy * dy).sqrt();
            let anel = limita(0.5 + (r - d)) * limita(0.5 + (d - (r - e)));
            if anel <= 0.0 {
                continue;
            }
            // O arco ciano: um quarto da volta a partir da fase; as pontas suavizadas.
            let mut rel = (dy.atan2(dx) - fase) % std::f64::consts::TAU;
            if rel < 0.0 {
                rel += std::f64::consts::TAU;
            }
            let arco = if rel <= quarto {
                limita(0.5 + rel.min(quarto - rel) * d)
            } else {
                limita(0.5 - (rel - quarto).min(std::f64::consts::TAU - rel) * d)
            };
            let cobertura = anel * (TRILHO + (1.0 - TRILHO) * arco);
            // Sobre o branco do cartão (BGRA, opaco).
            let b = 255.0 + (CIANO[2] - 255.0) * cobertura;
            let g = 255.0 + (CIANO[1] - 255.0) * cobertura;
            let rr = 255.0 + (CIANO[0] - 255.0) * cobertura;
            pixels[i] = b.round() as u8;
            pixels[i + 1] = g.round() as u8;
            pixels[i + 2] = rr.round() as u8;
            pixels[i + 3] = 255;
        }
    }
}

/// IZIDESK (07/12/2026): a tela de abertura sai antes de um aviso. Ela fica por cima de tudo e
/// esconderia a caixa do aviso (a pessoa veria "Abrindo…" girando sem fim). 0 = não abriu,
/// 1 = abrindo ou aberta, 2 = já saiu (ou nem chegou a aparecer).
static ESTADO: AtomicU8 = AtomicU8::new(0);
const SAIU: u8 = 2;
static PEDIU_PARA_SAIR: AtomicBool = AtomicBool::new(false);

fn abre(operador: bool) {
    mostra(operador);
    ESTADO.store(SAIU, Ordering::SeqCst);
}

fn mostra(operador: bool) {
    unsafe {
        // A escala da tela: o cartão desenhado mais perto dela (nítido, sem esticar).
        SetProcessDPIAware();
        let tela = GetDC(null_mut());
        let dpi = GetDeviceCaps(tela, LOGPIXELSX).max(96) as f64 / 96.0;
        let tabela = if operador { &OPERADOR } else { &CLIENTE };
        let (dados, escala) = if dpi < 1.125 {
            tabela[0]
        } else if dpi < 1.375 {
            tabela[1]
        } else if dpi < 1.75 {
            tabela[2]
        } else {
            tabela[3]
        };
        let largura = (LARGURA * escala).round() as i32;
        let altura = (ALTURA * escala).round() as i32;
        let mut original = Vec::new();
        if brotli::Decompressor::new(Cursor::new(dados), 4096)
            .read_to_end(&mut original)
            .is_err()
            || original.len() != (largura * altura * 4) as usize
        {
            eprintln!("abertura: cartão inválido");
            return;
        }

        let classe: Vec<u16> = "IZIDESK_ABERTURA\0".encode_utf16().collect();
        let titulo: Vec<u16> = "IZIDESK\0".encode_utf16().collect();
        let instancia = GetModuleHandleW(null());
        let mut wc: WNDCLASSW = zeroed();
        wc.lpfnWndProc = Some(DefWindowProcW);
        wc.hInstance = instancia;
        wc.hCursor = LoadCursorW(null_mut(), IDC_APPSTARTING);
        wc.lpszClassName = classe.as_ptr();
        RegisterClassW(&wc);

        // No meio da área de trabalho do monitor principal.
        let mut area: RECT = zeroed();
        SystemParametersInfoW(SPI_GETWORKAREA, 0, &mut area as *mut RECT as *mut _, 0);
        let x = area.left + ((area.right - area.left) - largura) / 2;
        let y = area.top + ((area.bottom - area.top) - altura) / 2;
        let janela: HWND = CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
            classe.as_ptr(),
            titulo.as_ptr(),
            WS_POPUP,
            x,
            y,
            largura,
            altura,
            null_mut(),
            null_mut(),
            instancia,
            null_mut(),
        );
        if janela.is_null() {
            return;
        }

        let memoria = CreateCompatibleDC(tela);
        let mut info: BITMAPINFO = zeroed();
        info.bmiHeader.biSize = size_of::<BITMAPINFOHEADER>() as DWORD;
        info.bmiHeader.biWidth = largura;
        info.bmiHeader.biHeight = -altura; // de cima para baixo
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        info.bmiHeader.biCompression = BI_RGB;
        let mut bits = null_mut();
        let imagem = CreateDIBSection(memoria, &info, DIB_RGB_COLORS, &mut bits, null_mut(), 0);
        if imagem.is_null() || bits.is_null() {
            return;
        }
        SelectObject(memoria, imagem as _);
        let pixels = std::slice::from_raw_parts_mut(bits as *mut u8, original.len());
        pixels.copy_from_slice(&original);

        let mut fase = -std::f64::consts::FRAC_PI_2 - std::f64::consts::FRAC_PI_4;
        let mut atualiza = |fase: f64| {
            desenha_circulo(pixels, &original, largura, escala, fase);
            let mut mistura = BLENDFUNCTION {
                BlendOp: AC_SRC_OVER,
                BlendFlags: 0,
                SourceConstantAlpha: 255,
                AlphaFormat: AC_SRC_ALPHA,
            };
            let mut tamanho = SIZE {
                cx: largura,
                cy: altura,
            };
            let mut origem = POINT { x: 0, y: 0 };
            let mut posicao = POINT { x, y };
            UpdateLayeredWindow(
                janela,
                tela,
                &mut posicao,
                &mut tamanho,
                memoria,
                &mut origem,
                0,
                &mut mistura,
                ULW_ALPHA,
            );
        };
        atualiza(fase);
        if PEDIU_PARA_SAIR.load(Ordering::SeqCst) {
            DestroyWindow(janela);
            return;
        }
        ShowWindow(janela, SW_SHOWNOACTIVATE);
        SetTimer(janela, 1, INTERVALO_MS, None);

        // A janela fica até o programa abrir: o processo do empacotador termina e a leva junto.
        // Antes de um aviso, ela sai (`fecha`): o próximo passo do relógio a destrói.
        let mut msg: MSG = zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > FALSE {
            if msg.message == WM_TIMER && msg.hwnd == janela {
                if PEDIU_PARA_SAIR.load(Ordering::SeqCst) {
                    DestroyWindow(janela);
                    return;
                }
                fase += PASSO;
                atualiza(fase);
                continue;
            }
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
}

/// Abre a tela de abertura numa linha de execução própria. [operador]: a do IZIDESK Operador.
/// Uma vez só por processo.
pub fn setup(operador: bool) {
    if ESTADO
        .compare_exchange(0, 1, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        return;
    }
    std::thread::spawn(move || abre(operador));
}

/// Tira a tela de abertura (antes de um aviso) e espera ela sair, até meio segundo.
pub fn fecha() {
    PEDIU_PARA_SAIR.store(true, Ordering::SeqCst);
    if ESTADO.load(Ordering::SeqCst) == 0 {
        return;
    }
    let inicio = std::time::Instant::now();
    while ESTADO.load(Ordering::SeqCst) != SAIU
        && inicio.elapsed() < std::time::Duration::from_millis(500)
    {
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
}
