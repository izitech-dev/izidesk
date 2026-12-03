// IZIDESK Operador — instalar o IZIDESK na Estação pela barra da sessão, e a permissão de
// administrador (amostra aprovada teste7-v1).
//
// Instalar: numa Estação com o IZIDESK portátil (o Cliente novo avisa que aceita), o técnico pede
// pela barra ou pelo menu Ações. Quem autoriza é a pessoa (clica em Sim na janela do Windows) ou a
// conta de um administrador que o técnico informa (computador de domínio): aí a pessoa só clica em
// Sim, sem digitar senha. A Estação conta o andamento; quando o portátil fecha, a conexão cai e a
// aba espera a Estação voltar pela versão instalada, por até 2 minutos, com a senha nova pedida à
// Plataforma.
//
// Permissão de administrador: o "Pedir Elevação" do motor, com o mesmo bloco "Quem autoriza". Com
// ela, o técnico clica e digita nas janelas de administrador até o fim do atendimento.
//
// A senha do administrador vai pela conexão criptografada, é usada uma vez e não fica guardada:
// nem aqui, nem na Estação, nem no diário.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// Quanto a aba espera o Sim na janela do Windows.
const Duration kIzideskEsperaDoSim = Duration(minutes: 2);

/// Quanto a aba espera a Estação voltar pela versão instalada.
const Duration kIzideskEsperaDaVoltaInstalada = Duration(minutes: 2);

/// Quanto a aba espera a Estação responder ao pedido (conferir a conta leva alguns segundos).
const Duration _kIzEsperaDoPedido = Duration(seconds: 30);

/// Quanto a aba espera a instalação terminar depois do Sim.
const Duration _kIzEsperaDaInstalacao = Duration(minutes: 5);

int _izGeracaoDasInstalacoes = 0;
final Map<String, Timer> _izPrazos = {};

/// Quando o técnico parou de esperar o Sim em cada Estação: a janela do Windows continua lá, e o
/// "esperando o Sim" que a Estação ainda mandar não reabre o cartão (só "instalando" e "feito").
final Map<String, DateTime> _izCancelouEm = {};

/// Quando a Estação avisou "feito" em cada Estação: o portátil sai em instantes.
final Map<String, DateTime> _izFeitoEm = {};

/// O último usuário escrito em cada Estação, para "Tentar de novo" (a senha nunca é lembrada).
final Map<String, String> _izUsuarioEscrito = {};

/// A última escolha de "Quem autoriza" em cada Estação. Sem escolha, a conta de um administrador
/// (como na amostra teste7-v1).
final Map<String, bool> _izEscolheuConta = {};

bool _izComContaPorPadrao(String motor) => _izEscolheuConta[motor] ?? true;

void _izMuda(String motor, IzInstalacao? instalacao) {
  final mapa = Map<String, IzInstalacao>.from(izideskInstalacoes.value);
  if (instalacao == null) {
    mapa.remove(motor);
  } else {
    mapa[motor] = instalacao;
  }
  izideskInstalacoes.value = mapa;
}

void _izTira(String motor) {
  _izPrazos.remove(motor)?.cancel();
  _izFeitoEm.remove(motor);
  izideskEsqueceInstalacao(motor);
}

void _izPrazo(String motor, Duration quanto, VoidCallback fim) {
  _izPrazos.remove(motor)?.cancel();
  _izPrazos[motor] = Timer(quanto, () {
    _izPrazos.remove(motor);
    fim();
  });
}

/// A Estação desta sessão aceita a instalação pela barra: o Cliente portátil novo, com o teclado
/// e o mouse liberados para esta sessão (sem eles a Estação recusa o pedido).
bool izideskPodeInstalar(FFI ffi) {
  if (!izideskOperador || ffi.connType != ConnType.defaultConn) return false;
  final pi = ffi.ffiModel.pi;
  return pi.platformAdditions['izidesk_instalar'] == true &&
      !pi.isInstalled &&
      ffi.ffiModel.keyboard;
}

// ---------------------------------------------------------------- quem autoriza

/// O que o técnico escolheu em "Quem autoriza na Estação".
class _IzQuemAutoriza {
  bool comConta;
  final TextEditingController usuario;
  final TextEditingController senha = TextEditingController();
  bool verSenha = false;
  String erro = '';
  _IzQuemAutoriza({required this.comConta, String usuario = ''})
      : usuario = TextEditingController(text: usuario);

  bool get preenchido => !comConta || (usuario.text.trim().isNotEmpty && senha.text.isNotEmpty);

  /// O diálogo fechou: a senha sai do campo na hora; os controladores são descartados depois,
  /// quando os campos já saíram da tela (descartar antes quebraria os campos ainda montados).
  void descarta() {
    senha.clear();
    usuario.clear();
    Future.delayed(const Duration(seconds: 1), () {
      usuario.dispose();
      senha.dispose();
    });
  }
}

Widget _izCampoDeTexto(IzCores c, TextEditingController controller,
    {bool senha = false, bool ver = false, bool autofocus = false, Widget? sufixo}) {
  OutlineInputBorder borda(Color cor, double largura) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: cor, width: largura),
      );
  return TextField(
    controller: controller,
    autofocus: autofocus,
    obscureText: senha && !ver,
    enableSuggestions: !senha,
    autocorrect: false,
    cursorColor: c.texto,
    style: izTexto(13.4, c.texto, w: FontWeight.w500),
    decoration: InputDecoration(
      isDense: true,
      filled: true,
      fillColor: c.surf2,
      hoverColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
      enabledBorder: borda(c.linha2, 1),
      border: borda(c.linha2, 1),
      focusedBorder: borda(c.ciano, 1.5),
      suffixIcon: sufixo,
      suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 30),
    ),
  );
}

