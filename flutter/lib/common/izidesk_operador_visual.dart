// IZIDESK Operador — o que a janela do programa, a tela de conexão e a barra da sessão
// compartilham: as cores da fundação da Plataforma (claro e escuro), os ícones, a escala de
// exibição e o tema.
//
// Tudo isto vive na janela do programa (a janela de sessão do motor), que guarda as abas
// "Nova Conexão" e as sessões. Amostras aprovadas: docs/amostras/conectar-console-v1 e
// docs/amostras/barra-da-sessao-v1.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/izidesk_operador_icones.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';

/// A edição Operador do programa: só conecta para fora.
bool get izideskOperador => isDesktop && bind.isOutgoingOnly();

/// As cores da fundação da Plataforma.
class IzCores {
  final Color chao, surf, surf2, surf3, linha, linha2, texto, texto2, apagado, fraco;
  final Color ciano, cianoTinta, cianoSuave, ok, okSuave, ruim, ruimSuave, sombra, quieto;
  const IzCores({
    required this.chao,
    required this.surf,
    required this.surf2,
    required this.surf3,
    required this.linha,
    required this.linha2,
    required this.texto,
    required this.texto2,
    required this.apagado,
    required this.fraco,
    required this.ciano,
    required this.cianoTinta,
    required this.cianoSuave,
    required this.ok,
    required this.okSuave,
    required this.ruim,
    required this.ruimSuave,
    required this.sombra,
    required this.quieto,
  });

  static const IzCores claro = IzCores(
    chao: Color(0xFFF1F5FA),
    surf: Color(0xFFFFFFFF),
    surf2: Color(0xFFF7F9FC),
    surf3: Color(0xFFEEF3F9),
    linha: Color(0x1F1E3E66),
    linha2: Color(0x381E3E66),
    texto: Color(0xFF0B1B33),
    texto2: Color(0xFF33476A),
    apagado: Color(0xFF55688A),
    fraco: Color(0xFF566A8E),
    ciano: Color(0xFF0E7490),
    cianoTinta: Color(0xFFF0FAFC),
    cianoSuave: Color(0x1A0E7490),
    ok: Color(0xFF047857),
    okSuave: Color(0x17047857),
    ruim: Color(0xFFBE1B1B),
    ruimSuave: Color(0x14D01F1F),
    sombra: Color(0x331E3E66),
    quieto: Color(0x0D1E3E66),
  );

  static const IzCores escuro = IzCores(
    chao: Color(0xFF020812),
    surf: Color(0xFF081326),
    surf2: Color(0xFF0D1B36),
    surf3: Color(0xFF10213F),
    linha: Color(0x1AB4CDF0),
    linha2: Color(0x33B4CDF0),
    texto: Color(0xFFEAF1FA),
    texto2: Color(0xFFC3D1E6),
    apagado: Color(0xFF8FA3BF),
    fraco: Color(0xFF7189AE),
    ciano: Color(0xFF22D3EE),
    cianoTinta: Color(0xFF020617),
    cianoSuave: Color(0x2422D3EE),
    ok: Color(0xFF34D399),
    okSuave: Color(0x2134D399),
    ruim: Color(0xFFF87171),
    ruimSuave: Color(0x21F87171),
    sombra: Color(0x99000000),
    quieto: Color(0x0DB4CDF0),
  );

  static bool escuroEm(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static IzCores of(BuildContext context) => escuroEm(context) ? escuro : claro;
}

const Color kIzDourado = Color(0xFFD9A441);
const Color kIzDouradoEscuro = Color(0xFFB8860B);

TextStyle izTexto(double tamanho, Color cor,
    {FontWeight w = FontWeight.w400, double? lh, double ls = 0, bool mono = false}) {
  return TextStyle(
    fontFamily: mono ? 'Cascadia Mono' : 'Segoe UI Variable Text',
    fontFamilyFallback: mono ? const ['Consolas'] : const ['Segoe UI'],
    fontSize: tamanho,
    fontWeight: w,
    color: cor,
    height: lh == null ? null : lh / tamanho,
    letterSpacing: ls,
    decoration: TextDecoration.none,
  );
}

/// Um ícone da Plataforma, em traço, na cor pedida.
Widget izIcone(String nome, double tamanho, Color cor, {bool cheio = false}) {
  final corpo = kIzideskIcones[nome] ?? '';
  return SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" '
    'fill="${cheio ? '#000000' : 'none'}" stroke="#000000" stroke-width="2" '
    'stroke-linecap="round" stroke-linejoin="round">$corpo</svg>',
    width: tamanho,
    height: tamanho,
    colorFilter: ColorFilter.mode(cor, BlendMode.srcIn),
  );
}

