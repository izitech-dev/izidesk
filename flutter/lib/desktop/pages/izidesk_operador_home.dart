// IZIDESK Operador — a janela principal de quem atende.
//
// É a tela aprovada do Console (docs/amostras/conectar-console-v1), agora dentro do programa:
// a barra com o brasão, o cartão "Conectar a uma Estação", Favoritos e Acessos Recentes.
// As medidas e as cores são as da fundação da Plataforma (claro e escuro).
//
// O Operador digita o ID de 9 dígitos. O programa pergunta à Plataforma qual é o acesso daquela
// Estação e abre a sessão na janela do motor. A lista de Favoritos e Recentes e as miniaturas
// ficam só neste computador.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/izidesk_operador_icones.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/izidesk_miniaturas.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:window_manager/window_manager.dart';

const String _kChaveDaLista = 'izidesk-operador-estacoes';
const String _kChaveDoTema = 'izidesk-operador-tema';
const String _kChaveDasMiniaturas = 'izidesk-operador-miniaturas-ocultas';
const String _kChaveDaJanela = 'izidesk-operador-janela';
const String _kErroPadrao = 'Erro ao processar. Tente novamente.';
const int _kLimiteDeFavoritos = 6;
const int _kLimiteDeRecentes = 12;
const int _kNomeMaximo = 40;

/// As cores da fundação da Plataforma, nos dois temas.
class _Cores {
  final Color chao, surf, surf2, surf3, linha, linha2, texto, texto2, apagado, fraco;
  final Color ciano, cianoTinta, cianoSuave, ok, okSuave, ruim, ruimSuave, sombra;
  const _Cores({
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
  });
}

const _Cores _claro = _Cores(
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
);

const _Cores _escuro = _Cores(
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
);

const Color _dourado = Color(0xFFD9A441);
const Color _douradoEscuro = Color(0xFFB8860B);

TextStyle _t(double tamanho, Color cor,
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

Widget _icone(String nome, double tamanho, Color cor, {bool cheio = false}) {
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

// O brasão da IZITECH: o mesmo desenho do Console da Plataforma.
const String _kBrasao =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 840 860">'
    '<g fill="#000000" stroke="#000000" stroke-linejoin="round" stroke-linecap="round">'
    '<polygon stroke="none" points="40,32 40,146 276,146 276,676 418,803 430,690 430,146 548,146 662,32"/>'
    '<path stroke="none" d="M690 352 A327.8 327.8 0 0 1 539 790 L473 790 A459.0 459.0 0 0 0 690 352 Z"/>'
    '<polyline fill="none" stroke-width="34" points="775,48 525,290 525,640 478,688"/>'
    '<circle stroke="none" cx="775" cy="48" r="46"/>'
    '<polyline fill="none" stroke-width="34" points="752,258 608,358 608,478"/>'
    '<circle fill="none" stroke-width="21" cx="783" cy="228" r="34"/>'
    '<circle fill="none" stroke-width="22" cx="611" cy="524" r="33"/></g></svg>';

String _formataId(String id) {
  if (id.length != 9) return id;
  return '${id.substring(0, 3)} ${id.substring(3, 6)} ${id.substring(6)}';
}

String _haQuanto(int quandoMs) {
  if (quandoMs <= 0) return 'Nunca conectado';
  final diff = DateTime.now().millisecondsSinceEpoch - quandoMs;
  final min = diff ~/ 60000;
  if (min < 1) return 'agora';
  if (min < 60) return 'há $min min';
  final horas = min ~/ 60;
  if (horas < 24) return 'há $horas h';
  final dias = horas ~/ 24;
  if (dias == 1) return 'ontem';
  if (dias < 7) return 'há $dias dias';
  if (dias < 14) return 'semana passada';
  final d = DateTime.fromMillisecondsSinceEpoch(quandoMs);
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(d.day)}/${dois(d.month)}/${d.year}';
}

/// Uma Estação da lista deste computador.
class _Estacao {
  final String id; // os 9 dígitos
  String nome; // o nome que a Plataforma conhece
  String apelido; // o nome dado aqui, pelo Renomear
  String motor; // o ID interno do motor (é o nome do arquivo da miniatura)
  bool favorita;
  int quando; // a última conexão, em milissegundos
  bool online = false;

  _Estacao({
    required this.id,
    this.nome = '',
    this.apelido = '',
    this.motor = '',
    this.favorita = false,
    this.quando = 0,
  });

  String get rotulo {
    if (apelido.trim().isNotEmpty) return apelido.trim();
    if (nome.trim().isNotEmpty) return nome.trim();
    return _formataId(id);
  }

  Map<String, dynamic> paraJson() => {
        'id': id,
        'nome': nome,
        'apelido': apelido,
        'motor': motor,
        'fav': favorita,
        'quando': quando,
      };

  static _Estacao? deJson(dynamic j) {
    if (j is! Map) return null;
    final id = (j['id'] ?? '').toString();
    if (!RegExp(r'^[0-9]{9}$').hasMatch(id)) return null;
    return _Estacao(
      id: id,
      nome: (j['nome'] ?? '').toString(),
      apelido: (j['apelido'] ?? '').toString(),
      motor: (j['motor'] ?? '').toString(),
      favorita: j['fav'] == true,
      quando: j['quando'] is int ? j['quando'] as int : 0,
    );
  }
}

class _MascaraDoId extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue antigo, TextEditingValue novo) {
    final texto = _mascara(novo.text);
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
  }
}

