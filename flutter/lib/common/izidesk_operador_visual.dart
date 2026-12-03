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

/// "Tentar de novo" em "A senha não foi aceita": recomeça a contagem das tentativas.
void izideskEsqueceTentativasDeSenha(String motor) {
  _izideskTentativasDeSenha.remove(motor);
}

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
  izideskDiario('${_izNomeDaEstacao(motor)}: a Estação recusou a senha; buscando a atual na '
      'Plataforma (vez ${tentativas.length} de 2)');
  final pausa = Duration(seconds: tentativas.length == 1 ? 2 : 6);
  Future.delayed(pausa, () async {
    var senha = '';
    try {
      final r = jsonDecode(await bind.mainGetCommon(
          key: 'izidesk-operador-senha-de-novo:$motor'));
      if (r is Map && r['ok'] == true) senha = (r['password'] ?? '').toString();
    } catch (_) {}
    if (senha.isEmpty) {
      izideskDiario('${_izNomeDaEstacao(motor)}: a Plataforma não devolveu a senha');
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

// ---------------------------------------------------------------- sessões e postos
//
// Amostra aprovada sessoes-v1 (v2): quando a Estação tem mais de uma pessoa usando ao mesmo tempo
// (os postos do ASTER, alguém por RDP), o Operador pergunta quem atender, deixa trocar sem
// desconectar, segue o posto no logoff e só avisa quando não dá mesmo para voltar.

/// Uma sessão do Windows na Estação: onde ela está e quem está nela.
class IzSessao {
  final int sid;

  /// 'principal' (o posto em que o computador liga), 'rdp' (acesso remoto) ou 'posto' (um posto
  /// do ASTER).
  final String tipo;

  /// O usuário do Windows; vazio na tela de login.
  final String usuario;
  const IzSessao(this.sid, this.tipo, this.usuario);

  /// A Estação manda o nome como "tipo|usuário".
  factory IzSessao.doMotor(int sid, String nome) {
    final i = nome.indexOf('|');
    if (i < 0) return IzSessao(sid, 'principal', nome);
    return IzSessao(sid, nome.substring(0, i), nome.substring(i + 1));
  }

  bool get naTelaDeLogin => usuario.isEmpty;

  /// Onde a pessoa está, como a lista mostra.
  String get onde => switch (tipo) {
        'rdp' => 'Acesso remoto (RDP)',
        'posto' => 'Outro posto',
        _ => 'Posto principal',
      };

  /// Como a aba e os avisos chamam esta sessão.
  String get rotulo => naTelaDeLogin ? 'tela de login' : usuario;

  String get iniciais {
    final partes =
        usuario.split(RegExp(r'[.\s_\-]+')).where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return '?';
    if (partes.length == 1) {
      final p = partes.first;
      return p.substring(0, math.min(2, p.length)).toUpperCase();
    }
    return (partes[0][0] + partes[1][0]).toUpperCase();
  }
}

/// O que a Estação contou das sessões dela: a lista e a sessão em que o IZIDESK está agora.
class IzSessoes {
  final List<IzSessao> lista;
  final int atual;
  const IzSessoes(this.lista, this.atual);

  IzSessao? get daqui {
    for (final s in lista) {
      if (s.sid == atual) return s;
    }
    return null;
  }

  bool tem(int sid) => lista.any((s) => s.sid == sid);
}

/// As sessões de cada Estação aberta (pela ID do motor), atualizadas na hora.
final ValueNotifier<Map<String, IzSessoes>> izideskSessoesDaEstacao =
    ValueNotifier<Map<String, IzSessoes>>({});

/// A sessão que o técnico escolheu em cada Estação.
final Map<String, int> _izideskSessaoEscolhida = {};

/// Para quem o técnico está trocando (o rótulo da sessão escolhida), por motor.
final Map<String, String> _izideskTrocandoPara = {};

/// Quem saiu do Windows na sessão atendida, por motor: (usuário, tipo da sessão).
final Map<String, (String, String)> _izideskSaiu = {};

/// A sessão atendida que foi para o segundo plano (trocaram de usuário sem sair), por motor: (de
/// quem, número). Ela continua existindo, mas sem tela: a imagem fica preta até o IZIDESK ir para
/// a sessão que está na tela.
final Map<String, (String, int)> _izideskFoiParaOFundo = {};

/// O cartão que está na tela enquanto o IZIDESK volta à Estação. É uma camada do próprio
/// Operador por cima da sessão ([IzideskCamadaDaVolta]), não um diálogo do motor: o motor fecha
/// todos os diálogos quando a conexão chega, e o cartão sumia sem o IZIDESK saber.
class IzVolta {
  final String titulo;
  final String texto;

  /// Muda a cada vez que o cartão é mostrado de novo (uma troca nova, uma tentativa nova).
  final int geracao;

  /// Desde quando a Estação está fora (para o diário dizer quanto tempo a volta levou).
  final DateTime desde;
  const IzVolta(this.titulo, this.texto, this.geracao, this.desde);
}

/// O cartão da volta de cada Estação aberta, por motor.
final ValueNotifier<Map<String, IzVolta>> izideskVoltas = ValueNotifier<Map<String, IzVolta>>({});
int _izideskGeracaoDaVolta = 0;

/// Quantas vezes seguidas o Operador pediu de novo a sessão escolhida e a Estação não ficou nela.
final Map<String, int> _izideskPedidosSeguidos = {};
const int _kIzideskPedidosAteDesistir = 3;

const String _kIzideskTagDaEscolha = 'izidesk-escolha-de-sessao';
const String _kIzideskTagDoAvisoFinal = 'izidesk-aviso-final';

/// Uma linha no diário do Operador (a pasta "diario" junto dos registros do Operador).
void izideskDiario(String texto) {
  bind.mainGetCommon(key: 'izidesk-diario:operador|$texto').ignore();
}

/// A aba de uma Estação foi fechada: esquece o que se sabia das sessões dela.
void izideskEsqueceSessao(String motor) {
  final mapa = Map<String, IzSessoes>.from(izideskSessoesDaEstacao.value)..remove(motor);
  izideskSessoesDaEstacao.value = mapa;
  _izideskSessaoEscolhida.remove(motor);
  _izideskTrocandoPara.remove(motor);
  _izideskSaiu.remove(motor);
  _izideskPedidosSeguidos.remove(motor);
  _izideskTiraVolta(motor);
  if (izideskAvisoDaSessao.value?.motor == motor) izideskAvisoDaSessao.value = null;
}

String _izNomeDaEstacao(String motor) => izideskNomeDaEstacao(motor);

/// O nome da Estação de uma sessão, sempre em maiúsculas. Sem ele nesta janela (a Transferência
/// de arquivos é outra janela, com memória própria), o nome gravado na lista do Operador; sem
/// nenhum dos dois, a ID do motor.
String izideskNomeDaEstacao(String motor) {
  final nome = izideskNomesDasSessoes[motor];
  if (nome != null && nome.isNotEmpty) return nome.toUpperCase();
  return izideskNomeGravado(motor);
}

/// O nome da Estação pela lista gravada do Operador (Favoritos e Acessos Recentes), pela ID do
/// motor: o apelido ou o nome da Plataforma, em maiúsculas. Sem ela na lista, a ID do motor.
String izideskNomeGravado(String motor) {
  try {
    final cru = bind.mainGetLocalOption(key: 'izidesk-operador-estacoes');
    if (cru.isEmpty) return motor;
    final lista = jsonDecode(cru);
    if (lista is! List) return motor;
    for (final j in lista) {
      if (j is! Map || '${j['motor'] ?? ''}' != motor) continue;
      final apelido = '${j['apelido'] ?? ''}'.trim();
      final nome = '${j['nome'] ?? ''}'.trim();
      if (apelido.isNotEmpty) return apelido.toUpperCase();
      if (nome.isNotEmpty) return nome.toUpperCase();
    }
  } catch (_) {
    // Sem a lista, fica a ID.
  }
  return motor;
}

/// As sessões numa lista vinda do motor: `{"atual":…, "lista":[{"sid":…,"nome":"tipo|usuário"}]}`
/// ou só a lista, com "sid" e "name" (a da escolha na entrada).
IzSessoes? _izLeSessoes(String json, {int? atual}) {
  try {
    final v = jsonDecode(json);
    final cru = v is Map ? v['lista'] : v;
    if (cru is! List) return null;
    final lista = <IzSessao>[];
    for (final s in cru) {
      if (s is! Map) continue;
      final sid = int.tryParse('${s['sid']}');
      if (sid == null) continue;
      lista.add(IzSessao.doMotor(sid, '${s['nome'] ?? s['name'] ?? ''}'));
    }
    final agora = v is Map ? int.tryParse('${v['atual']}') : atual;
    return IzSessoes(lista, agora ?? -1);
  } catch (_) {
    return null;
  }
}

/// Um aviso do canto da sessão ("Outra pessoa entrou", "Tela de login do posto"). Some em 10 s.
class IzAvisoDaSessao {
  final String motor;
  final String titulo;
  final String texto;
  final String icone;
  const IzAvisoDaSessao(
      {required this.motor, required this.titulo, required this.texto, required this.icone});
}

final ValueNotifier<IzAvisoDaSessao?> izideskAvisoDaSessao = ValueNotifier<IzAvisoDaSessao?>(null);
Timer? _izideskSomeOAvisoDaSessao;

void _izideskAvisa(IzAvisoDaSessao aviso) {
  izideskAvisoDaSessao.value = aviso;
  _izideskSomeOAvisoDaSessao?.cancel();
  _izideskSomeOAvisoDaSessao = Timer(const Duration(seconds: 10), () {
    if (izideskAvisoDaSessao.value == aviso) izideskAvisoDaSessao.value = null;
  });
}

/// A Estação mandou as sessões dela: na entrada e a cada mudança (alguém entrou ou saiu).
void izideskAoReceberSessoes(String motor, String json) {
  final novas = _izLeSessoes(json);
  if (novas == null) return;
  final antes = izideskSessoesDaEstacao.value[motor];
  final mapa = Map<String, IzSessoes>.from(izideskSessoesDaEstacao.value);
  mapa[motor] = novas;
  izideskSessoesDaEstacao.value = mapa;

  // O diário: onde a Estação está e se é a sessão escolhida.
  final escolhida = _izideskSessaoEscolhida[motor];
  if (antes == null || antes.atual != novas.atual || _izResumo(antes) != _izResumo(novas)) {
    final daqui = novas.daqui;
    izideskDiario('${_izNomeDaEstacao(motor)}: a Estação está na sessão ${novas.atual} '
        '(${daqui?.rotulo ?? '?'})'
        '${escolhida == null ? '' : escolhida == novas.atual ? ', a escolhida' : '; a escolhida é a $escolhida'}'
        '; sessões: ${_izResumo(novas)}');
  }
  // A Estação está na sessão escolhida: os pedidos de troca seguidos voltam a zero.
  if (escolhida == null || escolhida == novas.atual) _izideskPedidosSeguidos.remove(motor);
  if (antes == null) return;
  final daquiAntes = antes.daqui;
  final daquiAgora = novas.daqui;

  // A pessoa atendida saiu do Windows: a sessão dela foi para a tela de login ou acabou.
  if (daquiAntes != null && !daquiAntes.naTelaDeLogin && daquiAgora != null) {
    if (daquiAgora.sid == daquiAntes.sid) {
      // A mesma sessão foi para a tela de login: o logoff está acontecendo.
      if (daquiAgora.naTelaDeLogin) {
        _izideskSaiu[motor] = (daquiAntes.usuario, daquiAntes.tipo);
      }
    } else if (daquiAgora.naTelaDeLogin && !novas.tem(daquiAntes.sid)) {
      // O IZIDESK voltou na tela de login que nasceu no lugar da sessão que acabou (o logoff).
      final quem = _izideskSaiu[motor]?.$1 ?? daquiAntes.usuario;
      _izideskSaiu.remove(motor);
      final doPosto = daquiAgora.tipo == 'posto';
      _izideskAvisa(IzAvisoDaSessao(
        motor: motor,
        icone: 'entrar',
        titulo: doPosto ? 'Tela de login do posto' : 'Tela de login do Windows',
        texto: doPosto
            ? '$quem saiu do Windows. Quando a pessoa entrar de novo neste posto, a sessão continua aqui.'
            : '$quem saiu do Windows. Quando a pessoa entrar de novo, a sessão continua aqui.',
      ));
    }
  }

  // A pessoa voltou a entrar: o logoff não vale mais para o cartão da volta.
  if (daquiAgora != null && !daquiAgora.naTelaDeLogin) _izideskSaiu.remove(motor);

  // A sessão atendida saiu da lista sem acabar: trocaram de usuário sem sair. A imagem fica
  // preta; o cartão entra na hora, e o IZIDESK da Estação vai para a sessão da tela em segundos.
  final fundo = _izideskFoiParaOFundo[motor];
  if (fundo != null && daquiAgora != null && daquiAgora.sid == fundo.$2) {
    // Trocaram de volta antes de o IZIDESK mudar: a mesma sessão está na tela de novo.
    izideskAcabouAVolta(motor, como: 'a sessão voltou para a tela');
  } else if (daquiAntes != null && daquiAgora == null && !izideskTemVolta(motor)) {
    _izideskFoiParaOFundo[motor] =
        (daquiAntes.naTelaDeLogin ? 'tela de login' : daquiAntes.usuario, daquiAntes.sid);
    izideskDiario('${_izNomeDaEstacao(motor)}: a sessão ${daquiAntes.sid} '
        '(${daquiAntes.rotulo}) foi para o segundo plano; cartão da volta na tela');
    izideskMostraVolta(motor);
    // A Estação muda de sessão em até 5 s e a conexão volta. Se nada disso começar em 20 s (uma
    // Estação de versão anterior fica na sessão sem tela), o cartão sai e não prende o mouse.
    final geracao = izideskGeracaoDaVolta(motor);
    Timer(const Duration(seconds: 20), () {
      if (geracao == null || izideskGeracaoDaVolta(motor) != geracao) return;
      _izideskFoiParaOFundo.remove(motor);
      _izideskTiraVolta(motor);
      izideskDiario('${_izNomeDaEstacao(motor)}: a Estação não mudou de sessão em 20 s; '
          'cartão da volta retirado');
    });
  }

  // Entrou outra pessoa: o botão Trocar de sessão aparece, e o aviso só nessa hora.
  if (antes.lista.length == 1 && novas.lista.length > 1 && daquiAgora != null) {
    IzSessao? nova;
    for (final s in novas.lista) {
      if (!s.naTelaDeLogin && !antes.tem(s.sid)) {
        nova = s;
        break;
      }
    }
    if (nova != null) {
      final onde = switch (nova.tipo) {
        'rdp' => 'por Acesso remoto (RDP)',
        'posto' => 'em outro posto deste computador',
        _ => 'no posto principal',
      };
      _izideskAvisa(IzAvisoDaSessao(
        motor: motor,
        icone: 'usuarios',
        titulo: 'Outra pessoa entrou neste computador',
        texto: '${nova.usuario} entrou $onde. Você continua com ${daquiAgora.rotulo}; '
            'para atender ${nova.usuario}, use Trocar de sessão.',
      ));
    }
  }
}

/// A Estação pede a escolha da sessão (na entrada, ou depois de voltar de uma queda). Se o
/// técnico já tinha escolhido uma sessão, ela é mantida sem perguntar: ainda existe, ele volta
/// para ela; acabou (um logoff) e o IZIDESK está na tela de login que nasceu no lugar, fica nela.
void izideskAoPedirEscolha(String motor, SessionID sessionId,
    OverlayDialogManager dialogManager, String json) {
  final atual = izideskSessoesDaEstacao.value[motor]?.atual;
  final sessoes = _izLeSessoes(json, atual: atual);
  if (sessoes == null || sessoes.lista.isEmpty) return;
  final escolhida = _izideskSessaoEscolhida[motor];
  if (escolhida != null) {
    final daqui = sessoes.daqui;
    if (sessoes.tem(escolhida) && escolhida != sessoes.atual) {
      final alvo = sessoes.lista.firstWhere((s) => s.sid == escolhida);
      // A Estação voltou numa sessão que não é a escolhida: pede de novo, mas não para sempre.
      final pedidos = (_izideskPedidosSeguidos[motor] ?? 0) + 1;
      if (pedidos > _kIzideskPedidosAteDesistir) {
        _izideskPedidosSeguidos.remove(motor);
        _izideskDesiste(motor, sessionId, dialogManager, sessoes, alvo);
        return;
      }
      _izideskPedidosSeguidos[motor] = pedidos;
      izideskDiario('${_izNomeDaEstacao(motor)}: a Estação voltou na sessão ${sessoes.atual}; '
          'pedindo de novo a ${alvo.sid} (${alvo.rotulo}), pedido $pedidos de $_kIzideskPedidosAteDesistir');
      _izideskEntraNa(motor, sessionId, alvo, sessoes.atual);
      return;
    }
    if (!sessoes.tem(escolhida) && daqui != null && daqui.naTelaDeLogin) {
      izideskDiario('${_izNomeDaEstacao(motor)}: a sessão escolhida ($escolhida) acabou; '
          'fica na tela de login que nasceu no lugar (sessão ${daqui.sid})');
      _izideskSessaoEscolhida[motor] = daqui.sid;
      bind.sessionSendSelectedSessionId(sessionId: sessionId, sid: '${daqui.sid}');
      return;
    }
  }
  _izideskMostraEscolha(motor, sessionId, dialogManager, sessoes, naEntrada: true);
}

/// A Estação não ficou na sessão escolhida depois de [_kIzideskPedidosAteDesistir] pedidos
/// seguidos: para de pedir e pergunta. Sem isso, Operador e Estação ficavam num laço.
Future<void> _izideskDesiste(String motor, SessionID sessionId,
    OverlayDialogManager dialogManager, IzSessoes sessoes, IzSessao alvo) async {
  _izideskTiraVolta(motor);
  _izideskTrocandoPara.remove(motor);
  izideskDiario('${_izNomeDaEstacao(motor)}: a Estação não ficou na sessão ${alvo.sid} '
      '(${alvo.rotulo}) depois de $_kIzideskPedidosAteDesistir pedidos; o IZIDESK parou de pedir');
  izideskTrazAbaParaFrente?.call(motor);
  dialogManager.dismissAll();
  final quem = alvo.naTelaDeLogin ? 'na tela de login' : 'na sessão de ${alvo.usuario}';
  final resposta = await dialogManager.show<bool>((setState, close, context) {
    return IzDialogo(
      aoConfirmar: () => close(true),
      aoCancelar: () => close(false),
      corpo: _IzAvisoFinal(
        icone: 'usuarios',
        titulo: 'Não consegui entrar $quem',
        texto: 'O IZIDESK pediu essa sessão $_kIzideskPedidosAteDesistir vezes e a '
            '${_izNomeDaEstacao(motor)} não ficou nela. Tente de novo ou escolha outra sessão.',
        textoDoFechar: 'Escolher outra',
        aoFechar: () => close(false),
        aoTentar: () => close(true),
      ),
    );
  }, tag: _kIzideskTagDoAvisoFinal);
  if (resposta == true) {
    izideskDiario('${_izNomeDaEstacao(motor)}: o técnico pediu para tentar de novo');
    _izideskEntraNa(motor, sessionId, alvo, sessoes.atual);
  } else if (resposta == false) {
    final atuais = izideskSessoesDaEstacao.value[motor] ?? sessoes;
    _izideskMostraEscolha(motor, sessionId, dialogManager, atuais, naEntrada: true);
  }
}

/// As sessões numa linha curta, para o diário: "9 maria.silva (principal), 10 tela de login
/// (posto)".
String _izResumo(IzSessoes sessoes) => sessoes.lista
    .map((s) => '${s.sid} ${s.naTelaDeLogin ? 'tela de login' : s.usuario} (${s.tipo})')
    .join(', ');

/// O botão "Trocar de sessão" da barra: a mesma lista, com "Você está aqui" na sessão atual.
void izideskAbreTrocaDeSessao(
    String motor, SessionID sessionId, OverlayDialogManager dialogManager) {
  final sessoes = izideskSessoesDaEstacao.value[motor];
  if (sessoes == null || sessoes.lista.length < 2) return;
  _izideskMostraEscolha(motor, sessionId, dialogManager, sessoes, naEntrada: false);
}

void _izideskMostraEscolha(String motor, SessionID sessionId,
    OverlayDialogManager dialogManager, IzSessoes sessoes,
    {required bool naEntrada}) {
  // A escolha toma o lugar do que estiver na tela (o cartão da volta, "Conectado, esperando a
  // imagem"): sem escolher, a Estação não manda imagem.
  _izideskTiraVolta(motor);
  izideskDiario('${_izNomeDaEstacao(motor)}: mostrou a escolha de sessão '
      '(${naEntrada ? 'na entrada' : 'pelo botão Trocar de sessão'}); sessões: ${_izResumo(sessoes)}');
  dialogManager.dismissAll();
  dialogManager.show((setState, close, context) {
    void sai() {
      close();
      if (naEntrada) {
        izideskDiario('${_izNomeDaEstacao(motor)}: o técnico fechou a conexão na escolha de sessão');
        closeConnection(sessionId: sessionId);
      }
    }

    return IzDialogo(
      aoCancelar: naEntrada ? null : () => close(),
      corpo: _IzEscolhaDeSessao(
        sessoes: sessoes,
        naEntrada: naEntrada,
        aoSair: sai,
        aoEscolher: (sessao) {
          close();
          // Uma escolha do técnico recomeça a contagem dos pedidos seguidos.
          _izideskPedidosSeguidos.remove(motor);
          _izideskEntraNa(motor, sessionId, sessao, sessoes.atual);
        },
      ),
    );
  }, tag: _kIzideskTagDaEscolha);
}

/// Entra na sessão escolhida. Se é a mesma em que o IZIDESK está, a imagem vem na hora; se é
/// outra, o IZIDESK muda de sessão na Estação, a conexão cai e volta: "Entrando na sessão de …".
void _izideskEntraNa(String motor, SessionID sessionId, IzSessao sessao, int atual) {
  _izideskSessaoEscolhida[motor] = sessao.sid;
  if (sessao.sid != atual) {
    izideskDiario('${_izNomeDaEstacao(motor)}: pediu a troca da sessão $atual para a '
        '${sessao.sid} (${sessao.rotulo})');
    _izideskTrocandoPara[motor] = sessao.rotulo;
    _izideskTiraVolta(motor);
    izideskMostraVolta(motor);
  } else {
    izideskDiario('${_izNomeDaEstacao(motor)}: ficou na sessão ${sessao.sid} (${sessao.rotulo})');
  }
  bind.sessionSendSelectedSessionId(sessionId: sessionId, sid: '${sessao.sid}');
}

/// O cartão que fica na tela enquanto a conexão volta, no lugar do aviso de erro: a troca de
/// sessão, a pessoa que saiu do Windows ou uma queda.
(String, String) _izideskTextoDaVolta(String motor) {
  final trocando = _izideskTrocandoPara[motor];
  if (trocando != null) {
    return (
      trocando == 'tela de login' ? 'Entrando na tela de login' : 'Entrando na sessão de $trocando',
      'No computador atendido, o IZIDESK está mudando para essa sessão. Leva alguns segundos.',
    );
  }
  final fundo = _izideskFoiParaOFundo[motor]?.$1;
  if (fundo != null) {
    return (
      'Trocaram de usuário em ${_izNomeDaEstacao(motor)}',
      fundo == 'tela de login'
          ? 'A tela de login foi para o segundo plano. O IZIDESK está indo para a tela que está '
              'aberta agora no computador.'
          : 'A sessão de $fundo continua aberta, mas sem tela. O IZIDESK está indo para a tela '
              'que está aberta agora no computador.',
    );
  }
  final saiu = _izideskSaiu[motor];
  if (saiu != null) {
    return (
      '${saiu.$1} saiu do Windows',
      saiu.$2 == 'posto'
          ? 'Voltando para a tela de login deste posto. Se a pessoa entrar de novo aqui, você '
              'continua com ela nesta aba.'
          : 'Voltando para a tela de login do Windows. Se a pessoa entrar de novo, você continua '
              'com ela nesta aba.',
    );
  }
  return (
    'Reconectando à ${_izNomeDaEstacao(motor)}',
    'A conexão caiu. O IZIDESK está tentando voltar sozinho.',
  );
}

/// Mostra (ou mostra de novo, a cada tentativa) o cartão da volta. O texto de um cartão que já
/// está na tela não muda; cada vez que ele é mostrado de novo ganha uma geração nova.
void izideskMostraVolta(String motor) {
  final atual = izideskVoltas.value[motor];
  final (titulo, texto) =
      atual != null ? (atual.titulo, atual.texto) : _izideskTextoDaVolta(motor);
  final mapa = Map<String, IzVolta>.from(izideskVoltas.value);
  mapa[motor] = IzVolta(titulo, texto, ++_izideskGeracaoDaVolta, atual?.desde ?? DateTime.now());
  izideskVoltas.value = mapa;
}

/// O cartão da volta está na tela desta Estação.
bool izideskTemVolta(String motor) => izideskVoltas.value.containsKey(motor);

/// A geração do cartão da volta desta Estação (null sem cartão).
int? izideskGeracaoDaVolta(String motor) => izideskVoltas.value[motor]?.geracao;

void _izideskTiraVolta(String motor) {
  if (!izideskVoltas.value.containsKey(motor)) return;
  final mapa = Map<String, IzVolta>.from(izideskVoltas.value)..remove(motor);
  izideskVoltas.value = mapa;
}

/// A conexão voltou: o cartão sai. [como] vai para o diário.
void izideskAcabouAVolta(String motor, {String como = 'a imagem chegou'}) {
  final volta = izideskVoltas.value[motor];
  _izideskTrocandoPara.remove(motor);
  _izideskSaiu.remove(motor);
  _izideskFoiParaOFundo.remove(motor);
  if (volta == null) return;
  _izideskTiraVolta(motor);
  final segundos = DateTime.now().difference(volta.desde).inMilliseconds / 1000;
  izideskDiario('${_izNomeDaEstacao(motor)}: voltou em ${segundos.toStringAsFixed(1)} s '
      '("${volta.titulo}"); $como');
}

/// A conexão chegou à Estação. Normalmente o cartão sai com a primeira imagem; se esse aviso não
/// vier (o motor só o repete numa ordem certa de mensagens), o cartão sai em 2 s, desde que a
/// Estação esteja na sessão escolhida e nenhuma volta nova tenha começado.
void izideskConectou(String motor) {
  final geracao = izideskGeracaoDaVolta(motor);
  if (geracao == null) return;
  Timer(const Duration(seconds: 2), () {
    if (izideskGeracaoDaVolta(motor) != geracao) return;
    final escolhida = _izideskSessaoEscolhida[motor];
    final atual = izideskSessoesDaEstacao.value[motor]?.atual;
    if (escolhida != null && atual != null && escolhida != atual) return;
    izideskAcabouAVolta(motor, como: 'a Estação confirmou a sessão (sem o aviso da imagem)');
  });
}

/// O cartão da volta por cima da sessão desta Estação, quando há um. Bloqueia o mouse sobre a
/// sessão enquanto está na tela. Vai num Stack, dentro de um Positioned.fill.
class IzideskCamadaDaVolta extends StatelessWidget {
  final String motor;
  const IzideskCamadaDaVolta({Key? key, required this.motor}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (!izideskOperador) return const SizedBox.shrink();
    return ValueListenableBuilder<Map<String, IzVolta>>(
      valueListenable: izideskVoltas,
      builder: (context, voltas, _) {
        final volta = voltas[motor];
        if (volta == null) return const SizedBox.shrink();
        return AbsorbPointer(
          child: _IzCartaoDaVolta(titulo: volta.titulo, texto: volta.texto),
        );
      },
    );
  }
}

/// "A Estação não voltou" (depois de 1 minuto tentando) e "A senha não foi aceita" (depois de
/// buscar a senha na Plataforma duas vezes): no padrão do Console, com Fechar e Tentar de novo.
Future<void> izideskAvisoFinal(
  OverlayDialogManager dialogManager, {
  required String motor,
  required bool daSenha,
  required VoidCallback aoFechar,
  required VoidCallback aoTentar,
}) async {
  final desde = izideskVoltas.value[motor]?.desde;
  _izideskTiraVolta(motor);
  _izideskTrocandoPara.remove(motor);
  _izideskSaiu.remove(motor);
  _izideskFoiParaOFundo.remove(motor);
  final nome = _izNomeDaEstacao(motor);
  final tentando = desde == null
      ? 'sem cartão da volta'
      : '${DateTime.now().difference(desde).inSeconds} s tentando';
  izideskDiario(daSenha
      ? '$nome: aviso "A senha não foi aceita" (a Plataforma não tinha uma senha que a Estação aceitasse)'
      : '$nome: aviso "A Estação não voltou" ($tentando)');
  izideskTrazAbaParaFrente?.call(motor);
  dialogManager.dismissAll();
  final resposta = await dialogManager.show<bool>((setState, close, context) {
    return IzDialogo(
      aoConfirmar: () => close(true),
      aoCancelar: () => close(false),
      corpo: _IzAvisoFinal(
        icone: daSenha ? 'chave' : 'alerta',
        titulo: daSenha ? 'A senha não foi aceita' : 'A Estação não voltou',
        texto: daSenha
            ? 'O IZIDESK buscou a senha atual da $nome na Plataforma duas vezes e a Estação '
                'recusou. Feche esta aba e conecte de novo pelo ID.'
            : '$nome parou de responder e o IZIDESK tentou voltar por 1 minuto. Ela pode ter '
                'sido desligada ou ficado sem internet.',
        aoFechar: () => close(false),
        aoTentar: () => close(true),
      ),
    );
  }, tag: _kIzideskTagDoAvisoFinal);
  if (resposta == true) {
    aoTentar();
  } else if (resposta == false) {
    aoFechar();
  }
}

/// Um diálogo do Operador desenhado inteiro por ele (o gerenciador de diálogos do motor só
/// aceita o diálogo dele).
class IzDialogo extends CustomAlertDialog {
  final Widget corpo;
  const IzDialogo({Key? key, required this.corpo, Function()? aoConfirmar, Function()? aoCancelar})
      : super(
            key: key,
            content: const SizedBox.shrink(),
            onSubmit: aoConfirmar,
            onCancel: aoCancelar);

  @override
  Widget build(BuildContext context) => corpo;
}

// ---------------------------------------------------------------- o kit dos diálogos
// A moldura, os botões e o cartão dos diálogos do Operador (amostras aprovadas sessoes-v1 e
// repaginacao-v1). O véu é só o do IZIDESK: o gerenciador de diálogos do motor não pinta o dele
// no Operador (era o véu duplo).

/// O véu atrás dos diálogos: o mesmo nos dois temas, mais escuro no escuro.
Color izideskCorDoVeu(BuildContext context) =>
    IzCores.escuroEm(context) ? const Color(0x8C000000) : const Color(0x590B1B33);

Widget izVeu(BuildContext context, Widget filho) => Container(
      color: izideskCorDoVeu(context),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: Material(type: MaterialType.transparency, child: filho),
    );

Widget _izVeu(Widget filho) => Builder(builder: (context) => izVeu(context, filho));

BoxDecoration izCaixaDoDialogo(IzCores c) => BoxDecoration(
      color: c.surf,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: c.linha, width: 1),
      boxShadow: [BoxShadow(color: c.sombra, blurRadius: 60, offset: const Offset(0, 24))],
    );

BoxDecoration _izCaixaDoDialogo(IzCores c) => izCaixaDoDialogo(c);

/// O tipo de um botão do Operador.
enum IzTipoDeBotao { secundario, principal, perigo }

/// A cor do texto sobre o ciano e sobre o vermelho: clara no tema claro, escura no escuro (o
/// branco sobre o ciano claro do tema escuro ficava difícil de ler).
Color izideskTintaSobreCor(IzCores c) => c.cianoTinta;

Widget izBotao(IzCores c, String texto,
    {required VoidCallback? aoTocar,
    IzTipoDeBotao tipo = IzTipoDeBotao.secundario,
    String? icone,
    double altura = 38}) {
  final cheio = tipo != IzTipoDeBotao.secundario;
  final base = tipo == IzTipoDeBotao.perigo ? c.ruim : c.ciano;
  final tinta = cheio ? izideskTintaSobreCor(c) : c.texto2;
  final desligado = aoTocar == null;
  return Opacity(
    opacity: desligado ? 0.5 : 1,
    child: IzSobre(
      aoTocar: aoTocar,
      builder: (sobre) => Container(
        height: altura,
        padding: EdgeInsets.symmetric(horizontal: altura < 36 ? 13 : 18),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: cheio
              ? (sobre && !desligado ? base.withOpacity(0.88) : base)
              : (sobre && !desligado ? c.quieto : c.surf),
          border: cheio ? null : Border.all(color: c.linha2, width: 1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icone != null) ...[
              izIcone(icone, 15, tinta),
              const SizedBox(width: 7),
            ],
            Text(texto,
                style: izTexto(altura < 36 ? 12.6 : 13.4, tinta, w: FontWeight.w700)),
          ],
        ),
      ),
    ),
  );
}