/// O brasão da IZITECH: o mesmo desenho do Console da Plataforma.
const String kIzBrasao =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 840 860">'
    '<g fill="#000000" stroke="#000000" stroke-linejoin="round" stroke-linecap="round">'
    '<polygon stroke="none" points="40,32 40,146 276,146 276,676 418,803 430,690 430,146 548,146 662,32"/>'
    '<path stroke="none" d="M690 352 A327.8 327.8 0 0 1 539 790 L473 790 A459.0 459.0 0 0 0 690 352 Z"/>'
    '<polyline fill="none" stroke-width="34" points="775,48 525,290 525,640 478,688"/>'
    '<circle stroke="none" cx="775" cy="48" r="46"/>'
    '<polyline fill="none" stroke-width="34" points="752,258 608,358 608,478"/>'
    '<circle fill="none" stroke-width="21" cx="783" cy="228" r="34"/>'
    '<circle fill="none" stroke-width="22" cx="611" cy="524" r="33"/></g></svg>';

/// Uma área clicável que sabe quando o mouse está sobre ela.
class IzSobre extends StatefulWidget {
  final VoidCallback? aoTocar;
  final Widget Function(bool sobre) builder;
  const IzSobre({Key? key, required this.aoTocar, required this.builder})
      : super(key: key);

  @override
  State<IzSobre> createState() => _IzSobreState();
}

