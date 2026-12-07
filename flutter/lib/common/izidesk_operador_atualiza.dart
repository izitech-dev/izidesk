// IZIDESK Operador — instalar e atualizar (amostras aprovadas operador-atualiza-v1, 06/12/2026, e
// operador-instalado-v1, 07/12/2026).
//
// O Operador abre PORTÁTIL (de qualquer pasta) ou INSTALADO (em C:\Program Files\IZIDESK-Operador).
// - O portátil mostra, no canto esquerdo do cabeçalho, o botão Instalar: a janela diz onde ele
//   fica, deixa escolher os atalhos e avisa que o Windows pede a permissão de administrador. O
//   motor abre o próprio programa como administrador, que instala e conta o andamento; no fim o
//   Operador abre de novo, já instalado, e avisa no canto.
// - Só o instalado se atualiza. Ele pergunta à Plataforma, ao abrir e a cada hora, qual versão
//   deve ter (a do Canal dele: Estável ou Homologação). Sendo mais nova, o cabeçalho mostra o botão
//   Atualizar. Nada abre sozinho: quem decide a hora é o técnico. O motor baixa e confere (tamanho,
//   SHA-256 e a assinatura da IZITECH, que cobre o número da versão); o Windows pede a permissão
//   para instalar; o Operador fecha e abre de novo na versão nova, que avisa no canto.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// A versão que este Operador deve ter, quando é mais nova que a dele.
class IzVersaoNova {
  final String versao;
  final String minha;
  final int bytes;
  final List<String> notas;

  /// veio da Homologação (o computador está nesse Canal na Plataforma)
  final bool homologacao;
  const IzVersaoNova(
      {required this.versao,
      required this.minha,
      required this.bytes,
      required this.notas,
      this.homologacao = false});
}

/// "instalado" ou "portatil" (null enquanto o motor não respondeu).
final ValueNotifier<String?> izideskModoDoOperador = ValueNotifier<String?>(null);

/// Há versão nova: o cabeçalho do instalado mostra o botão Atualizar.
final ValueNotifier<IzVersaoNova?> izideskVersaoNova = ValueNotifier<IzVersaoNova?>(null);

/// O aviso do canto depois de instalar ou de atualizar (some sozinho).
class IzAvisoDoCanto {
  final String titulo;
  final String texto;
  const IzAvisoDoCanto(this.titulo, this.texto);
}

final ValueNotifier<IzAvisoDoCanto?> izideskOperadorAtualizado = ValueNotifier<IzAvisoDoCanto?>(null);

const String _kTag = 'izidesk-operador-atualizar';
const String _kTagInstalar = 'izidesk-operador-instalar';
const String _kPasta = r'C:\Program Files\IZIDESK-Operador';
bool _vigiando = false;

void _mostraNoCanto(IzAvisoDoCanto aviso) {
  izideskOperadorAtualizado.value = aviso;
  Future.delayed(const Duration(seconds: 8), () {
    if (izideskOperadorAtualizado.value == aviso) izideskOperadorAtualizado.value = null;
  });
}

/// Ao abrir a janela do programa e a cada hora. Chamar mais de uma vez não liga outro relógio.
void izideskVigiaAVersaoNova() {
  if (_vigiando) return;
  _vigiando = true;
  bind.mainGetCommon(key: 'izidesk-operador-modo').then((modo) {
    izideskModoDoOperador.value = modo == 'instalado' ? 'instalado' : 'portatil';
    if (modo != 'instalado') return;
    _confere();
    Timer.periodic(const Duration(hours: 1), (_) => _confere());
  }).catchError((_) {});
  bind.mainGetCommon(key: 'izidesk-operador-atualizado').then((texto) {
    if (texto.isEmpty) return;
    final m = jsonDecode(texto);
    if (m is! Map) return;
    final versao = (m['versao'] ?? '').toString();
    switch ((m['tipo'] ?? '').toString()) {
      case 'instalado':
        izideskDiario('instalação: o Operador instalado abriu na versão $versao');
        _mostraNoCanto(IzAvisoDoCanto(
            'IZIDESK Operador instalado', 'Versão $versao. Daqui em diante, ele recebe as atualizações.'));
        break;
      case 'atualizado':
        izideskDiario('atualização: o Operador abriu na versão $versao');
        _mostraNoCanto(IzAvisoDoCanto('Operador atualizado', 'Esta é a versão $versao.'));
        break;
      case 'falhou':
        final motivo = (m['motivo'] ?? '').toString();
        izideskDiario('atualização: a instalação não deu certo ($motivo); o Operador segue na $versao');
        _abreFalhaDaInstalacao(motivo, versao);
        break;
    }
  }).catchError((_) {});
}