Widget _izBotao(IzCores c, String texto,
        {required VoidCallback aoTocar, bool principal = false, String? icone}) =>
    izBotao(c, texto,
        aoTocar: aoTocar,
        tipo: principal ? IzTipoDeBotao.principal : IzTipoDeBotao.secundario,
        icone: icone);

/// O quadrado do ícone dos diálogos: ciano (informação, pergunta) ou vermelho (erro, ação que
/// apaga ou derruba).
Widget izQuadroDoIcone(IzCores c, String icone, {bool ruim = false, double tamanho = 40}) {
  return Container(
    width: tamanho,
    height: tamanho,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: ruim ? c.ruimSuave : c.cianoSuave,
      borderRadius: BorderRadius.circular(tamanho * 0.3),
    ),
    child: izIcone(icone, tamanho / 2, ruim ? c.ruim : c.ciano),
  );
}

/// Um botão de diálogo: o texto, o tipo, o ícone e o que faz.
class IzBotaoDoDialogo {
  final String texto;
  final IzTipoDeBotao tipo;
  final String? icone;
  final VoidCallback aoTocar;
  const IzBotaoDoDialogo(this.texto, this.aoTocar,
      {this.tipo = IzTipoDeBotao.secundario, this.icone});
}

/// O diálogo do Operador (amostra repaginacao-v1): o ícone no quadrado, o título, o texto, o que
/// vier abaixo dele (um campo, uma caixa de marcar, o detalhe) e os botões à direita.
class IzMoldura extends StatelessWidget {
  final String icone;
  final bool ruim;
  final String titulo;
  final String texto;
  final Widget? extra;
  final List<IzBotaoDoDialogo> botoes;
  final double largura;
  const IzMoldura({
    Key? key,
    required this.icone,
    this.ruim = false,
    required this.titulo,
    required this.texto,
    this.extra,
    required this.botoes,
    this.largura = 440,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return izVeu(
      context,
      Container(
        width: largura,
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        decoration: izCaixaDoDialogo(c),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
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
                      if (texto.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(texto, style: izTexto(13.4, c.texto2, lh: 19)),
                      ],
                      if (extra != null) extra!,
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in botoes) izBotao(c, b.texto, aoTocar: b.aoTocar, tipo: b.tipo, icone: b.icone),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A linha "Detalhe:" abaixo do texto (a frase do motor, para o diagnóstico).
Widget izDetalhe(IzCores c, String texto) => Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.surf2,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.linha, width: 1),
      ),
      child: SelectableText('Detalhe: $texto',
          style: izTexto(12, c.apagado, lh: 17, mono: true)),
    );

/// Mostra um diálogo do Operador. Enter aperta o botão principal (ou o de perigo); Esc, o
/// primeiro botão. Devolve a tag do diálogo.
String izideskMostraDialogo(
  OverlayDialogManager dialogManager, {
  required String icone,
  bool ruim = false,
  required String titulo,
  required String texto,
  Widget Function(StateSetter setState)? extra,
  required List<IzBotaoDoDialogo> Function(VoidCallback fecha) botoes,
  String? tag,
  double largura = 440,
}) {
  final marca = tag ?? 'izidesk-dialogo-${DateTime.now().microsecondsSinceEpoch}';
  dialogManager.show((setState, close, context) {
    final lista = botoes(() => close());
    IzBotaoDoDialogo? confirma;
    for (final b in lista) {
      if (b.tipo != IzTipoDeBotao.secundario) confirma = b;
    }
    final cancela = lista.isEmpty ? null : lista.first;
    return IzDialogo(
      aoConfirmar: confirma?.aoTocar,
      aoCancelar: cancela?.aoTocar,
      corpo: IzTeclas(
        aoConfirmar: confirma?.aoTocar,
        aoCancelar: cancela?.aoTocar,
        filho: IzMoldura(
          icone: icone,
          ruim: ruim,
          titulo: titulo,
          texto: texto,
          extra: extra?.call(setState),
          botoes: lista,
          largura: largura,
        ),
      ),
    );
  }, tag: marca);
  return marca;
}

/// Uma pergunta na moldura do Operador (Cancelar e o botão da ação). Enter confirma; Esc cancela.
/// Devolve true quando a pessoa confirma.
Future<bool> izideskConfirma(
  OverlayDialogManager dialogManager, {
  required String icone,
  bool ruim = false,
  required String titulo,
  required String texto,
  required String confirmar,
  IzTipoDeBotao tipo = IzTipoDeBotao.principal,
  Widget Function(StateSetter setState)? extra,
}) async {
  final resposta = await dialogManager.show<bool>((setState, close, context) {
    void sim() => close(true);
    void nao() => close(false);
    return IzDialogo(
      aoConfirmar: sim,
      aoCancelar: nao,
      corpo: IzTeclas(
        aoConfirmar: sim,
        aoCancelar: nao,
        filho: IzMoldura(
          icone: icone,
          ruim: ruim,
          titulo: titulo,
          texto: texto,
          extra: extra?.call(setState),
          botoes: [
            IzBotaoDoDialogo('Cancelar', nao),
            IzBotaoDoDialogo(confirmar, sim, tipo: tipo),
          ],
        ),
      ),
    );
  });
  return resposta == true;
}

/// Enter e Esc nos diálogos desenhados pelo IZIDESK (o IzDialogo não passa pela moldura do motor,
/// que é quem cuida das teclas).
class IzTeclas extends StatelessWidget {
  final VoidCallback? aoConfirmar;
  final VoidCallback? aoCancelar;
  final Widget filho;
  const IzTeclas({Key? key, this.aoConfirmar, this.aoCancelar, required this.filho})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (_, evento) {
        if (evento is! KeyDownEvent) return KeyEventResult.ignored;
        if (evento.logicalKey == LogicalKeyboardKey.escape && aoCancelar != null) {
          aoCancelar!();
          return KeyEventResult.handled;
        }
        if ((evento.logicalKey == LogicalKeyboardKey.enter ||
                evento.logicalKey == LogicalKeyboardKey.numpadEnter) &&
            aoConfirmar != null) {
          aoConfirmar!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: filho,
    );
  }
}

/// Uma lista que rola e esmaece o topo e o pé quando há mais itens para cima ou para baixo, com
/// uma margem à direita para a barra de rolagem, que fica fora do esmaecido (amostra
/// acabamento-v1, item 1: "Quem você vai atender?").
class IzListaQueEsmaece extends StatefulWidget {
  final Widget child;
  final double esmaecido;
  const IzListaQueEsmaece({Key? key, required this.child, this.esmaecido = 22})
      : super(key: key);

