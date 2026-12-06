// IZIDESK Cliente — o cartão "Suporte conectado" (amostra aprovada em 01/12/2026,
// docs/amostras/suporte-conectado-v1).
//
// É a janela de atendimento do motor (o processo `--cm`, que nasce a cada atendimento e some
// quando ele termina), redesenhada: um cartão pequeno no canto inferior direito, sempre por
// cima, que não rouba o foco de quem está digitando. Abre ao conectar e, em 10 segundos, vira a
// pílula verde com o tempo; volta a abrir sozinho com mensagem nova ou pedido de voz. Se a
// pessoa abrir pela pílula, fica aberto até ela recolher. "Encerrar suporte" pede confirmação.
//
// A janela é transparente, sem moldura, e tem o tamanho do cartão (ou da pílula) mais uma folga
// em volta para a sombra: o cartão é medido a cada quadro e a janela acompanha, presa ao canto
// da área de trabalho.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:flutter_hbb/native/izidesk_janela.dart'
    show izideskJanelaSolta, izideskBandejaEmUso, izideskBotaoApertado;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:window_size/window_size.dart' as window_size;

/// A edição Cliente: só recebe conexões.
bool get izideskCliente => isDesktop && bind.isIncomingOnly();

/// Conta as mensagens novas do técnico: o cartão abre a conversa a cada uma.
final ValueNotifier<int> izideskCartaoMensagemNova = ValueNotifier<int>(0);

/// Conta as vezes que o técnico começou a gravar: o cartão abre para mostrar o aviso.
final ValueNotifier<int> izideskCartaoGravacao = ValueNotifier<int>(0);

/// O cartão saiu da frente da bandeja (amostra aprovada bandeja-v1): ninguém o mostra até ele
/// voltar sozinho. Uma mensagem ou um pedido de voz nesse meio-tempo continua lá quando ele volta.
bool izideskCartaoFora = false;

/// Onde o cartão foi deixado neste atendimento (amostra bandeja-v1): o canto da janela que fica
/// preso, escolhido pelo lado da tela em que ela está, para o cartão abrir para o lado que tem
/// espaço. Sem ela, o canto inferior direito da área de trabalho.
class _Ancora {
  final bool direita;
  final bool baixo;
  final double x;
  final double y;
  const _Ancora(this.direita, this.baixo, this.x, this.y);
}

_Ancora? _ancora;

/// Depois de arrastar: guarda o canto da janela pelo lado da tela em que ela ficou.
Future<void> _guardaAncora() async {
  try {
    final janela = await window_size.getWindowInfo();
    final tela = janela.screen;
    if (tela == null) return;
    final f = janela.frame;
    final v = tela.visibleFrame;
    final direita = f.center.dx >= v.center.dx;
    final baixo = f.center.dy >= v.center.dy;
    _ancora = _Ancora(direita, baixo, direita ? f.right : f.left, baixo ? f.bottom : f.top);
    _diario('cartão: arrastado; preso ao canto ${baixo ? 'de baixo' : 'de cima'}, '
        '${direita ? 'à direita' : 'à esquerda'}');
  } catch (_) {}
}

/// O arraste está em curso: nada reposiciona nem esconde a janela enquanto isso.
bool _arrastando = false;

/// Depois de arrastar: a janela inteira volta para dentro da área de trabalho do monitor em que
/// ficou (o Windows deixa soltar o cartão por cima da barra de tarefas ou meio fora da tela).
Future<void> _prendeNaArea() async {
  try {
    final janela = await window_size.getWindowInfo();
    final tela = janela.screen;
    if (tela == null) return;
    final f = janela.frame;
    final v = tela.visibleFrame;
    final esquerda = f.left.clamp(v.left, math.max(v.left, v.right - f.width)).toDouble();
    final topo = f.top.clamp(v.top, math.max(v.top, v.bottom - f.height)).toDouble();
    if ((esquerda - f.left).abs() < 0.5 && (topo - f.top).abs() < 0.5) return;
    await windowManager.setBounds(
      Rect.fromLTWH(esquerda, topo, f.width, f.height),
      ignoreDevicePixelRatio: true,
    );
  } catch (_) {}
}

/// Arrasta a janela do cartão (ou da pílula) e guarda onde ela ficou. O Windows conduz o arraste
/// e só devolve quando o botão é solto.
Future<void> _arrasta() async {
  if (_arrastando) return;
  _arrastando = true;
  try {
    await windowManager.startDragging();
    await _prendeNaArea();
    await _guardaAncora();
  } finally {
    _arrastando = false;
  }
}

const double _kLargura = 340;
// A janela é transparente e maior que o cartão: esta folga em volta é onde a sombra cai. É
// também a distância do cartão ao canto da área de trabalho (a da amostra).
const double _kSombra = 16;
const Duration _kRecolheEm = Duration(seconds: 10);

// Cores do produto (as mesmas da janela do Cliente).
const Color _navy = Color(0xFF0F4C81);
const Color _ink = Color(0xFF0F172A);
const Color _ink2 = Color(0xFF475569);
const Color _borda = Color(0x1F0F172A);
const Color _verde = Color(0xFF16A34A);
const Color _verdeTexto = Color(0xFF1C7A3E);