Future<void> _confere() async {
  try {
    final r = jsonDecode(await bind.mainGetCommon(key: 'izidesk-operador-versao'));
    // Sem resposta da Plataforma: fica o que já se sabia.
    if (r is! Map || r['ok'] != true) return;
    final e = r['estavel'];
    if (r['temNova'] != true || e is! Map) {
      izideskVersaoNova.value = null;
      return;
    }
    final notas = (e['notas'] ?? '')
        .toString()
        .split('\n')
        .map((l) => l.trim().replaceFirst(RegExp(r'^[-*•]\s*'), ''))
        .where((l) => l.isNotEmpty)
        .take(8)
        .toList();
    final nova = IzVersaoNova(
      versao: (e['versao'] ?? '').toString(),
      minha: (r['minha'] ?? '').toString(),
      bytes: e['bytes'] is int ? e['bytes'] as int : 0,
      notas: notas,
      homologacao: r['canal'] == 'HOMOLOG',
    );
    if (izideskVersaoNova.value?.versao != nova.versao) {
      izideskDiario('atualização: há a versão ${nova.versao}'
          '${nova.homologacao ? ' (Homologação)' : ''} (este computador: ${nova.minha})');
    }
    izideskVersaoNova.value = nova;
  } catch (_) {}
}

// ---------------------------------------------------------------- o botão do cabeçalho

