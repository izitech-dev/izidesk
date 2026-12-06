// IZIDESK Operador — a atualização com um clique (amostra aprovada operador-atualiza-v1, 06/12/2026).
//
// O Operador pergunta à Plataforma, ao abrir e a cada hora, qual é a versão Estável dele (a que o
// dono escolhe em Serviços › IZIDESK › Atualizações). Sendo mais nova que a deste computador, o
// canto esquerdo do cabeçalho mostra o botão Atualizar. Nada abre sozinho: quem decide a hora é o
// técnico. O clique abre a janela de atualização: as duas versões, o que muda, as sessões que
// serão encerradas, e então o andamento (baixando, conferindo, abrindo de novo). O motor baixa,
// confere (tamanho, SHA-256 e a assinatura da IZITECH, que cobre o número da versão) e troca o
// próprio arquivo; um ajudante espera este programa fechar e abre a versão nova, que avisa no
// canto que foi atualizada.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// A versão Estável do Operador, quando é mais nova que a deste computador.
class IzVersaoNova {
  final String versao;
  final String minha;
  final int bytes;
  final List<String> notas;
  const IzVersaoNova(
      {required this.versao, required this.minha, required this.bytes, required this.notas});
}

/// Há versão nova: o cabeçalho mostra o botão Atualizar.
final ValueNotifier<IzVersaoNova?> izideskVersaoNova = ValueNotifier<IzVersaoNova?>(null);

/// A versão que acabou de ser instalada: o aviso "Operador atualizado" no canto (some sozinho).
final ValueNotifier<String?> izideskOperadorAtualizado = ValueNotifier<String?>(null);

const String _kTag = 'izidesk-operador-atualizar';
bool _vigiando = false;

/// Ao abrir a janela do programa e a cada hora. Chamar mais de uma vez não liga outro relógio.
void izideskVigiaAVersaoNova() {
  if (_vigiando) return;
  _vigiando = true;
  _confere();
  Timer.periodic(const Duration(hours: 1), (_) => _confere());
  bind.mainGetCommon(key: 'izidesk-operador-atualizado').then((versao) {
    if (versao.isEmpty) return;
    izideskDiario('atualização: o Operador abriu na versão $versao');
    izideskOperadorAtualizado.value = versao;
    Future.delayed(const Duration(seconds: 8), () {
      if (izideskOperadorAtualizado.value == versao) izideskOperadorAtualizado.value = null;
    });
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
    );
    if (izideskVersaoNova.value?.versao != nova.versao) {
      izideskDiario('atualização: há a versão ${nova.versao} (este computador: ${nova.minha})');
    }
    izideskVersaoNova.value = nova;
  } catch (_) {}
}

// ---------------------------------------------------------------- o botão do cabeçalho

