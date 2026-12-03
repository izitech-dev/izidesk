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
///
/// [voltandoDaInstalacao]: a Estação acabou de ser instalada e nasceu com senha nova, que leva um
/// tempo para chegar à Plataforma (amostra teste7-v1). Aí as buscas não têm limite de vezes (a
/// volta tem o prazo dela), mas vão a cada 12 segundos: a Estação recusa por 1 minuto quem erra a
/// senha 7 vezes no mesmo minuto.
bool izideskEntraDeNovo(String motor, SessionID sessionId,
    {required VoidCallback aoDesistir, bool voltandoDaInstalacao = false}) {
  final agora = DateTime.now();
  final Duration pausa;
  if (voltandoDaInstalacao) {
    izideskDiario('${_izNomeDaEstacao(motor)}: a versão instalada recusou a senha; buscando a '
        'nova na Plataforma');
    pausa = const Duration(seconds: 12);
  } else {
    final tentativas = _izideskTentativasDeSenha.putIfAbsent(motor, () => [])
      ..removeWhere((t) => agora.difference(t) > const Duration(minutes: 2));
    if (tentativas.length >= 2) return false;
    tentativas.add(agora);
    izideskDiario('${_izNomeDaEstacao(motor)}: a Estação recusou a senha; buscando a atual na '
        'Plataforma (vez ${tentativas.length} de 2)');
    pausa = Duration(seconds: tentativas.length == 1 ? 2 : 6);
  }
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

/// Quem atende uma sessão da Estação agora (dois atendimentos, amostra aprovada
/// atendimentos-v1): o IZIDESK principal (posto 0) ou um posto, com a ID do motor dele e quantos
/// atendimentos ele tem.
class IzPostoDaSessao {
  final int sid;
  final String id;
  final int posto;
  final int conexoes;
  const IzPostoDaSessao(this.sid, this.id, this.posto, this.conexoes);
}

/// Quantos atendimentos uma Estação tem ao mesmo tempo, no máximo (o principal e 9 postos).
const int kIzideskMaximoDeAtendimentos = 10;

/// O que a Estação contou das sessões dela: a lista, a sessão em que o IZIDESK está agora e quem
/// atende cada sessão. [varios] = a Estação atende mais de uma pessoa ao mesmo tempo (as de
/// versão anterior não sabem).
class IzSessoes {
  final List<IzSessao> lista;
  final int atual;
  final List<IzPostoDaSessao> postos;
  final bool varios;
  const IzSessoes(this.lista, this.atual, {this.postos = const [], this.varios = false});

  IzSessao? get daqui {
    for (final s in lista) {
      if (s.sid == atual) return s;
    }
    return null;
  }

  bool tem(int sid) => lista.any((s) => s.sid == sid);

  IzPostoDaSessao? postoDa(int sid) {
    for (final p in postos) {
      if (p.sid == sid) return p;
    }
    return null;
  }

  /// Quantas sessões estão sendo atendidas agora (por este técnico ou por outro).
  int get atendimentos => postos.where((p) => p.conexoes > 0).length;

  /// A Estação chegou ao máximo de atendimentos: não abre outro posto.
  bool get cheia =>
      atendimentos >= kIzideskMaximoDeAtendimentos ||
      postos.where((p) => p.posto > 0).length >= kIzideskMaximoDeAtendimentos - 1;

  /// Quantas pessoas (fora as telas de login) estão usando o computador.
  int get pessoas => lista.where((s) => !s.naTelaDeLogin).length;
}

/// As sessões de cada Estação aberta (pela ID do motor), atualizadas na hora.
final ValueNotifier<Map<String, IzSessoes>> izideskSessoesDaEstacao =
    ValueNotifier<Map<String, IzSessoes>>({});

/// A sessão que o técnico escolheu em cada Estação.
final Map<String, int> _izideskSessaoEscolhida = {};

/// Para quem o técnico está trocando (o rótulo da sessão escolhida), por motor.
final Map<String, String> _izideskTrocandoPara = {};

/// As abas na escolha de entrada: a Estação espera a sessão e ainda não manda imagem. Sai com a
/// primeira imagem.
final Set<String> _izideskNaEscolhaDeEntrada = {};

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

  /// A linha do pé do cartão: "Reconectando", ou "Conectando" no posto que acabou de abrir.
  final String passo;
  const IzVolta(this.titulo, this.texto, this.geracao, this.desde,
      {this.passo = 'Reconectando'});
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
  _izideskAbrindoPosto.remove(motor);
  _izideskSessaoDoMotor.remove(motor);
  _izideskPessoaAvisada.remove(motor);
  _izideskNaEscolhaDeEntrada.remove(motor);
  _izEsquecePessoaGravada(motor);
  _izideskTiraVolta(motor);
  izideskEsqueceInstalacao(motor);
  if (izideskAvisoDaSessao.value?.motor == motor) izideskAvisoDaSessao.value = null;
}

// ---------------------------------------------------------------- dois atendimentos
//
// Amostra aprovada atendimentos-v1: mais de uma pessoa do mesmo computador ao mesmo tempo, cada
// uma na sua aba. A Estação abre um IZIDESK só no posto da pessoa (um "posto", com ID própria e
// uma senha nova a cada abertura) e o Operador conecta nele numa aba nova. Na Plataforma a
// Estação continua uma só.

/// Cada posto aberto (ID do motor) → o motor principal da Estação (a ID que veio da Plataforma).
final Map<String, String> izideskPostoDe = {};

/// A Estação de uma aba: o motor principal dela (a própria ID, fora de um posto).
String izideskEstacaoDe(String motor) => izideskPostoDe[motor] ?? motor;

/// As abas de sessão abertas na janela do programa (a chave de cada uma = a ID do motor). A
/// janela mantém.
final ValueNotifier<Set<String>> izideskAbasAbertas = ValueNotifier<Set<String>>({});

/// As abas abertas de uma Estação (o principal e os postos dela).
List<String> izideskAbasDaEstacao(String estacao) =>
    izideskAbasAbertas.value.where((k) => izideskEstacaoDe(k) == estacao).toList();

/// Conecta numa aba nova da janela do programa; abre uma aba provisória (o posto abrindo) e
/// fecha uma aba pela chave. A janela liga as três.
Future<void> Function(String motor, String senha)? izideskConectaNaJanela;
void Function(String chave)? izideskAbreAbaProvisoria;
void Function(String chave)? izideskFechaAbaPorChave;

/// A sessão do motor de cada aba aberta (para pedir um posto por ela).
final Map<String, SessionID> _izideskSessaoDoMotor = {};

/// A sessão do motor de uma aba aberta, se houver.
SessionID? izideskSessaoDoMotor(String motor) => _izideskSessaoDoMotor[motor];