/// O canto esquerdo do cabeçalho: Instalar (no portátil) ou Atualizar (no instalado, com versão nova).
class IzideskBotaoAtualizar extends StatelessWidget {
  /// Os nomes das Estações com sessão aberta nesta janela (a janela avisa que serão encerradas).
  final List<String> Function() sessoesAbertas;
  const IzideskBotaoAtualizar({Key? key, required this.sessoesAbertas}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: izideskModoDoOperador,
      builder: (context, modo, _) {
        if (modo == 'portatil') return _BotaoInstalar(sessoesAbertas: sessoesAbertas);
        if (modo != 'instalado') return const SizedBox.shrink();
        return ValueListenableBuilder<IzVersaoNova?>(
          valueListenable: izideskVersaoNova,
          builder: (context, nova, _) {
            if (nova == null) return const SizedBox.shrink();
            final c = IzCores.of(context);
            return Tooltip(
              message: 'Versão nova: ${nova.versao}${nova.homologacao ? ' (Homologação)' : ''}'
                  ' · este computador: ${nova.minha}',
              waitDuration: const Duration(milliseconds: 350),
              child: IzSobre(
                aoTocar: () => izideskAbreAtualizar(nova, sessoesAbertas()),
                builder: (sobre) {
                  final tinta = sobre ? izideskTintaSobreCor(c) : c.ciano;
                  return Container(
                    height: 36,
                    padding: const EdgeInsets.only(left: 11, right: 14),
                    decoration: BoxDecoration(
                      color: sobre ? c.ciano : c.cianoSuave,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.ciano, width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        izIcone('baixar', 16, tinta),
                        const SizedBox(width: 7),
                        Text('Atualizar', style: izTexto(13.4, tinta, w: FontWeight.w700)),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

/// Instalar é um convite, não um aviso: contorno, sem fundo (amostra operador-instalado-v1).
class _BotaoInstalar extends StatelessWidget {
  final List<String> Function() sessoesAbertas;
  const _BotaoInstalar({Key? key, required this.sessoesAbertas}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return Tooltip(
      message: 'Instalar neste computador: só o instalado recebe as atualizações',
      waitDuration: const Duration(milliseconds: 350),
      child: IzSobre(
        aoTocar: () => izideskAbreInstalarOOperador(sessoesAbertas()),
        builder: (sobre) => Container(
          height: 36,
          padding: const EdgeInsets.only(left: 11, right: 14),
          decoration: BoxDecoration(
            color: sobre ? c.cianoSuave : c.surf,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: sobre ? c.ciano : c.linha2, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              izIcone('instalar', 16, c.ciano),
              const SizedBox(width: 7),
              Text('Instalar', style: izTexto(13.4, sobre ? c.ciano : c.texto2, w: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- as sessões abertas

/// Uma sessão aberta no programa (em qualquer janela), como o motor a vê.
class _Sessao {
  final String rotulo;
  final bool gravando;
  const _Sessao(this.rotulo, this.gravando);
}

String _rotuloDaSessao(String nome, String tipo) {
  if (tipo == 'arquivos') return '$nome (Transferência de arquivos)';
  if (tipo == 'camera') return '$nome (câmera)';
  if (tipo == 'terminal') return '$nome (terminal)';
  if (tipo == 'tunel') return '$nome (túnel)';
  return nome;
}

/// As sessões do programa inteiro: a da Transferência de arquivos mora em outra janela, e a janela
/// do programa não a vê. `null` quando o motor não respondeu.
Future<List<_Sessao>?> _sessoesDoPrograma() async {
  try {
    final r = jsonDecode(await bind.mainGetCommon(key: 'izidesk-operador-sessoes'));
    if (r is! Map || r['sessoes'] is! List) return null;
    final lista = <_Sessao>[
      for (final s in r['sessoes'] as List)
        if (s is Map)
          _Sessao(_rotuloDaSessao((s['nome'] ?? '').toString(), (s['tipo'] ?? '').toString()),
              s['gravando'] == true),
    ];
    lista.sort((a, b) => a.rotulo.compareTo(b.rotulo));
    return lista;
  } catch (_) {
    return null;
  }
}

/// O Operador fecha de vez (depois de abrir o instalado ou o pacote novo): as sessões abertas são
/// encerradas, e nada fica segurando os arquivos dele.
Future<void> _fechaDeVez() async {
  await Future.delayed(const Duration(milliseconds: 900));
  try {
    await bind.mainGetCommon(key: 'izidesk-operador-encerra');
  } catch (_) {}
}

// ---------------------------------------------------------------- a janela de atualização

/// O momento da atualização que a janela mostra.
enum _Fase { pergunta, baixando, conferindo, instalando, abrindo, erro }

String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',');

/// Abre a janela de atualização (o clique no botão Atualizar). [daJanela]: os nomes das Estações
/// com sessão nesta janela, mostrados até o motor responder com a lista do programa inteiro.
void izideskAbreAtualizar(IzVersaoNova nova, List<String> daJanela) {
  var fase = _Fase.pergunta;
  var baixado = 0;
  var total = nova.bytes;
  var erro = '';
  // O Windows não deu a permissão: o título e o texto do erro são outros (amostra).
  var recusada = false;
  var sessoes = List<String>.from(daJanela);
  var gravando = <String>[];
  // A janela fechou: nenhum relógio ou resposta atrasada mexe mais nela.
  var encerrada = false;
  var consultando = false;
  var conferindoSessoes = false;
  Timer? acompanha;
  StateSetter? redesenha;

  void desenha() {
    if (!encerrada) redesenha?.call(() {});
  }

  void para() {
    acompanha?.cancel();
    acompanha = null;
  }

  Future<void> atualizaSessoes() async {
    final lista = await _sessoesDoPrograma();
    if (lista == null) return;
    sessoes = [for (final s in lista) s.rotulo];
    gravando = [for (final s in lista) if (s.gravando) s.rotulo];
  }

  // O pacote baixado e conferido vai para o Operador instalado, que abre como administrador (o
  // Windows pede a permissão), espera este programa fechar e instala.
  Future<void> instala() async {
    // De novo, antes de fechar (auditoria, 07/12/2026): o download leva tempo, e nele pode ter
    // começado uma sessão ou uma gravação que a pergunta não mostrou. Volta à pergunta; o pacote
    // continua pronto, e o Atualizar segue dali.
    final avisadas = List<String>.from(sessoes);
    await atualizaSessoes();
    if (encerrada) return;
    if (gravando.isNotEmpty || sessoes.any((s) => !avisadas.contains(s))) {
      fase = _Fase.pergunta;
      desenha();
      return;
    }
    fase = _Fase.instalando;
    desenha();
    String r;
    try {
      r = await bind.mainGetCommon(key: 'izidesk-operador-instala-a-nova');
    } catch (_) {
      r = 'O Operador não conseguiu abrir o pacote da versão nova.';
    }
    if (r == 'recusada') {
      fase = _Fase.erro;
      recusada = true;
      desenha();
      return;
    }
    if (r != 'ok') {
      fase = _Fase.erro;
      erro = r;
      desenha();
      return;
    }
    fase = _Fase.abrindo;
    desenha();
    izideskDiario('atualização: fechando para instalar a ${nova.versao}');
    await _fechaDeVez();
  }

  Future<void> acompanhaUmaVez() async {
    // Uma consulta de cada vez: a resposta lenta não chama o instalar duas vezes.
    if (consultando || encerrada || fase == _Fase.instalando || fase == _Fase.abrindo) return;
    consultando = true;
    try {
      final s = jsonDecode(await bind.mainGetCommon(key: 'izidesk-operador-atualizacao'));
      if (encerrada || acompanha == null || fase == _Fase.instalando || fase == _Fase.abrindo || s is! Map) {
        return;
      }
      if (s['baixado'] is int) baixado = s['baixado'] as int;
      if (s['total'] is int && (s['total'] as int) > 0) total = s['total'] as int;
      switch ((s['fase'] ?? '').toString()) {
        case 'baixando':
          fase = _Fase.baixando;
          break;
        case 'conferindo':
          fase = _Fase.conferindo;
          break;
        case 'pronta':
          para();
          await instala();
          return;
        case 'erro':
          para();
          fase = _Fase.erro;
          erro = (s['erro'] ?? '').toString();
          break;
        default:
          // Parado, sem erro: o trabalho foi cancelado. Volta à pergunta.
          para();
          fase = _Fase.pergunta;
          break;
      }
      desenha();
    } catch (_) {
    } finally {
      consultando = false;
    }
  }

  Future<void> comeca() async {
    // Só da pergunta ou do erro (o Enter e o clique não começam duas vezes).
    if (encerrada || conferindoSessoes) return;
    if (fase != _Fase.pergunta && fase != _Fase.erro) return;
    // De novo, na hora do clique: uma sessão aberta depois da pergunta não foi avisada, e uma
    // gravação em andamento estragaria o arquivo.
    conferindoSessoes = true;
    final avisadas = List<String>.from(sessoes);
    await atualizaSessoes();
    conferindoSessoes = false;
    if (encerrada) return;
    if (gravando.isNotEmpty || sessoes.any((s) => !avisadas.contains(s))) {
      fase = _Fase.pergunta;
      desenha();
      return;
    }
    fase = _Fase.baixando;
    baixado = 0;
    erro = '';
    recusada = false;
    desenha();
    izideskDiario(sessoes.isEmpty
        ? 'atualização: o técnico pediu a ${nova.versao}'
        : 'atualização: o técnico pediu a ${nova.versao}, encerrando ${sessoes.join(', ')}');
    String r;
    try {
      r = await bind.mainGetCommon(key: 'izidesk-operador-atualiza:${nova.versao}');
    } catch (_) {
      r = 'O Operador não conseguiu começar a atualização.';
    }
    if (encerrada) {
      // A janela fechou (o Cancelar) antes de o download começar de fato: ele não segue
      // escondido.
      if (r == 'ok') bind.mainGetCommon(key: 'izidesk-operador-cancela').catchError((_) => '');
      return;
    }
    if (r != 'ok') {
      fase = _Fase.erro;
      erro = r;
      desenha();
      return;
    }
    para();
    acompanha = Timer.periodic(const Duration(milliseconds: 200), (_) => acompanhaUmaVez());
  }

  // A lista do programa inteiro, assim que o motor responder.
  atualizaSessoes().then((_) => desenha());

  gFFI.dialogManager.dismissByTag(_kTag);
  gFFI.dialogManager.show((setState, close, context) {
    redesenha = setState;
    final c = IzCores.of(context);
    void fecha() {
      para();
      close();
    }

    void cancela() {
      if (fase != _Fase.baixando) return;
      bind.mainGetCommon(key: 'izidesk-operador-cancela').then((r) {
        // "tarde": o pacote já está pronto; a janela segue para a instalação.
        if (r == 'tarde') return;
        izideskDiario('atualização: o técnico cancelou o download');
        fecha();
      }).catchError((_) {
        fecha();
      });
    }

    final passos = [
      'Baixar a versão ${nova.versao}',
      'Conferir o arquivo',
      'Instalar',
      'Abrir o Operador de novo',
    ];
    final Widget cartao;
    VoidCallback? aoConfirmar;
    VoidCallback? aoCancelar;
    switch (fase) {
      case _Fase.pergunta:
        aoConfirmar = gravando.isEmpty ? comeca : null;
        aoCancelar = fecha;
        cartao = _pergunta(c, nova, sessoes, gravando, aoAgoraNao: fecha, aoAtualizar: comeca);
        break;
      case _Fase.baixando:
        aoCancelar = cancela;
        cartao = _andamento(c, passos,
            etapa: 0,
            titulo: 'Baixando a versão ${nova.versao}',
            progresso: total > 0 ? (baixado / total).clamp(0.0, 1.0).toDouble() : 0,
            mb: '${_mb(baixado)} de ${_mb(total)} MB',
            aoCancelar: cancela);
        break;
      case _Fase.conferindo:
        cartao = _andamento(c, passos,
            etapa: 1,
            titulo: 'Conferindo o arquivo',
            texto: 'O tamanho, o SHA-256, a assinatura da IZITECH e o número da versão.');
        break;
      case _Fase.instalando:
        cartao = _andamento(c, passos,
            etapa: 2,
            titulo: 'Instalando a versão ${nova.versao}',
            texto: 'O Windows pede a permissão de administrador.');
        break;
      case _Fase.abrindo:
        cartao = _andamento(c, passos,
            etapa: 3,
            titulo: 'Abrindo o Operador de novo',
            texto: 'O Operador abre na versão ${nova.versao}.');
        break;
      case _Fase.erro:
        aoConfirmar = comeca;
        aoCancelar = fecha;
        cartao = recusada
            ? _erro(c,
                titulo: 'A atualização não aconteceu',
                texto: 'O Windows não deu a permissão de administrador. '
                    'Nada foi trocado: o Operador segue na ${nova.minha}.',
                aoFechar: fecha,
                aoTentar: comeca)
            : _erro(c,
                titulo: 'A atualização não deu certo',
                texto: '${_comPonto(erro, 'A atualização parou no meio.')} '
                    'Nada foi trocado: o Operador segue na ${nova.minha}.',
                fino: 'O motivo fica no diário do Operador. Se acontecer de novo, fale com a IZITECH.',
                aoFechar: fecha,
                aoTentar: comeca);
        break;
    }
    return IzDialogo(
      aoConfirmar: aoConfirmar,
      aoCancelar: aoCancelar,
      corpo: IzTeclas(
        aoConfirmar: aoConfirmar,
        aoCancelar: aoCancelar,
        filho: izVeu(context, cartao),
      ),
    );
  }, tag: _kTag).whenComplete(() {
    encerrada = true;
    para();
  });
}

/// A instalação (o pacote novo) não deu certo e o Operador de antes abriu de novo: conta o motivo.
void _abreFalhaDaInstalacao(String motivo, String versao) {
  gFFI.dialogManager.dismissByTag(_kTag);
  gFFI.dialogManager.show((setState, close, context) {
    final c = IzCores.of(context);
    return IzDialogo(
      aoConfirmar: close,
      aoCancelar: close,
      corpo: IzTeclas(
        aoConfirmar: close,
        aoCancelar: close,
        filho: izVeu(
            context,
            _erro(c,
                titulo: 'A atualização não deu certo',
                texto: '${_comPonto(motivo, 'A instalação parou no meio.')} '
                    'Nada foi trocado: o Operador segue na $versao.',
                fino: 'O motivo fica no diário do Operador. Se acontecer de novo, fale com a IZITECH.',
                aoFechar: close)),
      ),
    );
  }, tag: _kTag);
}

String _comPonto(String texto, String seVazio) {
  var t = texto.trim().isEmpty ? seVazio : texto.trim();
  if (!RegExp(r'[.!?]$').hasMatch(t)) t = '$t.';
  return t;
}

// ---------------------------------------------------------------- a janela de instalação

/// [naoAbriu]: instalado, mas o instalado não abriu agora (nada a refazer: só abrir de novo).
enum _FaseDaInstalacao { pergunta, instalando, abrindo, erro, naoAbriu }

/// Abre a janela de instalação (o clique no botão Instalar do portátil).
void izideskAbreInstalarOOperador(List<String> daJanela) {
  var fase = _FaseDaInstalacao.pergunta;
  var etapa = 0;
  var erro = '';
  var recusada = false;
  var area = true;
  var menu = true;
  var sessoes = List<String>.from(daJanela);
  var gravando = <String>[];
  var encerrada = false;
  var consultando = false;
  var conferindoSessoes = false;
  Timer? acompanha;
  StateSetter? redesenha;

  void desenha() {
    if (!encerrada) redesenha?.call(() {});
  }

  void para() {
    acompanha?.cancel();
    acompanha = null;
  }

  Future<void> atualizaSessoes() async {
    final lista = await _sessoesDoPrograma();
    if (lista == null) return;
    sessoes = [for (final s in lista) s.rotulo];
    gravando = [for (final s in lista) if (s.gravando) s.rotulo];
  }

  Future<void> abreOInstalado() async {
    fase = _FaseDaInstalacao.abrindo;
    etapa = 3;
    desenha();
    String r;
    try {
      r = await bind.mainGetCommon(key: 'izidesk-operador-abre-instalado');
    } catch (_) {
      r = 'O IZIDESK Operador foi instalado, mas não abriu agora. Abra-o pelo menu Iniciar.';
    }
    if (r != 'ok') {
      // A instalação está feita: o erro não é "nada foi instalado", e o Tentar só abre de novo.
      fase = _FaseDaInstalacao.naoAbriu;
      erro = r;
      desenha();
      return;
    }
    await _fechaDeVez();
  }

  Future<void> acompanhaUmaVez() async {
    if (consultando || encerrada || fase != _FaseDaInstalacao.instalando) return;
    consultando = true;
    try {
      final s = jsonDecode(await bind.mainGetCommon(key: 'izidesk-operador-instalacao'));
      if (encerrada || acompanha == null || fase != _FaseDaInstalacao.instalando || s is! Map) return;
      final passo = s['passo'] is int ? s['passo'] as int : 0;
      switch ((s['fase'] ?? '').toString()) {
        case 'pronto':
          para();
          await abreOInstalado();
          return;
        case 'erro':
          para();
          fase = _FaseDaInstalacao.erro;
          erro = (s['erro'] ?? '').toString();
          break;
        case '':
          // O motor perdeu a instalação de vista: a janela não fica esperando para sempre.
          para();
          fase = _FaseDaInstalacao.erro;
          erro = 'A instalação parou sem responder.';
          break;
        default:
          // 1 e 2: copiando; 3: os atalhos (a permissão já foi dada).
          etapa = passo >= 3 ? 2 : (passo >= 1 ? 1 : 0);
          break;
      }
      desenha();
    } catch (_) {
    } finally {
      consultando = false;
    }
  }

  Future<void> comeca() async {
    if (encerrada || conferindoSessoes) return;
    if (fase != _FaseDaInstalacao.pergunta && fase != _FaseDaInstalacao.erro) return;
    conferindoSessoes = true;
    final avisadas = List<String>.from(sessoes);
    await atualizaSessoes();
    conferindoSessoes = false;
    if (encerrada) return;
    if (gravando.isNotEmpty || sessoes.any((s) => !avisadas.contains(s))) {
      fase = _FaseDaInstalacao.pergunta;
      desenha();
      return;
    }
    fase = _FaseDaInstalacao.instalando;
    etapa = 0;
    erro = '';
    recusada = false;
    desenha();
    izideskDiario(sessoes.isEmpty
        ? 'instalação: o técnico pediu'
        : 'instalação: o técnico pediu, encerrando ${sessoes.join(', ')}');
    String r;
    try {
      r = await bind.mainGetCommon(key: 'izidesk-operador-instala:${area ? 1 : 0}|${menu ? 1 : 0}');
    } catch (_) {
      r = 'O Operador não conseguiu começar a instalação.';
    }
    if (encerrada) return;
    if (r == 'recusada') {
      fase = _FaseDaInstalacao.erro;
      recusada = true;
      desenha();
      return;
    }
    if (r != 'ok') {
      fase = _FaseDaInstalacao.erro;
      erro = r;
      desenha();
      return;
    }
    etapa = 1;
    desenha();
    para();
    acompanha = Timer.periodic(const Duration(milliseconds: 300), (_) => acompanhaUmaVez());
  }

  atualizaSessoes().then((_) => desenha());

  gFFI.dialogManager.dismissByTag(_kTagInstalar);
  gFFI.dialogManager.show((setState, close, context) {
    redesenha = setState;
    final c = IzCores.of(context);
    void fecha() {
      para();
      close();
    }

    // Instalado, mas o instalado não abriu: abrir de novo, ou fechar este portátil.
    void tentaAbrir() {
      if (fase == _FaseDaInstalacao.naoAbriu) abreOInstalado();
    }

    void fechaEste() {
      fecha();
      _fechaDeVez();
    }

    const passos = [
      'Pedir a permissão do Windows',
      'Copiar os arquivos',
      'Criar os atalhos',
      'Abrir o Operador instalado',
    ];
    final Widget cartao;
    VoidCallback? aoConfirmar;
    VoidCallback? aoCancelar;
    switch (fase) {
      case _FaseDaInstalacao.pergunta:
        aoConfirmar = gravando.isEmpty ? comeca : null;
        aoCancelar = fecha;
        cartao = _perguntaDeInstalar(c, sessoes, gravando,
            area: area,
            menu: menu,
            aoMudarArea: (v) => setState(() => area = v),
            aoMudarMenu: (v) => setState(() => menu = v),
            aoAgoraNao: fecha,
            aoInstalar: comeca);
        break;
      case _FaseDaInstalacao.instalando:
      case _FaseDaInstalacao.abrindo:
        cartao = _andamento(c, passos,
            etapa: etapa, titulo: 'Instalando o IZIDESK Operador', texto: 'Leva alguns segundos.');
        break;
      case _FaseDaInstalacao.erro:
        aoConfirmar = comeca;
        aoCancelar = fecha;
        cartao = recusada
            ? _erro(c,
                titulo: 'A instalação não aconteceu',
                texto: 'O Windows não deu a permissão de administrador. '
                    'Nada foi instalado: o Operador segue portátil.',
                fino: 'Para instalar, é preciso uma conta de administrador deste computador.',
                aoFechar: fecha,
                aoTentar: comeca)
            : _erro(c,
                titulo: 'A instalação não aconteceu',
                texto: '${_comPonto(erro, 'A instalação parou no meio.')} '
                    'Nada foi instalado: o Operador segue portátil.',
                fino: 'O motivo fica no diário do Operador. Se acontecer de novo, fale com a IZITECH.',
                aoFechar: fecha,
                aoTentar: comeca);
        break;
      case _FaseDaInstalacao.naoAbriu:
        aoConfirmar = tentaAbrir;
        aoCancelar = fechaEste;
        cartao = _erro(c,
            titulo: 'O Operador foi instalado, mas não abriu',
            texto: _comPonto(erro, 'O IZIDESK Operador instalado não abriu agora.'),
            fino: 'A instalação está feita. Daqui em diante, use o IZIDESK Operador do menu Iniciar.',
            fechar: 'Fechar este Operador',
            tentar: 'Tentar abrir de novo',
            aoFechar: fechaEste,
            aoTentar: tentaAbrir);
        break;
    }
    return IzDialogo(
      aoConfirmar: aoConfirmar,
      aoCancelar: aoCancelar,
      corpo: IzTeclas(
        aoConfirmar: aoConfirmar,
        aoCancelar: aoCancelar,
        filho: izVeu(context, cartao),
      ),
    );
  }, tag: _kTagInstalar).whenComplete(() {
    encerrada = true;
    para();
  });
}

// ---------------------------------------------------------------- peças das janelas

Widget _cabecalhoDoDialogo(IzCores c,
    {required String icone, bool ruim = false, required String titulo, required String texto}) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      izQuadroDoIcone(c, icone, ruim: ruim),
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
  );
}

Widget _botoes(IzCores c, List<Widget> botoes) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: botoes),
    );

Widget _caixa(IzCores c, Widget filho, {double largura = 470}) => Container(
      width: largura,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      decoration: izCaixaDoDialogo(c),
      child: filho,
    );

/// A nota com o escudo: o Windows vai pedir a permissão de administrador.
Widget _nota(IzCores c, String texto) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: izIcone('escudoCerto', 14, c.apagado)),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: izTexto(12, c.apagado, lh: 17))),
        ],
      ),
    );

/// "Este computador" e "Versão nova", lado a lado. A versão da Homologação ganha a etiqueta.
Widget _versoes(IzCores c, IzVersaoNova nova) {
  Widget caixa(String rotulo, String versao, bool destaque) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: BoxDecoration(
            color: destaque ? c.cianoSuave : c.surf2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: destaque ? c.ciano : c.linha, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rotulo.toUpperCase(), style: izTexto(11, c.apagado, w: FontWeight.w700, ls: 0.66)),
              const SizedBox(height: 2),
              Text(versao.isEmpty ? '—' : versao,
                  style: izTexto(14, destaque ? c.ciano : c.texto, w: FontWeight.w700, mono: true)),
              if (destaque && nova.homologacao)
                Container(
                  margin: const EdgeInsets.only(top: 5),
                  padding: const EdgeInsets.fromLTRB(6, 1, 7, 1),
                  decoration: BoxDecoration(
                    color: c.surf,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.ciano, width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      izIcone('frasco', 11, c.ciano),
                      const SizedBox(width: 4),
                      Text('HOMOLOGAÇÃO', style: izTexto(10.6, c.ciano, w: FontWeight.w700, ls: 0.42)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
  return Padding(
    padding: const EdgeInsets.only(top: 14),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          caixa('Este computador', nova.minha, false),
          const SizedBox(width: 10),
          caixa('Versão nova', nova.versao, true),
        ],
      ),
    ),
  );
}

String _lista(List<String> nomes) => nomes.length <= 1
    ? nomes.join()
    : '${nomes.sublist(0, nomes.length - 1).join(', ')} e ${nomes.last}';

/// A faixa vermelha: as sessões que serão encerradas, ou a gravação que trava.
Widget _faixa(IzCores c, String forte, String resto) => Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.ruimSuave,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: izIcone('alerta', 16, c.ruim),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: forte, style: izTexto(12.8, c.texto, w: FontWeight.w700, lh: 18)),
                TextSpan(text: resto),
              ]),
              style: izTexto(12.8, c.texto2, lh: 18),
            ),
          ),
        ],
      ),
    );