  @override
  State<IzListaQueEsmaece> createState() => _IzListaQueEsmaeceState();
}

class _IzListaQueEsmaeceState extends State<IzListaQueEsmaece> {
  final ScrollController _rolagem = ScrollController();
  bool _haEmCima = false;
  bool _haEmbaixo = false;

  @override
  void initState() {
    super.initState();
    _rolagem.addListener(_mede);
    WidgetsBinding.instance.addPostFrameCallback((_) => _mede());
  }

  @override
  void dispose() {
    _rolagem.removeListener(_mede);
    _rolagem.dispose();
    super.dispose();
  }

  void _mede() {
    if (!mounted || !_rolagem.hasClients) return;
    final p = _rolagem.position;
    final emCima = p.pixels > 0.5;
    final embaixo = p.pixels < p.maxScrollExtent - 0.5;
    if (emCima != _haEmCima || embaixo != _haEmbaixo) {
      setState(() {
        _haEmCima = emCima;
        _haEmbaixo = embaixo;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lista = ScrollConfiguration(
      // A barra fica por fora do esmaecido (o Scrollbar de baixo): aqui dentro, nenhuma.
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _mede());
          return false;
        },
        child: SingleChildScrollView(
          controller: _rolagem,
          padding: const EdgeInsets.only(right: 14),
          child: widget.child,
        ),
      ),
    );
    return Scrollbar(
      controller: _rolagem,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) {
          final double f =
              r.height <= 0 ? 0.0 : (widget.esmaecido / r.height).clamp(0.0, 0.5).toDouble();
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _haEmCima ? Colors.transparent : Colors.black,
              Colors.black,
              Colors.black,
              _haEmbaixo ? Colors.transparent : Colors.black,
            ],
            stops: [0, f, 1 - f, 1],
          ).createShader(r);
        },
        child: lista,
      ),
    );
  }
}

