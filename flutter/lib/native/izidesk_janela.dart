// IZIDESK: ajustes de janela que o window_manager não faz direito no cartão "Suporte conectado".
//
// O cartão é desenhado dentro de uma janela transparente, com uma folga em volta para a sombra.
// Para na tela ficar só o cartão:
//  - a janela vira "solta" (WS_POPUP): sem barra de título, sem borda, sem moldura. O
//    window_manager do motor só tira a barra quando o estilo do título é "oculto", e aí deixa 1
//    pixel no alto no Windows 10 (a "linha reta"); com o estilo normal, o Windows desenhava a
//    barra inteira (a "barra branca com o ícone", 02/12);
//  - fica fora da barra de tarefas (WS_EX_TOOLWINDOW) e deixa de ser "em camadas"
//    (WS_EX_LAYERED, que o setOpacity liga), porque a transparência por pixel não combina com ela;
//  - o vidro do Windows cobre a janela toda (DwmExtendFrameIntoClientArea com -1), que junto do
//    fundo transparente (setBackgroundColor) deixa ver o que está atrás da folga;
//  - no Windows 11, sem a borda e sem o canto arredondado que ele põe por cima de tudo (no
//    Windows 10 esses dois atributos não existem: as chamadas falham sem efeito).

import 'dart:ffi' hide Size;
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _ProcuraN = IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>);
typedef _ProcuraD = int Function(int, int, Pointer<Utf16>, Pointer<Utf16>);
typedef _DonoN = Uint32 Function(IntPtr, Pointer<Uint32>);
typedef _DonoD = int Function(int, Pointer<Uint32>);
typedef _AtributoN = Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32);
typedef _AtributoD = int Function(int, int, Pointer<Void>, int);
typedef _LeEstiloN = IntPtr Function(IntPtr, Int32);
typedef _LeEstiloD = int Function(int, int);
typedef _PoeEstiloN = IntPtr Function(IntPtr, Int32, IntPtr);
typedef _PoeEstiloD = int Function(int, int, int);
typedef _PosicaoN = Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32);
typedef _PosicaoD = int Function(int, int, int, int, int, int, int);
typedef _VidroN = Int32 Function(IntPtr, Pointer<_Margens>);
typedef _VidroD = int Function(int, Pointer<_Margens>);

final class _Margens extends Struct {
  @Int32()
  external int esquerda;
  @Int32()
  external int direita;
  @Int32()
  external int cima;
  @Int32()
  external int baixo;
}

const int _kBordaDaJanela = 34; // DWMWA_BORDER_COLOR
const int _kCantoDaJanela = 33; // DWMWA_WINDOW_CORNER_PREFERENCE
const int _kSemCor = 0xFFFFFFFE; // DWMWA_COLOR_NONE
const int _kSemArredondar = 1; // DWMWCP_DONOTROUND

const int _kEstilo = -16; // GWL_STYLE
const int _kEstiloEstendido = -20; // GWL_EXSTYLE
const int _kSolta = 0x80000000; // WS_POPUP
const int _kMoldura = 0x00C00000 | // WS_CAPTION (borda + barra)
    0x00040000 | // WS_THICKFRAME
    0x00080000 | // WS_SYSMENU
    0x00020000 | // WS_MINIMIZEBOX
    0x00010000; // WS_MAXIMIZEBOX
const int _kDeFerramenta = 0x00000080; // WS_EX_TOOLWINDOW
const int _kNaBarraDeTarefas = 0x00040000; // WS_EX_APPWINDOW
const int _kEmCamadas = 0x00080000; // WS_EX_LAYERED
const int _kBordasEstendidas = 0x00000100 | 0x00000200 | 0x00000001; // WINDOWEDGE, CLIENTEDGE, DLGMODALFRAME
// SWP_NOSIZE | SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED | SWP_NOOWNERZORDER
const int _kSoRedesenhaAMoldura = 0x0001 | 0x0002 | 0x0004 | 0x0010 | 0x0020 | 0x0200;