/// A faixa das sessões (ou da gravação), igual na atualização e na instalação.
Widget? _faixaDasSessoes(IzCores c, List<String> sessoes, List<String> gravando, String acao) {
  if (gravando.isNotEmpty) {
    return _faixa(
        c,
        gravando.length == 1
            ? 'A sessão ${gravando.first} está sendo gravada. '
            : 'As sessões ${_lista(gravando)} estão sendo gravadas. ',
        'Pare a gravação antes de $acao: fechar agora estragaria o arquivo.');
  }
  if (sessoes.isNotEmpty) {
    return _faixa(
        c,
        sessoes.length == 1 ? '1 sessão aberta será encerrada: ' : '${sessoes.length} sessões abertas serão encerradas: ',
        '${_lista(sessoes)}. Nas Estações, o IZIDESK continua aberto.');
  }
  return null;
}

Widget _pergunta(IzCores c, IzVersaoNova nova, List<String> sessoes, List<String> gravando,
    {required VoidCallback aoAgoraNao, required VoidCallback aoAtualizar}) {
  final faixa = _faixaDasSessoes(c, sessoes, gravando, 'atualizar');
  return _caixa(
    c,
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cabecalhoDoDialogo(c,
            icone: 'baixar',
            titulo: 'Atualizar o IZIDESK Operador',
            texto: 'O Operador fecha e abre de novo na versão nova, em alguns segundos.'),
        _versoes(c, nova),
        if (nova.notas.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('O que muda nesta versão', style: izTexto(12, c.texto, w: FontWeight.w700)),
                const SizedBox(height: 4),
                for (final linha in nova.notas)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3, left: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('•  ', style: izTexto(12.8, c.texto2, lh: 18)),
                        Expanded(child: Text(linha, style: izTexto(12.8, c.texto2, lh: 18))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        _nota(c, 'Depois de conferir o arquivo, o Windows pede a permissão de administrador para instalar.'),
        if (faixa != null) faixa,
        _botoes(c, [
          izBotao(c, 'Agora não', aoTocar: aoAgoraNao),
          izBotao(c, sessoes.isEmpty ? 'Atualizar' : 'Encerrar e atualizar',
              aoTocar: gravando.isEmpty ? aoAtualizar : null, tipo: IzTipoDeBotao.principal, icone: 'baixar'),
        ]),
      ],
    ),
  );
}