/// O posto que acabou de abrir (ID do motor) → a pessoa: o cartão "Abrindo o posto de …".
final Map<String, String> _izideskAbrindoPosto = {};

/// A pessoa que cada aba atende, já avisada ao motor (o nome da gravação leva a pessoa).
final Map<String, String> _izideskPessoaAvisada = {};

const String kIzideskPrefixoDoPosto = 'izidesk-posto-';

/// A aba provisória de um posto abrindo (ela dá lugar à sessão quando o posto responde).
bool izideskEhAbaProvisoria(String chave) => chave.startsWith(kIzideskPrefixoDoPosto);

/// Um pedido de posto em andamento: a aba provisória mostra "Abrindo o posto de …" ou o erro.
class IzPedidoDePosto {
  final String estacao;
  final SessionID sessionId;
  final int sid;
  final String pessoa;
  final String rotulo;
  final bool conectando;
  final String? erro;
  const IzPedidoDePosto(
      {required this.estacao,
      required this.sessionId,
      required this.sid,
      required this.pessoa,
      required this.rotulo,
      this.conectando = false,
      this.erro});

  IzPedidoDePosto copia({bool? conectando, String? erro, bool semErro = false}) =>
      IzPedidoDePosto(
          estacao: estacao,
          sessionId: sessionId,
          sid: sid,
          pessoa: pessoa,
          rotulo: rotulo,
          conectando: conectando ?? this.conectando,
          erro: semErro ? null : (erro ?? this.erro));
}

/// Os pedidos de posto em andamento, pela chave da aba provisória.
final ValueNotifier<Map<String, IzPedidoDePosto>> izideskPedidosDePosto =
    ValueNotifier<Map<String, IzPedidoDePosto>>({});

void _izMudaPedido(String chave, IzPedidoDePosto? pedido) {
  final mapa = Map<String, IzPedidoDePosto>.from(izideskPedidosDePosto.value);
  if (pedido == null) {
    mapa.remove(chave);
  } else {
    mapa[chave] = pedido;
  }
  izideskPedidosDePosto.value = mapa;
}

/// A aba provisória foi fechada (ou deu lugar à sessão): o pedido sai.
void izideskEsquecePedidoDePosto(String chave) {
  _izGeracaoDoPedido.remove(chave);
  if (izideskPedidosDePosto.value.containsKey(chave)) _izMudaPedido(chave, null);
}

/// Cada envio de um pedido de posto ganha um número: o tempo de 40 s e a resposta do envio só
/// valem para o envio que os criou (depois de "Tentar de novo", o tempo antigo não marca erro).
final Map<String, int> _izGeracaoDoPedido = {};
int _izGeracaoDosPedidos = 0;

/// A frase de cada motivo de um posto não abrir.
String _izMotivoDoPosto(String erro, String nome) => switch (erro) {
      'limite' =>
        'A $nome já tem $kIzideskMaximoDeAtendimentos atendimentos abertos, o máximo. Feche uma aba desta Estação para abrir outra.',
      'sem-tela' => 'Essa sessão está sem tela agora (desconectada ou em segundo plano).',
      'sessao-acabou' => 'A pessoa saiu do Windows antes de o posto abrir.',
      'desligado' => 'O acesso às outras sessões está desligado na $nome.',
      'nao-abriu' => 'A $nome não conseguiu abrir o IZIDESK nesse posto.',
      'nao-respondeu' => 'A $nome não respondeu em 30 segundos.',
      'sem-aba' =>
        'A aba da $nome que fez o pedido foi fechada. Abra a Estação de novo para pedir esta pessoa.',
      _ => 'A $nome não respondeu ao pedido.',
    };

/// "O atendimento de financeiro continua na outra aba." (as outras abas da mesma Estação).
String _izOutrosAtendimentos(String estacao, String fora) {
  final outros = izideskAbasDaEstacao(estacao)
      .where((k) => k != fora)
      .map((k) => izideskSessoesDaEstacao.value[k]?.daqui?.rotulo ?? '')
      .where((r) => r.isNotEmpty)
      .toList();
  if (outros.isEmpty) return '';
  if (outros.length == 1) return ' O atendimento de ${outros.first} continua na outra aba.';
  return ' Os outros atendimentos continuam nas outras abas.';
}

/// O texto da pergunta "Encerrar o atendimento" de uma aba (o X da aba e o Encerrar da barra):
/// diz qual atendimento cai e qual continua (atendimentos-v1). Sem outras abas da Estação, o
/// texto de sempre.
String izideskTextoDoEncerrar(String chave) {
  final nome = izideskNomeDaEstacao(chave);
  final estacao = izideskEstacaoDe(chave);
  final outras = izideskAbasDaEstacao(estacao).where((k) => k != chave).toList();
  if (outras.isEmpty) {
    return 'A tela de $nome fecha, e a Estação deixa de ser controlada.';
  }
  final pessoa = izideskSessoesDaEstacao.value[chave]?.daqui?.rotulo ?? nome;
  var continua = _izOutrosAtendimentos(estacao, chave);
  if (continua.isEmpty) {
    continua = outras.length == 1
        ? ' O outro atendimento continua na outra aba.'
        : ' Os outros atendimentos continuam nas outras abas.';
  }
  return 'A tela de $pessoa fecha, e aquele posto deixa de ser controlado.$continua';
}

/// "Nova aba": a pessoa da sessão [sessao] numa aba nova. O pedido vai pela conexão da aba
/// [motorDaAba]; enquanto a Estação abre o posto, uma aba provisória mostra "Abrindo o posto
/// de …". [abaQueSai] (a aba "Nova Conexão" que pediu) dá lugar a ela.
void izideskAbreEmNovaAba(String motorDaAba, SessionID sessionId, IzSessao sessao,
    {String? abaQueSai}) {
  final estacao = izideskEstacaoDe(motorDaAba);
  final chave = '$kIzideskPrefixoDoPosto$estacao-${sessao.sid}';
  final nome = _izNomeDaEstacao(estacao);
  _izMudaPedido(
      chave,
      IzPedidoDePosto(
          estacao: estacao,
          sessionId: sessionId,
          sid: sessao.sid,
          pessoa: sessao.rotulo,
          rotulo: '$nome · ${sessao.rotulo}'));
  izideskDiario('$nome: pediu ${sessao.rotulo} (sessão ${sessao.sid}) numa aba nova');
  izideskAbreAbaProvisoria?.call(chave);
  if (abaQueSai != null) izideskFechaAbaPorChave?.call(abaQueSai);
  _izPedePosto(chave);
}