class _IzSobreState extends State<IzSobre> {
  bool _sobre = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.aoTocar == null ? MouseCursor.defer : SystemMouseCursors.click,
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

// ---------------------------------------------------------------- a pergunta

/// Uma pergunta do Operador no padrão do Console (amostra suporte-conectado-v1, item 3): o
/// ícone no quadrado vermelho-claro, o título, o texto, Cancelar e o botão vermelho da ação
/// que derruba o atendimento. Enter confirma; Esc cancela.
Future<bool> izideskPergunta({
  required String titulo,
  required String texto,
  required String confirmar,
  String icone = 'desligar',
}) async {
  final resposta = await gFFI.dialogManager.show<bool>((setState, close, context) {
    final c = IzCores.of(context);
    return _IzPerguntaDialogo(
      aoConfirmar: () => close(true),
      aoCancelar: () => close(false),
      corpo: Container(
      color: const Color(0x590B1B33),
      alignment: Alignment.center,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, evento) {
          if (evento is! KeyDownEvent) return KeyEventResult.ignored;
          if (evento.logicalKey == LogicalKeyboardKey.escape) {
            close(false);
            return KeyEventResult.handled;
          }
          if (evento.logicalKey == LogicalKeyboardKey.enter ||
              evento.logicalKey == LogicalKeyboardKey.numpadEnter) {
            close(true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            width: 440,
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            decoration: BoxDecoration(
              color: c.surf,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.linha, width: 1),
              boxShadow: [BoxShadow(color: c.sombra, blurRadius: 60, offset: const Offset(0, 24))],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.ruimSuave,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: izIcone(icone, 20, c.ruim),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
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
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IzSobre(
                      aoTocar: () => close(false),
                      builder: (sobre) => Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sobre ? c.quieto : c.surf,
                          border: Border.all(color: c.linha2, width: 1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text('Cancelar',
                            style: izTexto(13.4, c.texto2, w: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IzSobre(
                      aoTocar: () => close(true),
                      builder: (sobre) => Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sobre ? c.ruim.withOpacity(0.88) : c.ruim,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(confirmar,
                            style: izTexto(13.4, Colors.white, w: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  });
  return resposta == true;
}

/// O gerenciador de diálogos do motor só aceita o diálogo dele; este o estende para desenhar a
/// pergunta no padrão do Console (Enter e Esc ficam com a própria pergunta).
class _IzPerguntaDialogo extends CustomAlertDialog {
  final Widget corpo;
  const _IzPerguntaDialogo({
    required this.corpo,
    required Function() aoConfirmar,
    required Function() aoCancelar,
  }) : super(content: const SizedBox.shrink(), onSubmit: aoConfirmar, onCancel: aoCancelar);

  @override
  Widget build(BuildContext context) => corpo;
}

// ---------------------------------------------------------------- as abas da janela

/// A chave das abas "Nova Conexão". As outras abas são sessões, pela ID do motor.
const String kIzideskPrefixoNovaConexao = 'izidesk-nova-';

bool izideskEhNovaConexao(String chave) => chave.startsWith(kIzideskPrefixoNovaConexao);

/// O nome de cada sessão aberta (pela ID do motor), dado pela tela de conexão.
final Map<String, String> izideskNomesDasSessoes = {};

/// Qual aba "Nova Conexão" pediu cada sessão: ela é trocada pela sessão quando a sessão abre.
final Map<String, String> izideskAbaQuePediu = {};

// ---------------------------------------------------------------- gravação da sessão

/// As sessões (ID do motor) que estão sendo gravadas agora: a aba mostra o selo REC.
final ValueNotifier<Set<String>> izideskSessoesGravando = ValueNotifier<Set<String>>({});

/// As tentativas de entrar de novo com a senha atual, por motor (ver [izideskEntraDeNovo]).
final Map<String, List<DateTime>> _izideskTentativasDeSenha = {};

/// A Estação respondeu "Senha incorreta" a uma sessão: ela trocou a senha (um logoff, uma troca de
/// sessão, um reinício) e o Operador ainda tinha a anterior. Pergunta a senha atual à Plataforma e
/// entra de novo, sem aviso: até duas vezes a cada dois minutos, com uma pausa para a senha nova
/// da Estação chegar à Plataforma. Devolve false quando não há mais o que tentar (o aviso normal
/// aparece); [aoDesistir] é chamado se a Plataforma não devolver a senha.
bool izideskEntraDeNovo(String motor, SessionID sessionId,
    {required VoidCallback aoDesistir}) {
  final agora = DateTime.now();
  final tentativas = _izideskTentativasDeSenha.putIfAbsent(motor, () => [])
    ..removeWhere((t) => agora.difference(t) > const Duration(minutes: 2));
  if (tentativas.length >= 2) return false;
  tentativas.add(agora);
  final pausa = Duration(seconds: tentativas.length == 1 ? 2 : 6);
  Future.delayed(pausa, () async {
    var senha = '';
    try {
      final r = jsonDecode(await bind.mainGetCommon(
          key: 'izidesk-operador-senha-de-novo:$motor'));
      if (r is Map && r['ok'] == true) senha = (r['password'] ?? '').toString();
    } catch (_) {}
    if (senha.isEmpty) {
      aoDesistir();
      return;
    }
    bind.sessionLogin(
        sessionId: sessionId,
        osUsername: '',
        osPassword: '',
        password: senha,
        remember: false);
  });
  return true;
}

/// A gravação que acabou de ser salva (o caminho completo): o aviso "Gravação salva".
final ValueNotifier<String?> izideskGravacaoSalva = ValueNotifier<String?>(null);
Timer? _izideskSomeOAviso;

/// A gravação de uma sessão começou ou parou. Parou: o motor fecha o arquivo e dá o nome final
/// (com o horário do fim); o aviso aparece quando o arquivo está pronto, e some em 10 segundos.
void izideskAoMudarGravacao(String id, bool gravando) {
  if (id.isEmpty) return;
  final atual = Set<String>.from(izideskSessoesGravando.value);
  final estava = atual.contains(id);
  if (gravando) {
    atual.add(id);
  } else {
    atual.remove(id);
  }
  izideskSessoesGravando.value = atual;
  if (!estava || gravando) return;
  () async {
    for (var tentativa = 0; tentativa < 20; tentativa++) {
      await Future.delayed(const Duration(milliseconds: 400));
      final caminho = await bind.mainGetCommon(key: 'izidesk-gravacao-salva:$id');
      if (caminho.isNotEmpty) {
        izideskGravacaoSalva.value = caminho;
        _izideskSomeOAviso?.cancel();
        _izideskSomeOAviso = Timer(const Duration(seconds: 10), () {
          if (izideskGravacaoSalva.value == caminho) izideskGravacaoSalva.value = null;
        });
        return;
      }
    }
  }();
}

/// Abre a pasta das gravações com o arquivo selecionado.
Future<void> izideskAbreAPastaDaGravacao(String caminho) async {
  try {
    await Process.run('explorer.exe', ['/select,', caminho]);
  } catch (_) {}
}

/// Traz para a frente a aba de uma sessão (pela ID do motor). A janela do programa preenche.
void Function(String chave)? izideskTrazAbaParaFrente;

/// O que cada aba "Nova Conexão" faz quando volta para a frente (pôr o cursor no campo da ID).
final Map<String, VoidCallback> izideskAoMostrarAba = {};

/// A altura do cabeçalho e da fileira de abas, na escala 100%.
const double kIzideskAlturaDoCabecalho = 64;
const double kIzideskAlturaDasAbas = 46;

/// Quanto a moldura (cabeçalho + abas) ocupa no topo da janela, na escala atual. O motor
/// desconta isto do tamanho da janela para desenhar a tela da Estação e para saber onde o
/// mouse está: com o valor errado, a imagem saía cortada e o clique caía abaixo do ponteiro.
double izideskAlturaDaMoldura() =>
    (kIzideskAlturaDoCabecalho + kIzideskAlturaDasAbas) * izideskEscala.value;

String izideskTituloDaAba(String chave) {
  if (izideskEhNovaConexao(chave)) return 'IZIDESK Operador';
  final nome = izideskNomesDasSessoes[chave];
  return '${nome == null || nome.isEmpty ? chave : nome} · IZIDESK Operador';
}

// ---------------------------------------------------------------- preferências deste computador

const String _kChaveDasMiniaturas = 'izidesk-operador-miniaturas-ocultas';
const String _kChaveDaEscala = 'izidesk-operador-escala';
const String _kChaveDaEscalaAuto = 'izidesk-operador-escala-auto';
const String _kChaveDoTemaAntigo = 'izidesk-operador-tema';

/// O olho do cabeçalho: as miniaturas são áreas de trabalho de clientes.
final ValueNotifier<bool> izideskMiniaturasOcultas = ValueNotifier<bool>(false);

/// A escala do cabeçalho, das abas e da tela de conexão (a tela da Estação não muda).
final ValueNotifier<double> izideskEscala = ValueNotifier<double>(1.0);

/// A escolha feita: 'auto', '100', '90', '80' ou '75' (as mesmas da Plataforma).
final ValueNotifier<String> izideskEscalaEscolhida = ValueNotifier<String>('auto');

/// O valor que o Auto encontrou neste monitor (em %).
final ValueNotifier<int> izideskEscalaAuto = ValueNotifier<int>(100);

const List<String> kIzideskEscalas = ['auto', '100', '90', '80', '75'];

String izideskRotuloDaEscala(String escolha) {
  if (escolha == 'auto') return 'Auto (${izideskEscalaAuto.value}%)';
  return '$escolha%';
}

void _aplicaEscala() {
  final escolha = izideskEscalaEscolhida.value;
  final porcento =
      escolha == 'auto' ? izideskEscalaAuto.value : (int.tryParse(escolha) ?? 100);
  izideskEscala.value = math.max(50, math.min(100, porcento)) / 100.0;
}

/// Lê as preferências guardadas neste computador. Chamado quando a janela do programa abre.
void izideskCarregaPreferencias() {
  try {
    izideskMiniaturasOcultas.value =
        bind.mainGetLocalOption(key: _kChaveDasMiniaturas) == 'Y';
    final escolha = bind.mainGetLocalOption(key: _kChaveDaEscala);
    izideskEscalaEscolhida.value = kIzideskEscalas.contains(escolha) ? escolha : 'auto';
    final auto = int.tryParse(bind.mainGetLocalOption(key: _kChaveDaEscalaAuto));
    if (auto != null && auto >= 50 && auto <= 100) izideskEscalaAuto.value = auto;
  } catch (_) {
    // Sem as preferências, valem os padrões.
  }
  _aplicaEscala();
}

Future<void> izideskAlternaMiniaturas() async {
  izideskMiniaturasOcultas.value = !izideskMiniaturasOcultas.value;
  try {
    await bind.mainSetLocalOption(
        key: _kChaveDasMiniaturas, value: izideskMiniaturasOcultas.value ? 'Y' : '');
  } catch (_) {}
}

Future<void> izideskEscolheEscala(String escolha) async {
  if (!kIzideskEscalas.contains(escolha)) return;
  izideskEscalaEscolhida.value = escolha;
  _aplicaEscala();
  try {
    await bind.mainSetLocalOption(key: _kChaveDaEscala, value: escolha == 'auto' ? '' : escolha);
  } catch (_) {}
}

/// Os monitores que a Plataforma já validou, com a escala que cada um pede
/// (`src/lib/display-scale.ts` da 2.0). Monitor que não casa fica em 100%.
const List<List<int>> _kCenariosDaEscala = [
  // largura, altura, escala do Windows (%), escala (%)
  [1920, 1080, 100, 90],
  [1920, 1080, 125, 75],
  [1366, 768, 100, 67],
];

int izideskEscalaParaMonitor(double largura, double altura, double escalaDoWindows) {
  final windows = (escalaDoWindows * 100).round();
  for (final c in _kCenariosDaEscala) {
    if ((c[0] - largura).abs() <= 2 && (c[1] - altura).abs() <= 2 && (c[2] - windows).abs() <= 2) {
      return c[3];
    }
  }
  return 100;
}

/// O Auto: pergunta à janela principal a lista de monitores (em pixels de verdade) e usa o
/// monitor com a escala do Windows em que esta janela está.
Future<void> izideskResolveEscalaAuto(double escalaDaJanela) async {
  try {
    final r = await rustDeskWinManager.call(WindowType.Main, kWindowGetScreenList, '');
    final telas = jsonDecode(r.result as String) as List<dynamic>;
    Map<String, dynamic>? escolhida;
    for (final t in telas) {
      if (t is! Map) continue;
      final fator = (t['scaleFactor'] as num?)?.toDouble() ?? 1.0;
      if ((fator - escalaDaJanela).abs() < 0.02) {
        escolhida = Map<String, dynamic>.from(t);
        break;
      }
    }
    if (escolhida == null && telas.isNotEmpty && telas.first is Map) {
      escolhida = Map<String, dynamic>.from(telas.first as Map);
    }
    if (escolhida == null) return;
    final quadro = escolhida['frame'] as Map;
    final largura = ((quadro['r'] as num) - (quadro['l'] as num)).toDouble();
    final altura = ((quadro['b'] as num) - (quadro['t'] as num)).toDouble();
    final fator = (escolhida['scaleFactor'] as num?)?.toDouble() ?? escalaDaJanela;
    final auto = izideskEscalaParaMonitor(largura, altura, fator);
    izideskEscalaAuto.value = auto;
    _aplicaEscala();
    await bind.mainSetLocalOption(key: _kChaveDaEscalaAuto, value: '$auto');
  } catch (_) {
    // Sem a lista de monitores, fica o último valor que o Auto achou.
  }
}

// ---------------------------------------------------------------- tema

/// O tema do programa é o do motor: troca aqui, vale para a barra, os menus e os diálogos.
Future<void> izideskTrocaTema(BuildContext context) async {
  final novo = IzCores.escuroEm(context) ? ThemeMode.light : ThemeMode.dark;
  Get.changeThemeMode(novo);
  try {
    await bind.mainSetLocalOption(key: kCommConfKeyTheme, value: novo.toShortString());
  } catch (_) {}
}

/// A primeira versão do Operador guardava o tema numa chave própria. Uma vez só.
void izideskMigraTemaAntigo() {
  try {
    if (bind.mainGetLocalOption(key: _kChaveDoTemaAntigo) == 'escuro') {
      bind.mainSetLocalOption(key: _kChaveDoTemaAntigo, value: '');
      bind.mainSetLocalOption(key: kCommConfKeyTheme, value: ThemeMode.dark.toShortString());
      Get.changeThemeMode(ThemeMode.dark);
    }
  } catch (_) {}
}

// ---------------------------------------------------------------- escala de exibição

/// Desenha o filho como se a área fosse 1/z maior e o reduz para caber: tudo fica na escala z,
/// como o zoom da Plataforma. Clique, foco e menus continuam no lugar certo.
class IzideskEscalaDaTela extends StatelessWidget {
  final double z;
  final Widget child;
  const IzideskEscalaDaTela({Key? key, required this.z, required this.child})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    if ((z - 1.0).abs() < 0.001) return child;
    return LayoutBuilder(builder: (context, limites) {
      final largura = limites.maxWidth / z;
      final altura = limites.maxHeight / z;
      return ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: largura,
          maxWidth: largura,
          minHeight: altura,
          maxHeight: altura,
          child: Transform.scale(
            scale: z,
            alignment: Alignment.topLeft,
            child: SizedBox(width: largura, height: altura, child: child),
          ),
        ),
      );
    });
  }
}
