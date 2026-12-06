import 'dart:convert';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/izidesk_operador_atualiza.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/izidesk_operador_home.dart';
import 'package:flutter_hbb/desktop/pages/izidesk_operador_janela.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/desktop/pages/remote_page.dart';
import 'package:flutter_hbb/desktop/widgets/remote_toolbar.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/desktop/widgets/material_mod_popup_menu.dart'
    as mod_menu;
import 'package:flutter_hbb/desktop/widgets/popup_menu.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:bot_toast/bot_toast.dart';

import '../../common/widgets/dialog.dart';
import '../../models/platform_model.dart';

class _MenuTheme {
  static const Color blueColor = MyTheme.button;
  // kMinInteractiveDimension
  static const double height = 20.0;
  static const double dividerHeight = 12.0;
}

class ConnectionTabPage extends StatefulWidget {
  final Map<String, dynamic> params;

  const ConnectionTabPage({Key? key, required this.params}) : super(key: key);

  @override
  State<ConnectionTabPage> createState() => _ConnectionTabPageState(params);
}

class _ConnectionTabPageState extends State<ConnectionTabPage> {
  final tabController =
      Get.put(DesktopTabController(tabType: DesktopTabType.remoteScreen));
  final contentKey = UniqueKey();
  static const IconData selectedIcon = Icons.desktop_windows_sharp;
  static const IconData unselectedIcon = Icons.desktop_windows_outlined;

  String? peerId;
  bool _isScreenRectSet = false;
  int? _display;

  var connectionMap = RxList<Widget>.empty(growable: true);

  _ConnectionTabPageState(Map<String, dynamic> params) {
    RemoteCountState.init();
    peerId = params['id'];
    final sessionId = params['session_id'];
    final tabWindowId = params['tab_window_id'];
    final display = params['display'];
    final displays = params['displays'];
    final screenRect = parseParamScreenRect(params);
    _isScreenRectSet = screenRect != null;
    _display = display as int?;
    tryMoveToScreenAndSetFullscreen(screenRect);
    if (peerId != null) {
      ConnectionTypeState.init(peerId!);
      tabController.onSelected = (id) {
        final remotePage = tabController.widget(id);
        if (remotePage is RemotePage) {
          final ffi = remotePage.ffi;
          bind.setCurSessionId(sessionId: ffi.sessionId);
        }
        WindowController.fromWindowId(params['windowId'])
            .setTitle(getWindowNameWithId(id));
        UnreadChatCountState.find(id).value = 0;
      };
      tabController.add(TabInfo(
        key: peerId!,
        label: peerId!,
        selectedIcon: selectedIcon,
        unselectedIcon: unselectedIcon,
        onTabCloseButton: () async {
          if (await desktopTryShowTabAuditDialogCloseCancelled(
            id: peerId!,
            tabController: tabController,
          )) {
            return;
          }
          tabController.closeBy(peerId!);
        },
        page: RemotePage(
          key: ValueKey(peerId),
          id: peerId!,
          sessionId: sessionId == null ? null : SessionID(sessionId),
          tabWindowId: tabWindowId,
          display: display,
          displays: displays?.cast<int>(),
          password: params['password'],
          loginMethod: params['loginMethod'] ?? '',
          toolbarState: ToolbarState(),
          tabController: tabController,
          switchUuid: params['switch_uuid'],
          forceRelay: params['forceRelay'],
          isSharedPassword: params['isSharedPassword'],
        ),
      ));
      _update_remote_count();
    }
    if (izideskOperador) {
      // IZIDESK Operador: esta é a janela do programa. A barra de abas do motor dá lugar ao
      // cabeçalho e às abas do Console; a janela nasce com a aba "Nova Conexão".
      // (No construtor ainda não há `widget`: o número da janela vem dos parâmetros.)
      _izideskIdDaJanela = params['windowId'] as int?;
      stateGlobal.showTabBar.value = false;
      stateGlobal.izideskSemBarraDeAbas = true;
      // O motor desconta o topo da janela para desenhar a tela e situar o mouse: aqui o topo é
      // o cabeçalho e as abas do Console, na escala escolhida (zero em tela cheia).
      stateGlobal.izideskAlturaDoTopo = izideskAlturaDaMoldura;
      izideskTrazAbaParaFrente = _izideskTrazParaFrente;
      // Dois atendimentos na mesma Estação (amostra atendimentos-v1): a aba do posto abre aqui.
      izideskConectaNaJanela = (motor, senha) async {
        if (!mounted) return;
        await connect(context, motor, password: senha);
      };
      izideskAbreAbaProvisoria = _izideskAbreAbaProvisoria;
      izideskFechaAbaPorChave = (chave) => tabController.closeBy(chave);
      izideskCarregaPreferencias();
      tabController.onSelected = _izideskAoSelecionar;
      // O título da janela leva a pessoa (amostra teste7-v1): muda quando a pessoa da aba muda.
      izideskSessoesDaEstacao.addListener(_izideskAtualizaTitulo);
      if (peerId == null) _izideskAbreNovaConexao();
      _izideskAtualizaAbasAbertas();
    }
    tabController.onRemoved = (_, id) => onRemoveId(id);
    rustDeskWinManager.setMethodHandler(_remoteMethodHandler);
  }

