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
import 'package:flutter_hbb/common/izidesk_operador_atualiza.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/remote_page.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/model.dart';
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

  /// O "+" das abas. Sem ele (a janela de Transferência de arquivos), o botão não aparece.
  final VoidCallback? aoNovaConexao;
  final void Function(String chave) aoFecharAba;
  final Future<void> Function() aoFecharJanela;

  /// O que vem depois do nome da Estação na aba (" · Arquivos" na Transferência de arquivos).
  final String sufixoDaAba;

  const IzideskMoldura({
    Key? key,
    required this.controller,
    this.aoNovaConexao,
    required this.aoFecharAba,
    required this.aoFecharJanela,
    this.sufixoDaAba = '',
  }) : super(key: key);

  /// Os nomes das Estações com sessão aberta nesta janela (não conta "Nova Conexão" nem a aba de
  /// um posto ainda abrindo).
  List<String> _sessoesAbertas() => controller.state.value.tabs
      .map((aba) => aba.key)
      .where((chave) => !izideskEhNovaConexao(chave) && !izideskEhAbaProvisoria(chave))
      .map(izideskNomeDaEstacao)
      .toList();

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
              child: _Cabecalho(
                aoFecharJanela: aoFecharJanela,
                // O botão Atualizar (amostra operador-atualiza-v1): só na janela do programa (a das
                // abas "Nova Conexão"), não na da Transferência de arquivos.
                sessoesAbertas: aoNovaConexao == null ? null : _sessoesAbertas,
              ),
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
                sufixo: sufixoDaAba,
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

  /// Na janela do programa: as sessões abertas, para a janela de atualização avisar quais serão
  /// encerradas. Sem ele (Transferência de arquivos), o botão Atualizar não aparece.
  final List<String> Function()? sessoesAbertas;
  const _Cabecalho({Key? key, required this.aoFecharJanela, this.sessoesAbertas})
      : super(key: key);

  WindowController get _janela => WindowController.fromWindowId(stateGlobal.windowId);

  void _alternaMaximizar() {
    toggleMaximize(false).then((maximizada) => stateGlobal.setMaximized(maximizada));
  }

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final sessoes = sessoesAbertas;
    if (sessoes != null) izideskVigiaAVersaoNova();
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
          // O botão Atualizar, no canto esquerdo (vazio até aqui): no direito ele chegaria ao nome
          // IZIDESK com a janela estreita (amostra operador-atualiza-v1). Vem depois da área de
          // arrastar a janela, que cobre o cabeçalho inteiro, para receber o clique.
          if (sessoes != null)
            Positioned(
              left: 12,
              top: 14,
              child: IzideskBotaoAtualizar(sessoesAbertas: sessoes),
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
  final VoidCallback? aoNovaConexao;
  final void Function(String chave) aoFecharAba;
  final String sufixo;

  const _Abas({
    Key? key,
    required this.controller,
    required this.aoNovaConexao,
    required this.aoFecharAba,
    this.sufixo = '',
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
                          sufixo: sufixo,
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
            if (aoNovaConexao != null) Padding(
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
  final String sufixo;
  final bool ativa;
  final bool podeFechar;
  final VoidCallback aoEscolher;
  final VoidCallback aoFechar;

  const _Aba({
    Key? key,
    required this.aba,
    this.sufixo = '',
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
    // O posto abrindo (dois atendimentos): "ESCRITORIO-01 · ana.souza".
    if (izideskEhAbaProvisoria(chave)) {
      return izideskPedidosDePosto.value[chave]?.rotulo ?? 'Abrindo…';
    }
    final nome = izideskNomeDaEstacao(chave);
    if (nome != chave) return '$nome${widget.sufixo}';
    return '${getDesktopTabLabel(chave, '')}${widget.sufixo}';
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
      // A aba provisória do posto abrindo fica com o ponto ciano, como uma sessão conectando.
      ponto = _ponto(c, conectado: false, sessao: izideskEhAbaProvisoria(chave));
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
          // Amostra aprovada teste7-v1: a aba cresce até 360 (era 250 e cortava a pessoa).
          constraints: const BoxConstraints(maxWidth: 360),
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
              // A Estação e, quando ela conta, a pessoa da sessão: "SERVIDOR-01 · financeiro"
              // (amostra aprovada sessoes-v1). Amostra aprovada teste7-v1: a pessoa nunca é
              // cortada (até 220); se faltar espaço, quem encolhe é o nome da Estação. Com o mouse
              // em cima, o nome inteiro.
              Flexible(
                child: ValueListenableBuilder<Map<String, IzSessoes>>(
                  valueListenable: izideskSessoesDaEstacao,
                  builder: (context, sessoes, _) {
                    var estacao = _rotulo;
                    String? quem = pagina is RemotePage ? sessoes[chave]?.daqui?.rotulo : null;
                    final pedido = izideskEhAbaProvisoria(chave)
                        ? izideskPedidosDePosto.value[chave]
                        : null;
                    if (pedido != null) {
                      estacao = izideskNomeDaEstacao(pedido.estacao);
                      quem = pedido.pessoa;
                    }
                    final estilo = izTexto(13.4,
                        widget.ativa ? c.texto : (_sobre ? c.texto2 : c.apagado),
                        w: FontWeight.w600, ls: -0.15);
                    return Tooltip(
                      message: quem == null ? estacao : '$estacao · $quem',
                      waitDuration: const Duration(milliseconds: 500),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(estacao,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: estilo),
                          ),
                          if (quem != null)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 220),
                              child: Text(' · $quem',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: izTexto(13.4, c.apagado,
                                      w: FontWeight.w600, ls: -0.15)),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              // A sessão está sendo gravada (amostra aprovada gravacao-v1).
              if (pagina is RemotePage)
                ValueListenableBuilder<Set<String>>(
                  valueListenable: izideskSessoesGravando,
                  builder: (context, gravando, _) => gravando.contains(chave)
                      ? const Padding(
                          padding: EdgeInsets.only(left: 7),
                          child: _SeloRec(),
                        )
                      : const SizedBox.shrink(),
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

/// O selo REC da aba: o ponto vermelho piscando e "REC".
class _SeloRec extends StatefulWidget {
  const _SeloRec({Key? key}) : super(key: key);

  @override
  State<_SeloRec> createState() => _SeloRecState();
}

class _SeloRecState extends State<_SeloRec> with SingleTickerProviderStateMixin {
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
    return Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: c.ruimSuave,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: Tween<double>(begin: 1, end: 0.25).animate(_pisca),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: c.ruim, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 5),
          Text('REC', style: izTexto(10.5, c.ruim, w: FontWeight.w800, ls: 0.6)),
        ],
      ),
    );
  }
}

/// O aviso "Gravação salva" (amostra aprovada gravacao-v1): no canto de baixo da sessão, com o
/// nome do arquivo e "Abrir pasta". Some sozinho em 10 segundos.
class IzideskAvisoDeGravacao extends StatelessWidget {
  const IzideskAvisoDeGravacao({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: izideskGravacaoSalva,
      builder: (context, caminho, _) {
        if (caminho == null) return const SizedBox.shrink();
        final c = IzCores.of(context);
        final nome = caminho.split(RegExp(r'[\\/]')).last;
        return ValueListenableBuilder<double>(
          valueListenable: izideskEscala,
          builder: (context, z, _) => Transform.scale(
            scale: z,
            alignment: Alignment.bottomRight,
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                width: 360,
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                decoration: BoxDecoration(
                  color: c.surf,
                  border: Border.all(color: c.linha, width: 1),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(color: c.sombra, blurRadius: 44, offset: const Offset(0, 18)),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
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
                          child: izIcone('certo', 18, c.ok),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 1),
                              Text('Gravação salva',
                                  style: izTexto(14, c.texto, w: FontWeight.w800)),
                              const SizedBox(height: 2),
                              Text(nome, style: izTexto(12.4, c.texto2, lh: 17)),
                            ],
                          ),
                        ),
                        IzSobre(
                          aoTocar: () => izideskGravacaoSalva.value = null,
                          builder: (sobre) => Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: sobre ? c.quieto : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: izIcone('fechar', 14, c.apagado),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: IzSobre(
                        aoTocar: () => izideskAbreAPastaDaGravacao(caminho),
                        builder: (sobre) => Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: sobre ? c.ciano.withOpacity(0.88) : c.ciano,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              izIcone('pasta', 15, Colors.white),
                              const SizedBox(width: 6),
                              Text('Abrir pasta',
                                  style: izTexto(12.6, Colors.white, w: FontWeight.w700)),
                            ],
                          ),
                        ),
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

/// O aviso do canto da sessão (amostra aprovada sessoes-v1): "Outra pessoa entrou neste
/// computador" e "Tela de login do posto", com "Trocar de sessão". Só na aba da Estação dele;
/// some sozinho em 10 segundos.
class IzideskAvisoDaSessao extends StatelessWidget {
  final String? abaAtiva;
  const IzideskAvisoDaSessao({Key? key, required this.abaAtiva}) : super(key: key);

  void _trocaDeSessao(String motor) {
    izideskAvisoDaSessao.value = null;
    if (!Get.isRegistered<FFI>(tag: motor)) return;
    final ffi = Get.find<FFI>(tag: motor);
    izideskAbreTrocaDeSessao(motor, ffi.sessionId, ffi.dialogManager);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<IzAvisoDaSessao?>(
      valueListenable: izideskAvisoDaSessao,
      builder: (context, aviso, _) {
        if (aviso == null || aviso.motor != abaAtiva) return const SizedBox.shrink();
        final c = IzCores.of(context);
        return ValueListenableBuilder<double>(
          valueListenable: izideskEscala,
          builder: (context, z, _) => Transform.scale(
            scale: z,
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  width: 370,
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                  decoration: BoxDecoration(
                    color: c.surf,
                    border: Border.all(color: c.linha, width: 1),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(color: c.sombra, blurRadius: 44, offset: const Offset(0, 18)),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: aviso.ok ? c.okSuave : c.cianoSuave,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: izIcone(aviso.icone, 18, aviso.ok ? c.ok : c.ciano),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 1),
                                Text(aviso.titulo,
                                    style: izTexto(14, c.texto, w: FontWeight.w800)),
                                const SizedBox(height: 2),
                                Text(aviso.texto, style: izTexto(12.4, c.texto2, lh: 17)),
                              ],
                            ),
                          ),
                          IzSobre(
                            aoTocar: () => izideskAvisoDaSessao.value = null,
                            builder: (sobre) => Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: sobre ? c.quieto : Colors.transparent,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: izIcone('fechar', 14, c.apagado),
                            ),
                          ),
                        ],
                      ),
                      if (!aviso.ok) const SizedBox(height: 10),
                      if (!aviso.ok)
                      Align(
                        alignment: Alignment.centerRight,
                        child: IzSobre(
                          aoTocar: () => _trocaDeSessao(aviso.motor),
                          builder: (sobre) => Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: sobre ? c.quieto : c.surf,
                              border: Border.all(color: c.linha2, width: 1),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                izIcone('usuarios', 15, c.texto2),
                                const SizedBox(width: 6),
                                Text('Trocar de sessão',
                                    style: izTexto(12.6, c.texto2, w: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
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