/// Uma caixa de marcar da janela de instalação (texto comum, como na amostra).
Widget _marca(IzCores c, String texto, bool marcada, ValueChanged<bool> aoMudar) => IzSobre(
      aoTocar: () => aoMudar(!marcada),
      builder: (_) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: marcada ? c.ciano : c.surf,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: marcada ? c.ciano : c.linha2, width: 2),
              ),
              child: marcada ? izIcone('certo', 12, c.cianoTinta) : null,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(texto, style: izTexto(13.2, c.texto))),
          ],
        ),
      ),
    );

Widget _perguntaDeInstalar(IzCores c, List<String> sessoes, List<String> gravando,
    {required bool area,
    required bool menu,
    required ValueChanged<bool> aoMudarArea,
    required ValueChanged<bool> aoMudarMenu,
    required VoidCallback aoAgoraNao,
    required VoidCallback aoInstalar}) {
  final faixa = _faixaDasSessoes(c, sessoes, gravando, 'instalar');
  return _caixa(
    c,
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cabecalhoDoDialogo(c,
            icone: 'instalar',
            titulo: 'Instalar o IZIDESK Operador',
            texto: 'Ele fica instalado neste computador e passa a receber as atualizações da IZITECH. '
                'O Operador fecha e abre de novo, já instalado.'),
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: BoxDecoration(
            color: c.surf2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.linha, width: 1),
          ),
          child: Row(
            children: [
              izIcone('pasta', 16, c.ciano),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ONDE FICA', style: izTexto(11, c.apagado, w: FontWeight.w700, ls: 0.66)),
                    Text(_kPasta, style: izTexto(13, c.texto, w: FontWeight.w600, mono: true)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            children: [
              _marca(c, 'Atalho na Área de Trabalho', area, aoMudarArea),
              _marca(c, 'Atalho no menu Iniciar', menu, aoMudarMenu),
            ],
          ),
        ),
        _nota(c,
            'O Windows vai pedir a permissão de administrador. As Estações, os favoritos e as miniaturas continuam os mesmos.'),
        if (faixa != null) faixa,
        _botoes(c, [
          izBotao(c, 'Agora não', aoTocar: aoAgoraNao),
          izBotao(c, sessoes.isEmpty ? 'Instalar' : 'Encerrar e instalar',
              aoTocar: gravando.isEmpty ? aoInstalar : null, tipo: IzTipoDeBotao.principal, icone: 'instalar'),
        ]),
      ],
    ),
  );
}