TextStyle _t(double tamanho,
    {FontWeight w = FontWeight.w400, Color c = _ink, double? lh, bool tabular = false}) {
  return TextStyle(
    fontFamily: 'Segoe UI Variable Text',
    fontFamilyFallback: const ['Segoe UI'],
    fontSize: tamanho,
    fontWeight: w,
    color: c,
    height: lh == null ? null : lh / tamanho,
    decoration: TextDecoration.none,
    fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
  );
}

// Ícones da Plataforma (lucide), os mesmos da amostra.
const Map<String, String> _kIcones = {
  'menos': '<path d="M5 12h14"/>',
  'mensagens':
      '<path d="M22 17a2 2 0 0 1-2 2H6.828a2 2 0 0 0-1.414.586l-2.202 2.202A.71.71 0 0 1 2 21.286V5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2z"/>',
  'desligar': '<path d="M12 2v10"/><path d="M18.4 6.6a9 9 0 1 1-12.77.04"/>',
  'telefone':
      '<path d="M13.832 16.568a1 1 0 0 0 1.213-.303l.355-.465A2 2 0 0 1 17 15h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2A18 18 0 0 1 2 4a2 2 0 0 1 2-2h3a2 2 0 0 1 2 2v3a2 2 0 0 1-.8 1.6l-.468.351a1 1 0 0 0-.292 1.233 14 14 0 0 0 6.392 6.384"/>',
  'recusar':
      '<path d="M10.1 13.9a14 14 0 0 0 3.732 2.668 1 1 0 0 0 1.213-.303l.355-.465A2 2 0 0 1 17 15h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2 18 18 0 0 1-12.728-5.272"/><path d="M22 2 2 22"/><path d="M4.76 13.582A18 18 0 0 1 2 4a2 2 0 0 1 2-2h3a2 2 0 0 1 2 2v3a2 2 0 0 1-.8 1.6l-.468.351a1 1 0 0 0-.292 1.233 14 14 0 0 0 .244.473"/>',
  'enviar':
      '<path d="M3.714 3.048a.498.498 0 0 0-.683.627l2.843 7.627a2 2 0 0 1 0 1.396l-2.842 7.627a.498.498 0 0 0 .682.627l18-8.5a.5.5 0 0 0 0-.904z"/><path d="M6 12h16"/>',
  'cima': '<path d="m18 15-6-6-6 6"/>',
  'baixo': '<path d="m6 9 6 6 6-6"/>',
  'arquivo':
      '<path d="M6 22a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h8a2.4 2.4 0 0 1 1.704.706l3.588 3.588A2.4 2.4 0 0 1 20 8v12a2 2 0 0 1-2 2z"/><path d="M14 2v5a1 1 0 0 0 1 1h5"/>',
};

Widget _icone(String nome, double tamanho, Color cor) {
  return SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" '
    'fill="none" stroke="#000000" stroke-width="2" stroke-linecap="round" '
    'stroke-linejoin="round">${_kIcones[nome] ?? ''}</svg>',
    width: tamanho,
    height: tamanho,
    colorFilter: ColorFilter.mode(cor, BlendMode.srcIn),
  );
}

/// O modo vitrine (`IZIDESK.exe --cm --izidesk-vitrine`): o cartão com um atendimento
/// fictício, sem conexão nenhuma, para medir a janela antes de entregar uma versão.
bool izideskVitrine = false;

/// Os atendimentos que de fato estão em curso (autenticados e não encerrados).
List<Client> _atendimentos(ServerModel modelo) {
  if (izideskVitrine) {
    return [
      Client(1, true, false, false, 'Suporte IZITECH', '000000000', true, true, true),
    ];
  }
  return modelo.clients.where((c) => c.authorized && !c.disconnected).toList();
}

/// Uma linha no diário do Cliente (a pasta "diario" junto dos registros, na conta da pessoa).
void _diario(String texto) {
  bind.mainGetCommon(key: 'izidesk-diario:janela|$texto').ignore();
}

// ---------------------------------------------------------------- a janela

/// Mostra a janela do cartão (no lugar da janela de atendimento do motor). Não rouba o foco:
/// quem está digitando (a pessoa ou o técnico) continua digitando.
bool _janelaPronta = false;

Future<void> izideskCartaoMostraJanela({bool inicio = false}) async {
  if (!_janelaPronta) {
    _janelaPronta = true;
    final opcoes = WindowOptions(
      size: const Size(_kLargura + 2 * _kSombra, 300),
      backgroundColor: Colors.transparent,
      skipTaskbar: true,
      alwaysOnTop: true,
      title: 'IZIDESK',
    );
    await windowManager.waitUntilReadyToShow(opcoes, null);
    // Fundo transparente e a janela "solta" (sem barra, sem borda, sem moldura), feita direto no
    // Windows: na tela fica só o cartão. Ver lib/native/izidesk_janela.dart.
    await windowManager.setBackgroundColor(Colors.transparent);
    await windowManager.setResizable(false);
    final relato = izideskJanelaSolta('FLUTTER_RUNNER_WIN32_WINDOW');
    _diario('cartão${izideskVitrine ? ' (vitrine)' : ''}: janela preparada: $relato');
    bind.mainHideDock();
    // Sem a moldura, a área útil muda: um quadro novo é desenhado antes de a janela aparecer
    // (na medição de 02/12, a janela mostrada antes dele tinha restos do quadro anterior).
    WidgetsBinding.instance.scheduleFrame();
    await Future.delayed(const Duration(milliseconds: 150));
  }
  // Conexão ainda se autenticando (ou já encerrada): nada para mostrar. Sem setOpacity: ele
  // liga o modo "em camadas" da janela, que estraga a transparência.
  if (_atendimentos(gFFI.serverModel).isEmpty) {
    await windowManager.hide();
    return;
  }
  // Fora da frente da bandeja: volta sozinho quando ela deixa de estar em uso.
  if (izideskCartaoFora) return;
  await windowManager.setAlwaysOnTop(true);
  await windowManager.setSkipTaskbar(true);
  await windowManager.show(inactive: true);
}