void _izPedePosto(String chave) {
  final pedido = izideskPedidosDePosto.value[chave];
  if (pedido == null) return;
  final geracao = ++_izGeracaoDosPedidos;
  _izGeracaoDoPedido[chave] = geracao;
  // O pedido vai pela conexão da aba que pediu; se ela fechou, por outra aba aberta da mesma
  // Estação. Sem nenhuma, não há por onde pedir.
  SessionID? sessao;
  if (_izideskSessaoDoMotor.containsValue(pedido.sessionId)) {
    sessao = pedido.sessionId;
  } else {
    for (final aba in izideskAbasDaEstacao(pedido.estacao)) {
      sessao = izideskSessaoDoMotor(aba);
      if (sessao != null) break;
    }
  }
  if (sessao == null) {
    _izMarcaErroDoPosto(chave, 'sem-aba');
    return;
  }
  bind.mainGetCommon(key: 'izidesk-abre-posto:$sessao|${pedido.sid}').then((r) {
    // Sem a conexão da aba, o pedido não sai.
    if (r != 'ok' && _izGeracaoDoPedido[chave] == geracao) {
      _izMarcaErroDoPosto(chave, 'servico');
    }
  });
  // A Estação responde em até 30 s; sem resposta em 40 s, a aba mostra o erro.
  Timer(const Duration(seconds: 40), () {
    if (_izGeracaoDoPedido[chave] != geracao) return;
    final ainda = izideskPedidosDePosto.value[chave];
    if (ainda != null && ainda.erro == null && !ainda.conectando) {
      _izMarcaErroDoPosto(chave, 'nao-respondeu');
    }
  });
}

void _izMarcaErroDoPosto(String chave, String erro) {
  final pedido = izideskPedidosDePosto.value[chave];
  if (pedido == null) return;
  izideskDiario('${_izNomeDaEstacao(pedido.estacao)}: o posto de ${pedido.pessoa} não abriu ($erro)');
  _izMudaPedido(chave, pedido.copia(erro: erro));
}

void _izTentaDeNovo(String chave) {
  final pedido = izideskPedidosDePosto.value[chave];
  if (pedido == null) return;
  izideskDiario('${_izNomeDaEstacao(pedido.estacao)}: tentando de novo o posto de ${pedido.pessoa}');
  _izMudaPedido(chave, pedido.copia(semErro: true, conectando: false));
  _izPedePosto(chave);
}

/// A Estação respondeu qual motor atende uma sessão: o posto que abriu para a "Nova aba", ou o
/// motor para onde esta aba vai (uma escolha de sessão que ela não podia fazer sozinha).
void izideskAoReceberPosto(String motorDaAba, SessionID sessionId,
    OverlayDialogManager dialogManager, String json) {
  dynamic v;
  try {
    v = jsonDecode(json);
  } catch (_) {
    return;
  }
  if (v is! Map) return;
  final sid = int.tryParse('${v['sid']}') ?? -1;
  final id = '${v['id'] ?? ''}';
  final senha = '${v['senha'] ?? ''}';
  final erro = '${v['erro'] ?? ''}';
  final posto = int.tryParse('${v['posto']}') ?? 0;
  final troca = v['troca'] == true;
  final estacao = izideskEstacaoDe(motorDaAba);
  final nome = _izNomeDaEstacao(estacao);
  final chave = '$kIzideskPrefixoDoPosto$estacao-$sid';
  final pedido = troca ? null : izideskPedidosDePosto.value[chave];
  final pessoa = pedido?.pessoa ?? _izPessoaDaSessao(motorDaAba, sid);
  // Uma troca vale só se esta aba pediu essa sessão (a escolhida é gravada antes de o pedido
  // sair). Sem isso, a Estação poderia mandar a aba para um motor que o técnico não pediu.
  if (troca && _izideskSessaoEscolhida[motorDaAba] != sid) {
    izideskDiario('$nome: a Estação mandou a aba para a sessão $sid, que ela não pediu; ignorado');
    return;
  }

  if (erro.isNotEmpty) {
    if (pedido != null) {
      _izMarcaErroDoPosto(chave, erro);
    } else if (troca) {
      _izideskPostoNaoAbriuNaTroca(motorDaAba, sessionId, dialogManager, sid, pessoa, erro);
    }
    return;
  }
  if (id.isEmpty) return;
  // Uma resposta sem pedido: o técnico cancelou (fechou a aba provisória) antes de ela chegar.
  // Não conecta; o posto ocioso fecha sozinho em 2 minutos.
  if (!troca && pedido == null) {
    izideskDiario('$nome: o posto de $pessoa respondeu, mas o pedido foi cancelado; não conecta');
    return;
  }

  // Já há uma aba neste motor: vai para ela.
  if (izideskAbasAbertas.value.contains(id)) {
    izideskDiario('$nome: $pessoa já está numa aba; indo para ela');
    if (pedido != null) {
      izideskEsquecePedidoDePosto(chave);
      izideskFechaAbaPorChave?.call(chave);
    }
    if (troca) {
      _izideskTiraVolta(motorDaAba);
      _izideskTrocandoPara.remove(motorDaAba);
      final atual = izideskSessoesDaEstacao.value[motorDaAba]?.atual;
      if (atual != null) {
        _izideskSessaoEscolhida[motorDaAba] = atual;
        // Na escolha de entrada esta aba ainda não tem imagem: fica na sessão em que está.
        if (_izideskNaEscolhaDeEntrada.contains(motorDaAba)) {
          bind.sessionSendSelectedSessionId(sessionId: sessionId, sid: '$atual');
        }
      }
    }
    izideskTrazAbaParaFrente?.call(id);
    return;
  }

  // A aba que sai quando a nova abrir: a provisória, ou esta (na troca).
  final sai = pedido != null ? chave : (troca ? motorDaAba : null);
  if (pedido != null) _izMudaPedido(chave, pedido.copia(conectando: true, semErro: true));
  if (troca) {
    _izideskTiraVolta(motorDaAba);
    _izideskTrocandoPara.remove(motorDaAba);
  }

  if (posto == 0) {
    // A sessão é do IZIDESK principal da Estação: a aba entra nele, com a senha da Plataforma.
    _izAbreNoPrincipal(id, sid, sai, pessoa);
    return;
  }

  izideskPostoDe[id] = estacao;
  izideskNomesDasSessoes[id] = izideskNomesDasSessoes[estacao] ?? nome;
  bind.mainGetCommon(key: 'izidesk-operador-posto:$id|$estacao').ignore();
  _izideskSessaoEscolhida[id] = sid;
  _izideskAbrindoPosto[id] = pessoa;
  if (sai != null) izideskAbaQuePediu[id] = sai;
  izideskMostraVolta(id);
  izideskDiario('$nome: $pessoa (sessão $sid) está no posto $posto; conectando numa aba nova');
  izideskConectaNaJanela?.call(id, senha);
}

/// A pessoa da sessão [sid] pela lista que a aba [motor] tem.
String _izPessoaDaSessao(String motor, int sid) {
  final sessoes = izideskSessoesDaEstacao.value[motor];
  if (sessoes == null) return 'a sessão $sid';
  for (final s in sessoes.lista) {
    if (s.sid == sid) return s.rotulo;
  }
  return 'a sessão $sid';
}

