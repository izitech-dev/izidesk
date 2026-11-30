// IZIDESK Operador: onde ficam as miniaturas dos cartões.
//
// A miniatura é a última tela de um atendimento, guardada só neste computador. Quem a grava é a
// janela da sessão (models/model.dart); quem a mostra é a janela principal do Operador.

import 'dart:io';

import 'package:flutter_hbb/models/platform_model.dart';

String izideskPastaDasMiniaturas() {
  final base = Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
  return '$base\\${bind.mainGetAppNameSync()}\\miniaturas';
}

/// O arquivo da miniatura de uma Estação, pelo ID do motor. Cria a pasta se faltar.
String izideskCaminhoDaMiniatura(String idDoMotor) {
  final pasta = Directory(izideskPastaDasMiniaturas());
  try {
    if (!pasta.existsSync()) {
      pasta.createSync(recursive: true);
    }
  } catch (_) {
    // Sem a pasta a captura só não é guardada.
  }
  final nome = idDoMotor.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_');
  return '${pasta.path}\\$nome.png';
}
