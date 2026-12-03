// IZIDESK Operador: a janela "Salvar como" do Windows para a captura de tela, com o nome sugerido e
// o tipo do arquivo em português (amostra acabamento-v1, item 6).
//
// O file_picker do motor monta o filtro sempre como "Files (*.png)", em inglês, e o nome sugerido
// era "screenshot_<número>". A janela é a mesma do Windows (GetSaveFileNameW); muda o que o
// programa passa a ela: "Imagem PNG (*.png)" e "Captura <ESTAÇÃO> 02-12-2026 20h34".
//
// A janela do Windows prende quem a chama até a pessoa escolher. Por isso ela roda numa isolate à
// parte: a tela do Operador continua desenhando enquanto a janela está aberta.

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// O nome sugerido para a captura da [estacao], com a data e a hora de [quando].
String izideskNomeDaCaptura(String estacao, DateTime quando) {
  String dois(int n) => n.toString().padLeft(2, '0');
  // O Windows não aceita estes sinais no nome de um arquivo.
  final limpo = estacao.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').trim();
  final data = '${dois(quando.day)}-${dois(quando.month)}-${quando.year}';
  final hora = '${dois(quando.hour)}h${dois(quando.minute)}';
  return limpo.isEmpty ? 'Captura $data $hora' : 'Captura $limpo $data $hora';
}

/// Abre o "Salvar como" do Windows para uma imagem PNG. Devolve o caminho escolhido (com .png) ou
/// null se a pessoa cancelar.
Future<String?> izideskSalvarPngComo({required String nomeSugerido}) async {
  if (!Platform.isWindows) return null;
  final dono = GetForegroundWindow();
  final pasta = _izPastaDeImagens();
  return Isolate.run(() => _izAbreSalvarComo(dono, nomeSugerido, pasta));
}

String? _izPastaDeImagens() {
  final perfil = Platform.environment['USERPROFILE'];
  if (perfil == null || perfil.isEmpty) return null;
  final imagens = '$perfil\\Pictures';
  return Directory(imagens).existsSync() ? imagens : null;
}

String? _izAbreSalvarComo(int dono, String nomeSugerido, String? pasta) {
  const tamanho = 1024;
  final com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
  final ofn = calloc<OPENFILENAME>();
  final arquivo = wsalloc(tamanho);
  // O filtro do Windows: pares "nome visível\0padrão\0", terminados por mais um \0.
  final filtro = 'Imagem PNG (*.png)\u0000*.png\u0000\u0000'.toNativeUtf16();
  final titulo = 'Salvar como...'.toNativeUtf16();
  final extensao = 'png'.toNativeUtf16();
  final inicial = pasta == null ? nullptr : pasta.toNativeUtf16();
  try {
    final sugerido = nomeSugerido.length >= tamanho
        ? nomeSugerido.substring(0, tamanho - 1)
        : nomeSugerido;
    // O campo do nome vem preenchido com o sugerido (UTF-16, terminado em 0).
    final letras = arquivo.cast<Uint16>();
    for (var i = 0; i < sugerido.length; i++) {
      letras[i] = sugerido.codeUnitAt(i);
    }
    letras[sugerido.length] = 0;
    ofn.ref
      ..lStructSize = sizeOf<OPENFILENAME>()
      ..hwndOwner = dono
      ..lpstrFilter = filtro
      ..nFilterIndex = 1
      ..lpstrFile = arquivo
      ..nMaxFile = tamanho
      ..lpstrInitialDir = inicial
      ..lpstrTitle = titulo
      ..lpstrDefExt = extensao
      ..Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR | OFN_EXPLORER;
    if (GetSaveFileName(ofn) == 0) return null;
    final escolhido = arquivo.toDartString();
    if (escolhido.isEmpty) return null;
    return escolhido.toLowerCase().endsWith('.png') ? escolhido : '$escolhido.png';
  } finally {
    // Cada memória volta para quem a deu: calloc (estrutura e campo do nome) e malloc (os
    // textos do toNativeUtf16).
    calloc.free(ofn);
    calloc.free(arquivo);
    malloc.free(filtro);
    malloc.free(titulo);
    malloc.free(extensao);
    if (inicial != nullptr) malloc.free(inicial);
    if (com == S_OK || com == S_FALSE) CoUninitialize();
  }
}