  @override
  void dispose() {
    if (izideskOperador) {
      izideskSessoesDaEstacao.removeListener(_izideskAtualizaTitulo);
    }
    super.dispose();
  }

  // ------------------------------------------------------------------ IZIDESK Operador
  int _izideskContador = 0;
  int? _izideskIdDaJanela;

  /// O título da janela é o da aba da frente (com a pessoa, quando ela conta).
  void _izideskAtualizaTitulo() {
    if (!mounted) return;
    final estado = tabController.state.value;
    if (estado.selected < 0 || estado.selected >= estado.tabs.length) return;
    WindowController.fromWindowId(_izideskIdDaJanela ?? stateGlobal.windowId)
        .setTitle(izideskTituloDaAba(estado.tabs[estado.selected].key));
  }

  /// Uma aba veio para a frente. A página da sessão pode ainda não ter montado (acabou de ser
  /// criada): nada aqui pode depender dela, e a própria página chama isto de novo ao montar.
  void _izideskAoSelecionar(String id) {
    final pagina = tabController.widget(id);
    if (pagina is RemotePage) {
      final ffi = pagina.ffiSeMontada;
      if (ffi != null) bind.setCurSessionId(sessionId: ffi.sessionId);
      if (Get.isRegistered<RxInt>(tag: UnreadChatCountState.tag(id))) {
        UnreadChatCountState.find(id).value = 0;
      }
    } else {
      // A aba "Nova Conexão": o cursor volta para o campo da ID.
      final aoMostrar = izideskAoMostrarAba[id];
      if (aoMostrar != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => aoMostrar());
      }
    }
    WindowController.fromWindowId(_izideskIdDaJanela ?? stateGlobal.windowId)
        .setTitle(izideskTituloDaAba(id));
  }

  /// O aviso de uma sessão (senha errada, conexão caiu) traz a aba dela para a frente.
  void _izideskTrazParaFrente(String id) {
    final estado = tabController.state.value;
    final indice = estado.tabs.indexWhere((tab) => tab.key == id);
    if (indice < 0 || indice == estado.selected) return;
    tabController.jumpTo(indice);
  }

  /// As abas de sessão abertas, para a lista e o Conectar saberem quem já tem aba.
  void _izideskAtualizaAbasAbertas() {
    izideskAbasAbertas.value = tabController.state.value.tabs
        .where((t) => t.page is RemotePage)
        .map((t) => t.key)
        .toSet();
  }

  /// A aba provisória de um posto abrindo ("Abrindo o posto de …"): dá lugar à sessão quando a
  /// Estação responde (a sessão nova fecha a aba que a pediu).
  void _izideskAbreAbaProvisoria(String chave) {
    if (tabController.state.value.tabs.any((t) => t.key == chave)) {
      tabController.jumpToByKey(chave);
      return;
    }
    tabController.add(TabInfo(
      key: chave,
      label: izideskPedidosDePosto.value[chave]?.rotulo ?? '',
      selectedIcon: selectedIcon,
      unselectedIcon: unselectedIcon,
      onTabCloseButton: () => tabController.closeBy(chave),
      page: IzideskAbaDoPosto(key: ValueKey(chave), chave: chave),
    ));
    Future.delayed(Duration.zero, () => tabController.jumpToByKey(chave));
  }

  void _izideskAbreNovaConexao() {
    _izideskContador++;
    final chave = '$kIzideskPrefixoNovaConexao$_izideskContador';
    tabController.add(TabInfo(
      key: chave,
      label: 'Nova Conexão',
      selectedIcon: selectedIcon,
      unselectedIcon: unselectedIcon,
      onTabCloseButton: () => tabController.closeBy(chave),
      page: IzideskOperadorHome(key: ValueKey(chave), chaveDaAba: chave),
    ));
    Future.delayed(Duration.zero, () => tabController.jumpToByKey(chave));
  }

  /// O X de uma aba. A de sessão confirma antes, porque o atendimento cai. A pergunta aparece
  /// sobre a janela inteira (e não dentro da página da sessão, que pode estar escondida atrás
  /// de outra aba ou ainda nem ter montado).
  Future<void> _izideskFechaAba(String chave) async {
    final pagina = tabController.widget(chave);
    if (pagina is! RemotePage) {
      tabController.closeBy(chave);
      return;
    }
    // Dois atendimentos na mesma Estação (atendimentos-v1): diz qual cai e qual continua.
    final confirmou = await izideskPergunta(
      titulo: 'Encerrar o atendimento',
      texto: izideskTextoDoEncerrar(chave),
      confirmar: 'Encerrar',
    );
    if (!confirmou) return;
    if (await desktopTryShowTabAuditDialogCloseCancelled(
      id: chave,
      tabController: tabController,
    )) {
      return;
    }
    tabController.closeBy(chave);
  }

  /// O X do cabeçalho: o mesmo caminho do botão de fechar do motor.
  Future<void> _izideskFechaJanela() async {
    final fecha = await handleWindowCloseButton();
    if (fecha) {
      Future.delayed(Duration.zero, () async {
        await WindowController.fromWindowId(windowId()).close();
      });
    }
  }

  Future<bool> _izideskConfirmaFecharJanela(int sessoes) {
    return izideskPergunta(
      titulo: 'Fechar o IZIDESK Operador',
      texto: sessoes == 1
          ? 'O atendimento aberto vai cair.'
          : 'Os $sessoes atendimentos abertos vão cair.',
      confirmar: 'Fechar',
    );
  }

  @override
  void initState() {
    super.initState();

    if (!_isScreenRectSet) {
      Future.delayed(Duration.zero, () {
        final tabs = tabController.state.value.tabs;
        restoreWindowPosition(
          WindowType.RemoteDesktop,
          windowId: windowId(),
          peerId: tabs.isEmpty || izideskEhNovaConexao(tabs[0].key)
              ? null
              : tabs[0].key,
          display: _display,
        );
      });
    }
    if (izideskOperador) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        izideskMigraTemaAntigo();
        if (!mounted) return;
        final escalaDaJanela = MediaQuery.of(context).devicePixelRatio;
        izideskResolveEscalaAuto(escalaDaJanela);
        final tabs = tabController.state.value.tabs;
        final selecionada = tabController.state.value.selected;
        if (selecionada >= 0 && selecionada < tabs.length) {
          WindowController.fromWindowId(windowId())
              .setTitle(izideskTituloDaAba(tabs[selecionada].key));
        }
      });
    }
  }

  /// IZIDESK Operador: o cabeçalho e as abas do Console em cima; embaixo, as páginas (a tela
  /// "Nova Conexão" ou a sessão). Em tela cheia sobra só a página.
  Widget _izideskConteudo(BuildContext context) {
    return Column(
      children: [
        Obx(() => stateGlobal.fullscreen.isTrue
            ? const SizedBox.shrink()
            : IzideskMoldura(
                controller: tabController,
                aoNovaConexao: _izideskAbreNovaConexao,
                aoFecharAba: _izideskFechaAba,
                aoFecharJanela: _izideskFechaJanela,
              )),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: DesktopTab(
                  controller: tabController,
                  onWindowCloseButton: handleWindowCloseButton,
                  selectedBorderColor: MyTheme.accent,
                  pageViewBuilder: (pageView) => pageView,
                  labelGetter: DesktopTab.tablabelGetter,
                ),
              ),
              // Os avisos do canto de baixo da sessão: o da sessão (alguém entrou, tela de login;
              // só na aba da Estação dele) e "Gravação salva".
              Positioned(
                right: 16,
                bottom: 16,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Obx(() {
                      final estado = tabController.state.value;
                      final ativa = estado.selected >= 0 && estado.selected < estado.tabs.length
                          ? estado.selectedTabInfo.key
                          : null;
                      return IzideskAvisoDaSessao(abaAtiva: ativa);
                    }),
                    const IzideskAvisoDeGravacao(),
                    // "Operador atualizado" (amostra operador-atualiza-v1): some sozinho.
                    const IzideskAvisoDeAtualizado(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = izideskOperador
        ? Scaffold(
            backgroundColor: IzCores.of(context).chao,
            body: _izideskConteudo(context),
          )
        : Scaffold(
      backgroundColor: Theme.of(context).colorScheme.background,
      body: DesktopTab(
        controller: tabController,
        onWindowCloseButton: handleWindowCloseButton,
        tail: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _RelativeMouseModeHint(tabController: tabController),
            const AddButton(),
          ],
        ),
        selectedBorderColor: MyTheme.accent,
        pageViewBuilder: (pageView) => pageView,
        labelGetter: DesktopTab.tablabelGetter,
        tabBuilder: (key, icon, label, themeConf) => Obx(() {
          final connectionType = ConnectionTypeState.find(key);
          if (!connectionType.isValid()) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                label,
              ],
            );
          } else {
            bool secure =
                connectionType.secure.value == ConnectionType.strSecure;
            bool direct =
                connectionType.direct.value == ConnectionType.strDirect;
            String msgConn = getConnectionText(
                secure, direct, connectionType.stream_type.value);
            var msgFingerprint = '${translate('Fingerprint')}:\n';
            var fingerprint = FingerprintState.find(key).value;
            if (fingerprint.isEmpty) {
              fingerprint = 'N/A';
            }
            if (fingerprint.length > 5 * 8) {
              var first = fingerprint.substring(0, 39);
              var second = fingerprint.substring(40);
              msgFingerprint += '$first\n$second';
            } else {
              msgFingerprint += fingerprint;
            }

            final tab = Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                Tooltip(
                  message: '$msgConn\n$msgFingerprint',
                  child: SvgPicture.asset(
                    'assets/${connectionType.secure.value}${connectionType.direct.value}.svg',
                    width: themeConf.iconSize,
                    height: themeConf.iconSize,
                  ).paddingOnly(right: 5),
                ),
                label,
                unreadMessageCountBuilder(UnreadChatCountState.find(key))
                    .marginOnly(left: 4),
              ],
            );

            return Listener(
              onPointerDown: (e) {
                if (e.kind != ui.PointerDeviceKind.mouse) {
                  return;
                }
                final remotePage = tabController.state.value.tabs
                    .firstWhere((tab) => tab.key == key)
                    .page as RemotePage;
                if (remotePage.ffi.ffiModel.pi.isSet.isTrue && e.buttons == 2) {
                  showRightMenu(
                    (CancelFunc cancelFunc) {
                      return _tabMenuBuilder(key, cancelFunc);
                    },
                    target: e.position,
                  );
                }
              },
              child: tab,
            );
          }
        }),
      ),
    );
    final tabWidget = isLinux
        ? buildVirtualWindowFrame(context, child)
        : workaroundWindowBorder(
            context,
            Obx(() => Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                        color: MyTheme.color(context).border!,
                        width: stateGlobal.windowBorderWidth.value),
                  ),
                  child: child,
                )));
    return isMacOS || kUseCompatibleUiMode
        ? tabWidget
        : Obx(() => SubWindowDragToResizeArea(
              key: contentKey,
              child: tabWidget,
              // Specially configured for a better resize area and remote control.
              childPadding: kDragToResizeAreaPadding,
              resizeEdgeSize: stateGlobal.resizeEdgeSize.value,
              enableResizeEdges: subWindowManagerEnableResizeEdges,
              windowId: stateGlobal.windowId,
            ));
  }

  // Note: Some dup code to ../widgets/remote_toolbar
  Widget _tabMenuBuilder(String key, CancelFunc cancelFunc) {
    final List<MenuEntryBase<String>> menu = [];
    const EdgeInsets padding = EdgeInsets.only(left: 8.0, right: 5.0);
    final remotePage = tabController.state.value.tabs
        .firstWhere((tab) => tab.key == key)
        .page as RemotePage;
    final ffi = remotePage.ffi;
    final pi = ffi.ffiModel.pi;
    final perms = ffi.ffiModel.permissions;
    final sessionId = ffi.sessionId;
    final toolbarState = remotePage.toolbarState;
    menu.addAll([
      MenuEntryButton<String>(
        childBuilder: (TextStyle? style) => Obx(() => Text(
              translate(
                  toolbarState.hide.isTrue ? 'Show Toolbar' : 'Hide Toolbar'),
              style: style,
            )),
        proc: () {
          toolbarState.switchHide(sessionId);
          cancelFunc();
        },
        padding: padding,
      ),
    ]);

    if (tabController.state.value.tabs.length > 1) {
      final splitAction = MenuEntryButton<String>(
        childBuilder: (TextStyle? style) => Text(
          translate('Move tab to new window'),
          style: style,
        ),
        proc: () async {
          await DesktopMultiWindow.invokeMethod(
              kMainWindowId,
              kWindowEventMoveTabToNewWindow,
              '${windowId()},$key,$sessionId,RemoteDesktop');
          cancelFunc();
        },
        padding: padding,
      );
      menu.insert(1, splitAction);
    }

    if (perms['restart'] != false &&
        (pi.platform == kPeerPlatformLinux ||
            pi.platform == kPeerPlatformWindows ||
            pi.platform == kPeerPlatformMacOS)) {
      menu.add(MenuEntryButton<String>(
        childBuilder: (TextStyle? style) => Text(
          translate('Restart remote device'),
          style: style,
        ),
        proc: () => showRestartRemoteDevice(
            pi, peerId ?? '', sessionId, ffi.dialogManager),
        padding: padding,
        dismissOnClicked: true,
        dismissCallback: cancelFunc,
      ));
    }

    if (perms['keyboard'] != false && !ffi.ffiModel.viewOnly) {
      menu.add(RemoteMenuEntry.insertLock(sessionId, padding,
          dismissFunc: cancelFunc));

      if (pi.platform == kPeerPlatformLinux || pi.sasEnabled) {
        menu.add(RemoteMenuEntry.insertCtrlAltDel(sessionId, padding,
            dismissFunc: cancelFunc));
      }
    }

    menu.addAll([
      MenuEntryDivider<String>(),
      MenuEntryButton<String>(
        childBuilder: (TextStyle? style) => Text(
          translate('Copy Fingerprint'),
          style: style,
        ),
        proc: () => onCopyFingerprint(FingerprintState.find(key).value),
        padding: padding,
        dismissOnClicked: true,
        dismissCallback: cancelFunc,
      ),
      MenuEntryButton<String>(
        childBuilder: (TextStyle? style) => Text(
          translate('Close'),
          style: style,
        ),
        proc: () async {
          if (await desktopTryShowTabAuditDialogCloseCancelled(
            id: key,
            tabController: tabController,
          )) {
            return;
          }
          tabController.closeBy(key);
          cancelFunc();
        },
        padding: padding,
      )
    ]);

    return mod_menu.PopupMenu<String>(
      items: menu
          .map((entry) => entry.build(
              context,
              const MenuConfig(
                commonColor: _MenuTheme.blueColor,
                height: _MenuTheme.height,
                dividerHeight: _MenuTheme.dividerHeight,
              )))
          .expand((i) => i)
          .toList(),
    );
  }

  void onRemoveId(String id) async {
    // IZIDESK Operador: a aba da Estação fechou; o que se sabia das sessões dela sai.
    if (izideskOperador) {
      izideskEsqueceSessao(id);
      izideskEsquecePedidoDePosto(id);
      _izideskAtualizaAbasAbertas();
    }
    if (izideskOperador && tabController.state.value.tabs.isEmpty) {
      // IZIDESK Operador: a janela nunca fica vazia; a última aba fechada volta a ser
      // "Nova Conexão". Fechar a janela é pelo X do cabeçalho.
      ConnectionTypeState.delete(id);
      stateGlobal.relativeMouseModeState.remove(id);
      Future.microtask(_izideskAbreNovaConexao);
      _update_remote_count();
      return;
    }
    if (tabController.state.value.tabs.isEmpty) {
      // Keep calling until the window status is hidden.
      //
      // Workaround for Windows:
      // If you click other buttons and close in msgbox within a very short period of time, the close may fail.
      // `await WindowController.fromWindowId(windowId()).close();`.
      Future<void> loopCloseWindow() async {
        int c = 0;
        final windowController = WindowController.fromWindowId(windowId());
        while (c < 20 &&
            tabController.state.value.tabs.isEmpty &&
            (!await windowController.isHidden())) {
          await windowController.close();
          await Future.delayed(Duration(milliseconds: 100));
          c++;
        }
      }

      loopCloseWindow();
    }
    ConnectionTypeState.delete(id);
    // Clean up relative mouse mode state for this peer.
    stateGlobal.relativeMouseModeState.remove(id);
    _update_remote_count();
  }

  int windowId() {
    return widget.params["windowId"];
  }

  Future<bool> handleWindowCloseButton() async {
    if (izideskOperador) {
      // As abas "Nova Conexão" não contam: só os atendimentos abertos pedem confirmação.
      final sessoes = tabController.state.value.tabs
          .where((tab) => tab.page is RemotePage)
          .toList();
      if (sessoes.isEmpty) {
        tabController.clear();
        return true;
      }
      if (sessoes.length == 1 &&
          await desktopTryShowTabAuditDialogCloseCancelled(
            id: sessoes[0].key,
            tabController: tabController,
          )) {
        return false;
      }
      final fecha = await _izideskConfirmaFecharJanela(sessoes.length);
      if (fecha) tabController.clear();
      return fecha;
    }
    final connLength = tabController.length;
    if (connLength == 1) {
      if (await desktopTryShowTabAuditDialogCloseCancelled(
        id: tabController.state.value.tabs[0].key,
        tabController: tabController,
      )) {
        return false;
      }
    }
    if (connLength <= 1) {
      tabController.clear();
      return true;
    } else {
      final bool res;
      if (!option2bool(kOptionEnableConfirmClosingTabs,
          bind.mainGetLocalOption(key: kOptionEnableConfirmClosingTabs))) {
        res = true;
      } else {
        res = await closeConfirmDialog();
      }
      if (res) {
        tabController.clear();
      }
      return res;
    }
  }

  // IZIDESK Operador: conta só as sessões (a aba "Nova Conexão" não é atendimento).
  _update_remote_count() => RemoteCountState.find().value = izideskOperador
      ? tabController.state.value.tabs.where((e) => e.page is RemotePage).length
      : tabController.length;

  Future<dynamic> _remoteMethodHandler(call, fromWindowId) async {
    debugPrint(
        "[Remote Page] call ${call.method} with args ${call.arguments} from window $fromWindowId");

    dynamic returnValue;
    // for simplify, just replace connectionId
    if (call.method == kWindowEventNewRemoteDesktop) {
      final args = jsonDecode(call.arguments);
      final id = args['id'];
      final switchUuid = args['switch_uuid'];
      final sessionId = args['session_id'];
      final tabWindowId = args['tab_window_id'];
      final display = args['display'];
      final displays = args['displays'];
      final screenRect = parseParamScreenRect(args);
      final prePeerCount = tabController.length;
      final jaExistia = tabController.state.value.tabs.any((tab) => tab.key == id);
      if (izideskOperador) {
        final pediu = izideskAbaQuePediu[id];
        // O técnico cancelou (fechou a aba provisória) quando a conexão com o posto já tinha
        // começado: a aba do posto nem abre (e a aba que está na frente continua na frente).
        if (!jaExistia &&
            pediu != null &&
            izideskEhAbaProvisoria(pediu) &&
            !tabController.state.value.tabs.any((tab) => tab.key == pediu)) {
          izideskAbaQuePediu.remove(id);
          izideskEsqueceSessao(id);
          izideskDiario('${izideskNomeDaEstacao(id)}: o pedido do posto foi cancelado durante '
              'a conexão; a aba do posto não abre');
          return null;
        }
        // O Conectar numa Estação que já tem aba (a do principal ou a de um posto), pelo link do
        // Console da Plataforma, também pergunta "Voltar para a aba" ou "Atender outra pessoa"
        // quando há mais de uma pessoa (atendimentos-v1). Pela aba "Nova Conexão" a pergunta já
        // foi feita antes (ela deixa a aba que pediu em izideskAbaQuePediu). Com a aba desta ID
        // aberta, ela vem para a frente; sem ela, nada abre até o técnico escolher.
        if (pediu == null &&
            izideskPerguntaEstacaoAberta(izideskEstacaoDe(id), null) &&
            !jaExistia) {
          windowOnTop(windowId());
          return null;
        }
      }
      Future.delayed(Duration.zero, () async {
        if (stateGlobal.fullscreen.isTrue) {
          await WindowController.fromWindowId(windowId()).setFullscreen(false);
          stateGlobal.setFullscreen(false, procWnd: false);
        }
        await setNewConnectWindowFrame(windowId(), id!, prePeerCount,
            WindowType.RemoteDesktop, display, screenRect);
        Future.delayed(Duration(milliseconds: isWindows ? 100 : 0), () async {
          await windowOnTop(windowId());
        });
      });
      ConnectionTypeState.init(id);
      tabController.add(TabInfo(
        key: id,
        label: id,
        selectedIcon: selectedIcon,
        unselectedIcon: unselectedIcon,
        onTabCloseButton: () async {
          if (await desktopTryShowTabAuditDialogCloseCancelled(
            id: id,
            tabController: tabController,
          )) {
            return;
          }
          tabController.closeBy(id);
        },
        page: RemotePage(
          key: ValueKey(id),
          id: id,
          sessionId: sessionId == null ? null : SessionID(sessionId),
          tabWindowId: tabWindowId,
          display: display,
          displays: displays?.cast<int>(),
          password: args['password'],
          loginMethod: args['loginMethod'] ?? '',
          toolbarState: ToolbarState(),
          tabController: tabController,
          switchUuid: switchUuid,
          forceRelay: args['forceRelay'],
          isSharedPassword: args['isSharedPassword'],
        ),
      ));
      if (izideskOperador) {
        _izideskAtualizaAbasAbertas();
        // A sessão toma o lugar da aba "Nova Conexão" que a pediu, como no Console (ou da aba
        // provisória do posto, ou da aba que trocou de pessoa para o posto).
        final aba = izideskAbaQuePediu.remove(id);
        if (!jaExistia &&
            aba != null &&
            aba != id &&
            tabController.state.value.tabs.any((tab) => tab.key == aba)) {
          tabController.closeBy(aba);
          tabController.jumpToByKey(id);
        }
      }
    } else if (call.method == kWindowDisableGrabKeyboard) {
      // ???
    } else if (call.method == "onDestroy") {
      tabController.clear();
    } else if (call.method == kWindowActionRebuild) {
      reloadCurrentWindow();
    } else if (call.method == kWindowEventActiveSession) {
      final jumpOk = tabController.jumpToByKey(call.arguments);
      if (jumpOk) {
        windowOnTop(windowId());
      }
      return jumpOk;
    } else if (call.method == kWindowEventActiveDisplaySession) {
      final args = jsonDecode(call.arguments);
      final id = args['id'];
      final display = args['display'];
      final jumpOk = tabController.jumpToByKeyAndDisplay(id, display);
      if (jumpOk) {
        windowOnTop(windowId());
      }
      return jumpOk;
    } else if (call.method == kWindowEventGetRemoteList) {
      // Só as sessões: as abas "Nova Conexão" do IZIDESK Operador não são Estações. Sem
      // sessão, nulo (uma lista vazia virava uma Estação de ID em branco nas preferências).
      final ids = tabController.state.value.tabs
          .where((e) => e.page is RemotePage)
          .map((e) => e.key)
          .toList();
      return ids.isEmpty ? null : ids.join(',');
    } else if (call.method == kWindowEventGetSessionIdList) {
      final pares = <String>[];
      for (final e in tabController.state.value.tabs) {
        final pagina = e.page;
        if (pagina is! RemotePage) continue;
        final ffi = pagina.ffiSeMontada;
        if (ffi != null) pares.add('${e.key},${ffi.sessionId}');
      }
      return pares.join(';');
    } else if (call.method == kWindowEventGetCachedSessionData) {
      // Ready to show new window and close old tab.
      final args = jsonDecode(call.arguments);
      final id = args['id'];
      final close = args['close'];
      RemotePage? remotePage;
      try {
        remotePage = tabController.state.value.tabs
            .firstWhere((tab) => tab.key == id)
            .page as RemotePage;
        returnValue = remotePage.ffi.ffiModel.cachedPeerData.toString();
      } catch (e) {
        debugPrint('Failed to get cached session data: $e');
      }
      if (close && returnValue != null && remotePage != null) {
        remotePage.releaseMacOSInputForTabTransfer();
        closeSessionOnDispose[id] = false;
        tabController.closeBy(id);
      }
    } else if (call.method == kWindowEventRemoteWindowCoords) {
      final estado = tabController.state.value;
      final paginaSelecionada = estado.selected >= 0 && estado.selected < estado.tabs.length
          ? estado.selectedTabInfo.page
          : null;
      final ffi = paginaSelecionada is RemotePage ? paginaSelecionada.ffiSeMontada : null;
      if (ffi == null) {
        _update_remote_count();
        return null;
      }
      final displayRect = ffi.ffiModel.displaysRect();
      if (displayRect != null) {
        final wc = WindowController.fromWindowId(windowId());
        Rect? frame;
        try {
          frame = await wc.getFrame();
        } catch (e) {
          debugPrint(
              "Failed to get frame of window $windowId, it may be hidden");
        }
        if (frame != null) {
          ffi.cursorModel.moveLocal(0, 0);
          final coords = RemoteWindowCoords(
              frame,
              CanvasCoords.fromCanvasModel(ffi.canvasModel),
              CursorCoords.fromCursorModel(ffi.cursorModel),
              displayRect);
          returnValue = jsonEncode(coords.toJson());
        }
      }
    } else if (call.method == kWindowEventSetFullscreen) {
      stateGlobal.setFullscreen(call.arguments == 'true');
    }
    _update_remote_count();
    return returnValue;
  }
}