/// As janelas de primeiro nível da [classe] que são deste processo.
List<int> _janelasDesteProcesso(DynamicLibrary user32, String classe) {
  final procura = user32.lookupFunction<_ProcuraN, _ProcuraD>('FindWindowExW');
  final dono = user32.lookupFunction<_DonoN, _DonoD>('GetWindowThreadProcessId');
  final nomeDaClasse = classe.toNativeUtf16(allocator: calloc);
  final processo = calloc<Uint32>();
  final achadas = <int>[];
  try {
    var janela = 0;
    for (var i = 0; i < 64; i++) {
      janela = procura(0, janela, nomeDaClasse, nullptr);
      if (janela == 0) break;
      dono(janela, processo);
      if (processo.value == pid) achadas.add(janela);
    }
  } finally {
    calloc.free(nomeDaClasse);
    calloc.free(processo);
  }
  return achadas;
}

/// Deixa as janelas da [classe] deste processo "soltas" e transparentes (ver o topo do
/// arquivo). Devolve uma linha para o diário: o que mudou em cada janela, ou o que falhou.
String izideskJanelaSolta(String classe) {
  if (!Platform.isWindows) return 'não é Windows';
  try {
    final user32 = DynamicLibrary.open('user32.dll');
    final dwmapi = DynamicLibrary.open('dwmapi.dll');
    final leEstilo = user32.lookupFunction<_LeEstiloN, _LeEstiloD>('GetWindowLongPtrW');
    final poeEstilo = user32.lookupFunction<_PoeEstiloN, _PoeEstiloD>('SetWindowLongPtrW');
    final posicao = user32.lookupFunction<_PosicaoN, _PosicaoD>('SetWindowPos');
    final vidro = dwmapi.lookupFunction<_VidroN, _VidroD>('DwmExtendFrameIntoClientArea');
    final atributo =
        dwmapi.lookupFunction<_AtributoN, _AtributoD>('DwmSetWindowAttribute');
    final janelas = _janelasDesteProcesso(user32, classe);
    if (janelas.isEmpty) return 'nenhuma janela $classe deste processo';
    final relato = <String>[];
    final margens = calloc<_Margens>();
    final valor = calloc<Uint32>();
    try {
      margens.ref
        ..esquerda = -1
        ..direita = -1
        ..cima = -1
        ..baixo = -1;
      for (final janela in janelas) {
        final antes = leEstilo(janela, _kEstilo);
        final depois = (antes & ~_kMoldura) | _kSolta;
        poeEstilo(janela, _kEstilo, depois);
        final antesEx = leEstilo(janela, _kEstiloEstendido);
        final depoisEx =
            (antesEx & ~(_kNaBarraDeTarefas | _kEmCamadas | _kBordasEstendidas)) | _kDeFerramenta;
        poeEstilo(janela, _kEstiloEstendido, depoisEx);
        posicao(janela, 0, 0, 0, 0, 0, _kSoRedesenhaAMoldura);
        final vidroOk = vidro(janela, margens);
        valor.value = _kSemCor;
        final bordaOk = atributo(janela, _kBordaDaJanela, valor.cast(), sizeOf<Uint32>());
        valor.value = _kSemArredondar;
        final cantoOk = atributo(janela, _kCantoDaJanela, valor.cast(), sizeOf<Uint32>());
        relato.add('estilo ${_hex(antes)} → ${_hex(depois)}, '
            'estendido ${_hex(antesEx)} → ${_hex(depoisEx)}, '
            'vidro ${vidroOk == 0 ? 'ok' : 'falhou (${_hex(vidroOk)})'}, '
            'borda do Windows 11 ${bordaOk == 0 ? 'tirada' : 'não se aplica'}, '
            'canto ${cantoOk == 0 ? 'reto' : 'não se aplica'}');
      }
    } finally {
      calloc.free(margens);
      calloc.free(valor);
    }
    return relato.join('; ');
  } catch (e) {
    return 'falhou: $e';
  }
}

String _hex(int v) => '0x${(v & 0xFFFFFFFF).toRadixString(16).toUpperCase()}';

// ---------------------------------------------------------------- a bandeja em uso
//
// Amostra aprovada bandeja-v1 (06/12/2026): o cartão sai da frente enquanto a barra de tarefas
// ou o que abre dela está em uso: os ícones ocultos, a rede, o volume, o relógio, a central de
// ações e o menu de um ícone. Vale para o mouse do técnico e para o da pessoa.