/// O cartão do andamento: o ícone, o título, a barra (baixando) ou o texto, e as etapas.
Widget _andamento(IzCores c, List<String> passos,
    {required int etapa,
    required String titulo,
    String? texto,
    double? progresso,
    String? mb,
    VoidCallback? aoCancelar}) {
  return _caixa(
    c,
    _IzAndamento(
      etapa: etapa,
      titulo: titulo,
      texto: texto,
      progresso: progresso,
      mb: mb,
      passos: passos,
      aoCancelar: aoCancelar,
    ),
    largura: 420,
  );
}

class _IzAndamento extends StatefulWidget {
  final int etapa;
  final String titulo;
  final String? texto;
  final double? progresso;
  final String? mb;
  final List<String> passos;
  final VoidCallback? aoCancelar;
  const _IzAndamento({
    Key? key,
    required this.etapa,
    required this.titulo,
    required this.texto,
    required this.progresso,
    required this.mb,
    required this.passos,
    required this.aoCancelar,
  }) : super(key: key);

  @override
  State<_IzAndamento> createState() => _IzAndamentoState();
}

class _IzAndamentoState extends State<_IzAndamento> with SingleTickerProviderStateMixin {
  late final AnimationController _gira =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _gira.dispose();
    super.dispose();
  }

  Widget _etapa(IzCores c, String texto, int i) {
    final feita = i < widget.etapa;
    final agora = i == widget.etapa;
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
          Text(texto, style: izTexto(13, feita || agora ? c.texto : c.apagado, w: FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final baixando = widget.progresso != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.cianoSuave, borderRadius: BorderRadius.circular(12)),
          child: baixando
              ? izIcone('baixar', 21, c.ciano)
              : RotationTransition(turns: _gira, child: izIcone('girando', 21, c.ciano)),
        ),
        const SizedBox(height: 12),
        Text(widget.titulo, textAlign: TextAlign.center, style: izTexto(16, c.texto, w: FontWeight.w800)),
        if (baixando) ...[
          Container(
            height: 8,
            margin: const EdgeInsets.fromLTRB(0, 16, 0, 8),
            decoration: BoxDecoration(color: c.surf3, borderRadius: BorderRadius.circular(999)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: widget.progresso!,
              child: Container(
                decoration: BoxDecoration(color: c.ciano, borderRadius: BorderRadius.circular(999)),
              ),
            ),
          ),
          Text(widget.mb ?? '', style: izTexto(12.4, c.apagado, w: FontWeight.w600, mono: true)),
        ],
        if (widget.texto != null) ...[
          const SizedBox(height: 6),
          Text(widget.texto!, textAlign: TextAlign.center, style: izTexto(13.2, c.texto2, lh: 19)),
        ],
        const SizedBox(height: 7),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.passos.length; i++) _etapa(c, widget.passos[i], i),
          ],
        ),
        if (widget.aoCancelar != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: izBotao(c, 'Cancelar', aoTocar: widget.aoCancelar),
          ),
      ],
    );
  }
}