/// Tamanho de arquivo como no Brasil: 512 KB, 3,8 MB, 1,2 GB (amostra acabamento-v1, item 5).
String izTamanho(num bytes) {
  final b = bytes.toDouble();
  if (b < 1024) return '${b.round()} B';
  if (b < 1024 * 1024) return '${(b / 1024).round()} KB';
  final mb = b / (1024 * 1024);
  final texto =
      mb < 1024 ? '${mb.toStringAsFixed(1)} MB' : '${(mb / 1024).toStringAsFixed(1)} GB';
  return texto.replaceAll('.', ',');
}

/// Data e hora como no Brasil: 02/12/2026 10:05 (amostra acabamento-v1, item 5).
String izDataHora(DateTime d) {
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(d.day)}/${dois(d.month)}/${d.year} ${dois(d.hour)}:${dois(d.minute)}';
}

/// O campo de texto dos diálogos do Operador (Renomear, Nova pasta): altura 40, borda que fica
/// ciano com o foco.
class IzCampo extends StatelessWidget {
  final TextEditingController controller;
  final String dica;
  final int? maximo;
  final bool maiusculas;
  final ValueChanged<String>? aoEnviar;
  const IzCampo({
    Key? key,
    required this.controller,
    this.dica = '',
    this.maximo,
    this.maiusculas = false,
    this.aoEnviar,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    OutlineInputBorder borda(Color cor, double largura) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: cor, width: largura),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        controller: controller,
        autofocus: true,
        maxLength: maximo,
        textCapitalization:
            maiusculas ? TextCapitalization.characters : TextCapitalization.none,
        onSubmitted: aoEnviar,
        cursorColor: c.texto,
        style: izTexto(13.6, c.texto),
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          hintText: dica,
          hintStyle: izTexto(13.6, c.apagado),
          filled: true,
          fillColor: c.surf,
          // Sem o cinza do tema com o mouse em cima (amostra acabamento-v1, item 4).
          hoverColor: Colors.transparent,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          enabledBorder: borda(c.linha2, 1),
          border: borda(c.linha2, 1),
          focusedBorder: borda(c.ciano, 1.5),
        ),
      ),
    );
  }
}