/// O bloco "Quem autoriza na Estação" (amostra teste7-v1): a pessoa clica em Sim, ou a conta de
/// um administrador (usuário e senha), com a nota de que a senha não fica guardada.
Widget _izBlocoQuemAutoriza(IzCores c, _IzQuemAutoriza q, StateSetter setState) {
  Widget opcao(bool conta, String titulo, String texto) {
    final on = q.comConta == conta;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: IzSobre(
        aoTocar: () => setState(() {
          q.comConta = conta;
          q.erro = '';
        }),
        builder: (sobre) => Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: on ? c.cianoSuave : (sobre ? c.quieto : c.surf),
            border: Border.all(color: on ? c.ciano : c.linha, width: 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 16,
                height: 16,
                margin: const EdgeInsets.only(top: 2),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: on ? c.ciano : c.linha2, width: 2),
                ),
                child: on
                    ? Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: c.ciano, shape: BoxShape.circle))
                    : null,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: izTexto(13.4, c.texto, w: FontWeight.w700, lh: 18)),
                    Text(texto, style: izTexto(12.2, c.apagado, lh: 17)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget rotulo(String texto) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Text(texto, style: izTexto(12, c.texto2, w: FontWeight.w700)),
      );

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 16),
      Text('QUEM AUTORIZA NA ESTAÇÃO',
          style: izTexto(11, c.apagado, w: FontWeight.w700, ls: 0.9)),
      const SizedBox(height: 8),
      opcao(false, 'A pessoa clica em Sim',
          'Quando a conta dela é de administrador. A janela do Windows aparece na tela dela.'),
      opcao(true, 'Usar a conta de um administrador',
          'Computador de domínio ou conta sem permissão. A pessoa só clica em Sim, sem digitar senha.'),
      if (q.comConta) ...[
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  rotulo('Usuário'),
                  _izCampoDeTexto(c, q.usuario, autofocus: q.usuario.text.isEmpty),
                  const SizedBox(height: 5),
                  Text('usuário, DOMÍNIO\\usuário ou usuário@domínio',
                      style: izTexto(11.6, c.apagado, lh: 15)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  rotulo('Senha'),
                  _izCampoDeTexto(
                    c,
                    q.senha,
                    senha: true,
                    ver: q.verSenha,
                    autofocus: q.usuario.text.isNotEmpty,
                    sufixo: Tooltip(
                      message: q.verSenha ? 'Esconder a senha' : 'Mostrar a senha',
                      waitDuration: const Duration(milliseconds: 500),
                      child: IzSobre(
                        aoTocar: () => setState(() => q.verSenha = !q.verSenha),
                        builder: (sobre) => Container(
                          width: 30,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: sobre ? c.quieto : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: izIcone(q.verSenha ? 'olhoFechado' : 'olho', 16, c.apagado),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: izIcone('cadeado', 14, c.apagado),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  'A senha vai pela conexão criptografada, é usada uma vez e não fica guardada: '
                  'nem neste computador, nem na Estação.',
                  style: izTexto(12, c.apagado, lh: 17)),
            ),
          ],
        ),
      ],
      if (q.erro.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(q.erro, style: izTexto(12, c.ruim, w: FontWeight.w600)),
        ),
    ],
  );
}

/// A faixa ciano de informação dos diálogos (amostra teste7-v1).
Widget _izFaixa(IzCores c, String icone, List<InlineSpan> texto) {
  return Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: c.cianoSuave,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: izIcone(icone, 16, c.ciano),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(TextSpan(children: texto),
              style: izTexto(12.8, c.texto2, lh: 18)),
        ),
      ],
    ),
  );
}