/// A sessão escolhida é do IZIDESK principal e não há aba nele: conecta com a senha da
/// Plataforma e fica na sessão escolhida (sem perguntar de novo).
Future<void> _izAbreNoPrincipal(String principal, int sid, String? sai, String pessoa) async {
  var senha = '';
  try {
    final r = jsonDecode(
        await bind.mainGetCommon(key: 'izidesk-operador-senha-de-novo:$principal'));
    if (r is Map && r['ok'] == true) senha = '${r['password'] ?? ''}';
  } catch (_) {}
  if (senha.isEmpty) {
    izideskDiario('${_izNomeDaEstacao(principal)}: a Plataforma não devolveu a senha para '
        'entrar em $pessoa');
    if (sai != null && izideskEhAbaProvisoria(sai)) _izMarcaErroDoPosto(sai, 'servico');
    return;
  }
  // O técnico cancelou (fechou a aba provisória) enquanto a senha chegava: não conecta.
  if (sai != null && izideskEhAbaProvisoria(sai) && izideskPedidosDePosto.value[sai] == null) {
    izideskDiario('${_izNomeDaEstacao(principal)}: o pedido de $pessoa foi cancelado; não conecta');
    return;
  }
  _izideskSessaoEscolhida[principal] = sid;
  if (sai != null) izideskAbaQuePediu[principal] = sai;
  izideskDiario('${_izNomeDaEstacao(principal)}: $pessoa está no IZIDESK principal; conectando '
      'numa aba nova');
  await izideskConectaNaJanela?.call(principal, senha);
}

/// A troca de sessão desta aba virou um posto, e ele não abriu: o aviso, com "Escolher outra" e
/// "Tentar de novo".
Future<void> _izideskPostoNaoAbriuNaTroca(String motor, SessionID sessionId,
    OverlayDialogManager dialogManager, int sid, String pessoa, String erro) async {
  _izideskTiraVolta(motor);
  _izideskTrocandoPara.remove(motor);
  // A escolhida volta a ser a sessão em que a aba está: numa queda seguinte, a aba não pede de
  // novo, sozinha, a sessão que não abriu.
  final atualAgora = izideskSessoesDaEstacao.value[motor]?.atual;
  if (atualAgora != null) _izideskSessaoEscolhida[motor] = atualAgora;
  final naEntrada = _izideskNaEscolhaDeEntrada.contains(motor);
  final nome = _izNomeDaEstacao(izideskEstacaoDe(motor));
  izideskDiario('$nome: $pessoa (sessão $sid) ficou sem IZIDESK ($erro)');
  izideskTrazAbaParaFrente?.call(motor);
  dialogManager.dismissAll();
  final resposta = await dialogManager.show<bool>((setState, close, context) {
    return IzDialogo(
      aoConfirmar: () => close(true),
      aoCancelar: () => close(false),
      corpo: _IzAvisoFinal(
        icone: 'usuarios',
        titulo: 'Não consegui abrir o posto de $pessoa',
        texto: _izMotivoDoPosto(erro, nome),
        textoDoFechar: 'Escolher outra',
        aoFechar: () => close(false),
        aoTentar: () => close(true),
      ),
    );
  }, tag: _kIzideskTagDoAvisoFinal);
  final sessoes = izideskSessoesDaEstacao.value[motor];
  if (resposta == true && sessoes != null && sessoes.tem(sid)) {
    final alvo = sessoes.lista.firstWhere((s) => s.sid == sid);
    _izideskEntraNa(motor, sessionId, alvo, sessoes.atual);
  } else if (resposta == false && sessoes != null) {
    // Na escolha de entrada (a aba ainda sem imagem), a lista volta a ser a da entrada: dá para
    // ficar na sessão em que a Estação está, ou fechar a conexão.
    _izideskMostraEscolha(motor, sessionId, dialogManager, sessoes,
        modo: naEntrada ? IzModoDaLista.entrada : IzModoDaLista.barra);
  }
}

/// A aba provisória de um posto: "Abrindo o posto de …" até a sessão tomar o lugar dela, ou o
/// aviso de que não abriu (Fechar aba / Tentar de novo).
class IzideskAbaDoPosto extends StatelessWidget {
  final String chave;
  const IzideskAbaDoPosto({Key? key, required this.chave}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0E2233),
      child: ValueListenableBuilder<Map<String, IzPedidoDePosto>>(
        valueListenable: izideskPedidosDePosto,
        builder: (context, pedidos, _) {
          final pedido = pedidos[chave];
          if (pedido == null) return const SizedBox.shrink();
          final nome = _izNomeDaEstacao(pedido.estacao);
          final outros = _izOutrosAtendimentos(pedido.estacao, '');
          if (pedido.erro != null) {
            return _IzAvisoFinal(
              icone: 'alerta',
              titulo: 'Não consegui abrir o posto de ${pedido.pessoa}',
              texto: '${_izMotivoDoPosto(pedido.erro!, nome)}$outros',
              textoDoFechar: 'Fechar aba',
              aoFechar: () => izideskFechaAbaPorChave?.call(chave),
              aoTentar: () => _izTentaDeNovo(chave),
            );
          }
          return _IzCartaoDaVolta(
            titulo: pedido.pessoa == 'tela de login'
                ? 'Abrindo a tela de login do posto'
                : 'Abrindo o posto de ${pedido.pessoa}',
            texto: 'A $nome está preparando um IZIDESK só para este posto.$outros',
            passo: pedido.conectando ? 'Conectando' : 'Preparando o posto',
            aoCancelar: () => izideskFechaAbaPorChave?.call(chave),
          );
        },
      ),
    );
  }
}