/// A widget that displays a hint in the tab bar when relative mouse mode is active.
/// This helps users remember how to exit relative mouse mode.
class _RelativeMouseModeHint extends StatelessWidget {
  final DesktopTabController tabController;

  const _RelativeMouseModeHint({Key? key, required this.tabController})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      // Check if there are any tabs
      if (tabController.state.value.tabs.isEmpty) {
        return const SizedBox.shrink();
      }

      // Get current selected tab's RemotePage
      final selectedTabInfo = tabController.state.value.selectedTabInfo;
      if (selectedTabInfo.page is! RemotePage) {
        return const SizedBox.shrink();
      }

      final remotePage = selectedTabInfo.page as RemotePage;
      final String peerId = remotePage.id;

      // Use global state to check relative mouse mode (synced from InputModel).
      // This avoids timing issues with FFI registration.
      final isRelativeMouseMode =
          stateGlobal.relativeMouseModeState[peerId] ?? false;

      if (!isRelativeMouseMode) {
        return const SizedBox.shrink();
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        margin: const EdgeInsets.only(right: 8),
        decoration: BoxDecoration(
          color: Colors.orange.withOpacity(0.2),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.orange.withOpacity(0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.mouse,
              size: 14,
              color: Colors.orange[700],
            ),
            const SizedBox(width: 4),
            Text(
              translate(
                  'rel-mouse-exit-{${isMacOS ? "Cmd+G" : "Ctrl+Alt"}}-tip'),
              style: TextStyle(
                fontSize: 11,
                color: Colors.orange[700],
              ),
            ),
          ],
        ),
      );
    });
  }
}