/// Um diálogo do Operador com o cabeçalho (ícone, título, texto) e, embaixo, o corpo na largura
/// inteira (a faixa e o bloco "Quem autoriza" da amostra teste7-v1). Enter aperta o botão
/// principal; Esc, o primeiro.
void _izMostraLargo(
  OverlayDialogManager dialogManager, {
  required String tag,
  required String icone,
  required String titulo,
  required String texto,
  required Widget Function(IzCores c, StateSetter setState) corpo,
  required List<IzBotaoDoDialogo> Function(VoidCallback fecha, StateSetter setState) botoes,
  VoidCallback? aoFechar,
}) {
  dialogManager.dismissByTag(tag);
  // [aoFechar] roda em qualquer saída: pelos botões, pelo Esc, ou quando o diálogo é tirado de
  // fora (aberto de novo, primeira imagem, aviso de fim).
  dialogManager.show((setState, close, context) {
    void fecha() => close();

    final lista = botoes(fecha, setState);
    IzBotaoDoDialogo? confirma;
    for (final b in lista) {
      if (b.tipo != IzTipoDeBotao.secundario) confirma = b;
    }
    final cancela = lista.isEmpty ? null : lista.first;
    final c = IzCores.of(context);
    return IzDialogo(
      aoConfirmar: confirma?.aoTocar,
      aoCancelar: cancela?.aoTocar,
      corpo: IzTeclas(
        aoConfirmar: confirma?.aoTocar,
        aoCancelar: cancela?.aoTocar,
        filho: izVeu(
          context,
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
            child: Container(
              width: 500,
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              decoration: izCaixaDoDialogo(c),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        izQuadroDoIcone(c, icone),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: 2),
                              Text(titulo, style: izTexto(17, c.texto, w: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text(texto, style: izTexto(13.4, c.texto2, lh: 19)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    corpo(c, setState),
                    const SizedBox(height: 18),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final b in lista)
                          izBotao(c, b.texto, aoTocar: b.aoTocar, tipo: b.tipo, icone: b.icone),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }, tag: tag).then((_) => aoFechar?.call(), onError: (_) => aoFechar?.call());
}

String _izTagDoInstalar(SessionID sessionId) => '$sessionId-izidesk-instalar';
String _izTagDoErroDoInstalar(SessionID sessionId) => '$sessionId-izidesk-instalar-erro';
String _izTagDaPermissao(SessionID sessionId) => '$sessionId-request-elevation';
String _izTagDoSim(SessionID sessionId) => '$sessionId-wait-uac';

// ---------------------------------------------------------------- instalar

/// "Instalar o IZIDESK na …" (amostra teste7-v1): a faixa de que a conexão volta sozinha e o
/// bloco "Quem autoriza".
void izideskAbreInstalar(FFI ffi) {
  final motor = ffi.id;
  if (!izideskPodeInstalar(ffi) || izideskInstalando(motor)) return;
  final nome = izideskNomeDaEstacao(motor);
  final q = _IzQuemAutoriza(
      comConta: _izComContaPorPadrao(motor), usuario: _izUsuarioEscrito[motor] ?? '');
  var descartado = false;
  void descarta() {
    if (descartado) return;
    descartado = true;
    q.descarta();
  }

  _izMostraLargo(
    ffi.dialogManager,
    tag: _izTagDoInstalar(ffi.sessionId),
    icone: 'instalar',
    titulo: 'Instalar o IZIDESK na $nome',
    texto: 'Instalado, o IZIDESK atende esta Estação a qualquer hora: depois de reiniciar, na tela '
        'de login e nas janelas de administrador do Windows, sem ninguém abrir o programa.',
    corpo: (c, setState) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _izFaixa(c, 'info', [
          const TextSpan(text: 'A conexão cai por alguns segundos durante a instalação e '),
          TextSpan(
              text: 'volta sozinha, nesta aba',
              style: izTexto(12.8, c.texto, w: FontWeight.w700, lh: 18)),
          const TextSpan(text: '.'),
        ]),
        _izBlocoQuemAutoriza(c, q, setState),
      ],
    ),
    aoFechar: descarta,
    botoes: (fecha, setState) => [
      IzBotaoDoDialogo('Cancelar', fecha),
      IzBotaoDoDialogo('Instalar', () {
        if (!q.preenchido) {
          setState(() => q.erro = 'Preencha o usuário e a senha do administrador.');
          return;
        }
        final usuario = q.comConta ? q.usuario.text.trim() : '';
        final senha = q.comConta ? q.senha.text : '';
        _izEscolheuConta[motor] = q.comConta;
        if (q.comConta) _izUsuarioEscrito[motor] = usuario;
        fecha();
        _izPedeInstalacao(ffi, usuario, senha);
      }, tipo: IzTipoDeBotao.principal, icone: 'instalar'),
    ],
  );
}

void _izPedeInstalacao(FFI ffi, String usuario, String senha) {
  final motor = ffi.id;
  final nome = izideskNomeDaEstacao(motor);
  final comConta = usuario.isNotEmpty;
  final geracao = ++_izGeracaoDasInstalacoes;
  _izCancelouEm.remove(motor);
  _izMuda(
      motor,
      IzInstalacao('pedindo',
          comConta: comConta,
          sessionId: ffi.sessionId,
          desde: DateTime.now(),
          geracao: geracao));
  izideskDiario(comConta
      ? '$nome: pediu a instalação do IZIDESK com a conta de administrador $usuario'
      : '$nome: pediu a instalação do IZIDESK (a pessoa autoriza)');
  bind
      .mainGetCommon(
          key: 'izidesk-instalar:${jsonEncode({
            'sessao': ffi.sessionId.toString(),
            'usuario': usuario,
            'senha': senha,
          })}')
      .then((r) {
    if (r != 'ok' && izideskInstalacoes.value[motor]?.geracao == geracao) {
      _izTira(motor);
      _izAvisoDeErro(ffi, 'servico');
    }
  });
  _izPrazo(motor, _kIzEsperaDoPedido, () {
    final atual = izideskInstalacoes.value[motor];
    if (atual == null || atual.geracao != geracao || atual.etapa != 'pedindo') return;
    _izTira(motor);
    izideskDiario('$nome: a Estação não respondeu ao pedido de instalação');
    _izAvisoDeErro(ffi, 'nao-respondeu');
  });
}

/// O andamento que a Estação mandou: "esperando-sim", "instalando", "feito", "cancelada", "erro".
void izideskAoReceberInstalacao(
    String motor, SessionID sessionId, OverlayDialogManager dialogManager, String estado, String erro) {
  if (!izideskOperador) return;
  final nome = izideskNomeDaEstacao(motor);
  final atual = izideskInstalacoes.value[motor];
  final FFI? ffi = Get.isRegistered<FFI>(tag: motor) ? Get.find<FFI>(tag: motor) : null;
  IzInstalacao nova(String etapa) =>
      atual?.em(etapa) ??
      IzInstalacao(etapa,
          comConta: false,
          sessionId: sessionId,
          desde: DateTime.now(),
          geracao: ++_izGeracaoDasInstalacoes);
  switch (estado) {
    case 'esperando-sim':
      if (atual?.etapa == 'sim') return;
      // O técnico parou de esperar este Sim: a janela do Windows continua na tela da pessoa,
      // e a aba só volta a acompanhar se a instalação andar.
      final cancelou = _izCancelouEm[motor];
      if (atual == null &&
          cancelou != null &&
          DateTime.now().difference(cancelou) < kIzideskEsperaDoSim) {
        return;
      }
      _izCancelouEm.remove(motor);
      dialogManager.dismissByTag(_izTagDoErroDoInstalar(sessionId));
      izideskDiario('$nome: instalação: esperando o Sim na janela do Windows');
      final i = nova('sim');
      _izMuda(motor, i);
      _izPrazo(motor, kIzideskEsperaDoSim, () {
        final agora = izideskInstalacoes.value[motor];
        if (agora == null || agora.geracao != i.geracao || agora.etapa != 'sim') return;
        _izTira(motor);
        izideskDiario('$nome: instalação: 2 minutos sem o Sim');
        if (ffi != null) _izAvisoDeErro(ffi, 'sem-resposta');
      });
      return;
    case 'instalando':
      // Voltando, um relato só chega por uma conexão nova: a aba voltou ao portátil, que ainda
      // instala. Segue acompanhando a instalação.
      if (atual?.etapa == 'instalando') return;
      _izCancelouEm.remove(motor);
      dialogManager.dismissByTag(_izTagDoErroDoInstalar(sessionId));
      izideskDiario('$nome: instalação: autorizada, instalando');
      final i = nova('instalando');
      _izMuda(motor, i);
      // Uma instalação que não termina não pode prender a sessão debaixo do cartão.
      _izPrazo(motor, _kIzEsperaDaInstalacao, () {
        final agora = izideskInstalacoes.value[motor];
        if (agora == null || agora.geracao != i.geracao || agora.etapa != 'instalando') return;
        _izTira(motor);
        izideskDiario('$nome: instalação: 5 minutos sem terminar');
        if (ffi != null) _izAvisoDeErro(ffi, '');
      });
      return;
    case 'feito':
      _izFeitoEm[motor] = DateTime.now();
      // Sem cartão (a aba voltou ao portátil, que está saindo, e a imagem chegou antes do
      // relato; ou a pessoa clicou em Sim depois do Cancelar): a aba passa a esperar a versão
      // instalada do mesmo jeito.
      if (atual == null) _izMuda(motor, nova('instalando'));
      dialogManager.dismissByTag(_izTagDoErroDoInstalar(sessionId));
      izideskMarcaVoltandoDaInstalacao(motor, sessionId, feito: true);
      return;
    case 'cancelada':
    case 'erro':
      // (Voltando, também vale: o relato veio do portátil, numa conexão nova.)
      _izTira(motor);
      izideskDiario('$nome: instalação: $estado${erro.isEmpty ? '' : ' ($erro)'}');
      // O técnico já tinha parado de esperar: o fim fica só no diário.
      final cancelou = _izCancelouEm[motor];
      if (atual == null &&
          cancelou != null &&
          DateTime.now().difference(cancelou) < kIzideskEsperaDoSim) {
        return;
      }
      if (ffi != null) _izAvisoDeErro(ffi, estado == 'cancelada' ? 'cancelada' : erro);
      return;
  }
}

/// A instalação terminou ([feito], a Estação avisou) ou a conexão caiu com ela andando: a aba
/// espera a Estação voltar pela versão instalada. Uma queda ainda no pedido não é a instalação.
void izideskMarcaVoltandoDaInstalacao(String motor, SessionID sessionId, {bool feito = false}) {
  final atual = izideskInstalacoes.value[motor];
  if (atual == null || atual.etapa == 'voltando') return;
  if (atual.etapa != 'instalando' && atual.etapa != 'sim' && !feito) return;
  final nome = izideskNomeDaEstacao(motor);
  izideskDiario(feito
      ? '$nome: instalação: feita; esperando a Estação voltar pela versão instalada'
      : atual.etapa == 'sim'
          ? '$nome: instalação: a conexão caiu esperando o Sim; esperando a Estação voltar'
          : '$nome: instalação: a conexão caiu instalando; esperando a Estação voltar pela '
              'versão instalada');
  final i = atual.em('voltando');
  _izMuda(motor, i);
  _izPrazo(motor, kIzideskEsperaDaVoltaInstalada + const Duration(seconds: 10), () {
    final agora = izideskInstalacoes.value[motor];
    if (agora != null && agora.geracao == i.geracao) _izTira(motor);
  });
}

/// A instalação chegou à janela do Windows (esperando o Sim, instalando, ou voltando pela versão
/// instalada): uma queda da conexão agora é a instalação andando (o lote da instalação, a
/// versão instalada subindo, o portátil saindo). Antes disso ('pedindo'), é uma queda comum.
bool izideskInstalacaoAndando(String motor) {
  final etapa = izideskInstalacoes.value[motor]?.etapa;
  return etapa == 'sim' || etapa == 'instalando' || etapa == 'voltando';
}

/// A aba está esperando a Estação voltar pela versão instalada, ainda dentro do prazo.
bool izideskVoltandoDaInstalacao(String motor) {
  final i = izideskInstalacoes.value[motor];
  return i != null &&
      i.etapa == 'voltando' &&
      DateTime.now().difference(i.desde) < kIzideskEsperaDaVoltaInstalada;
}

/// A imagem chegou: se a aba estava voltando pela versão instalada, terminou (amostra teste7-v1:
/// "IZIDESK instalado na …").
void izideskVoltouDaInstalacao(String motor) {
  final i = izideskInstalacoes.value[motor];
  if (i == null || i.etapa != 'voltando') return;
  final nome = izideskNomeDaEstacao(motor);
  final segundos = DateTime.now().difference(i.desde).inSeconds;
  // Só é "instalado" se quem voltou é a versão instalada (a informação dela chega antes da
  // imagem). Voltou o portátil: a Estação conta de novo o andamento (o relato pode chegar antes
  // ou logo depois da imagem); se ele já avisou que terminou, vai sair em instantes.
  // (No meio da instalação, a cópia em Arquivos de Programas já existe e o portátil também se diz
  // instalado: por isso a marca "izidesk_portatil".)
  final FFI? ffi = Get.isRegistered<FFI>(tag: motor) ? Get.find<FFI>(tag: motor) : null;
  final pi = ffi?.ffiModel.pi;
  if (pi == null || !pi.isInstalled || pi.platformAdditions['izidesk_portatil'] == true) {
    final feito = _izFeitoEm[motor];
    if (feito != null && DateTime.now().difference(feito) < const Duration(seconds: 15)) {
      izideskDiario('$nome: instalação: a Estação voltou pelo portátil, que está saindo');
      return;
    }
    _izTira(motor);
    izideskDiario('$nome: instalação: a Estação voltou, mas ainda pelo IZIDESK portátil');
    return;
  }
  _izTira(motor);
  izideskDiario('$nome: instalação: a Estação voltou pela versão instalada em $segundos s');
  izideskAvisaNaSessao(IzAvisoDaSessao(
    motor: motor,
    titulo: 'IZIDESK instalado na $nome',
    texto: 'A Estação atende sozinha a partir de agora, mesmo depois de reiniciar. A ID continua '
        'a mesma.',
    icone: 'certoCirculo',
    ok: true,
  ));
}

/// Os avisos de quando a instalação não andou.
void _izAvisoDeErro(FFI ffi, String motivo) {
  final nome = izideskNomeDaEstacao(ffi.id);
  final (icone, titulo, texto) = switch (motivo) {
    'cancelada' || 'sem-resposta' => (
        'escudoX',
        'A instalação não foi autorizada',
        'Na $nome, a janela do Windows foi fechada sem o Sim, ou ficou 2 minutos sem resposta. '
            'Nada foi instalado e o atendimento continua pelo IZIDESK portátil.'
      ),
    'senha' => (
        'chave',
        'O Windows não aceitou o usuário ou a senha',
        'Confira como o usuário foi escrito: DOMÍNIO\\usuário ou usuário@domínio. Para uma conta '
            'do próprio computador, use .\\usuário.'
      ),
    'nao-admin' => (
        'chave',
        'Essa conta não é administradora deste computador',
        'Use a conta de um administrador da $nome ou do domínio.'
      ),
    'logon-secundario' => (
        'chave',
        'O Windows desta Estação não deixa usar outra conta',
        'O serviço Logon Secundário está desligado na $nome. Se a conta da pessoa for de '
            'administrador, ela pode autorizar com o Sim.'
      ),
    'conta' => (
        'chave',
        'O Windows recusou a conta',
        'O Windows recusou a conta ou não deixou usá-la neste computador. Confira se ela está '
            'ativa e pode entrar na $nome.'
      ),
    'nao-respondeu' || 'servico' => (
        'alerta',
        'A Estação não respondeu ao pedido',
        'A $nome não respondeu ao pedido de instalação. Tente de novo.'
      ),
    _ => (
        'alerta',
        'Não foi possível instalar',
        'A instalação na $nome não terminou. O atendimento continua pelo IZIDESK portátil.'
      ),
  };
  final daConta = motivo == 'senha' || motivo == 'nao-admin' || motivo == 'conta';
  final tag = _izTagDoErroDoInstalar(ffi.sessionId);
  ffi.dialogManager.dismissByTag(tag);
  izideskMostraDialogo(
    ffi.dialogManager,
    icone: icone,
    ruim: true,
    titulo: titulo,
    texto: texto,
    tag: tag,
    botoes: (fecha) => [
      IzBotaoDoDialogo('Fechar', fecha),
      IzBotaoDoDialogo('Tentar de novo', () {
        fecha();
        if (!daConta) _izUsuarioEscrito.remove(ffi.id);
        izideskAbreInstalar(ffi);
      }, tipo: IzTipoDeBotao.principal, icone: 'recarregar'),
    ],
  );
}

/// O técnico parou de esperar o Sim (a janela do Windows continua na tela da pessoa; se ela
/// clicar em Sim depois, a aba volta a acompanhar).
void _izParaDeEsperar(String motor, SessionID sessionId) {
  _izTira(motor);
  _izCancelouEm[motor] = DateTime.now();
  izideskDiario('${izideskNomeDaEstacao(motor)}: o técnico parou de esperar o Sim da instalação');
  bind
      .mainGetCommon(
          key: 'izidesk-instalar:${jsonEncode({
            'sessao': sessionId.toString(),
            'cancela': true,
          })}')
      .ignore();
}