/// A caixa de marcar dos diálogos do Operador ("Fazer isto para todos"), com uma explicação
/// opcional embaixo.
Widget izMarca(IzCores c, String texto, bool marcada, ValueChanged<bool> aoMudar,
    {String? explicacao}) {
  return Padding(
    padding: const EdgeInsets.only(top: 12),
    child: IzSobre(
      aoTocar: () => aoMudar(!marcada),
      builder: (_) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 18,
            height: 18,
            margin: const EdgeInsets.only(top: 1),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: marcada ? c.ciano : c.surf,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: marcada ? c.ciano : c.linha2, width: 1),
            ),
            child: marcada ? izIcone('certo', 13, c.cianoTinta) : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(texto, style: izTexto(13.2, c.texto, w: FontWeight.w700)),
                if (explicacao != null)
                  Text(explicacao, style: izTexto(12, c.apagado, lh: 17)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// O tema dos controles dentro dos diálogos do motor que ganham a moldura do Operador
/// (Qualidade personalizada, Velocidade do trackpad, Resolução): campos, caixas, opções e
/// controles deslizantes em ciano.
ThemeData izideskTemaDosControles(BuildContext context) {
  final c = IzCores.of(context);
  final base = Theme.of(context);
  OutlineInputBorder borda(Color cor, double largura) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: cor, width: largura),
      );
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: c.ciano, secondary: c.ciano),
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.texto),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: c.surf,
      hoverColor: Colors.transparent,
      hintStyle: izTexto(13.6, c.apagado),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: borda(c.linha2, 1),
      enabledBorder: borda(c.linha2, 1),
      focusedBorder: borda(c.ciano, 1.5),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: MaterialStateProperty.resolveWith(
          (s) => s.contains(MaterialState.selected) ? c.ciano : Colors.transparent),
      checkColor: MaterialStatePropertyAll(c.cianoTinta),
      side: BorderSide(color: c.linha2, width: 1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    radioTheme: RadioThemeData(
      fillColor: MaterialStateProperty.resolveWith(
          (s) => s.contains(MaterialState.selected) ? c.ciano : c.apagado),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: c.ciano,
      inactiveTrackColor: c.surf3,
      thumbColor: c.ciano,
      overlayColor: c.cianoSuave,
      valueIndicatorColor: c.ciano,
    ),
  );
}