/// Conectar numa Estação que já tem aba, com mais de uma pessoa usando o computador: "Voltar
/// para a aba" ou "Atender outra pessoa" (a lista; a escolhida ganha uma aba nova no lugar da
/// aba "Nova Conexão" [abaQuePediu]). Devolve false quando não há o que perguntar (uma pessoa
/// só, ou a Estação de versão anterior): o Conectar segue como sempre, indo para a aba aberta.
bool izideskPerguntaEstacaoAberta(String estacao, String? abaQuePediu) {
  final abas = izideskAbasDaEstacao(estacao);
  if (abas.isEmpty) return false;
  // A lista mais nova entre as abas da Estação, e a conexão de uma delas para pedir o posto.
  IzSessoes? sessoes;
  String? abaDaLista;
  for (final aba in abas) {
    final s = izideskSessoesDaEstacao.value[aba];
    if (s != null && izideskSessaoDoMotor(aba) != null) {
      sessoes = s;
      abaDaLista = aba;
    }
  }
  if (sessoes == null || abaDaLista == null || !sessoes.varios || sessoes.pessoas < 2) {
    return false;
  }
  final IzSessoes lista = sessoes;
  final String aba = abaDaLista;
  final SessionID? sessaoDaAba = izideskSessaoDoMotor(aba);
  if (sessaoDaAba == null) return false;
  final nome = _izNomeDaEstacao(estacao);
  final atendidas = abas
      .map((k) => izideskSessoesDaEstacao.value[k]?.daqui?.rotulo ?? '')
      .where((r) => r.isNotEmpty)
      .toList();
  final quem = atendidas.isEmpty
      ? 'esta Estação'
      : atendidas.length == 1
          ? atendidas.first
          : '${atendidas.sublist(0, atendidas.length - 1).join(', ')} e ${atendidas.last}';
  final abertasNaLista = lista.lista
      .where((s) => !s.naTelaDeLogin)
      .where((s) {
        final p = lista.postoDa(s.sid);
        return p != null && abas.contains(p.id);
      })
      .length;
  final restam = lista.pessoas - abertasNaLista;
  final ultima = abas.last;
  izideskDiario('$nome: Conectar com a Estação já aberta; perguntou');
  // Dois cliques no Conectar (o link do Console com a janela atrás do navegador) não empilham
  // duas perguntas.
  gFFI.dialogManager.dismissByTag(_kIzideskTagDaEstacaoAberta);
  gFFI.dialogManager.show((setState, close, context) {
    final c = IzCores.of(context);
    return IzDialogo(
      aoCancelar: () => close(),
      corpo: _izVeu(Container(
        width: 450,
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        decoration: _izCaixaDoDialogo(c),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                izQuadroDoIcone(c, 'usuarios'),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 2),
                      Text('$nome já está aberta',
                          style: izTexto(17, c.texto, w: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(
                          restam > 0
                              ? 'Você está atendendo $quem nesta Estação, e '
                                  '${restam == 1 ? 'outra pessoa está' : 'outras $restam pessoas estão'} '
                                  'usando este computador agora.'
                              : 'Você está atendendo $quem nesta Estação.',
                          style: izTexto(13.4, c.texto2, lh: 19)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                izBotao(c, 'Voltar para a aba', aoTocar: () {
                  close();
                  izideskTrazAbaParaFrente?.call(ultima);
                }),
                const SizedBox(width: 8),
                izBotao(c, 'Atender outra pessoa',
                    tipo: IzTipoDeBotao.principal, icone: 'mais', aoTocar: () {
                  close();
                  _izideskMostraEscolha(aba, sessaoDaAba, gFFI.dialogManager,
                      izideskSessoesDaEstacao.value[aba] ?? lista,
                      modo: IzModoDaLista.console, abaQuePediu: abaQuePediu);
                }),
              ],
            ),
          ],
        ),
      )),
    );
  }, tag: _kIzideskTagDaEstacaoAberta);
  return true;
}

const String _kIzideskTagDaEstacaoAberta = 'izidesk-estacao-aberta';

/// Avisa ao motor quem a aba atende (numa Estação com mais de uma pessoa): o nome da gravação e
/// o título da Transferência de arquivos levam a pessoa.
void _izAvisaAPessoa(String motor, IzSessoes sessoes) {
  final pessoa = sessoes.pessoas > 1 ? (sessoes.daqui?.rotulo ?? '') : '';
  if (_izideskPessoaAvisada[motor] == pessoa) return;
  _izideskPessoaAvisada[motor] = pessoa;
  bind.mainGetCommon(key: 'izidesk-operador-pessoa:$motor|$pessoa').ignore();
  // A janela da Transferência de arquivos é outra, sem esta memória: lê a lista gravada.
  try {
    final cru = bind.mainGetLocalOption(key: _kChaveDasPessoas);
    final mapa = cru.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(cru));
    if (pessoa.isEmpty) {
      mapa.remove(motor);
    } else {
      mapa[motor] = {'estacao': _izNomeDaEstacao(izideskEstacaoDe(motor)), 'pessoa': pessoa};
    }
    bind.mainSetLocalOption(key: _kChaveDasPessoas, value: jsonEncode(mapa));
  } catch (_) {
    // Sem a lista, o título fica só com a Estação.
  }
}

const String _kChaveDasPessoas = 'izidesk-operador-pessoas';

/// A aba fechou: a pessoa dela sai da lista gravada (sem isso, a lista cresce a cada posto e a
/// Transferência de arquivos pode mostrar uma pessoa antiga).
void _izEsquecePessoaGravada(String motor) {
  try {
    final cru = bind.mainGetLocalOption(key: _kChaveDasPessoas);
    if (cru.isEmpty) return;
    final v = jsonDecode(cru);
    if (v is! Map || !v.containsKey(motor)) return;
    final mapa = Map<String, dynamic>.from(v)..remove(motor);
    bind.mainSetLocalOption(key: _kChaveDasPessoas, value: jsonEncode(mapa));
  } catch (_) {
    // Sem a lista, nada a limpar.
  }
}

/// A pessoa que a aba do motor atende, pela lista gravada (a janela da Transferência de
/// arquivos); "" numa Estação de uma pessoa só.
String izideskPessoaGravada(String motor) {
  try {
    final cru = bind.mainGetLocalOption(key: _kChaveDasPessoas);
    if (cru.isEmpty) return '';
    final mapa = jsonDecode(cru);
    if (mapa is! Map) return '';
    final item = mapa[motor];
    if (item is Map) return '${item['pessoa'] ?? ''}';
  } catch (_) {}
  return '';
}