/// O botão Atualizar, no canto esquerdo do cabeçalho (vazio até aqui). Só aparece com versão nova.
class IzideskBotaoAtualizar extends StatelessWidget {
  /// Os nomes das Estações com sessão aberta nesta janela (a janela avisa que serão encerradas).
  final List<String> Function() sessoesAbertas;
  const IzideskBotaoAtualizar({Key? key, required this.sessoesAbertas}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<IzVersaoNova?>(
      valueListenable: izideskVersaoNova,
      builder: (context, nova, _) {
        if (nova == null) return const SizedBox.shrink();
        final c = IzCores.of(context);
        return Tooltip(
          message: 'Versão nova: ${nova.versao} · este computador: ${nova.minha}',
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
  }
}

// ---------------------------------------------------------------- a janela de atualização

/// O momento da atualização que a janela mostra.
enum _Fase { pergunta, baixando, conferindo, abrindo, erro }

String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',');

/// Abre a janela de atualização (o clique no botão Atualizar).
void izideskAbreAtualizar(IzVersaoNova nova, List<String> sessoes) {
  var fase = _Fase.pergunta;
  var baixado = 0;
  var total = nova.bytes;
  var erro = '';
  Timer? acompanha;
  StateSetter? redesenha;

  void para() {
    acompanha?.cancel();
    acompanha = null;
  }

  Future<void> reabre() async {
    final r = await bind.mainGetCommon(key: 'izidesk-operador-reabre');
    if (r != 'ok') {
      fase = _Fase.erro;
      erro = r;
      redesenha?.call(() {});
      return;
    }
    izideskDiario('atualização: fechando para abrir a ${nova.versao}');
    await Future.delayed(const Duration(milliseconds: 900));
    // Fecha o programa inteiro (as sessões abertas são encerradas): o ajudante abre a versão nova.
    exit(0);
  }

  void comeca() {
    fase = _Fase.baixando;
    baixado = 0;
    erro = '';
    redesenha?.call(() {});
    izideskDiario(sessoes.isEmpty
        ? 'atualização: o técnico pediu a ${nova.versao}'
        : 'atualização: o técnico pediu a ${nova.versao}, encerrando ${sessoes.join(', ')}');
    bind.mainGetCommon(key: 'izidesk-operador-atualiza').then((r) {
      if (r != 'ok') {
        fase = _Fase.erro;
        erro = r;
        redesenha?.call(() {});
        return;
      }
      para();
      acompanha = Timer.periodic(const Duration(milliseconds: 200), (_) async {
        try {
          final s = jsonDecode(await bind.mainGetCommon(key: 'izidesk-operador-atualizacao'));
          if (s is! Map) return;
          baixado = s['baixado'] is int ? s['baixado'] as int : baixado;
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
              fase = _Fase.abrindo;
              redesenha?.call(() {});
              reabre();
              return;
            case 'erro':
              para();
              fase = _Fase.erro;
              erro = (s['erro'] ?? '').toString();
              break;
          }
          redesenha?.call(() {});
        } catch (_) {}
      });
    });
  }

  gFFI.dialogManager.dismissByTag(_kTag);
  gFFI.dialogManager.show((setState, close, context) {
    redesenha = setState;
    final c = IzCores.of(context);
    void fecha() {
      para();
      close();
    }

    void cancela() {
      bind.mainGetCommon(key: 'izidesk-operador-cancela');
      fecha();
    }

    final Widget cartao;
    VoidCallback? aoConfirmar;
    VoidCallback? aoCancelar;
    switch (fase) {
      case _Fase.pergunta:
        aoConfirmar = comeca;
        aoCancelar = fecha;
        cartao = _pergunta(c, nova, sessoes, aoAgoraNao: fecha, aoAtualizar: comeca);
        break;
      case _Fase.baixando:
        aoCancelar = cancela;
        cartao = _andamento(c, nova,
            etapa: 0,
            titulo: 'Baixando a versão ${nova.versao}',
            progresso: total > 0 ? (baixado / total).clamp(0.0, 1.0).toDouble() : 0,
            mb: '${_mb(baixado)} de ${_mb(total)} MB',
            aoCancelar: cancela);
        break;
      case _Fase.conferindo:
        cartao = _andamento(c, nova,
            etapa: 1,
            titulo: 'Conferindo o arquivo',
            texto: 'O tamanho, o SHA-256, a assinatura da IZITECH e o número da versão.');
        break;
      case _Fase.abrindo:
        cartao = _andamento(c, nova,
            etapa: 2,
            titulo: 'Abrindo o Operador de novo',
            texto: 'O Operador fecha e abre na versão ${nova.versao}.');
        break;
      case _Fase.erro:
        aoConfirmar = comeca;
        aoCancelar = fecha;
        cartao = _erro(c, nova, erro, aoFechar: fecha, aoTentar: comeca);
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
  }, tag: _kTag).whenComplete(para);
}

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

/// "Este computador" e "Versão nova", lado a lado.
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
              Text(rotulo.toUpperCase(),
                  style: izTexto(11, c.apagado, w: FontWeight.w700, ls: 0.66)),
              const SizedBox(height: 2),
              Text(versao.isEmpty ? '—' : versao,
                  style: izTexto(14, destaque ? c.ciano : c.texto, w: FontWeight.w700, mono: true)),
            ],
          ),
        ),
      );
  return Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Row(
      children: [
        caixa('Este computador', nova.minha, false),
        const SizedBox(width: 10),
        caixa('Versão nova', nova.versao, true),
      ],
    ),
  );
}