/// A moldura dos diálogos do motor no Operador: a caixa, o véu, o título e o texto com a letra
/// do Operador, os controles em ciano e os botões à direita. A largura é a dos diálogos IZIDESK
/// (440); diálogos que pedem mais espaço ganham até 640.
Widget izideskMolduraGenerica(BuildContext context,
    {Widget? titulo,
    required Widget conteudo,
    List<Widget>? acoes,
    BoxConstraints? restricao}) {
  final c = IzCores.of(context);
  final pedida = restricao?.maxWidth ?? 500;
  final double largura =
      (pedida.isFinite && pedida != 500) ? (pedida + 44).clamp(440.0, 640.0) : 440.0;
  return Theme(
    data: izideskTemaDosControles(context),
    child: izVeu(
      context,
      ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: largura, maxHeight: MediaQuery.of(context).size.height * 0.86),
        child: Container(
          width: largura,
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          decoration: izCaixaDoDialogo(c),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (titulo != null) ...[
                IconTheme.merge(
                  data: IconThemeData(color: c.ciano, size: 20),
                  child: DefaultTextStyle.merge(
                    style: izTexto(17, c.texto, w: FontWeight.w800),
                    child: titulo,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Flexible(
                child: SingleChildScrollView(
                  child: DefaultTextStyle.merge(
                    style: izTexto(13.4, c.texto2, lh: 19),
                    child: conteudo,
                  ),
                ),
              ),
              if (acoes != null && acoes.isNotEmpty) ...[
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: acoes,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// O ícone de cada tipo de mensagem do motor, no quadrado do Operador: (ícone, vermelho?).
(String, bool) _izIconeDaMensagem(String type) {
  if (type.contains('error') || type == 're-input-password') return ('alerta', true);
  if (type.contains('success')) return ('certo', false);
  if (type == 'wait-uac' || type == 'wait-remote-accept-nook') return ('relogio', false);
  if (type == 'on-uac' || type == 'on-foreground-elevated') return ('chave', false);
  if (type.contains('insecure')) return ('alerta', true);
  return ('info', false);
}

/// O conteúdo das mensagens do motor no Operador (o "title" vai aqui, não na moldura).
Widget izideskConteudoDaMensagem(String type, String titulo, String texto) {
  return Builder(builder: (context) {
    final c = IzCores.of(context);
    final (icone, ruim) = _izIconeDaMensagem(type);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        izQuadroDoIcone(c, icone, ruim: ruim),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 2),
              Text(titulo, style: izTexto(17, c.texto, w: FontWeight.w800)),
              const SizedBox(height: 4),
              SelectableText(texto, style: izTexto(13.4, c.texto2, lh: 19)),
            ],
          ),
        ),
      ],
    );
  });
}

/// O aviso rápido do Operador (no lugar da pílula preta do rodapé): o ícone, o texto, a caixa
/// do Operador. Some em 4 segundos.
void izideskAvisoRapido(String texto,
    {OverlayState? overlayState, bool erro = true, Duration duracao = const Duration(seconds: 4)}) {
  final estado = overlayState ?? globalKey.currentState?.overlay;
  if (estado == null) return;
  final entrada = OverlayEntry(builder: (context) {
    final c = IzCores.of(context);
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0.0, 0.88),
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 520),
            padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
            decoration: BoxDecoration(
              color: c.surf,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.linha, width: 1),
              boxShadow: [BoxShadow(color: c.sombra, blurRadius: 44, offset: const Offset(0, 18))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                izQuadroDoIcone(c, erro ? 'alerta' : 'info', ruim: erro, tamanho: 30),
                const SizedBox(width: 10),
                Flexible(child: Text(texto, style: izTexto(13.2, c.texto))),
              ],
            ),
          ),
        ),
      ),
    );
  });
  estado.insert(entrada);
  Future.delayed(duracao, () {
    try {
      entrada.remove();
    } catch (_) {}
  });
}