String _mascara(String valor) {
  var digitos = valor.replaceAll(RegExp(r'[^0-9]'), '');
  if (digitos.length > 9) digitos = digitos.substring(0, 9);
  final partes = <String>[];
  for (var i = 0; i < digitos.length; i += 3) {
    partes.add(digitos.substring(i, math.min(i + 3, digitos.length)));
  }
  return partes.join(' ');
}

class _Miniatura {
  final int gravadaEm;
  final Uint8List bytes;
  const _Miniatura(this.gravadaEm, this.bytes);
}

class IzideskOperadorHome extends StatefulWidget {
  const IzideskOperadorHome({Key? key}) : super(key: key);

  @override
  State<IzideskOperadorHome> createState() => _IzideskOperadorHomeState();
}

class _IzideskOperadorHomeState extends State<IzideskOperadorHome> {
  final List<_Estacao> _estacoes = [];
  final Map<String, _Miniatura> _miniaturas = {};
  final TextEditingController _campoId = TextEditingController();
  final FocusNode _focoDoId = FocusNode();
  final TextEditingController _buscaFav = TextEditingController();
  final TextEditingController _buscaRec = TextEditingController();

  bool _temaEscuro = false;
  bool _semMiniaturas = false;
  bool _focoNoId = false;
  String _erro = '';
  String? _conectando;
  Timer? _relogio;
  bool _lendoSituacao = false;

  _Cores get _c => _temaEscuro ? _escuro : _claro;