typedef _CursorN = Int32 Function(Pointer<_Ponto>);
typedef _CursorD = int Function(Pointer<_Ponto>);
typedef _NoPontoN = IntPtr Function(Int64);
typedef _NoPontoD = int Function(int);
typedef _AncestralN = IntPtr Function(IntPtr, Uint32);
typedef _AncestralD = int Function(int, int);
typedef _ClasseN = Int32 Function(IntPtr, Pointer<Utf16>, Int32);
typedef _ClasseD = int Function(int, Pointer<Utf16>, int);
typedef _FrenteN = IntPtr Function();
typedef _FrenteD = int Function();
typedef _VisivelN = Int32 Function(IntPtr);
typedef _VisivelD = int Function(int);

final class _Ponto extends Struct {
  @Int32()
  external int x;
  @Int32()
  external int y;
}

const int _kRaiz = 2; // GA_ROOT

/// A barra de tarefas (a principal e a de outro monitor) e os painéis que abrem dela.
const Set<String> _kBarraDeTarefas = {
  'Shell_TrayWnd',
  'Shell_SecondaryTrayWnd',
  'NotifyIconOverflowWindow', // ícones ocultos (Windows 10)
  'TopLevelWindowForOverflowXamlIsland', // ícones ocultos (Windows 11)
};

/// O que fica na frente quando um painel da bandeja está aberto: os de cima, mais rede, volume,
/// relógio e central de ações (Windows 10 e 11), as miniaturas da barra e os menus.
const Set<String> _kPaineisDaBandeja = {
  ..._kBarraDeTarefas,
  'Windows.UI.Core.CoreWindow',
  'ControlCenterWindow',
  'Xaml_WindowedPopupClass',
  'TaskListThumbnailWnd',
  '#32768',
};

_IzideskBandeja? _bandeja;

class _IzideskBandeja {
  final _CursorD cursor;
  final _NoPontoD noPonto;
  final _AncestralD ancestral;
  final _ClasseD classe;
  final _FrenteD frente;
  final _VisivelD visivel;
  final _ProcuraD procura;
  _IzideskBandeja(DynamicLibrary u)
      : cursor = u.lookupFunction<_CursorN, _CursorD>('GetCursorPos'),
        noPonto = u.lookupFunction<_NoPontoN, _NoPontoD>('WindowFromPoint'),
        ancestral = u.lookupFunction<_AncestralN, _AncestralD>('GetAncestor'),
        classe = u.lookupFunction<_ClasseN, _ClasseD>('GetClassNameW'),
        frente = u.lookupFunction<_FrenteN, _FrenteD>('GetForegroundWindow'),
        visivel = u.lookupFunction<_VisivelN, _VisivelD>('IsWindowVisible'),
        procura = u.lookupFunction<_ProcuraN, _ProcuraD>('FindWindowExW');
}

String _classeDe(_IzideskBandeja b, int janela, Pointer<Utf16> buf) {
  if (janela == 0) return '';
  final n = b.classe(janela, buf, 128);
  return n > 0 ? buf.toDartString(length: n) : '';
}

/// A barra de tarefas ou um painel/menu da bandeja está em uso agora: o mouse está sobre a barra
/// (ou sobre os ícones ocultos), um painel dela está na frente, ou há um menu aberto.
bool izideskBandejaEmUso() {
  if (!Platform.isWindows) return false;
  try {
    final b = _bandeja ??= _IzideskBandeja(DynamicLibrary.open('user32.dll'));
    final ponto = calloc<_Ponto>();
    final buf = calloc<Uint16>(130).cast<Utf16>();
    try {
      if (b.cursor(ponto) != 0) {
        // WindowFromPoint recebe o POINT por valor: no x64, os 8 bytes vão num registrador.
        final empacotado = (ponto.ref.y << 32) | (ponto.ref.x & 0xFFFFFFFF);
        final sob = b.noPonto(empacotado);
        final raiz = sob == 0 ? 0 : b.ancestral(sob, _kRaiz);
        if (_kBarraDeTarefas.contains(_classeDe(b, raiz, buf))) return true;
      }
      if (_kPaineisDaBandeja.contains(_classeDe(b, b.frente(), buf))) return true;
      final menu = '#32768'.toNativeUtf16(allocator: calloc);
      try {
        final aberto = b.procura(0, 0, menu, nullptr);
        if (aberto != 0 && b.visivel(aberto) != 0) return true;
      } finally {
        calloc.free(menu);
      }
      return false;
    } finally {
      calloc.free(ponto);
      calloc.free(buf);
    }
  } catch (_) {
    return false;
  }
}