// ---------------------------------------------------------------- conectando

/// O cartão de "acontecendo agora" (Conectando, Esperando a imagem, a volta): o círculo girando,
/// o título, o texto, o passo piscando e, se houver, o Cancelar.
Widget izideskCartaoAgora(
    {required String titulo,
    required String texto,
    String passo = 'Reconectando',
    VoidCallback? aoCancelar}) {
  return _IzCartaoDaVolta(titulo: titulo, texto: texto, passo: passo, aoCancelar: aoCancelar);
}

/// "Conectando à X" (ou, com [imagem], "Conectado à X · Esperando a primeira imagem da tela"),
/// no lugar do "Conectando..." e do "Aguardando pela imagem" do motor. Cancelar fecha a aba.
void izideskMostraConectando(OverlayDialogManager dialogManager, String motor,
    {bool imagem = false, required VoidCallback aoCancelar, String? tag}) {
  final nome = izideskNomeDaEstacao(motor);
  dialogManager.show((setState, close, context) {
    return IzDialogo(
      aoCancelar: aoCancelar,
      corpo: izideskCartaoAgora(
        titulo: imagem ? 'Conectado à $nome' : 'Conectando à $nome',
        texto: imagem
            ? 'Esperando a primeira imagem da tela.'
            : 'Abrindo a conexão com a Estação. Leva alguns segundos.',
        passo: imagem ? 'Esperando a imagem' : 'Conectando',
        aoCancelar: aoCancelar,
      ),
    );
  }, tag: tag);
}