  @override
  void initState() {
    super.initState();
    _temaEscuro = bind.mainGetLocalOption(key: _kChaveDoTema) == 'escuro';
    _semMiniaturas = bind.mainGetLocalOption(key: _kChaveDasMiniaturas) == 'Y';
    _carrega();
    _focoDoId.addListener(() {
      if (mounted) setState(() => _focoNoId = _focoDoId.hasFocus);
    });
    _relogio = Timer.periodic(const Duration(seconds: 20), (_) => _atualiza());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _arrumaJanela();
      _atualiza();
    });
  }

  @override
  void dispose() {
    _relogio?.cancel();
    _campoId.dispose();
    _focoDoId.dispose();
    _buscaFav.dispose();
    _buscaRec.dispose();
    super.dispose();
  }

  Future<void> _arrumaJanela() async {
    try {
      await windowManager.setMinimumSize(const Size(760, 560));
      if (bind.mainGetLocalOption(key: _kChaveDaJanela) != 'Y') {
        await bind.mainSetLocalOption(key: _kChaveDaJanela, value: 'Y');
        await windowManager.setSize(const Size(1180, 800));
        await windowManager.center();
      }
    } catch (_) {
      // A janela fica do tamanho que o motor abriu.
    }
  }

  // ------------------------------------------------------------------ a lista deste computador
  void _carrega() {
    _estacoes.clear();
    try {
      final cru = bind.mainGetLocalOption(key: _kChaveDaLista);
      if (cru.isNotEmpty) {
        final lista = jsonDecode(cru);
        if (lista is List) {
          for (final j in lista) {
            final e = _Estacao.deJson(j);
            if (e != null) _estacoes.add(e);
          }
        }
      }
    } catch (_) {
      // Lista ilegível: começa vazia.
    }
  }

  void _grava() {
    try {
      bind.mainSetLocalOption(
          key: _kChaveDaLista,
          value: jsonEncode(_estacoes.map((e) => e.paraJson()).toList()));
    } catch (_) {
      // Fica só na memória até a próxima gravação.
    }
  }

  _Estacao? _acha(String id) {
    for (final e in _estacoes) {
      if (e.id == id) return e;
    }
    return null;
  }

  List<_Estacao> _recentes() {
    final lista = _estacoes.where((e) => e.quando > 0).toList();
    lista.sort((a, b) => b.quando.compareTo(a.quando));
    return lista;
  }

  List<_Estacao> _favoritas() {
    final lista = _estacoes.where((e) => e.favorita).toList();
    lista.sort((a, b) => b.quando.compareTo(a.quando));
    return lista;
  }

  // ------------------------------------------------------------------ situação e miniaturas
  Future<void> _atualiza() async {
    await _leMiniaturas();
    if (_lendoSituacao || _estacoes.isEmpty) return;
    _lendoSituacao = true;
    try {
      final ids = _estacoes.map((e) => e.id).join(',');
      final r = jsonDecode(
          await bind.mainGetCommon(key: 'izidesk-operador-situacao:$ids'));
      if (r is Map && r['ok'] == true && r['stations'] is List) {
        final vivas = <String, Map>{};
        for (final s in r['stations'] as List) {
          if (s is Map) vivas[(s['stationId'] ?? '').toString()] = s;
        }
        var mudou = false;
        for (final e in _estacoes) {
          final s = vivas[e.id];
          final online = s != null && s['online'] == true;
          final nome = s == null ? '' : (s['name'] ?? '').toString();
          if (online != e.online) {
            e.online = online;
            mudou = true;
          }
          if (nome.isNotEmpty && nome != e.nome) {
            e.nome = nome;
            mudou = true;
            _grava();
          }
        }
        if (mudou && mounted) setState(() {});
      }
    } catch (_) {
      // Sem resposta: os pontos ficam como estavam.
    } finally {
      _lendoSituacao = false;
    }
  }

  Future<void> _leMiniaturas() async {
    var mudou = false;
    for (final e in List<_Estacao>.from(_estacoes)) {
      if (e.motor.isEmpty) continue;
      try {
        final arquivo = File(izideskCaminhoDaMiniatura(e.motor));
        if (!await arquivo.exists()) continue;
        final gravada = (await arquivo.lastModified()).millisecondsSinceEpoch;
        final atual = _miniaturas[e.motor];
        if (atual != null && atual.gravadaEm == gravada) continue;
        final bytes = await arquivo.readAsBytes();
        if (bytes.length < 100) continue;
        _miniaturas[e.motor] = _Miniatura(gravada, bytes);
        mudou = true;
      } catch (_) {
        // A captura pode estar sendo gravada agora: a próxima leitura pega.
      }
    }
    if (mudou && mounted) setState(() {});
  }

  // ------------------------------------------------------------------ conectar
  Future<void> _conectaPeloCampo() async {
    final cru = _campoId.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (cru.length != 9) {
      setState(() {
        _erro = cru.isEmpty
            ? 'Digite o ID que o Cliente IZIDESK mostra na tela do computador atendido.'
            : 'O ID tem nove dígitos — faltam ${9 - cru.length}.';
      });
      _focoDoId.requestFocus();
      return;
    }
    final deuCerto = await _conecta(cru, peloCampo: true);
    if (deuCerto) _campoId.clear();
  }

  Future<bool> _conecta(String id, {bool peloCampo = false}) async {
    if (_conectando != null) return false;
    setState(() {
      _conectando = id;
      if (peloCampo) _erro = '';
    });
    var erro = '';
    try {
      final r = jsonDecode(
          await bind.mainGetCommon(key: 'izidesk-operador-conectar:$id'));
      if (r is Map && r['ok'] == true) {
        final motor = (r['engineId'] ?? '').toString();
        final senha = (r['password'] ?? '').toString();
        final nome = (r['name'] ?? '').toString();
        if (motor.isEmpty || senha.isEmpty) {
          erro = _kErroPadrao;
        } else {
          var e = _acha(id);
          if (e == null) {
            e = _Estacao(id: id);
            _estacoes.add(e);
          }
          e.motor = motor;
          if (nome.isNotEmpty) e.nome = nome;
          e.quando = DateTime.now().millisecondsSinceEpoch;
          e.online = true;
          _grava();
          if (mounted) {
            connect(context, motor, password: senha);
          }
        }
      } else if (r is Map) {
        erro = (r['erro'] ?? _kErroPadrao).toString();
      } else {
        erro = _kErroPadrao;
      }
    } catch (_) {
      erro = _kErroPadrao;
    }
    if (!mounted) return erro.isEmpty;
    setState(() {
      _conectando = null;
      if (peloCampo) _erro = erro;
    });
    if (erro.isNotEmpty && !peloCampo) showToast(erro);
    if (erro.isNotEmpty && peloCampo) _focoDoId.requestFocus();
    return erro.isEmpty;
  }

  // ------------------------------------------------------------------ ações do cartão
  void _alternaFavorita(_Estacao e) {
    setState(() => e.favorita = !e.favorita);
    _grava();
  }

  void _renomeia(_Estacao e) {
    final campo = TextEditingController(text: e.apelido.isNotEmpty ? e.apelido : e.nome);
    gFFI.dialogManager.show((setState, close, context) {
      void grava() {
        var novo = campo.text.trim().toUpperCase();
        if (novo.length > _kNomeMaximo) novo = novo.substring(0, _kNomeMaximo);
        this.setState(() => e.apelido = novo);
        _grava();
        close();
      }

      return CustomAlertDialog(
        title: const Text('Renomear'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Estação ${_formataId(e.id)}. O nome vale só neste computador de atendimento.'),
            const SizedBox(height: 12),
            TextField(
              controller: campo,
              autofocus: true,
              maxLength: _kNomeMaximo,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(hintText: 'Nome da Estação'),
              onSubmitted: (_) => grava(),
            ),
          ],
        ),
        actions: [
          dialogButton('Cancelar', onPressed: close, isOutline: true),
          dialogButton('Salvar', onPressed: grava),
        ],
        onSubmit: grava,
        onCancel: close,
      );
    });
  }

  void _remove(_Estacao e) {
    gFFI.dialogManager.show((setState, close, context) {
      void tira() {
        this.setState(() {
          _estacoes.remove(e);
          _miniaturas.remove(e.motor);
        });
        _grava();
        if (e.motor.isNotEmpty) {
          try {
            final arquivo = File(izideskCaminhoDaMiniatura(e.motor));
            if (arquivo.existsSync()) arquivo.deleteSync();
          } catch (_) {
            // A miniatura some na próxima limpeza.
          }
        }
        close();
      }

      return CustomAlertDialog(
        title: const Text('Remover da lista'),
        content: Text(
            'Remover ${e.rotulo} de Favoritos e Acessos Recentes? A última tela guardada é apagada. '
            'A Estação continua atendível pelo ID.'),
        actions: [
          dialogButton('Cancelar', onPressed: close, isOutline: true),
          dialogButton('Remover', onPressed: tira),
        ],
        onSubmit: tira,
        onCancel: close,
      );
    });
  }

  void _alternaTema() {
    setState(() => _temaEscuro = !_temaEscuro);
    bind.mainSetLocalOption(key: _kChaveDoTema, value: _temaEscuro ? 'escuro' : 'claro');
  }

  void _alternaMiniaturas() {
    setState(() => _semMiniaturas = !_semMiniaturas);
    bind.mainSetLocalOption(key: _kChaveDasMiniaturas, value: _semMiniaturas ? 'Y' : '');
  }

  Future<void> _alternaMaximizar() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {
      // Sem efeito.
    }
  }

  // ------------------------------------------------------------------ desenho
  @override
  Widget build(BuildContext context) {
    final c = _c;
    return Material(
      color: c.chao,
      child: Column(
        children: [
          _barra(c),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _cartaoDeConectar(c),
                  const SizedBox(height: 22),
                  _secao(
                    c,
                    titulo: 'Favoritos',
                    subtitulo: 'Suas estações fixadas',
                    icone: 'estrela',
                    dourada: true,
                    origem: _favoritas(),
                    limite: _kLimiteDeFavoritos,
                    busca: _buscaFav,
                    vazioTitulo: 'Nenhuma Estação fixada',
                    vazioTexto: 'A estrela no canto da miniatura fixa a Estação aqui.',
                  ),
                  const SizedBox(height: 22),
                  _secao(
                    c,
                    titulo: 'Acessos Recentes',
                    subtitulo: 'Últimas conexões',
                    icone: 'relogio',
                    dourada: false,
                    origem: _recentes(),
                    limite: _kLimiteDeRecentes,
                    busca: _buscaRec,
                    vazioTitulo: 'Nenhuma conexão ainda',
                    vazioTexto: 'As Estações aparecem aqui depois da primeira conexão.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _barra(_Cores c) {
    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: c.surf,
        border: Border(bottom: BorderSide(color: c.linha, width: 1)),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => windowManager.startDragging(),
              onDoubleTap: _alternaMaximizar,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgPicture.string(_kBrasao,
                      width: 34,
                      height: 34,
                      colorFilter: ColorFilter.mode(c.texto, BlendMode.srcIn)),
                  const SizedBox(width: 13),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('IZIDESK',
                          style: _t(19, c.texto, w: FontWeight.w800, ls: -0.4, lh: 21)),
                      Text('Suporte Remoto', style: _t(13.4, c.apagado, lh: 17)),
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
                _botaoDaBarra(c,
                    icone: _semMiniaturas ? 'olhoFechado' : 'olho',
                    dica: _semMiniaturas
                        ? 'Mostrar as miniaturas'
                        : 'Ocultar as miniaturas — são áreas de trabalho de clientes',
                    aceso: _semMiniaturas,
                    aoTocar: _alternaMiniaturas),
                const SizedBox(width: 8),
                _botaoDaBarra(c,
                    icone: _temaEscuro ? 'sol' : 'lua',
                    dica: 'Tema claro / escuro',
                    aoTocar: _alternaTema),
                const SizedBox(width: 18),
                _botaoDaBarra(c,
                    icone: 'minimizar',
                    dica: 'Minimizar',
                    semBorda: true,
                    aoTocar: () => windowManager.minimize()),
                const SizedBox(width: 4),
                _botaoDaBarra(c,
                    icone: 'maximizar',
                    dica: 'Maximizar',
                    semBorda: true,
                    tamanhoDoIcone: 14,
                    aoTocar: _alternaMaximizar),
                const SizedBox(width: 4),
                _botaoDaBarra(c,
                    icone: 'fechar',
                    dica: 'Fechar',
                    semBorda: true,
                    perigo: true,
                    aoTocar: () => windowManager.close()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _botaoDaBarra(_Cores c,
      {required String icone,
      required String dica,
      required VoidCallback aoTocar,
      bool aceso = false,
      bool semBorda = false,
      bool perigo = false,
      double tamanhoDoIcone = 17}) {
    return Tooltip(
      message: dica,
      waitDuration: const Duration(milliseconds: 500),
      child: _Sobre(
        aoTocar: aoTocar,
        builder: (sobre) => Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sobre ? (perigo ? c.ruimSuave : c.surf3) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: semBorda
                ? null
                : Border.all(color: aceso ? c.ciano : (sobre ? c.linha2 : c.linha), width: 1),
          ),
          child: _icone(icone, tamanhoDoIcone,
              aceso ? c.ciano : (perigo && sobre ? c.ruim : (sobre ? c.texto : c.apagado))),
        ),
      ),
    );
  }

  BoxDecoration _painel(_Cores c) {
    return BoxDecoration(
      color: c.surf,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: c.linha, width: 1),
      boxShadow: [
        BoxShadow(color: c.sombra, blurRadius: 34, spreadRadius: -26, offset: const Offset(0, 16)),
      ],
    );
  }

  Widget _cartaoDeConectar(_Cores c) {
    final ocupado = _conectando != null;
    final temErro = _erro.isNotEmpty;
    final texto = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _icone('tomada', 22, c.ciano),
            const SizedBox(width: 11),
            Flexible(
              child: Text('Conectar a uma Estação',
                  style: _t(25.6, c.texto, w: FontWeight.w800, ls: -0.8, lh: 30)),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text.rich(
          TextSpan(
            style: _t(13.4, c.apagado, lh: 21.5),
            children: [
              const TextSpan(
                  text:
                      'Digite o ID de 9 dígitos que o Cliente IZIDESK exibe na tela do computador atendido.\nPressione '),
              TextSpan(text: 'Enter', style: _t(13.4, c.texto2, w: FontWeight.w700, lh: 21.5)),
              const TextSpan(text: ' para conectar.'),
            ],
          ),
        ),
      ],
    );
    final acoes = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: _focoNoId ? c.surf : c.surf2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: temErro ? c.ruim : (_focoNoId ? c.ciano : c.linha2), width: 1),
            boxShadow: temErro
                ? [BoxShadow(color: c.ruimSuave, blurRadius: 0, spreadRadius: 3)]
                : (_focoNoId ? [BoxShadow(color: c.cianoSuave, blurRadius: 0, spreadRadius: 3)] : null),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('#', style: _t(19.2, c.fraco, w: FontWeight.w700, mono: true)),
              const SizedBox(width: 11),
              SizedBox(
                width: 168,
                child: TextField(
                  controller: _campoId,
                  focusNode: _focoDoId,
                  enabled: !ocupado,
                  keyboardType: TextInputType.number,
                  inputFormatters: [_MascaraDoId()],
                  maxLines: 1,
                  cursorColor: c.ciano,
                  style: _t(19.2, c.texto, w: FontWeight.w700, ls: 1.5, mono: true),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: '000 000 000',
                    hintStyle: _t(19.2, c.fraco, w: FontWeight.w500, ls: 1.5, mono: true),
                  ),
                  onChanged: (_) {
                    if (_erro.isNotEmpty) setState(() => _erro = '');
                  },
                  onSubmitted: (_) => _conectaPeloCampo(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _botaoPrimario(c,
            rotulo: ocupado ? 'Conectando…' : 'Conectar',
            icone: 'conectar',
            altura: 52,
            horizontal: 24,
            tamanho: 15,
            aoTocar: ocupado ? null : _conectaPeloCampo),
      ],
    );
    return Container(
      decoration: _painel(c),
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 26,
            runSpacing: 18,
            children: [
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: texto),
              acoes,
            ],
          ),
          if (temErro) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: _icone('alerta', 14, c.ruim),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(_erro, style: _t(13.4, c.ruim, w: FontWeight.w600, lh: 19)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _botaoPrimario(_Cores c,
      {required String rotulo,
      required String icone,
      required VoidCallback? aoTocar,
      double altura = 38,
      double horizontal = 16,
      double tamanho = 14}) {
    final desligado = aoTocar == null;
    return _Sobre(
      aoTocar: aoTocar ?? () {},
      builder: (sobre) => Opacity(
        opacity: desligado ? 0.65 : 1,
        child: Container(
          height: altura,
          padding: EdgeInsets.symmetric(horizontal: horizontal),
          decoration: BoxDecoration(
            color: sobre && !desligado ? Color.lerp(c.ciano, c.texto, 0.12) : c.ciano,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _icone(icone, tamanho + 2, c.cianoTinta),
              const SizedBox(width: 8),
              Text(rotulo, style: _t(tamanho, c.cianoTinta, w: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _secao(
    _Cores c, {
    required String titulo,
    required String subtitulo,
    required String icone,
    required bool dourada,
    required List<_Estacao> origem,
    required int limite,
    required TextEditingController busca,
    required String vazioTitulo,
    required String vazioTexto,
  }) {
    final q = busca.text.trim().toLowerCase();
    final qDigitos = q.replaceAll(RegExp(r'[^0-9]'), '');
    final lista = q.isEmpty
        ? origem.take(limite).toList()
        : origem
            .where((e) =>
                e.rotulo.toLowerCase().contains(q) ||
                (qDigitos.isNotEmpty && e.id.contains(qDigitos)))
            .toList();

    Widget miolo;
    if (lista.isNotEmpty) {
      miolo = LayoutBuilder(builder: (context, limites) {
        const vao = 16.0;
        final largura = limites.maxWidth;
        final colunas = math.max(1, ((largura + vao) / (236 + vao)).floor());
        final cada = (largura - vao * (colunas - 1)) / colunas;
        return Wrap(
          spacing: vao,
          runSpacing: vao,
          children: [
            for (final e in lista)
              SizedBox(
                width: cada,
                child: _CartaoDaEstacao(
                  key: ValueKey('${titulo}_${e.id}'),
                  cores: c,
                  estacao: e,
                  miniatura: _semMiniaturas ? null : _miniaturas[e.motor],
                  conectando: _conectando == e.id,
                  aoConectar: () => _conecta(e.id),
                  aoFavoritar: () => _alternaFavorita(e),
                  aoRenomear: () => _renomeia(e),
                  aoRemover: () => _remove(e),
                ),
              ),
          ],
        );
      });
    } else {
      miolo = _vazio(
        c,
        icone: q.isEmpty ? icone : 'buscar',
        titulo: q.isEmpty ? vazioTitulo : 'Nenhuma Estação encontrada',
        texto: q.isEmpty ? vazioTexto : 'Nada casa com "${busca.text.trim()}" aqui.',
      );
    }

    return Container(
      decoration: _painel(c),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 13,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: dourada ? _dourado.withOpacity(0.16) : c.cianoSuave,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: _icone(icone, 18, dourada ? _douradoEscuro : c.ciano),
                  ),
                  const SizedBox(width: 13),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(titulo,
                          style: _t(19.2, c.texto, w: FontWeight.w800, ls: -0.5, lh: 23)),
                      const SizedBox(height: 2),
                      Text(subtitulo, style: _t(13.4, c.apagado, lh: 17)),
                    ],
                  ),
                  const SizedBox(width: 13),
                  Container(
                    height: 24,
                    constraints: const BoxConstraints(minWidth: 24),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.surf2,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.linha, width: 1),
                    ),
                    child: Text('${origem.length}',
                        style: _t(12, c.texto2, w: FontWeight.w700, mono: true)),
                  ),
                ],
              ),
              Container(
                width: 280,
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 15),
                decoration: BoxDecoration(
                  color: c.surf2,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.linha, width: 1),
                ),
                child: Row(
                  children: [
                    _icone('buscar', 15, c.fraco),
                    const SizedBox(width: 9),
                    Expanded(
                      child: TextField(
                        controller: busca,
                        maxLines: 1,
                        cursorColor: c.ciano,
                        style: _t(13.4, c.texto),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: 'Buscar por nome ou ID...',
                          hintStyle: _t(13.4, c.fraco),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          miolo,
        ],
      ),
    );
  }

  Widget _vazio(_Cores c,
      {required String icone, required String titulo, required String texto}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      child: Column(
        children: [
          _icone(icone, 32, c.fraco),
          const SizedBox(height: 11),
          Text(titulo,
              textAlign: TextAlign.center, style: _t(16, c.texto, w: FontWeight.w800, ls: -0.3)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child:
                Text(texto, textAlign: TextAlign.center, style: _t(13.4, c.apagado, lh: 21.5)),
          ),
        ],
      ),
    );
  }
}

/// O cartão de Estação: miniatura (ou o monitor), estrela, Conectar por cima, nome, ID e o pé.
class _CartaoDaEstacao extends StatefulWidget {
  final _Cores cores;
  final _Estacao estacao;
  final _Miniatura? miniatura;
  final bool conectando;
  final VoidCallback aoConectar;
  final VoidCallback aoFavoritar;
  final VoidCallback aoRenomear;
  final VoidCallback aoRemover;

  const _CartaoDaEstacao({
    Key? key,
    required this.cores,
    required this.estacao,
    required this.miniatura,
    required this.conectando,
    required this.aoConectar,
    required this.aoFavoritar,
    required this.aoRenomear,
    required this.aoRemover,
  }) : super(key: key);

  @override
  State<_CartaoDaEstacao> createState() => _CartaoDaEstacaoState();
}

class _CartaoDaEstacaoState extends State<_CartaoDaEstacao> {
  bool _sobre = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.cores;
    final e = widget.estacao;
    final mostraConectar = _sobre || widget.conectando;
    return MouseRegion(
      onEnter: (_) => setState(() => _sobre = true),
      onExit: (_) => setState(() => _sobre = false),
      child: GestureDetector(
        onDoubleTap: widget.aoConectar,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.surf,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: _sobre ? Color.lerp(c.linha, c.ciano, 0.46) ?? c.linha : c.linha,
                width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 4 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.miniatura != null)
                      Image.memory(
                        widget.miniatura!.bytes,
                        key: ValueKey(widget.miniatura!.gravadaEm),
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        cacheWidth: 640,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, __, ___) => _semTela(c),
                      )
                    else
                      _semTela(c),
                    if (mostraConectar)
                      Container(
                        color: const Color(0x8C0B1420),
                        alignment: Alignment.center,
                        child: _Sobre(
                          aoTocar: widget.aoConectar,
                          builder: (sobre) => Container(
                            height: 38,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: sobre ? Color.lerp(c.ciano, c.texto, 0.12) : c.ciano,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _icone('conectar', 16, c.cianoTinta),
                                const SizedBox(width: 8),
                                Text(widget.conectando ? 'Conectando…' : 'Conectar',
                                    style: _t(14, c.cianoTinta, w: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Tooltip(
                        message: e.favorita ? 'Desfavoritar' : 'Favoritar',
                        waitDuration: const Duration(milliseconds: 500),
                        child: _Sobre(
                          aoTocar: widget.aoFavoritar,
                          builder: (sobre) => Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: sobre ? const Color(0xCC0B1420) : const Color(0x990B1420),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: _icone('estrela', 16,
                                e.favorita ? _dourado : const Color(0xFFE2E8F0),
                                cheio: e.favorita),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(e.rotulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(15, c.texto, w: FontWeight.w700, lh: 20)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: e.online ? c.ok : c.fraco,
                            shape: BoxShape.circle,
                            boxShadow: e.online
                                ? [BoxShadow(color: c.okSuave, blurRadius: 0, spreadRadius: 3)]
                                : null,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(_formataId(e.id),
                            style: _t(13.4, c.texto2, w: FontWeight.w600, ls: 0.6, mono: true)),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: c.surf2,
                  border: Border(top: BorderSide(color: c.linha, width: 1)),
                ),
                padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_haQuanto(e.quando),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(12, c.apagado)),
                    ),
                    _miniBotao(c, 'renomear', 'Renomear', widget.aoRenomear),
                    _miniBotao(c, 'remover', 'Remover da lista (Favoritos e Recentes)',
                        widget.aoRemover,
                        perigo: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _semTela(_Cores c) {
    return Container(
      color: c.surf3,
      alignment: Alignment.center,
      child: _icone('monitor', 30, c.fraco),
    );
  }

  Widget _miniBotao(_Cores c, String icone, String dica, VoidCallback aoTocar,
      {bool perigo = false}) {
    return Tooltip(
      message: dica,
      waitDuration: const Duration(milliseconds: 500),
      child: _Sobre(
        aoTocar: aoTocar,
        builder: (sobre) => Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sobre ? (perigo ? c.ruimSuave : c.surf3) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: _icone(icone, 15, sobre ? (perigo ? c.ruim : c.texto) : c.apagado),
        ),
      ),
    );
  }
}

class _Sobre extends StatefulWidget {
  final VoidCallback aoTocar;
  final Widget Function(bool sobre) builder;
  const _Sobre({Key? key, required this.aoTocar, required this.builder}) : super(key: key);

  @override
  State<_Sobre> createState() => _SobreState();
}

class _SobreState extends State<_Sobre> {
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