/// O cartão da instalação por cima da sessão desta Estação (amostra teste7-v1): "Esperando o Sim
/// na …" ou "Instalando o IZIDESK na …" com as etapas. Vai num Stack, num Positioned.fill.
class IzideskCamadaDaInstalacao extends StatelessWidget {
  final String motor;
  const IzideskCamadaDaInstalacao({Key? key, required this.motor}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (!izideskOperador) return const SizedBox.shrink();
    return ValueListenableBuilder<Map<String, IzInstalacao>>(
      valueListenable: izideskInstalacoes,
      builder: (context, instalacoes, _) {
        final i = instalacoes[motor];
        if (i == null) return const SizedBox.shrink();
        final nome = izideskNomeDaEstacao(motor);
        if (i.etapa == 'pedindo' || i.etapa == 'sim') {
          final sim = i.etapa == 'sim';
          return _IzCartaoDoSim(
            titulo: sim ? 'Esperando o Sim na $nome' : 'Pedindo a instalação à $nome',
            texto: sim
                ? 'Apareceu na tela da $nome a janela do Windows que pede permissão. Peça à '
                    'pessoa para clicar em Sim.${i.comConta ? ' Ela não precisa digitar senha.' : ''}'
                : (i.comConta
                    ? 'A Estação está conferindo a conta do administrador.'
                    : 'Esperando a Estação responder.'),
            fino: sim
                ? 'Daqui você não consegue clicar nessa janela: o Windows não deixa um programa '
                    'ainda não instalado mexer nela.'
                : null,
            passo: sim ? 'Aguardando o Sim' : 'Pedindo',
            textoDoCancelar: 'Cancelar a instalação',
            aoCancelar: () => _izParaDeEsperar(motor, i.sessionId),
          );
        }
        return AbsorbPointer(child: _IzCartaoInstalando(nome: nome, etapa: i.etapa));
      },
    );
  }
}