String _izEstacaoGravadaDoPosto(String motor) {
  try {
    final cru = bind.mainGetLocalOption(key: _kChaveDasPessoas);
    if (cru.isEmpty) return '';
    final mapa = jsonDecode(cru);
    if (mapa is! Map) return '';
    final item = mapa[motor];
    if (item is Map) return '${item['estacao'] ?? ''}';
  } catch (_) {}
  return '';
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
    final lista = cru.isEmpty ? null : jsonDecode(cru);
    if (lista is List) {
      for (final j in lista) {
        if (j is! Map || '${j['motor'] ?? ''}' != motor) continue;
        final apelido = '${j['apelido'] ?? ''}'.trim();
        final nome = '${j['nome'] ?? ''}'.trim();
        if (apelido.isNotEmpty) return apelido.toUpperCase();
        if (nome.isNotEmpty) return nome.toUpperCase();
      }
    }
  } catch (_) {
    // Sem a lista, fica a ID.
  }
  // Um posto (dois atendimentos): a Estação dele, gravada quando a aba abriu.
  final doPosto = _izEstacaoGravadaDoPosto(motor);
  if (doPosto.isNotEmpty) return doPosto.toUpperCase();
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
    final postos = <IzPostoDaSessao>[];
    final cruDosPostos = v is Map ? v['postos'] : null;
    if (cruDosPostos is List) {
      for (final p in cruDosPostos) {
        if (p is! Map) continue;
        final sid = int.tryParse('${p['sid']}');
        final id = '${p['id'] ?? ''}';
        if (sid == null || id.isEmpty) continue;
        postos.add(IzPostoDaSessao(sid, id, int.tryParse('${p['posto']}') ?? 0,
            int.tryParse('${p['conexoes']}') ?? 0));
      }
    }
    return IzSessoes(lista, agora ?? -1,
        postos: postos, varios: v is Map && v['varios'] == true);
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

  /// O resultado de uma ação que deu certo (instalado, permissão liberada): verde e sem o
  /// "Trocar de sessão" (amostra teste7-v1).
  final bool ok;
  const IzAvisoDaSessao(
      {required this.motor,
      required this.titulo,
      required this.texto,
      required this.icone,
      this.ok = false});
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
void izideskAoReceberSessoes(String motor, SessionID sessionId, String json) {
  final lidas = _izLeSessoes(json);
  if (lidas == null) return;
  _izideskSessaoDoMotor[motor] = sessionId;
  final antes = izideskSessoesDaEstacao.value[motor];
  // A lista que vem na entrada da conexão (a do motor) não traz quem atende cada sessão: até a
  // lista completa chegar (segundos depois), fica o que já se sabia desta Estação nova. Sem isso,
  // a lista mostraria a faixa de Estação de versão anterior por um instante.
  final IzSessoes novas = (!lidas.varios && antes != null && antes.varios)
      ? IzSessoes(lidas.lista, lidas.atual, postos: antes.postos, varios: true)
      : lidas;
  final mapa = Map<String, IzSessoes>.from(izideskSessoesDaEstacao.value);
  mapa[motor] = novas;
  izideskSessoesDaEstacao.value = mapa;
  _izAvisaAPessoa(motor, novas);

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
    // A Estação já está na sessão escolhida (a aba aberta para uma pessoa certa): fica nela.
    if (escolhida == sessoes.atual && sessoes.tem(escolhida)) {
      izideskDiario('${_izNomeDaEstacao(motor)}: a Estação já está na sessão escolhida '
          '($escolhida); fica nela');
      bind.sessionSendSelectedSessionId(sessionId: sessionId, sid: '$escolhida');
      return;
    }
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
  _izideskMostraEscolha(motor, sessionId, dialogManager, sessoes, modo: IzModoDaLista.entrada);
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
    _izideskMostraEscolha(motor, sessionId, dialogManager, atuais, modo: IzModoDaLista.entrada);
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
  _izideskMostraEscolha(motor, sessionId, dialogManager, sessoes, modo: IzModoDaLista.barra);
}

/// De onde a lista "Quem você vai atender?" foi aberta.
enum IzModoDaLista {
  /// Ao conectar: um clique entra na pessoa; "Fechar conexão".
  entrada,

  /// O botão "Trocar de sessão" da barra: "Trocar para cá" e "Nova aba" (amostra
  /// atendimentos-v1, item 1).
  barra,

  /// "Atender outra pessoa", do Conectar numa Estação já aberta: a escolhida ganha uma aba nova
  /// (item 2).
  console,
}