Widget _erro(IzCores c,
    {required String titulo,
    required String texto,
    String? fino,
    String fechar = 'Fechar',
    String tentar = 'Tentar de novo',
    required VoidCallback aoFechar,
    VoidCallback? aoTentar}) {
  return _caixa(
    c,
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cabecalhoDoDialogo(c, icone: 'alerta', ruim: true, titulo: titulo, texto: texto),
        if (fino != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(fino, style: izTexto(12.2, c.apagado, lh: 17)),
          ),
        _botoes(c, [
          izBotao(c, fechar, aoTocar: aoFechar),
          if (aoTentar != null)
            izBotao(c, tentar, aoTocar: aoTentar, tipo: IzTipoDeBotao.principal, icone: 'tentarDeNovo'),
        ]),
      ],
    ),
    largura: 440,
  );
}

// ---------------------------------------------------------------- o aviso no canto

/// "Operador atualizado" ou "IZIDESK Operador instalado", no canto de baixo. Some sozinho.
class IzideskAvisoDeAtualizado extends StatelessWidget {
  const IzideskAvisoDeAtualizado({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<IzAvisoDoCanto?>(
      valueListenable: izideskOperadorAtualizado,
      builder: (context, aviso, _) {
        if (aviso == null) return const SizedBox.shrink();
        final c = IzCores.of(context);
        return ValueListenableBuilder<double>(
          valueListenable: izideskEscala,
          builder: (context, z, _) => Transform.scale(
            scale: z,
            alignment: Alignment.bottomRight,
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                width: 370,
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                decoration: BoxDecoration(
                  color: c.surf,
                  border: Border.all(color: c.linha, width: 1),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(color: c.sombra, blurRadius: 40, offset: const Offset(0, 18)),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.okSuave,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: izIcone('certoCirculo', 17, c.ok),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aviso.titulo, style: izTexto(13.6, c.texto, w: FontWeight.w800, lh: 18)),
                          const SizedBox(height: 2),
                          Text(aviso.texto, style: izTexto(12.4, c.texto2, lh: 17)),
                        ],
                      ),
                    ),
                    IzSobre(
                      aoTocar: () => izideskOperadorAtualizado.value = null,
                      builder: (sobre) => Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sobre ? c.quieto : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: izIcone('fechar', 13, c.fraco),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