/// Prende a janela ao canto inferior direito da área de trabalho, com a área útil do tamanho do
/// cartão mais a folga da sombra. Tudo em pixels de verdade: [conteudo] é o cartão com a folga
/// (em pontos) e [dpr] a escala desta janela; [clienteFisico] é a área útil que a janela tem agora.
///
/// Uma janela com moldura tem borda invisível (uns 8 pixels de cada lado) que conta no tamanho
/// da janela mas não na área útil. A janela do cartão não tem moldura, mas a diferença entre a
/// janela e a área útil continua medida e somada, caso o Windows ponha alguma.
Future<void> _posiciona(Size conteudo, double dpr, Size clienteFisico) async {
  window_size.PlatformWindow? janela;
  try {
    janela = await window_size.getWindowInfo();
  } catch (_) {}
  final tela = janela?.screen;
  if (janela == null || tela == null) {
    await windowManager.setSizeAlignment(conteudo, Alignment.bottomRight);
    return;
  }
  final sobraW = math.max(0.0, janela.frame.width - clienteFisico.width);
  final sobraH = math.max(0.0, janela.frame.height - clienteFisico.height);
  final w = (conteudo.width * dpr).ceilToDouble() + sobraW;
  final h = (conteudo.height * dpr).ceilToDouble() + sobraH;
  // Sem âncora, a janela encosta no canto inferior direito (a distância visível do cartão ao
  // canto é a folga da sombra). Arrastada, o canto preso fica onde foi deixado, e o cartão
  // cresce para o outro lado, sem sair da área de trabalho.
  final vf = tela.visibleFrame;
  final a = _ancora;
  var esquerda = a == null ? vf.right - w : (a.direita ? a.x - w : a.x);
  var topo = a == null ? vf.bottom - h : (a.baixo ? a.y - h : a.y);
  esquerda = esquerda.clamp(vf.left, math.max(vf.left, vf.right - w)).toDouble();
  topo = topo.clamp(vf.top, math.max(vf.top, vf.bottom - h)).toDouble();
  await windowManager.setBounds(
    Rect.fromLTWH(esquerda, topo, w, h),
    ignoreDevicePixelRatio: true,
  );
}

// ---------------------------------------------------------------- o cartão

class IzideskCartaoDeSuporte extends StatefulWidget {
  const IzideskCartaoDeSuporte({Key? key}) : super(key: key);

  @override
  State<IzideskCartaoDeSuporte> createState() => _IzideskCartaoDeSuporteState();
}

