// IZIDESK: um ajuste de janela que o window_manager não oferece.
//
// O Windows 11 desenha borda e canto arredondado próprios em toda janela, por cima do que o
// programa desenha. No cartão "Suporte conectado" (janela transparente, o cartão desenhado
// dentro dela) isso apareceria como um retângulo em volta do cartão. Aqui os dois saem.
// No Windows 10 esses atributos não existem: as chamadas falham sem efeito.

import 'dart:ffi' hide Size;
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _ProcuraN = IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>);
typedef _ProcuraD = int Function(int, int, Pointer<Utf16>, Pointer<Utf16>);
typedef _DonoN = Uint32 Function(IntPtr, Pointer<Uint32>);
typedef _DonoD = int Function(int, Pointer<Uint32>);
typedef _AtributoN = Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32);
typedef _AtributoD = int Function(int, int, Pointer<Void>, int);

const int _kBordaDaJanela = 34; // DWMWA_BORDER_COLOR
const int _kCantoDaJanela = 33; // DWMWA_WINDOW_CORNER_PREFERENCE
const int _kSemCor = 0xFFFFFFFE; // DWMWA_COLOR_NONE
const int _kSemArredondar = 1; // DWMWCP_DONOTROUND

/// Tira a borda e o canto arredondado que o Windows 11 põe nas janelas deste processo.
void izideskTiraBordaDoWindows(String classe) {
  if (!Platform.isWindows) return;
  try {
    final user32 = DynamicLibrary.open('user32.dll');
    final dwmapi = DynamicLibrary.open('dwmapi.dll');
    final procura = user32.lookupFunction<_ProcuraN, _ProcuraD>('FindWindowExW');
    final dono = user32.lookupFunction<_DonoN, _DonoD>('GetWindowThreadProcessId');
    final atributo =
        dwmapi.lookupFunction<_AtributoN, _AtributoD>('DwmSetWindowAttribute');
    final nomeDaClasse = classe.toNativeUtf16(allocator: calloc);
    final processo = calloc<Uint32>();
    final valor = calloc<Uint32>();
    try {
      var janela = 0;
      // As janelas de primeiro nível desta classe; só as deste processo.
      for (var i = 0; i < 64; i++) {
        janela = procura(0, janela, nomeDaClasse, nullptr);
        if (janela == 0) break;
        dono(janela, processo);
        if (processo.value != pid) continue;
        valor.value = _kSemCor;
        atributo(janela, _kBordaDaJanela, valor.cast(), sizeOf<Uint32>());
        valor.value = _kSemArredondar;
        atributo(janela, _kCantoDaJanela, valor.cast(), sizeOf<Uint32>());
      }
    } finally {
      calloc.free(nomeDaClasse);
      calloc.free(processo);
      calloc.free(valor);
    }
  } catch (_) {}
}