Widget _pergunta(IzCores c, IzVersaoNova nova, List<String> sessoes,
    {required VoidCallback aoAgoraNao, required VoidCallback aoAtualizar}) {
  final nomes = sessoes.length <= 1
      ? sessoes.join()
      : '${sessoes.sublist(0, sessoes.length - 1).join(', ')} e ${sessoes.last}';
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
                Text('O que muda nesta versão',
                    style: izTexto(12, c.texto, w: FontWeight.w700)),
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
        if (sessoes.isNotEmpty)
          Container(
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
                      TextSpan(
                        text: sessoes.length == 1
                            ? '1 sessão aberta será encerrada: '
                            : '${sessoes.length} sessões abertas serão encerradas: ',
                        style: izTexto(12.8, c.texto, w: FontWeight.w700, lh: 18),
                      ),
                      TextSpan(text: '$nomes. Nas Estações, o IZIDESK continua aberto.'),
                    ]),
                    style: izTexto(12.8, c.texto2, lh: 18),
                  ),
                ),
              ],
            ),
          ),
        _botoes(c, [
          izBotao(c, 'Agora não', aoTocar: aoAgoraNao),
          izBotao(c, sessoes.isEmpty ? 'Atualizar' : 'Encerrar e atualizar',
              aoTocar: aoAtualizar, tipo: IzTipoDeBotao.principal, icone: 'baixar'),
        ]),
      ],
    ),
  );
}

/// O cartão do andamento: o ícone, o título, a barra (baixando) ou o texto, e as três etapas.
Widget _andamento(IzCores c, IzVersaoNova nova,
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
      versao: nova.versao,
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
  final String versao;
  final VoidCallback? aoCancelar;
  const _IzAndamento({
    Key? key,
    required this.etapa,
    required this.titulo,
    required this.texto,
    required this.progresso,
    required this.mb,
    required this.versao,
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
          Text(texto,
              style: izTexto(13, feita || agora ? c.texto : c.apagado, w: FontWeight.w600)),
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
        Text(widget.titulo,
            textAlign: TextAlign.center, style: izTexto(16, c.texto, w: FontWeight.w800)),
        if (baixando) ...[
          Container(
            height: 8,
            margin: const EdgeInsets.fromLTRB(0, 16, 0, 8),
            decoration: BoxDecoration(color: c.surf3, borderRadius: BorderRadius.circular(999)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: widget.progresso!,
              child: Container(
                decoration:
                    BoxDecoration(color: c.ciano, borderRadius: BorderRadius.circular(999)),
              ),
            ),
          ),
          Text(widget.mb ?? '',
              style: izTexto(12.4, c.apagado, w: FontWeight.w600, mono: true)),
        ],
        if (widget.texto != null) ...[
          const SizedBox(height: 6),
          Text(widget.texto!,
              textAlign: TextAlign.center, style: izTexto(13.2, c.texto2, lh: 19)),
        ],
        const SizedBox(height: 7),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _etapa(c, 'Baixar a versão ${widget.versao}', 0),
            _etapa(c, 'Conferir o arquivo', 1),
            _etapa(c, 'Abrir o Operador de novo', 2),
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

Widget _erro(IzCores c, IzVersaoNova nova, String erro,
    {required VoidCallback aoFechar, required VoidCallback aoTentar}) {
  final texto = erro.trim().isEmpty
      ? 'A atualização parou no meio. Nada foi trocado: o Operador segue na ${nova.minha}.'
      : erro.trim();
  return _caixa(
    c,
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cabecalhoDoDialogo(c,
            icone: 'alerta', ruim: true, titulo: 'A atualização não deu certo', texto: texto),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text('O motivo fica no diário do Operador. Se acontecer de novo, fale com a IZITECH.',
              style: izTexto(12.2, c.apagado, lh: 17)),
        ),
        _botoes(c, [
          izBotao(c, 'Fechar', aoTocar: aoFechar),
          izBotao(c, 'Tentar de novo',
              aoTocar: aoTentar, tipo: IzTipoDeBotao.principal, icone: 'tentarDeNovo'),
        ]),
      ],
    ),
    largura: 440,
  );
}

// ---------------------------------------------------------------- o aviso no canto

/// "Operador atualizado — Esta é a versão X." no canto de baixo, depois da troca. Some sozinho.
class IzideskAvisoDeAtualizado extends StatelessWidget {
  const IzideskAvisoDeAtualizado({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: izideskOperadorAtualizado,
      builder: (context, versao, _) {
        if (versao == null) return const SizedBox.shrink();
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
                          Text('Operador atualizado',
                              style: izTexto(13.6, c.texto, w: FontWeight.w800, lh: 18)),
                          const SizedBox(height: 2),
                          Text('Esta é a versão $versao.',
                              style: izTexto(12.4, c.texto2, lh: 17)),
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