/// O texto do "Esperando o Sim" com o "Sim" em negrito (amostra teste7-v1).
Widget _izTextoComSim(String texto, TextStyle estilo, TextStyle negrito) {
  const marca = 'clicar em Sim';
  final i = texto.indexOf(marca);
  if (i < 0) return Text(texto, textAlign: TextAlign.center, style: estilo);
  final sim = i + marca.length - 3;
  return Text.rich(
    TextSpan(children: [
      TextSpan(text: texto.substring(0, sim)),
      TextSpan(text: 'Sim', style: negrito),
      TextSpan(text: texto.substring(sim + 3)),
    ]),
    textAlign: TextAlign.center,
    style: estilo,
  );
}

/// "Esperando o Sim na …": o escudo, o título, o texto, a linha fina, o passo piscando e o
/// Cancelar (instalar e a permissão de administrador).
class _IzCartaoDoSim extends StatefulWidget {
  final String titulo;
  final String texto;
  final String? fino;
  final String passo;
  final String textoDoCancelar;
  final VoidCallback aoCancelar;
  const _IzCartaoDoSim({
    Key? key,
    required this.titulo,
    required this.texto,
    this.fino,
    required this.passo,
    required this.textoDoCancelar,
    required this.aoCancelar,
  }) : super(key: key);