/// "Quem você vai atender?": as pessoas usando agora e as telas de login.
class _IzEscolhaDeSessao extends StatelessWidget {
  final IzSessoes sessoes;
  final bool naEntrada;
  final VoidCallback aoSair;
  final void Function(IzSessao sessao) aoEscolher;
  const _IzEscolhaDeSessao({
    Key? key,
    required this.sessoes,
    required this.naEntrada,
    required this.aoSair,
    required this.aoEscolher,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final pessoas = sessoes.lista.where((s) => !s.naTelaDeLogin).toList()
      ..sort((a, b) {
        if (a.tipo == 'principal' && b.tipo != 'principal') return -1;
        if (b.tipo == 'principal' && a.tipo != 'principal') return 1;
        return a.usuario.toLowerCase().compareTo(b.usuario.toLowerCase());
      });
    final logins = sessoes.lista.where((s) => s.naTelaDeLogin).toList();
    Widget grupo(String texto) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 5),
          child: Text(texto.toUpperCase(),
              style: izTexto(11, c.apagado, w: FontWeight.w700, ls: 0.9)),
        );
    return _izVeu(Container(
      width: 470,
      constraints: const BoxConstraints(maxHeight: 560),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: _izCaixaDoDialogo(c),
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
                    color: c.cianoSuave, borderRadius: BorderRadius.circular(12)),
                child: izIcone('usuarios', 20, c.ciano),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text('Quem você vai atender?',
                        style: izTexto(17, c.texto, w: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                        'Este computador está com mais de uma pessoa usando ao mesmo tempo. '
                        'Escolha a sessão.',
                        style: izTexto(13.4, c.texto2, lh: 19)),
                  ],
                ),
              ),
            ],
          ),
          Flexible(
            child: IzListaQueEsmaece(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pessoas.isNotEmpty) grupo('Pessoas usando agora'),
                  for (final s in pessoas)
                    _IzLinhaDeSessao(
                      sessao: s,
                      aqui: !naEntrada && s.sid == sessoes.atual,
                      aoEscolher: () => aoEscolher(s),
                    ),
                  if (logins.isNotEmpty) grupo('Telas de login'),
                  for (final s in logins)
                    _IzLinhaDeSessao(
                      sessao: s,
                      aqui: !naEntrada && s.sid == sessoes.atual,
                      aoEscolher: () => aoEscolher(s),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _izBotao(c, naEntrada ? 'Fechar conexão' : 'Cancelar', aoTocar: aoSair),
            ],
          ),
        ],
      ),
    ));
  }
}

class _IzLinhaDeSessao extends StatelessWidget {
  final IzSessao sessao;
  final bool aqui;
  final VoidCallback aoEscolher;
  const _IzLinhaDeSessao(
      {Key? key, required this.sessao, required this.aqui, required this.aoEscolher})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final login = sessao.naTelaDeLogin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: IzSobre(
        aoTocar: aqui ? null : aoEscolher,
        builder: (sobre) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: sobre && !aqui ? c.cianoTinta : c.surf,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: sobre && !aqui ? c.ciano.withOpacity(0.45) : c.linha, width: 1),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: login ? c.surf3 : c.cianoSuave,
                  shape: BoxShape.circle,
                ),
                child: login
                    ? izIcone('entrar', 17, c.apagado)
                    : Text(sessao.iniciais,
                        style: izTexto(12.5, c.ciano, w: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(login ? 'Tela de login' : sessao.usuario,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: izTexto(13.6, c.texto, w: FontWeight.w700, lh: 17.7)),
                    Text(login ? '${sessao.onde} · ninguém entrou' : sessao.onde,
                        style: izTexto(12, c.apagado, lh: 15.6)),
                  ],
                ),
              ),
              if (aqui)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                      color: c.okSuave, borderRadius: BorderRadius.circular(999)),
                  child: Text('Você está aqui', style: izTexto(11, c.ok, w: FontWeight.w700)),
                )
              else
                Opacity(
                  opacity: sobre ? 1 : 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Entrar', style: izTexto(12.6, c.ciano, w: FontWeight.w700)),
                      const SizedBox(width: 3),
                      izIcone('setaDir', 15, c.ciano),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// O cartão "Entrando na sessão de …" / "… saiu do Windows" / "Reconectando".
class _IzCartaoDaVolta extends StatefulWidget {
  final String titulo;
  final String texto;
  final String passo;
  final VoidCallback? aoCancelar;
  const _IzCartaoDaVolta(
      {Key? key,
      required this.titulo,
      required this.texto,
      this.passo = 'Reconectando',
      this.aoCancelar})
      : super(key: key);

  @override
  State<_IzCartaoDaVolta> createState() => _IzCartaoDaVoltaState();
}

class _IzCartaoDaVoltaState extends State<_IzCartaoDaVolta> with TickerProviderStateMixin {
  late final AnimationController _gira =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  late final AnimationController _pisca = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _gira.dispose();
    _pisca.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return _izVeu(Container(
      width: 390,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: _izCaixaDoDialogo(c),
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
          Text(widget.titulo,
              textAlign: TextAlign.center, style: izTexto(16, c.texto, w: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(widget.texto,
              textAlign: TextAlign.center, style: izTexto(13.2, c.texto2, lh: 19)),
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
          if (widget.aoCancelar != null) ...[
            const SizedBox(height: 16),
            izBotao(c, 'Cancelar', aoTocar: widget.aoCancelar),
          ],
        ],
      ),
    ));
  }
}

/// "A Estação não voltou" / "A senha não foi aceita".
class _IzAvisoFinal extends StatelessWidget {
  final String icone;
  final String titulo;
  final String texto;

  /// O botão da esquerda: "Fechar" ou, na sessão que não deu, "Escolher outra".
  final String textoDoFechar;
  final VoidCallback aoFechar;
  final VoidCallback aoTentar;
  const _IzAvisoFinal({
    Key? key,
    required this.icone,
    required this.titulo,
    required this.texto,
    this.textoDoFechar = 'Fechar',
    required this.aoFechar,
    required this.aoTentar,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    return _izVeu(Container(
      width: 440,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      decoration: _izCaixaDoDialogo(c),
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
                    color: c.ruimSuave, borderRadius: BorderRadius.circular(12)),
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
              _izBotao(c, textoDoFechar, aoTocar: aoFechar),
              const SizedBox(width: 8),
              _izBotao(c, 'Tentar de novo',
                  aoTocar: aoTentar, principal: true, icone: 'recarregar'),
            ],
          ),
        ],
      ),
    ));
  }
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
  return '${nome == null || nome.isEmpty ? chave : nome.toUpperCase()} · IZIDESK Operador';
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
