// IZIDESK Operador: onde ficam as miniaturas dos cartões.
//
// A miniatura é a última tela de um atendimento, guardada só neste computador. Quem a grava é a
// janela da sessão (models/model.dart); quem a mostra é a janela principal do Operador.

import 'dart:io';

import 'package:flutter_hbb/models/platform_model.dart';

bool _grafiaConferida = false;

/// `%APPDATA%\<programa>\Miniaturas` (até a 2.0.0.27, "miniaturas": a pasta antiga é renomeada na
/// primeira vez; o Windows não muda sozinho a grafia de uma pasta que já existe).
String izideskPastaDasMiniaturas() {
  final base = Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
  final app = '$base\\${bind.mainGetAppNameSync()}';
  final pasta = '$app\\Miniaturas';
  if (!_grafiaConferida) {
    _grafiaConferida = true;
    try {
      for (final entrada in Directory(app).listSync(followLinks: false)) {
        final nome = entrada.path.split('\\').last;
        if (entrada is Directory && nome != 'Miniaturas' && nome.toLowerCase() == 'miniaturas') {
          // Em dois passos, por um nome de passagem: no Windows, o Dart apaga o destino que já
          // existe antes de renomear, e "Miniaturas" é a própria pasta com outra grafia.
          final passagem = Directory('$app\\Miniaturas.renomeando');
          if (passagem.existsSync()) break;
          final meio = entrada.renameSync(passagem.path);
          try {
            meio.renameSync(pasta);
          } catch (_) {
            // Não deu o segundo passo: volta o nome de antes (o caminho vale do mesmo jeito).
            meio.renameSync(entrada.path);
          }
          break;
        }
      }
    } catch (_) {
      // Se não der agora (arquivo aberto), o caminho vale do mesmo jeito.
    }
  }
  return pasta;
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