void _izideskMostraEscolha(String motor, SessionID sessionId,
    OverlayDialogManager dialogManager, IzSessoes sessoes,
    {required IzModoDaLista modo, String? abaQuePediu}) {
  final naEntrada = modo == IzModoDaLista.entrada;
  if (naEntrada) _izideskNaEscolhaDeEntrada.add(motor);
  // A escolha toma o lugar do que estiver na tela (o cartão da volta, "Conectado, esperando a
  // imagem"): sem escolher, a Estação não manda imagem.
  if (modo != IzModoDaLista.console) _izideskTiraVolta(motor);
  izideskDiario('${_izNomeDaEstacao(izideskEstacaoDe(motor))}: mostrou a escolha de sessão '
      '(${switch (modo) {
        IzModoDaLista.entrada => 'na entrada',
        IzModoDaLista.barra => 'pelo botão Trocar de sessão',
        IzModoDaLista.console => 'pelo Conectar, para uma aba nova',
      }}); sessões: ${_izResumo(sessoes)}');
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
        modo: modo,
        motor: motor,
        aoSair: sai,
        aoEscolher: (sessao) {
          close();
          // Uma escolha do técnico recomeça a contagem dos pedidos seguidos.
          _izideskPedidosSeguidos.remove(motor);
          _izideskEntraNa(motor, sessionId, sessao, sessoes.atual);
        },
        aoNovaAba: (sessao) {
          close();
          izideskAbreEmNovaAba(motor, sessionId, sessao,
              abaQueSai: modo == IzModoDaLista.console ? abaQuePediu : null);
        },
        aoIrParaAba: (outra) {
          close();
          izideskTrazAbaParaFrente?.call(outra);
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
  // O posto que acabou de abrir para uma pessoa (dois atendimentos, atendimentos-v1).
  final abrindo = _izideskAbrindoPosto[motor];
  if (abrindo != null) {
    final estacao = izideskEstacaoDe(motor);
    return (
      abrindo == 'tela de login'
          ? 'Abrindo a tela de login do posto'
          : 'Abrindo o posto de $abrindo',
      'A ${_izNomeDaEstacao(estacao)} está preparando um IZIDESK só para este posto.'
          '${_izOutrosAtendimentos(estacao, motor)}',
    );
  }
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
  mapa[motor] = IzVolta(titulo, texto, ++_izideskGeracaoDaVolta, atual?.desde ?? DateTime.now(),
      passo: _izideskAbrindoPosto.containsKey(motor) ? 'Conectando' : 'Reconectando');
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
  _izideskNaEscolhaDeEntrada.remove(motor);
  _izideskAbrindoPosto.remove(motor);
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

// ---------------------------------------------------------------- instalar pela barra
// Amostra aprovada teste7-v1. O andamento fica aqui (o cartão da volta não aparece enquanto a
// instalação tem o cartão dela); o resto mora em izidesk_operador_instalar.dart.

/// Uma instalação do IZIDESK pedida (ou acompanhada) por uma aba.
class IzInstalacao {
  /// 'pedindo' (o pedido foi; a Estação ainda não respondeu), 'sim' (a janela do Windows pede
  /// permissão), 'instalando' ou 'voltando' (instalou; a conexão cai e volta pela instalada).
  final String etapa;
  final bool comConta;
  final SessionID sessionId;
  final DateTime desde;
  final int geracao;
  const IzInstalacao(this.etapa,
      {required this.comConta,
      required this.sessionId,
      required this.desde,
      required this.geracao});

  IzInstalacao em(String nova) => IzInstalacao(nova,
      comConta: comConta,
      sessionId: sessionId,
      desde: nova == etapa ? desde : DateTime.now(),
      geracao: geracao);
}

/// As instalações em andamento, pela ID do motor da aba.
final ValueNotifier<Map<String, IzInstalacao>> izideskInstalacoes =
    ValueNotifier<Map<String, IzInstalacao>>({});

bool izideskInstalando(String motor) => izideskInstalacoes.value.containsKey(motor);

/// A aba esquece a instalação (terminou, não deu, a aba fechou).
void izideskEsqueceInstalacao(String motor) {
  if (!izideskInstalacoes.value.containsKey(motor)) return;
  final mapa = Map<String, IzInstalacao>.from(izideskInstalacoes.value)..remove(motor);
  izideskInstalacoes.value = mapa;
}

/// O aviso do canto da sessão (o mesmo de "Outra pessoa entrou"), para o resultado de uma ação.
void izideskAvisaNaSessao(IzAvisoDaSessao aviso) => _izideskAvisa(aviso);

/// O cartão da volta por cima da sessão desta Estação, quando há um. Bloqueia o mouse sobre a
/// sessão enquanto está na tela. Vai num Stack, dentro de um Positioned.fill.
class IzideskCamadaDaVolta extends StatelessWidget {
  final String motor;
  const IzideskCamadaDaVolta({Key? key, required this.motor}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (!izideskOperador) return const SizedBox.shrink();
    return ValueListenableBuilder<Map<String, IzInstalacao>>(
      valueListenable: izideskInstalacoes,
      builder: (context, instalacoes, _) => ValueListenableBuilder<Map<String, IzVolta>>(
        valueListenable: izideskVoltas,
        builder: (context, voltas, _) {
          final volta = voltas[motor];
          // A instalação tem o cartão dela (izidesk_operador_instalar.dart), que cobre a volta.
          if (volta == null || instalacoes.containsKey(motor)) return const SizedBox.shrink();
          return AbsorbPointer(
            child: _IzCartaoDaVolta(
                titulo: volta.titulo, texto: volta.texto, passo: volta.passo),
          );
        },
      ),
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
  // A volta pela versão instalada também desiste aqui (amostra teste7-v1).
  final daInstalacao = izideskInstalacoes.value[motor]?.etapa == 'voltando';
  izideskEsqueceInstalacao(motor);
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
            : daInstalacao
                ? '$nome parou de responder e o IZIDESK tentou voltar por 2 minutos, depois da '
                    'instalação. Ela pode ter sido desligada ou ficado sem internet.'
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

/// "Quem você vai atender?": as pessoas usando agora e as telas de login. Pela barra (amostra
/// atendimentos-v1, item 1), cada pessoa tem "Trocar para cá" e "Nova aba"; quem já está numa
/// aba deste Operador aparece com "Na aba ao lado"; embaixo, quantos atendimentos a Estação tem.
class _IzEscolhaDeSessao extends StatelessWidget {
  final IzSessoes sessoes;
  final IzModoDaLista modo;

  /// A aba que abriu a lista (a ID do motor).
  final String motor;
  final VoidCallback aoSair;
  final void Function(IzSessao sessao) aoEscolher;
  final void Function(IzSessao sessao) aoNovaAba;
  final void Function(String motor) aoIrParaAba;
  const _IzEscolhaDeSessao({
    Key? key,
    required this.sessoes,
    required this.modo,
    required this.motor,
    required this.aoSair,
    required this.aoEscolher,
    required this.aoNovaAba,
    required this.aoIrParaAba,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final naEntrada = modo == IzModoDaLista.entrada;
    final nome = _izNomeDaEstacao(izideskEstacaoDe(motor));
    // Uma Estação de versão anterior não atende duas pessoas: a lista fica como sempre.
    final antigo = !naEntrada && !sessoes.varios;
    final cheia = !naEntrada && !antigo && sessoes.cheia;
    final abas = izideskAbasAbertas.value;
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
    Widget linha(IzSessao s) {
      final posto = sessoes.postoDa(s.sid);
      final aqui = modo == IzModoDaLista.barra && s.sid == sessoes.atual;
      // Numa aba deste Operador (pela barra, fora a que abriu a lista; pelo Conectar, qualquer
      // aba).
      final abaAoLado = !naEntrada &&
              posto != null &&
              (modo == IzModoDaLista.console || posto.id != motor) &&
              abas.contains(posto.id)
          ? posto.id
          : null;
      final outroTecnico = !naEntrada &&
          !aqui &&
          abaAoLado == null &&
          posto != null &&
          posto.conexoes > 0 &&
          !abas.contains(posto.id);
      final _IzAcaoDaLinha acao;
      if (aqui) {
        acao = _IzAcaoDaLinha.nada;
      } else if (abaAoLado != null) {
        acao = _IzAcaoDaLinha.irParaAba;
      } else if (naEntrada || antigo) {
        acao = _IzAcaoDaLinha.entrar;
      } else if (modo == IzModoDaLista.console) {
        acao = _IzAcaoDaLinha.atender;
      } else {
        acao = _IzAcaoDaLinha.trocarOuNova;
      }
      return _IzLinhaDeSessao(
        sessao: s,
        acao: acao,
        selo: aqui ? 'Você está aqui' : (abaAoLado != null ? 'Na aba ao lado' : null),
        seloAqui: aqui,
        outroTecnico: outroTecnico,
        novaDesligada: cheia,
        aoEntrar: () => aoEscolher(s),
        aoNova: () => aoNovaAba(s),
        aoIr: abaAoLado == null ? null : () => aoIrParaAba(abaAoLado),
      );
    }

    final String texto;
    if (modo == IzModoDaLista.console) {
      texto = 'Este computador está com mais de uma pessoa usando ao mesmo tempo. Quem você '
          'escolher ganha uma aba nova.';
    } else {
      texto = 'Este computador está com mais de uma pessoa usando ao mesmo tempo. Escolha a sessão.';
    }
    Widget faixa(String icone, String frase, {bool ruim = false}) => Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: ruim ? c.ruimSuave : c.cianoSuave,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: izIcone(icone, 16, ruim ? c.ruim : c.ciano),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(frase, style: izTexto(12.8, c.texto2, lh: 18))),
            ],
          ),
        );
    final conta = sessoes.atendimentos;
    return _izVeu(Container(
      width: 560,
      constraints: const BoxConstraints(maxHeight: 600),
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
                    Text(texto, style: izTexto(13.4, c.texto2, lh: 19)),
                    if (modo == IzModoDaLista.barra && !antigo) ...[
                      const SizedBox(height: 6),
                      Text.rich(
                        TextSpan(
                          style: izTexto(12.6, c.apagado, lh: 18),
                          children: [
                            TextSpan(
                                text: 'Trocar para cá',
                                style: izTexto(12.6, c.texto2, w: FontWeight.w700, lh: 18)),
                            const TextSpan(text: ' muda esta aba para a pessoa. '),
                            TextSpan(
                                text: 'Nova aba',
                                style: izTexto(12.6, c.texto2, w: FontWeight.w700, lh: 18)),
                            const TextSpan(
                                text: ' atende a pessoa ao mesmo tempo, sem sair desta.'),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (antigo)
            faixa(
                'info',
                'Para atender duas pessoas ao mesmo tempo, a $nome precisa do IZIDESK 2.0.0.24 '
                    'ou mais novo. Com o que ela tem hoje, dá para trocar de pessoa, como sempre.')
          else if (cheia)
            faixa(
                'alerta',
                'A $nome já tem $kIzideskMaximoDeAtendimentos atendimentos abertos, o máximo. '
                    'Feche uma aba desta Estação para abrir outra.',
                ruim: true),
          Flexible(
            child: IzListaQueEsmaece(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pessoas.isNotEmpty) grupo('Pessoas usando agora'),
                  for (final s in pessoas) linha(s),
                  if (logins.isNotEmpty) grupo('Telas de login'),
                  for (final s in logins) linha(s),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (!naEntrada && !antigo)
                Expanded(
                  child: Text(
                    cheia
                        ? '$conta de $kIzideskMaximoDeAtendimentos atendimentos nesta Estação · o máximo'
                        : '$conta de $kIzideskMaximoDeAtendimentos atendimentos nesta Estação',
                    style: izTexto(12.4, cheia ? c.ruim : c.apagado,
                        w: cheia ? FontWeight.w700 : FontWeight.w400, mono: true),
                  ),
                )
              else
                const Spacer(),
              _izBotao(c, naEntrada ? 'Fechar conexão' : 'Cancelar', aoTocar: aoSair),
            ],
          ),
        ],
      ),
    ));
  }
}

/// O que um clique numa pessoa da lista faz.
enum _IzAcaoDaLinha {
  /// Entra na pessoa (esta aba vai para ela): na entrada e na Estação de versão anterior.
  entrar,

  /// Atende numa aba nova (do Conectar numa Estação já aberta).
  atender,

  /// Vai para a aba ao lado, onde a pessoa já está.
  irParaAba,

  /// Os dois botões: "Trocar para cá" e "Nova aba" (aparecem com o mouse em cima).
  trocarOuNova,

  /// A pessoa desta aba ("Você está aqui").
  nada,
}

class _IzLinhaDeSessao extends StatelessWidget {
  final IzSessao sessao;
  final _IzAcaoDaLinha acao;
  final String? selo;
  final bool seloAqui;
  final bool outroTecnico;
  final bool novaDesligada;
  final VoidCallback aoEntrar;
  final VoidCallback aoNova;
  final VoidCallback? aoIr;
  const _IzLinhaDeSessao({
    Key? key,
    required this.sessao,
    required this.acao,
    this.selo,
    this.seloAqui = false,
    this.outroTecnico = false,
    this.novaDesligada = false,
    required this.aoEntrar,
    required this.aoNova,
    this.aoIr,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = IzCores.of(context);
    final login = sessao.naTelaDeLogin;
    final VoidCallback? aoTocar = switch (acao) {
      _IzAcaoDaLinha.entrar => aoEntrar,
      // No limite de atendimentos a Estação não abre outro posto: "Atender" fica apagado.
      _IzAcaoDaLinha.atender => novaDesligada ? null : aoNova,
      _IzAcaoDaLinha.irParaAba => aoIr,
      _ => null,
    };
    final destaca = acao != _IzAcaoDaLinha.nada &&
        !(acao == _IzAcaoDaLinha.atender && novaDesligada);
    final onde = login
        ? '${sessao.onde} · ninguém entrou'
        : (outroTecnico ? '${sessao.onde} · outro técnico atendendo' : sessao.onde);
    Widget seta(String texto, bool sobre) => IgnorePointer(
          child: Opacity(
            opacity: sobre ? 1 : 0,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(texto, style: izTexto(12.6, c.ciano, w: FontWeight.w700)),
                const SizedBox(width: 3),
                izIcone('setaDir', 15, c.ciano),
              ],
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: IzSobre(
        aoTocar: aoTocar,
        builder: (sobre) => Container(
          constraints: const BoxConstraints(minHeight: 50),
          padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
          decoration: BoxDecoration(
            color: sobre && destaca ? c.cianoTinta : c.surf,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: sobre && destaca ? c.ciano.withOpacity(0.45) : c.linha, width: 1),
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
                    Text(onde,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: izTexto(12, c.apagado, lh: 15.6)),
                  ],
                ),
              ),
              if (selo != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                      color: seloAqui ? c.okSuave : c.cianoSuave,
                      borderRadius: BorderRadius.circular(999)),
                  child: Text(selo!,
                      style: izTexto(11, seloAqui ? c.ok : c.ciano, w: FontWeight.w700)),
                ),
              ],
              if (acao == _IzAcaoDaLinha.irParaAba) ...[
                const SizedBox(width: 8),
                seta('Ir para a aba', sobre),
              ],
              if (acao == _IzAcaoDaLinha.entrar) seta('Entrar', sobre),
              if (acao == _IzAcaoDaLinha.atender && !novaDesligada) seta('Atender', sobre),
              if (acao == _IzAcaoDaLinha.trocarOuNova) ...[
                const SizedBox(width: 8),
                IgnorePointer(
                  ignoring: !sobre,
                  child: Opacity(
                    opacity: sobre ? 1 : 0,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        izBotao(c, 'Trocar para cá', aoTocar: aoEntrar, altura: 30),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: novaDesligada
                              ? 'A Estação já tem $kIzideskMaximoDeAtendimentos atendimentos'
                              : 'Atender ao mesmo tempo, numa aba nova',
                          waitDuration: const Duration(milliseconds: 500),
                          child: izBotao(c, 'Nova aba',
                              tipo: IzTipoDeBotao.principal,
                              icone: 'mais',
                              altura: 30,
                              aoTocar: novaDesligada ? null : aoNova),
                        ),
                      ],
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
  // A aba provisória de um posto abrindo: "ESCRITORIO-01 · ana.souza", não a chave interna.
  if (izideskEhAbaProvisoria(chave)) {
    final rotulo = izideskPedidosDePosto.value[chave]?.rotulo;
    return '${rotulo ?? 'Abrindo o posto'} · IZIDESK Operador';
  }
  final nome = izideskNomesDasSessoes[chave];
  // Amostra aprovada teste7-v1: a pessoa também na barra de tarefas do Windows.
  final quem = izideskSessoesDaEstacao.value[chave]?.daqui?.rotulo;
  return '${nome == null || nome.isEmpty ? chave : nome.toUpperCase()}'
      '${quem == null || quem.isEmpty ? '' : ' · $quem'} · IZIDESK Operador';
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
