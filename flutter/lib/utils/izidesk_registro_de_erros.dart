// IZIDESK — o registro dos erros da tela.
//
// No programa compilado, um erro de tela vira um retângulo cinza e não deixa rastro. Aqui cada
// erro vai para um arquivo, ao lado dos registros do motor:
//
//   %APPDATA%\<nome do programa>\Registros\Janela\erros-da-tela.log
//   %APPDATA%\<nome do programa>\Registros\Cartão\erros-da-tela.log   (o cartão do atendimento)
//
// (até a 2.0.0.27, em "log"; a pasta de registros mudou em 06/12/2026, a pedido do dono)
//
// (IZIDESK-Operador ou IZIDESK.) O arquivo guarda a hora, a janela, o erro e o caminho dele no
// código. Não guarda senha nem token: só o que o próprio erro diz. Passou de 1 MB, fica com o
// último quarto e segue.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

const int _kTamanhoMaximo = 1024 * 1024;
const int _kLinhasDaPilha = 40;

File? _arquivo;
String _janela = '';

void izideskRegistraErrosDaTela(List<String> args) {
  if (!Platform.isWindows) return;
  try {
    final appData = Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) return;
    final exe = Platform.resolvedExecutable.split(RegExp(r'[\\/]')).last;
    final nome = exe.toLowerCase().endsWith('.exe') ? exe.substring(0, exe.length - 4) : exe;
    if (nome.isEmpty) return;
    // O cartão "Suporte conectado" é outro processo (`--cm`): grava na pasta dele, como o motor.
    final cartao = args.isNotEmpty && args.first == '--cm';
    final parte = cartao ? 'Cartão' : 'Janela';
    _arquivo = File('$appData\\$nome\\Registros\\$parte\\erros-da-tela.log');
    _janela = cartao
        ? 'cartão do atendimento'
        : args.length > 1 && args.first == 'multi_window'
            ? 'janela ${args[1]}'
            : 'janela principal';
  } catch (_) {
    return;
  }

  final anterior = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails detalhes) {
    _grava('tela', detalhes.exception, detalhes.stack,
        contexto: detalhes.context?.toDescription());
    if (anterior != null) {
      anterior(detalhes);
    } else {
      FlutterError.presentError(detalhes);
    }
  };

  final anteriorDaPlataforma = ui.PlatformDispatcher.instance.onError;
  ui.PlatformDispatcher.instance.onError = (Object erro, StackTrace pilha) {
    _grava('fora da tela', erro, pilha);
    return anteriorDaPlataforma?.call(erro, pilha) ?? false;
  };
}

void _grava(String tipo, Object erro, StackTrace? pilha, {String? contexto}) {
  final arquivo = _arquivo;
  if (arquivo == null) return;
  try {
    final pasta = arquivo.parent;
    if (!pasta.existsSync()) pasta.createSync(recursive: true);
    if (arquivo.existsSync() && arquivo.lengthSync() > _kTamanhoMaximo) {
      final texto = arquivo.readAsStringSync();
      arquivo.writeAsStringSync(texto.substring(texto.length - _kTamanhoMaximo ~/ 4));
    }
    final linhas = (pilha?.toString() ?? '').split('\n');
    final trecho = linhas.take(_kLinhasDaPilha).join('\n');
    final quando = DateTime.now().toIso8601String();
    final registro = StringBuffer()
      ..writeln('===== $quando · $_janela · erro $tipo')
      ..writeln(erro.toString());
    if (contexto != null && contexto.isNotEmpty) registro.writeln('onde: $contexto');
    if (trecho.isNotEmpty) registro.writeln(trecho);
    arquivo.writeAsStringSync(registro.toString(), mode: FileMode.append, flush: true);
  } catch (_) {
    // Sem como gravar: o programa segue, como seguiria sem o registro.
  }
}