  @override
  State<_IzCartaoDoSim> createState() => _IzCartaoDoSimState();
}

class _IzCartaoDoSimState extends State<_IzCartaoDoSim> with SingleTickerProviderStateMixin {
  late final AnimationController _pisca = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pisca.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return izVeu(
      context,
      Container(
        width: 420,
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        decoration: izCaixaDoDialogo(c),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration:
                  BoxDecoration(color: c.cianoSuave, borderRadius: BorderRadius.circular(12)),
              child: izIcone('escudo', 21, c.ciano),
            ),
            const SizedBox(height: 12),
            Text(widget.titulo,
                textAlign: TextAlign.center, style: izTexto(16, c.texto, w: FontWeight.w800)),
            const SizedBox(height: 6),
            _izTextoComSim(widget.texto, izTexto(13.2, c.texto2, lh: 19),
                izTexto(13.2, c.texto, w: FontWeight.w700, lh: 19)),
            if (widget.fino != null) ...[
              const SizedBox(height: 8),
              Text(widget.fino!,
                  textAlign: TextAlign.center, style: izTexto(12.2, c.apagado, lh: 17)),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FadeTransition(
                  opacity: Tween<double>(begin: 1, end: 0.25).animate(_pisca),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: c.ciano, shape: BoxShape.circle),
                  ),
                ),
                const SizedBox(width: 8),
                Text(widget.passo, style: izTexto(12, c.apagado, w: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 16),
            izBotao(c, widget.textoDoCancelar, aoTocar: widget.aoCancelar),
          ],
        ),
      ),
    );
  }
}

/// "Instalando o IZIDESK na …" com as três etapas: autorizado, instalando, voltando pela versão
/// instalada.
class _IzCartaoInstalando extends StatefulWidget {
  final String nome;
  final String etapa;
  const _IzCartaoInstalando({Key? key, required this.nome, required this.etapa})
      : super(key: key);

  @override
  State<_IzCartaoInstalando> createState() => _IzCartaoInstalandoState();
}