class _IzideskCartaoDeSuporteState extends State<IzideskCartaoDeSuporte>
    with TickerProviderStateMixin {
  final GlobalKey _medida = GlobalKey();
  final TextEditingController _texto = TextEditingController();
  final FocusNode _focoDoTexto = FocusNode();
  final ScrollController _rolagem = ScrollController();

  late final AnimationController _pulso = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800))
    ..repeat();

  bool _aberto = true;
  bool _abertoPelaPessoa = false;
  bool _conversa = false;
  bool _confirmaEncerrar = false;
  Timer? _recolhe;
  Timer? _relogio;
  bool _ajustando = false;
  bool _tinhaAtendimento = false;
  final Map<int, DateTime> _inicio = {};

  // Amostra aprovada bandeja-v1: o cartão sai da frente enquanto a barra de tarefas ou a bandeja
  // está em uso e volta 2 segundos depois que ela deixa de estar.
  Timer? _olhaBandeja;
  Timer? _volta;
  double _opacidade = 1;
  // Cada saída e cada volta ganham um número: a espera de uma não termina o trabalho da outra.
  int _geracao = 0;
  // O recolher automático venceu com o cartão fora: recolhe 10 segundos depois que ele voltar
  // (a pessoa vê o aviso de gravação antes).
  bool _recolherDepois = false;
  // A janela volta ao lugar mesmo sem mudar de tamanho (um atendimento novo, depois de arrastar).
  bool _reposicionar = false;
  // O arraste só começa depois de 5 pixels com o botão apertado (um clique tremido abre a pílula).
  Offset _arrasto = Offset.zero;
  bool _arrastoComecou = false;

  @override
  void initState() {
    super.initState();
    // O cartão é a janela do atendimento: a marca que a janela antiga do motor ligava
    // (ConnectionManagerState). Sem ela, cada mensagem do técnico abria também a conversa
    // antiga do motor por cima do cartão (Teste 6, amostra acabamento-v1, item 3).
    gFFI.chatModel.isConnManager = true;
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    izideskCartaoMensagemNova.addListener(_mensagemNova);
    izideskCartaoGravacao.addListener(_gravacaoComecou);
    if (!izideskVitrine) {
      _olhaBandeja =
          Timer.periodic(const Duration(milliseconds: 200), (_) => _confereBandeja());
    }
  }

  /// O que está em uso na barra agora. Escrevendo no cartão, o mouse sobre a barra não conta:
  /// esconder a janela ativa mandaria o que a pessoa digita para outro lugar.
  String? _bandejaEmUso() => izideskBandejaEmUso(soPaineis: _focoDoTexto.hasFocus);

  void _confereBandeja() {
    if (!mounted || _arrastando || _atendimentos(gFFI.serverModel).isEmpty) return;
    final motivo = _bandejaEmUso();
    if (motivo != null) {
      _volta?.cancel();
      _volta = null;
      if (!izideskCartaoFora) _saiDaFrente(motivo);
    } else if (izideskCartaoFora && _volta == null) {
      _volta = Timer(const Duration(seconds: 2), () {
        _volta = null;
        if (_bandejaEmUso() == null) _voltaParaAFrente();
      });
    }
  }

  /// Esmaece e desce 6 pixels em 150 ms e esconde a janela (escondida, ela não segura clique
  /// nenhum).
  Future<void> _saiDaFrente(String motivo) async {
    final geracao = ++_geracao;
    izideskCartaoFora = true;
    _diario('cartão: saiu da frente ($motivo)');
    if (mounted) setState(() => _opacidade = 0);
    await Future.delayed(const Duration(milliseconds: 150));
    if (geracao == _geracao && izideskCartaoFora) await windowManager.hide();
  }

  Future<void> _voltaParaAFrente() async {
    final geracao = ++_geracao;
    izideskCartaoFora = false;
    // Sem atendimento, a janela segue escondida, mas o cartão fica pronto (visível) para o próximo.
    if (!mounted) return;
    if (_atendimentos(gFFI.serverModel).isEmpty) {
      setState(() => _opacidade = 1);
      return;
    }
    _diario('cartão: voltou para a frente');
    await windowManager.setAlwaysOnTop(true);
    await windowManager.show(inactive: true);
    if (!mounted || geracao != _geracao) return;
    setState(() => _opacidade = 1);
    if (_recolherDepois) {
      _recolherDepois = false;
      _agendaRecolher();
    }
  }

  /// Um clique que treme não vira arraste: o arraste começa depois de 5 pixels, com o botão
  /// ainda apertado. Soltar antes disso conta como clique ([aoTocar]).
  Widget _arrastavel({required Widget filho, VoidCallback? aoTocar}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) {
        _arrasto = Offset.zero;
        _arrastoComecou = false;
      },
      onPanUpdate: (d) {
        if (_arrastoComecou || _arrastando) return;
        _arrasto += d.delta;
        if (_arrasto.distance < 5 || !izideskBotaoApertado()) return;
        _arrastoComecou = true;
        _arrasta().whenComplete(() {
          // A janela pode ter mudado de monitor: a medida é refeita no lugar novo.
          _reposicionar = true;
          if (mounted) setState(() {});
        });
      },
      onPanEnd: (_) {
        final arrastou = _arrastoComecou;
        _arrastoComecou = false;
        if (!arrastou) aoTocar?.call();
      },
      onPanCancel: () => _arrastoComecou = false,
      child: filho,
    );
  }

  @override
  void dispose() {
    izideskCartaoMensagemNova.removeListener(_mensagemNova);
    izideskCartaoGravacao.removeListener(_gravacaoComecou);
    _olhaBandeja?.cancel();
    _volta?.cancel();
    _recolhe?.cancel();
    _relogio?.cancel();
    _pulso.dispose();
    _texto.dispose();
    _focoDoTexto.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  void _agendaRecolher() {
    _recolhe?.cancel();
    _recolhe = Timer(_kRecolheEm, () {
      if (!mounted || _abertoPelaPessoa || _conversa || _confirmaEncerrar) return;
      if (_atendimentos(gFFI.serverModel).any((c) => c.incomingVoiceCall)) return;
      // Fora da frente, a pessoa não viu o cartão aberto (o aviso de gravação, por exemplo):
      // recolhe depois que ele voltar.
      if (izideskCartaoFora) {
        _recolherDepois = true;
        return;
      }
      setState(() => _aberto = false);
    });
  }

  void _mensagemNova() {
    if (!mounted) return;
    _recolhe?.cancel();
    setState(() {
      _aberto = true;
      _conversa = true;
    });
    izideskCartaoMostraJanela();
  }

  /// A gravação começou: o cartão abre para a pessoa ver o aviso e recolhe em 10 segundos.
  void _gravacaoComecou() {
    if (!mounted) return;
    setState(() => _aberto = true);
    _agendaRecolher();
  }

  void _abrePelaPessoa() {
    _recolhe?.cancel();
    setState(() {
      _aberto = true;
      _abertoPelaPessoa = true;
    });
  }

  void _recolher() {
    _recolhe?.cancel();
    setState(() {
      _aberto = false;
      _abertoPelaPessoa = false;
      _conversa = false;
      _confirmaEncerrar = false;
    });
  }

  Future<void> _encerrarTudo() async {
    setState(() => _confirmaEncerrar = false);
    await gFFI.serverModel.closeAll(byOperator: true);
    await windowManager.close();
  }

  void _enviar(Client cliente) {
    final texto = _texto.text.trim();
    if (texto.isEmpty) return;
    final chat = gFFI.chatModel;
    chat.changeCurrentKey(MessageKey(cliente.peerId, cliente.id));
    chat.send(ChatMessage(text: texto, user: chat.me, createdAt: DateTime.now()));
    _texto.clear();
    _focoDoTexto.requestFocus();
  }

  String _tempo(Client cliente) {
    final inicio = _inicio.putIfAbsent(cliente.id, () => DateTime.now());
    final s = DateTime.now().difference(inicio).inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final r = s % 60;
    String dois(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${dois(m)}:${dois(r)}' : '${dois(m)}:${dois(r)}';
  }

  /// Depois de desenhar: a área útil da janela fica do tamanho do cartão (ou da pílula). Compara
  /// com a área útil de verdade a cada quadro, e corrige se não couber (ou sobrar).
  void _ajustaJanela() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Durante o arraste, quem manda na posição é o Windows.
      if (!mounted || _ajustando || _arrastando) return;
      final caixa = _medida.currentContext?.findRenderObject();
      if (caixa is! RenderBox || !caixa.hasSize) return;
      final conteudo = caixa.size;
      final vista = View.of(context);
      final dpr = vista.devicePixelRatio;
      final area = vista.physicalSize / dpr;
      if (!_reposicionar &&
          (conteudo.width - area.width).abs() < 0.5 &&
          (conteudo.height - area.height).abs() < 0.5) {
        return;
      }
      _reposicionar = false;
      _ajustando = true;
      try {
        await _posiciona(conteudo, dpr, vista.physicalSize);
      } finally {
        _ajustando = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<ServerModel, ChatModel>(builder: (context, modelo, chat, _) {
      final lista = _atendimentos(modelo);
      if (lista.isEmpty) {
        _tinhaAtendimento = false;
        return const SizedBox.shrink();
      }
      if (!_tinhaAtendimento) {
        // Um atendimento começou: o cartão abre no canto de sempre e recolhe sozinho em 10
        // segundos (o lugar para onde foi arrastado no atendimento anterior não vale mais).
        _tinhaAtendimento = true;
        _aberto = true;
        _abertoPelaPessoa = false;
        _conversa = false;
        _confirmaEncerrar = false;
        _ancora = null;
        _reposicionar = true;
        // Um atendimento anterior pode ter terminado com o cartão fora da frente: a janela
        // escondida volta a aparecer (o pedido de mostrar pode ter chegado antes deste quadro).
        final estavaFora = izideskCartaoFora;
        _geracao++;
        _volta?.cancel();
        _volta = null;
        izideskCartaoFora = false;
        _recolherDepois = false;
        _opacidade = 1;
        if (estavaFora) {
          WidgetsBinding.instance.addPostFrameCallback((_) => izideskCartaoMostraJanela());
        }
        _agendaRecolher();
      }
      final chamando = lista.where((c) => c.incomingVoiceCall).toList();
      if (chamando.isNotEmpty && !_aberto) {
        _aberto = true;
      }
      _ajustaJanela();
      final conteudo = _aberto
          ? _moldura(_cartao(lista, chamando, chat), raio: 14)
          : _moldura(_pilula(lista.first), raio: 21);
      // A janela é transparente: o que pinta o fundo é a moldura do cartão.
      return Material(
        type: MaterialType.transparency,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: KeyedSubtree(
            key: _medida,
            child: AnimatedOpacity(
              opacity: _opacidade,
              duration: const Duration(milliseconds: 150),
              child: AnimatedSlide(
                // 6 pixels para baixo ao sair (a medida da janela não muda: só o desenho desce).
                offset: Offset(0, _opacidade == 0 ? 6 / _alturaDoDesenho() : 0),
                duration: const Duration(milliseconds: 150),
                child: conteudo,
              ),
            ),
          ),
        ),
      );
    });
  }

  /// A altura do cartão (ou da pílula) como foi medida no último quadro.
  double _alturaDoDesenho() {
    final caixa = _medida.currentContext?.findRenderObject();
    if (caixa is RenderBox && caixa.hasSize && caixa.size.height > 0) return caixa.size.height;
    return 300;
  }

  // ---------------------------------------------------------------- partes

  /// O cartão (ou a pílula) como na amostra: fundo branco, canto arredondado, contorno fino e
  /// sombra. A folga [_kSombra] em volta é transparente; a sombra é a que cabe nela sem corte.
  Widget _moldura(Widget filho, {required double raio}) {
    final canto = BorderRadius.circular(raio);
    return Padding(
      padding: const EdgeInsets.all(_kSombra),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: canto,
          boxShadow: const [
            // O contorno de 1 pixel da amostra.
            BoxShadow(color: Color(0x240F172A), spreadRadius: 1),
            BoxShadow(color: Color(0x4D06111D), blurRadius: 12, offset: Offset(0, 4)),
          ],
        ),
        // O véu do "Encerrar o suporte?" também respeita o canto.
        child: ClipRRect(borderRadius: canto, child: filho),
      ),
    );
  }

  Widget _ponto({double tamanho = 10}) {
    return SizedBox(
      width: tamanho,
      height: tamanho,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -5,
            top: -5,
            child: AnimatedBuilder(
              animation: _pulso,
              builder: (_, __) {
                final v = Curves.easeOut.transform(_pulso.value);
                return Transform.scale(
                  scale: 0.6 + v,
                  child: Opacity(
                    opacity: 0.45 * (1 - v),
                    child: Container(
                      width: tamanho + 10,
                      height: tamanho + 10,
                      decoration:
                          const BoxDecoration(color: _verde, shape: BoxShape.circle),
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            width: tamanho,
            height: tamanho,
            decoration: const BoxDecoration(color: _verde, shape: BoxShape.circle),
          ),
        ],
      ),
    );
  }

  /// Amostra aprovada (gravacao-v1): a linha vermelha enquanto o técnico grava.
  Widget _avisoDeGravacao() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFDF1F1),
        border: Border.all(color: const Color(0xFFF6D5D5), width: 1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          _PiscaVermelho(pulso: _pulso, tamanho: 10),
          const SizedBox(width: 9),
          Expanded(
            child: Text('O técnico está gravando esta sessão.',
                style: _t(12.5, w: FontWeight.w700, c: const Color(0xFFB42D31))),
          ),
        ],
      ),
    );
  }

  Widget _selo() {
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFDF1F1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PiscaVermelho(pulso: _pulso, tamanho: 6),
          const SizedBox(width: 5),
          Text('REC',
              style: _t(10.5, w: FontWeight.w800, c: const Color(0xFFB42D31))),
        ],
      ),
    );
  }

  Widget _pilula(Client cliente) {
    final gravando = _atendimentos(gFFI.serverModel).any((c) => c.izideskGravando);
    // Amostra bandeja-v1: a pílula se arrasta (um clique sem arrastar abre o cartão, como antes).
    return _arrastavel(aoTocar: _abrePelaPessoa, filho: _pilulaTocavel(cliente, gravando));
  }

  Widget _pilulaTocavel(Client cliente, bool gravando) {
    return _Toque(
      aoTocar: _abrePelaPessoa,
      builder: (sobre) => Container(
        height: 42,
        padding: const EdgeInsets.only(left: 14, right: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ponto(tamanho: 9),
            const SizedBox(width: 10),
            Text('Suporte conectado', style: _t(13, w: FontWeight.w700, c: _verdeTexto)),
            const SizedBox(width: 10),
            Text(_tempo(cliente),
                style: _t(12.5, w: FontWeight.w600, c: _verdeTexto, tabular: true)),
            if (gravando) ...[
              const SizedBox(width: 10),
              _selo(),
            ],
            const SizedBox(width: 10),
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sobre ? const Color(0xFFE2E8F0) : const Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
              child: _icone('cima', 15, _ink2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cartao(List<Client> lista, List<Client> chamando, ChatModel chat) {
    final primeiro = lista.first;
    final arquivos = lista.any((c) => c.type_() == ClientType.file);
    final naoLidas =
        lista.fold<int>(0, (soma, c) => soma + c.unreadChatMessageCount.value);
    return SizedBox(
      width: _kLargura,
      child: Stack(
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _cabecalho(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _situacao(primeiro),
                    const SizedBox(height: 12),
                    if (lista.any((c) => c.izideskGravando)) ...[
                      _avisoDeGravacao(),
                      const SizedBox(height: 12),
                    ],
                    if (chamando.isNotEmpty) ...[
                      _pedidoDeVoz(),
                      const SizedBox(height: 12),
                      _acoesDaVoz(chamando.first),
                    ] else if (_conversa) ...[
                      _conversaCom(primeiro, chat),
                      const SizedBox(height: 12),
                      _acoes(
                        esquerda: _Botao(
                          icone: 'baixo',
                          texto: 'Fechar conversa',
                          tipo: _TipoDeBotao.secundario,
                          aoTocar: () => setState(() => _conversa = false),
                        ),
                      ),
                    ] else ...[
                      Text('O técnico da IZITECH está vendo e controlando este computador.',
                          style: _t(12.5, c: _ink2, lh: 18)),
                      const SizedBox(height: 12),
                      for (final c in lista) ...[
                        _tecnico(c, varios: lista.length > 1),
                        const SizedBox(height: 8),
                      ],
                      if (arquivos) ...[
                        Row(
                          children: [
                            _icone('arquivo', 14, _ink2),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text('Transferência de arquivos com o técnico em andamento',
                                  style: _t(12, c: _ink2)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 6),
                      _acoes(
                        esquerda: _Botao(
                          icone: 'mensagens',
                          texto: 'Mensagens',
                          tipo: _TipoDeBotao.secundario,
                          contador: naoLidas,
                          aoTocar: () {
                            _recolhe?.cancel();
                            setState(() => _conversa = true);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (_confirmaEncerrar) Positioned.fill(child: _perguntaDeEncerrar()),
        ],
      ),
    );
  }

  Widget _cabecalho() {
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 14, right: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _borda, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _arrastavel(
              filho: Row(
                children: [
                  Image.asset('assets/izidesk_symbol.webp',
                      width: 18, height: 18, filterQuality: FilterQuality.high),
                  const SizedBox(width: 9),
                  Text('IZIDESK', style: _t(13, w: FontWeight.w800, c: _navy)),
                ],
              ),
            ),
          ),
          Tooltip(
            message: 'Recolher',
            waitDuration: const Duration(milliseconds: 500),
            child: _Toque(
              aoTocar: _recolher,
              builder: (sobre) => Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sobre ? const Color(0xFFEEF2F7) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: _icone('menos', 15, _ink2),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _situacao(Client cliente) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F9F5),
        border: Border.all(color: const Color(0xFFDCEFE0), width: 1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          _ponto(),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Suporte conectado',
                style: _t(13.5, w: FontWeight.w700, c: _verdeTexto)),
          ),
          Text(_tempo(cliente),
              style: _t(12.5, w: FontWeight.w600, c: _verdeTexto, tabular: true)),
        ],
      ),
    );
  }

  Widget _tecnico(Client cliente, {required bool varios}) {
    final nome = cliente.name.trim().isEmpty ? 'Suporte IZITECH' : cliente.name.trim();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        border: Border.all(color: _borda, width: 1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration:
                const BoxDecoration(color: Color(0xFFE8F1F8), shape: BoxShape.circle),
            child: Image.asset('assets/izidesk_symbol.webp',
                width: 20, height: 20, filterQuality: FilterQuality.high),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nome,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(13, w: FontWeight.w700, c: _navy)),
                const SizedBox(height: 1),
                Text('Técnico · IZIDESK Operador', style: _t(11.5, c: _ink2)),
              ],
            ),
          ),
          if (varios)
            _Toque(
              aoTocar: () => bind.cmCloseConnection(connId: cliente.id),
              builder: (sobre) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text('Encerrar',
                    style: _t(12,
                        w: FontWeight.w700,
                        c: sobre ? const Color(0xFFB42D31) : const Color(0xFFD93D43))),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pedidoDeVoz() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF8FC),
        border: Border.all(color: const Color(0xFFCDE9F5), width: 1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration:
                const BoxDecoration(color: Color(0xFF2AA8D8), shape: BoxShape.circle),
            child: _icone('telefone', 16, Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text('O técnico quer falar com você por voz.',
                style: _t(12.5, w: FontWeight.w600, c: const Color(0xFF0E6B93), lh: 17)),
          ),
        ],
      ),
    );
  }

  Widget _acoesDaVoz(Client cliente) {
    return Row(
      children: [
        Expanded(
          child: _Botao(
            icone: 'recusar',
            texto: 'Recusar',
            tipo: _TipoDeBotao.secundario,
            aoTocar: () => gFFI.serverModel.handleVoiceCall(cliente, false),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _Botao(
            icone: 'telefone',
            texto: 'Atender',
            tipo: _TipoDeBotao.confirma,
            aoTocar: () => gFFI.serverModel.handleVoiceCall(cliente, true),
          ),
        ),
      ],
    );
  }

  /// Mensagens (a mais antiga em cima) e o campo para responder.
  Widget _conversaCom(Client cliente, ChatModel chat) {
    final corpo = chat.messages[MessageKey(cliente.peerId, cliente.id)];
    final mensagens = corpo == null ? <ChatMessage>[] : corpo.chatMessages.reversed.toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Com a conversa aberta, as mensagens estão lidas.
      for (final c in gFFI.serverModel.clients) {
        if (c.unreadChatMessageCount.value > 0) c.unreadChatMessageCount.value = 0;
      }
      if (_rolagem.hasClients) _rolagem.jumpTo(_rolagem.position.maxScrollExtent);
    });
    String hora(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: _borda, width: 1),
        borderRadius: BorderRadius.circular(11),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            constraints: const BoxConstraints(maxHeight: 170),
            color: const Color(0xFFFAFCFE),
            child: mensagens.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Nenhuma mensagem ainda.',
                        style: _t(12, c: _ink2)),
                  )
                : ListView(
                    controller: _rolagem,
                    shrinkWrap: true,
                    // A margem à direita é o lugar da barra de rolagem (acabamento-v1, item 1).
                    padding: const EdgeInsets.fromLTRB(10, 10, 18, 10),
                    children: [
                      for (final m in mensagens) ...[
                        _bolha(
                          texto: m.text,
                          minha: m.user.id == chat.me.id,
                          rodape: m.user.id == chat.me.id
                              ? 'Você · ${hora(m.createdAt)}'
                              : '${cliente.name.trim().isEmpty ? 'Suporte IZITECH' : cliente.name.trim()} · ${hora(m.createdAt)}',
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: _borda, width: 1)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 34,
                    child: TextField(
                      controller: _texto,
                      focusNode: _focoDoTexto,
                      style: _t(12.5),
                      onSubmitted: (_) => _enviar(cliente),
                      decoration: InputDecoration(
                        hintText: 'Escreva uma mensagem…',
                        hintStyle: _t(12.5, c: const Color(0xFF94A3B8)),
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        enabledBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: _borda),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: Color(0x590F4C81)),
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _Toque(
                  aoTocar: () => _enviar(cliente),
                  builder: (sobre) => Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sobre ? const Color(0xFF12568F) : _navy,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: _icone('enviar', 15, Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bolha({required String texto, required bool minha, required String rodape}) {
    return Align(
      alignment: minha ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 230),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: minha ? _navy : const Color(0xFFE8F1F8),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(12),
              topRight: const Radius.circular(12),
              bottomLeft: Radius.circular(minha ? 12 : 4),
              bottomRight: Radius.circular(minha ? 4 : 12),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(texto,
                  style: _t(12.5,
                      c: minha ? Colors.white : const Color(0xFF0B3A63), lh: 17)),
              const SizedBox(height: 2),
              Text(rodape,
                  style: _t(10.5,
                      c: minha ? const Color(0xB3FFFFFF) : const Color(0xB30B3A63))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _acoes({required Widget esquerda}) {
    return Row(
      children: [
        Expanded(child: esquerda),
        const SizedBox(width: 8),
        Expanded(
          child: _Botao(
            icone: 'desligar',
            texto: 'Encerrar suporte',
            tipo: _TipoDeBotao.perigo,
            aoTocar: () {
              _recolhe?.cancel();
              setState(() => _confirmaEncerrar = true);
            },
          ),
        ),
      ],
    );
  }

  Widget _perguntaDeEncerrar() {
    return Container(
      color: const Color(0x8C06111D),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 40, offset: Offset(0, 18)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration:
                  const BoxDecoration(color: Color(0xFFFDECEC), shape: BoxShape.circle),
              child: _icone('desligar', 22, const Color(0xFFD93D43)),
            ),
            const SizedBox(height: 10),
            Text('Encerrar o suporte?', style: _t(15, w: FontWeight.w800, c: _navy)),
            const SizedBox(height: 4),
            Text('O técnico deixa de ver e controlar este computador.',
                textAlign: TextAlign.center, style: _t(12.5, c: _ink2, lh: 17)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _Botao(
                    texto: 'Continuar',
                    tipo: _TipoDeBotao.secundario,
                    aoTocar: () => setState(() => _confirmaEncerrar = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _Botao(
                    texto: 'Encerrar',
                    tipo: _TipoDeBotao.perigo,
                    aoTocar: _encerrarTudo,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// O ponto vermelho que pisca (gravando).
class _PiscaVermelho extends StatelessWidget {
  final AnimationController pulso;
  final double tamanho;
  const _PiscaVermelho({Key? key, required this.pulso, required this.tamanho})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulso,
      builder: (_, __) {
        // Acende e apaga uma vez a cada volta do pulso (1,8 s).
        final v = pulso.value;
        final opacidade = v < 0.5 ? 1.0 - v * 1.5 : 0.25 + (v - 0.5) * 1.5;
        return Opacity(
          opacity: opacidade.clamp(0.25, 1.0),
          child: Container(
            width: tamanho,
            height: tamanho,
            decoration: const BoxDecoration(color: Color(0xFFE5484D), shape: BoxShape.circle),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- botões

enum _TipoDeBotao { secundario, perigo, confirma }

class _Botao extends StatelessWidget {
  final String? icone;
  final String texto;
  final _TipoDeBotao tipo;
  final int contador;
  final VoidCallback aoTocar;

  const _Botao({
    Key? key,
    this.icone,
    required this.texto,
    required this.tipo,
    required this.aoTocar,
    this.contador = 0,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return _Toque(
      aoTocar: aoTocar,
      builder: (sobre) {
        final Color tinta = tipo == _TipoDeBotao.secundario ? _navy : Colors.white;
        BoxDecoration decoracao;
        switch (tipo) {
          case _TipoDeBotao.secundario:
            decoracao = BoxDecoration(
              color: sobre ? const Color(0xFFEEF6FC) : Colors.white,
              border: Border.all(color: sobre ? const Color(0x590F4C81) : _borda, width: 1),
              borderRadius: BorderRadius.circular(10),
            );
            break;
          case _TipoDeBotao.perigo:
            decoracao = BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: sobre
                    ? const [Color(0xFFEF6A6E), Color(0xFFDE474D)]
                    : const [Color(0xFFEC5A5F), Color(0xFFD93D43)],
              ),
              borderRadius: BorderRadius.circular(10),
            );
            break;
          case _TipoDeBotao.confirma:
            decoracao = BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: sobre
                    ? const [Color(0xFF22B95C), Color(0xFF17A94D)]
                    : const [Color(0xFF1FAE55), Color(0xFF16A34A)],
              ),
              borderRadius: BorderRadius.circular(10),
            );
            break;
        }
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              height: 38,
              alignment: Alignment.center,
              decoration: decoracao,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icone != null) ...[
                    _icone(icone!, 15, tinta),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(texto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(13, w: FontWeight.w700, c: tinta)),
                  ),
                ],
              ),
            ),
            if (contador > 0)
              Positioned(
                top: -6,
                right: -6,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5484D),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('$contador',
                      style: _t(11, w: FontWeight.w800, c: Colors.white)),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Uma área clicável que sabe quando o mouse está sobre ela.
class _Toque extends StatefulWidget {
  final VoidCallback aoTocar;
  final Widget Function(bool sobre) builder;
  const _Toque({Key? key, required this.aoTocar, required this.builder}) : super(key: key);

  @override
  State<_Toque> createState() => _ToqueState();
}

class _ToqueState extends State<_Toque> {
  bool _sobre = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _sobre = true),
      onExit: (_) => setState(() => _sobre = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.aoTocar,
        child: widget.builder(_sobre),
      ),
    );
  }
}
