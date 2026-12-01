// IZIDESK Operador — a moldura da janela do programa: o cabeçalho e as abas do Console aprovado.
//
// A janela do programa é a janela de sessão do motor. Em cima dela ficam o cabeçalho (o brasão,
// o olho das miniaturas, o tema, a escala e os botões da janela) e a fileira de abas: as abas
// "Nova Conexão" e as sessões, cada uma com o ponto de estado e o nome da Estação.
//
// A janela principal do motor fica escondida o tempo todo; `IzideskPrincipalOculta` é o que ela
// mostra, e devolve a pessoa à janela do programa se algo a trouxer para a frente.

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/remote_page.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

const double _kAlturaDoCabecalho = kIzideskAlturaDoCabecalho;
const double _kAlturaDasAbas = kIzideskAlturaDasAbas;

/// O cabeçalho e as abas, na escala de exibição. Some em tela cheia.
class IzideskMoldura extends StatelessWidget {
  final DesktopTabController controller;
  final VoidCallback aoNovaConexao;
  final void Function(String chave) aoFecharAba;
  final Future<void> Function() aoFecharJanela;

  const IzideskMoldura({
    Key? key,
    required this.controller,
    required this.aoNovaConexao,
    required this.aoFecharAba,
    required this.aoFecharJanela,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: izideskEscala,
      builder: (context, z, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: _kAlturaDoCabecalho * z,
            child: IzideskEscalaDaTela(
              z: z,
              child: _Cabecalho(aoFecharJanela: aoFecharJanela),
            ),
          ),
          SizedBox(
            height: _kAlturaDasAbas * z,
            child: IzideskEscalaDaTela(
              z: z,
              child: _Abas(
                controller: controller,
                aoNovaConexao: aoNovaConexao,
                aoFecharAba: aoFecharAba,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- o cabeçalho

class _Cabecalho extends StatelessWidget {
  final Future<void> Function() aoFecharJanela;
  const _Cabecalho({Key? key, required this.aoFecharJanela}) : super(key: key);

  WindowController get _janela => WindowController.fromWindowId(stateGlobal.windowId);

  void _alternaMaximizar() {
    toggleMaximize(false).then((maximizada) => stateGlobal.setMaximized(maximizada));
  }

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surf,
        border: Border(bottom: BorderSide(color: c.linha, width: 1)),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => startDragging(false),
              onDoubleTap: _alternaMaximizar,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgPicture.string(kIzBrasao,
                      width: 34,
                      height: 34,
                      colorFilter: ColorFilter.mode(c.texto, BlendMode.srcIn)),
                  const SizedBox(width: 13),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('IZIDESK',
                          style: izTexto(19, c.texto, w: FontWeight.w800, ls: -0.4, lh: 21)),
                      Text('Suporte Remoto', style: izTexto(13.4, c.apagado, lh: 17)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 12,
            top: 14,
            child: Row(
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: izideskMiniaturasOcultas,
                  builder: (context, ocultas, _) => _BotaoRedondo(
                    icone: ocultas ? 'olhoFechado' : 'olho',
                    dica: ocultas
                        ? 'Mostrar as miniaturas'
                        : 'Ocultar as miniaturas — são áreas de trabalho de clientes',
                    aceso: ocultas,
                    aoTocar: izideskAlternaMiniaturas,
                  ),
                ),
                const SizedBox(width: 8),
                _BotaoRedondo(
                  icone: IzCores.escuroEm(context) ? 'sol' : 'lua',
                  dica: 'Tema claro / escuro',
                  aoTocar: () => izideskTrocaTema(context),
                ),
                const SizedBox(width: 8),
                const _BotaoDaEscala(),
                const SizedBox(width: 14),
                _BotaoDaJanela(
                  icone: 'minimizar',
                  dica: 'Minimizar',
                  aoTocar: () => _janela.minimize(),
                ),
                const SizedBox(width: 2),
                Obx(() => _BotaoDaJanela(
                      icone: stateGlobal.isMaximized.isTrue ? 'restaurar' : 'maximizar',
                      dica: stateGlobal.isMaximized.isTrue ? 'Restaurar' : 'Maximizar',
                      tamanho: 14,
                      aoTocar: _alternaMaximizar,
                    )),
                const SizedBox(width: 2),
                _BotaoDaJanela(
                  icone: 'fechar',
                  dica: 'Fechar',
                  perigo: true,
                  aoTocar: () => aoFecharJanela(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BotaoRedondo extends StatelessWidget {
  final String icone;
  final String dica;
  final bool aceso;
  final VoidCallback aoTocar;
  const _BotaoRedondo({
    Key? key,
    required this.icone,
    required this.dica,
    required this.aoTocar,
    this.aceso = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return Tooltip(
      message: dica,
      waitDuration: const Duration(milliseconds: 500),
      child: IzSobre(
        aoTocar: aoTocar,
        builder: (sobre) => Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sobre ? c.quieto : c.surf,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
                color: aceso ? c.ciano : (sobre ? c.linha2 : c.linha), width: 1),
          ),
          child: izIcone(icone, 17, aceso ? c.ciano : (sobre ? c.texto : c.apagado)),
        ),
      ),
    );
  }
}

class _BotaoDaJanela extends StatelessWidget {
  final String icone;
  final String dica;
  final bool perigo;
  final double tamanho;
  final VoidCallback aoTocar;
  const _BotaoDaJanela({
    Key? key,
    required this.icone,
    required this.dica,
    required this.aoTocar,
    this.perigo = false,
    this.tamanho = 16,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return Tooltip(
      message: dica,
      waitDuration: const Duration(milliseconds: 500),
      child: IzSobre(
        aoTocar: aoTocar,
        builder: (sobre) => Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sobre ? (perigo ? c.ruimSuave : c.surf3) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: izIcone(icone, tamanho,
              sobre ? (perigo ? c.ruim : c.texto) : c.apagado),
        ),
      ),
    );
  }
}

/// A escala de exibição: Auto, 100%, 90%, 80% ou 75%, como na Plataforma.
class _BotaoDaEscala extends StatelessWidget {
  const _BotaoDaEscala({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: izideskEscala,
      builder: (context, z, _) => PopupMenuButton<String>(
        tooltip: 'Escala de exibição',
        position: PopupMenuPosition.under,
        color: c.surf,
        onSelected: izideskEscolheEscala,
        itemBuilder: (context) => kIzideskEscalas
            .map((escolha) => PopupMenuItem<String>(
                  value: escolha,
                  height: 36,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 22,
                        child: izideskEscalaEscolhida.value == escolha
                            ? izIcone('certo', 15, c.ciano)
                            : null,
                      ),
                      Text(izideskRotuloDaEscala(escolha),
                          style: izTexto(13.4, c.texto, w: FontWeight.w600)),
                    ],
                  ),
                ))
            .toList(),
        child: Container(
          height: 36,
          padding: const EdgeInsets.only(left: 13, right: 10),
          decoration: BoxDecoration(
            color: c.surf,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.linha, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${(z * 100).round()}%',
                  style: izTexto(13.4, c.texto2, w: FontWeight.w700, mono: true)),
              const SizedBox(width: 5),
              izIcone('setaBaixo', 14, c.apagado),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- as abas

class _Abas extends StatelessWidget {
  final DesktopTabController controller;
  final VoidCallback aoNovaConexao;
  final void Function(String chave) aoFecharAba;

  const _Abas({
    Key? key,
    required this.controller,
    required this.aoNovaConexao,
    required this.aoFecharAba,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
      decoration: BoxDecoration(
        color: c.surf2,
        border: Border(bottom: BorderSide(color: c.linha, width: 1)),
      ),
      child: Obx(() {
        final estado = controller.state.value;
        final abas = List<TabInfo>.from(estado.tabs);
        final selecionada = estado.selected;
        final soUmaNova = abas.length == 1 && izideskEhNovaConexao(abas.first.key);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (int i = 0; i < abas.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: _Aba(
                          key: ValueKey(abas[i].key),
                          aba: abas[i],
                          ativa: i == selecionada,
                          podeFechar: !soUmaNova,
                          aoEscolher: () => controller.jumpToByKey(abas[i].key),
                          aoFechar: () => aoFecharAba(abas[i].key),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (selecionada >= 0 && selecionada < abas.length)
              _DicaDoMouseRelativo(chave: abas[selecionada].key),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Tooltip(
                message: 'Abrir outra aba de conexão',
                waitDuration: const Duration(milliseconds: 500),
                child: IzSobre(
                  aoTocar: aoNovaConexao,
                  builder: (sobre) => Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sobre ? c.surf : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                          color: sobre ? c.linha2 : Colors.transparent, width: 1),
                    ),
                    child: izIcone('mais', 16, sobre ? c.ciano : c.apagado),
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _Aba extends StatefulWidget {
  final TabInfo aba;
  final bool ativa;
  final bool podeFechar;
  final VoidCallback aoEscolher;
  final VoidCallback aoFechar;

  const _Aba({
    Key? key,
    required this.aba,
    required this.ativa,
    required this.podeFechar,
    required this.aoEscolher,
    required this.aoFechar,
  }) : super(key: key);

  @override
  State<_Aba> createState() => _AbaState();
}

class _AbaState extends State<_Aba> {
  bool _sobre = false;

  String get _rotulo {
    final chave = widget.aba.key;
    if (izideskEhNovaConexao(chave)) return 'Nova Conexão';
    final nome = izideskNomesDasSessoes[chave];
    if (nome != null && nome.isNotEmpty) return nome;
    return getDesktopTabLabel(chave, '');
  }

  String _dicaDoPonto(bool conectado) {
    if (!conectado) return 'Conectando…';
    final chave = widget.aba.key;
    if (!Get.isRegistered<ConnectionType>(tag: ConnectionTypeState.tag(chave))) {
      return 'Conectado';
    }
    final tipo = ConnectionTypeState.find(chave);
    if (!tipo.isValid()) return 'Conectado';
    final texto = getConnectionText(tipo.secure.value == ConnectionType.strSecure,
        tipo.direct.value == ConnectionType.strDirect, tipo.stream_type.value);
    return 'Conectado · $texto';
  }

  Widget _ponto(IzCores c, {required bool conectado, required bool sessao}) {
    final cor = !sessao ? c.fraco : (conectado ? c.ok : c.ciano);
    final halo = !sessao ? null : (conectado ? c.okSuave : c.cianoSuave);
    final ponto = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: cor,
        shape: BoxShape.circle,
        boxShadow: halo == null ? null : [BoxShadow(color: halo, blurRadius: 0, spreadRadius: 3)],
      ),
    );
    if (!sessao) return ponto;
    return Tooltip(
      message: _dicaDoPonto(conectado),
      waitDuration: const Duration(milliseconds: 400),
      child: ponto,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final pagina = widget.aba.page;
    final chave = widget.aba.key;
    // A sessão está conectada quando o motor informou o tipo da conexão (segura, direta). Lê o
    // estado compartilhado da aba, e não a página: ela pode ainda não ter montado. (O Obx só
    // entra com o estado registrado: um Obx sem nada para observar vira o retângulo cinza.)
    final Widget ponto;
    if (pagina is! RemotePage) {
      ponto = _ponto(c, conectado: false, sessao: false);
    } else if (Get.isRegistered<ConnectionType>(tag: ConnectionTypeState.tag(chave))) {
      final tipo = ConnectionTypeState.find(chave);
      ponto = Obx(() => _ponto(c, conectado: tipo.isValid(), sessao: true));
    } else {
      ponto = _ponto(c, conectado: false, sessao: true);
    }
    final temContador = pagina is RemotePage &&
        Get.isRegistered<RxInt>(tag: UnreadChatCountState.tag(chave));
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _sobre = true),
      onExit: (_) => setState(() => _sobre = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.aoEscolher,
        child: Container(
          height: 38,
          constraints: const BoxConstraints(maxWidth: 250),
          padding: EdgeInsets.only(left: 14, right: widget.podeFechar ? 8 : 14),
          decoration: BoxDecoration(
            color: widget.ativa ? c.surf : (_sobre ? c.quieto : Colors.transparent),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            border: Border(
              top: BorderSide(color: widget.ativa ? c.linha : Colors.transparent),
              left: BorderSide(color: widget.ativa ? c.linha : Colors.transparent),
              right: BorderSide(color: widget.ativa ? c.linha : Colors.transparent),
              bottom: BorderSide(color: widget.ativa ? c.ciano : Colors.transparent, width: 2),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ponto,
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  _rotulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: izTexto(13.4,
                      widget.ativa ? c.texto : (_sobre ? c.texto2 : c.apagado),
                      w: FontWeight.w600, ls: -0.15),
                ),
              ),
              // Mensagens do chat ainda não lidas nesta sessão.
              if (temContador)
                unreadMessageCountBuilder(UnreadChatCountState.find(chave))
                    .marginOnly(left: 6),
              if (widget.podeFechar) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Fechar $_rotulo',
                  waitDuration: const Duration(milliseconds: 500),
                  child: IzSobre(
                    aoTocar: widget.aoFechar,
                    builder: (sobre) => Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sobre ? c.ruimSuave : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: izIcone('fechar', 13, sobre ? c.ruim : c.fraco),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Com o mouse relativo ligado (jogos, programas 3D), o ponteiro fica preso na tela da Estação.
/// A dica de como soltar, que morava na barra de abas do motor, fica no fim da fileira de abas.
class _DicaDoMouseRelativo extends StatelessWidget {
  final String chave;
  const _DicaDoMouseRelativo({Key? key, required this.chave}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (izideskEhNovaConexao(chave)) return const SizedBox.shrink();
    final c = IzCores.of(context);
    return Obx(() {
      if (stateGlobal.relativeMouseModeState[chave] != true) {
        return const SizedBox.shrink();
      }
      return Container(
        margin: const EdgeInsets.only(left: 8, right: 6, bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: c.cianoSuave,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.ciano.withOpacity(0.4), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            izIcone('teclado', 14, c.ciano),
            const SizedBox(width: 6),
            Text(
              '${translate('Relative mouse mode')} · '
              '${translate('rel-mouse-exit-{${isMacOS ? "Cmd+G" : "Ctrl+Alt"}}-tip')}',
              style: izTexto(12.4, c.ciano, w: FontWeight.w600),
            ),
          ],
        ),
      );
    });
  }
}

// ---------------------------------------------------------------- a janela principal escondida

/// O que a janela principal do motor mostra no Operador. Ela fica escondida; se algo a trouxer
/// para a frente (abrir o programa de novo, por exemplo), ela volta a se esconder e a janela do
/// programa vem para a frente.
class IzideskPrincipalOculta extends StatefulWidget {
  const IzideskPrincipalOculta({Key? key}) : super(key: key);

  @override
  State<IzideskPrincipalOculta> createState() => _IzideskPrincipalOcultaState();
}

class _IzideskPrincipalOcultaState extends State<IzideskPrincipalOculta>
    with WindowListener {
  bool _voltando = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _volta() async {
    if (_voltando) return;
    _voltando = true;
    try {
      await rustDeskWinManager.izideskAbreJanelaDoOperador();
      await windowManager.hide();
      await rustDeskWinManager.unregisterActiveWindow(kMainWindowId);
    } finally {
      _voltando = false;
    }
  }

  @override
  void onWindowFocus() => _volta();

  @override
  void onWindowRestore() => _volta();

  @override
  Widget build(BuildContext context) {
    return Container(color: IzCores.of(context).chao);
  }
}