class _IzCartaoInstalandoState extends State<_IzCartaoInstalando>
    with SingleTickerProviderStateMixin {
  late final AnimationController _gira =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _gira.dispose();
    super.dispose();
  }

  Widget _etapa(IzCores c, String texto, {required bool feita, required bool agora}) {
    final Widget marca;
    if (feita) {
      marca = Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.ok, shape: BoxShape.circle),
        child: izIcone('certo', 12, c.cianoTinta),
      );
    } else if (agora) {
      marca = RotationTransition(
        turns: _gira,
        child: SizedBox(width: 20, height: 20, child: izIcone('girando', 20, c.ciano)),
      );
    } else {
      marca = Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: c.linha2, width: 2),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          marca,
          const SizedBox(width: 10),
          Text(texto,
              style: izTexto(13, feita || agora ? c.texto : c.apagado, w: FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final voltando = widget.etapa == 'voltando';
    return izVeu(
      context,
      Container(
        width: 420,
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
        decoration: izCaixaDoDialogo(c),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration:
                  BoxDecoration(color: c.cianoSuave, borderRadius: BorderRadius.circular(12)),
              child: RotationTransition(turns: _gira, child: izIcone('girando', 21, c.ciano)),
            ),
            const SizedBox(height: 12),
            Text('Instalando o IZIDESK na ${widget.nome}',
                textAlign: TextAlign.center, style: izTexto(16, c.texto, w: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('A conexão cai por alguns segundos e volta sozinha nesta aba.',
                textAlign: TextAlign.center, style: izTexto(13.2, c.texto2, lh: 19)),
            const SizedBox(height: 7),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _etapa(c, 'Autorizado na Estação', feita: true, agora: false),
                _etapa(c, 'Instalando', feita: voltando, agora: !voltando),
                _etapa(c, 'Voltando pela versão instalada', feita: false, agora: voltando),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- permissão de administrador

/// O que o técnico escolheu no último pedido de permissão (para o "Esperando o Sim").
final Map<String, bool> _izPermissaoComConta = {};

/// "Permissão de administrador na …" (amostra teste7-v1): o "Pedir Elevação" do motor com o bloco
/// "Quem autoriza".
void izideskPedePermissao(FFI ffi) {
  final motor = ffi.id;
  final nome = izideskNomeDaEstacao(motor);
  final sessionId = ffi.sessionId;
  final q = _IzQuemAutoriza(
      comConta: _izComContaPorPadrao(motor), usuario: _izUsuarioEscrito[motor] ?? '');
  var descartado = false;
  void descarta() {
    if (descartado) return;
    descartado = true;
    q.descarta();
  }

  ffi.dialogManager.dismissByTag('$sessionId-on-uac');
  ffi.dialogManager.dismissByTag('$sessionId-on-foreground-elevated');
  _izMostraLargo(
    ffi.dialogManager,
    tag: _izTagDaPermissao(sessionId),
    icone: 'chave',
    titulo: 'Permissão de administrador na $nome',
    texto: 'Com a permissão, você clica e digita nas janelas de administrador do Windows até o fim '
        'deste atendimento. Nada é instalado.',
    corpo: (c, setState) => _izBlocoQuemAutoriza(c, q, setState),
    aoFechar: descarta,
    botoes: (fecha, setState) => [
      IzBotaoDoDialogo('Cancelar', fecha),
      IzBotaoDoDialogo('Pedir permissão', () {
        if (!q.preenchido) {
          setState(() => q.erro = 'Preencha o usuário e a senha do administrador.');
          return;
        }
        final comConta = q.comConta;
        final usuario = q.usuario.text.trim();
        final senha = q.senha.text;
        _izPermissaoComConta[motor] = comConta;
        _izEscolheuConta[motor] = comConta;
        if (comConta) _izUsuarioEscrito[motor] = usuario;
        fecha();
        izideskDiario(comConta
            ? '$nome: pediu a permissão de administrador com a conta $usuario'
            : '$nome: pediu a permissão de administrador (a pessoa autoriza)');
        if (comConta) {
          bind.sessionElevateWithLogon(
              sessionId: sessionId, username: usuario, password: senha);
        } else {
          bind.sessionElevateDirect(sessionId: sessionId);
        }
        _izMostraEsperandoPermissao(ffi, comConta);
      }, tipo: IzTipoDeBotao.principal, icone: 'chave'),
    ],
  );
}

void _izMostraEsperandoPermissao(FFI ffi, bool? comConta) {
  final nome = izideskNomeDaEstacao(ffi.id);
  final tag = _izTagDoSim(ffi.sessionId);
  ffi.dialogManager.dismissByTag(tag);
  ffi.dialogManager.show((setState, close, context) {
    return IzDialogo(
      aoCancelar: close,
      corpo: IzTeclas(
        aoCancelar: close,
        filho: _IzCartaoDoSim(
          titulo: 'Esperando o Sim na $nome',
          texto: 'Apareceu na tela da $nome a janela do Windows que pede permissão. Peça à '
              'pessoa para clicar em Sim.${comConta == true ? ' Ela não precisa digitar senha.' : ''}',
          fino: 'Daqui você não consegue clicar nessa janela: o Windows não deixa um programa '
              'ainda não instalado mexer nela.',
          passo: 'Aguardando o Sim',
          textoDoCancelar: 'Cancelar',
          aoCancelar: close,
        ),
      ),
    );
  }, tag: tag);
}

/// As mensagens do motor sobre a permissão de administrador, no Operador (amostra teste7-v1).
/// Devolve true quando tratou.
bool izideskTrataMensagemDePermissao(
    FFI ffi, String type, String title, String text) {
  if (!izideskOperador) return false;
  final sessionId = ffi.sessionId;
  final dm = ffi.dialogManager;
  final nome = izideskNomeDaEstacao(ffi.id);
  // Uma janela de administrador abriu na Estação (ou está na frente) e o portátil não mexe nela.
  if (type == 'on-uac' || type == 'on-foreground-elevated') {
    // Durante a instalação pela barra, a janela do Windows é a dela (o cartão já explica).
    if (izideskInstalando(ffi.id) ||
        dm.existing(_izTagDaPermissao(sessionId)) ||
        dm.existing(_izTagDoSim(sessionId))) {
      return true;
    }
    final tag = '$sessionId-$type';
    dm.dismissByTag(tag);
    final instalar = izideskPodeInstalar(ffi) && !izideskInstalando(ffi.id);
    izideskMostraDialogo(
      dm,
      icone: 'escudoAlerta',
      titulo: type == 'on-uac'
          ? 'Uma janela de administrador abriu na $nome'
          : 'Uma janela de administrador está na frente na $nome',
      texto: 'O IZIDESK portátil não vê nem digita nessa janela: o Windows protege as janelas de '
          'administrador de programas que ainda não estão instalados. Peça à pessoa para '
          'responder, ou peça a permissão de administrador.',
      largura: 500,
      extra: instalar
          ? (setState) => Builder(
                builder: (context) {
                  final c = IzCores.of(context);
                  return _izFaixa(c, 'instalar', [
                    const TextSpan(text: 'Para não precisar mais disso nesta Estação, '),
                    TextSpan(
                        text: 'instale o IZIDESK',
                        style: izTexto(12.8, c.texto, w: FontWeight.w700, lh: 18)),
                    const TextSpan(text: ' (botão da barra).'),
                  ]);
                },
              )
          : null,
      tag: tag,
      botoes: (fecha) => [
        IzBotaoDoDialogo('Esperar', fecha),
        IzBotaoDoDialogo('Permissão de administrador', () {
          fecha();
          izideskPedePermissao(ffi);
        }, tipo: IzTipoDeBotao.principal, icone: 'chave'),
      ],
    );
    return true;
  }
  // A Estação aceitou o pedido: a janela do Windows apareceu na tela da pessoa.
  if (type == 'wait-uac') {
    if (!dm.existing(_izTagDoSim(sessionId))) {
      _izMostraEsperandoPermissao(ffi, _izPermissaoComConta[ffi.id]);
    }
    return true;
  }
  // Deu certo: o serviço do portátil está rodando como administrador.
  if (type == 'custom-nocancel-success' && text == 'Elevate successfully') {
    dm.dismissByTag(_izTagDoSim(sessionId));
    izideskDiario('$nome: permissão de administrador liberada');
    izideskAvisaNaSessao(IzAvisoDaSessao(
      motor: ffi.id,
      titulo: 'Permissão de administrador liberada',
      texto: 'Até o fim deste atendimento, você clica e digita nas janelas de administrador da '
          '$nome.',
      icone: 'escudoCerto',
      ok: true,
    ));
    return true;
  }
  if (type == 'elevation-error') {
    dm.dismissByTag(_izTagDoSim(sessionId));
    izideskDiario('$nome: a permissão de administrador não foi dada ($text)');
    final String titulo;
    final String explicacao;
    var detalhe = false;
    if (text.contains('não aceitou o usuário ou a senha')) {
      titulo = 'O Windows não aceitou o usuário ou a senha';
      explicacao = 'Confira como o usuário foi escrito: DOMÍNIO\\usuário ou usuário@domínio. '
          'Para uma conta do próprio computador, use .\\usuário.';
    } else if (text.contains('user name or password is incorrect') ||
        text.contains('os error 1326')) {
      // Estação com o IZIDESK anterior (2.0.0.24 ou mais antigo): lá, só estes dois formatos.
      titulo = 'O Windows não aceitou o usuário ou a senha';
      explicacao = 'Escreva o usuário como DOMÍNIO\\usuário. Para uma conta do próprio '
          'computador, use .\\usuário.';
    } else if (text.contains('recusou a conta')) {
      titulo = 'O Windows recusou a conta';
      explicacao = 'O Windows recusou a conta ou não deixou usá-la neste computador. Confira se '
          'ela está ativa e pode entrar na $nome.';
    } else if (text.contains('não é administradora')) {
      titulo = 'Essa conta não é administradora deste computador';
      explicacao = 'Use a conta de um administrador da $nome ou do domínio.';
    } else if (text.contains('Logon Secundário')) {
      titulo = 'O Windows desta Estação não deixa usar outra conta';
      explicacao = 'O serviço Logon Secundário está desligado na $nome. Se a conta da pessoa for '
          'de administrador, ela pode autorizar com o Sim.';
    } else if (text.contains('No permission')) {
      titulo = 'Sem permissão de teclado e mouse';
      explicacao = 'Esta sessão não tem o teclado e o mouse liberados na $nome.';
    } else if (text.contains('already running')) {
      // Um pedido anterior ainda espera o Sim na Estação.
      titulo = 'A permissão já foi pedida';
      explicacao = 'A janela do Windows ainda está na tela da $nome. Peça à pessoa para responder '
          'e tente de novo em alguns segundos.';
    } else if (text.contains('No need to elevate')) {
      titulo = 'A permissão já está dada';
      explicacao = 'O IZIDESK da $nome já mexe nas janelas de administrador.';
    } else {
      titulo = 'Não foi possível pedir a permissão';
      explicacao = 'A $nome não conseguiu abrir a janela do Windows que pede a permissão.';
      detalhe = text.isNotEmpty;
    }
    final daConta = titulo.startsWith('O Windows não aceitou') ||
        titulo.startsWith('O Windows recusou') ||
        titulo.startsWith('Essa conta');
    if (!daConta) _izUsuarioEscrito.remove(ffi.id);
    izideskMostraDialogo(
      dm,
      icone: 'chave',
      ruim: true,
      titulo: titulo,
      texto: explicacao,
      extra: detalhe
          ? (setState) => Builder(builder: (context) => izDetalhe(IzCores.of(context), text))
          : null,
      tag: '$sessionId-$type',
      botoes: (fecha) => [
        IzBotaoDoDialogo('Fechar', fecha),
        IzBotaoDoDialogo('Tentar de novo', () {
          fecha();
          izideskPedePermissao(ffi);
        }, tipo: IzTipoDeBotao.principal, icone: 'recarregar'),
      ],
    );
    return true;
  }
  return false;
}
