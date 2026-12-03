// IZIDESK Operador — a tela de cada aba "Nova Conexão".
//
// É a tela aprovada do Console (docs/amostras/conectar-console-v1): o cartão "Conectar a uma
// Estação", Favoritos e Acessos Recentes. O cabeçalho e as abas são da moldura da janela
// (izidesk_operador_janela.dart). Tudo aqui fica na escala de exibição escolhida.
//
// O Operador digita o ID de 9 dígitos. O programa pergunta à Plataforma qual é o acesso daquela
// Estação e pede a sessão; quando ela abre, a sessão toma o lugar desta aba. A lista de
// Favoritos e Recentes e as miniaturas ficam só neste computador.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/izidesk_operador_visual.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/izidesk_miniaturas.dart';

const String _kChaveDaLista = 'izidesk-operador-estacoes';
const String _kErroPadrao = 'Erro ao processar. Tente novamente.';
const int _kLimiteDeFavoritos = 6;
const int _kLimiteDeRecentes = 12;
const int _kNomeMaximo = 40;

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

  /// O nome na tela: sempre em maiúsculas (amostra aprovada repaginacao-v1, item 4). O Windows da
  /// Estação manda o nome do computador em minúsculas.
  String get rotulo {
    if (apelido.trim().isNotEmpty) return apelido.trim().toUpperCase();
    if (nome.trim().isNotEmpty) return nome.trim().toUpperCase();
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
  /// A chave da aba "Nova Conexão" que mostra esta tela: a sessão pedida daqui toma o lugar dela.
  final String chaveDaAba;
  const IzideskOperadorHome({Key? key, required this.chaveDaAba}) : super(key: key);

  @override
  State<IzideskOperadorHome> createState() => _IzideskOperadorHomeState();
}

class _IzideskOperadorHomeState extends State<IzideskOperadorHome>
    with AutomaticKeepAliveClientMixin {
  final List<_Estacao> _estacoes = [];
  final Map<String, _Miniatura> _miniaturas = {};
  final TextEditingController _campoId = TextEditingController();
  final FocusNode _focoDoId = FocusNode();
  final TextEditingController _buscaFav = TextEditingController();
  final TextEditingController _buscaRec = TextEditingController();

  bool _focoNoId = false;
  String _erro = '';
  String? _conectando;
  Timer? _relogio;
  bool _lendoSituacao = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _carrega();
    _focoDoId.addListener(() {
      if (mounted) setState(() => _focoNoId = _focoDoId.hasFocus);
    });
    _relogio = Timer.periodic(const Duration(seconds: 20), (_) => _atualiza());
    // Quando esta aba volta para a frente, o cursor volta para o campo da ID.
    izideskAoMostrarAba[widget.chaveDaAba] = () {
      if (mounted) _focoDoId.requestFocus();
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _atualiza();
      if (mounted) _focoDoId.requestFocus();
    });
  }

  @override
  void dispose() {
    izideskAoMostrarAba.remove(widget.chaveDaAba);
    _relogio?.cancel();
    _campoId.dispose();
    _focoDoId.dispose();
    _buscaFav.dispose();
    _buscaRec.dispose();
    super.dispose();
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

  /// Outra aba pode ter mudado a lista (um Favorito, uma conexão): relê antes de gravar.
  void _relePreservandoSituacao() {
    final online = {for (final e in _estacoes) e.id: e.online};
    _carrega();
    for (final e in _estacoes) {
      e.online = online[e.id] ?? false;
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
    if (!mounted) return;
    _relePreservandoSituacao();
    await _leMiniaturas();
    if (_lendoSituacao || _estacoes.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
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
        var mudouNome = false;
        for (final e in _estacoes) {
          final s = vivas[e.id];
          e.online = s != null && s['online'] == true;
          final nome = s == null ? '' : (s['name'] ?? '').toString();
          if (nome.isNotEmpty && nome != e.nome) {
            e.nome = nome;
            mudouNome = true;
          }
        }
        if (mudouNome) _grava();
      }
    } catch (_) {
      // Sem resposta: os pontos ficam como estavam.
    } finally {
      _lendoSituacao = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _leMiniaturas() async {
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
      } catch (_) {
        // A captura pode estar sendo gravada agora: a próxima leitura pega.
      }
    }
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
    if (deuCerto && mounted) _campoId.clear();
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
          _relePreservandoSituacao();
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
          // A aba da sessão leva o nome da Estação, e toma o lugar desta aba quando abrir.
          izideskNomesDasSessoes[motor] = e.rotulo;
          // A Estação já tem aba e mais de uma pessoa usando o computador: pergunta se volta
          // para a aba ou atende outra pessoa (amostra atendimentos-v1, item 2). Com uma
          // pessoa só, vai para a aba aberta, como sempre.
          if (!izideskPerguntaEstacaoAberta(motor, widget.chaveDaAba)) {
            izideskAbaQuePediu[motor] = widget.chaveDaAba;
            if (mounted) {
              connect(context, motor, password: senha);
            }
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
  void _alternaFavorita(_Estacao alvo) {
    _relePreservandoSituacao();
    final e = _acha(alvo.id);
    if (e == null) return;
    setState(() => e.favorita = !e.favorita);
    _grava();
  }

  void _renomeia(_Estacao alvo) {
    final campo = TextEditingController(
        text: (alvo.apelido.isNotEmpty ? alvo.apelido : alvo.nome).toUpperCase());
    // Amostra aprovada repaginacao-v1, item 4: a moldura dos diálogos do Operador.
    izideskMostraDialogo(
      gFFI.dialogManager,
      icone: 'lapis',
      titulo: 'Renomear',
      texto: 'Estação ${_formataId(alvo.id)}. O nome vale só neste computador de atendimento.',
      extra: (_) => IzCampo(
        controller: campo,
        dica: 'Nome da Estação',
        maximo: _kNomeMaximo,
        maiusculas: true,
      ),
      botoes: (fecha) {
        void grava() {
          var novo = campo.text.trim().toUpperCase();
          if (novo.length > _kNomeMaximo) novo = novo.substring(0, _kNomeMaximo);
          _relePreservandoSituacao();
          final e = _acha(alvo.id);
          if (e != null) {
            setState(() => e.apelido = novo);
            _grava();
          }
          fecha();
        }

        return [
          IzBotaoDoDialogo('Cancelar', fecha),
          IzBotaoDoDialogo('Salvar', grava, tipo: IzTipoDeBotao.principal),
        ];
      },
    );
  }

  void _remove(_Estacao alvo) {
    // Amostra aprovada repaginacao-v1, item 4: apaga da lista, então o botão é vermelho.
    izideskMostraDialogo(
      gFFI.dialogManager,
      icone: 'remover',
      ruim: true,
      titulo: 'Remover da lista',
      texto: 'Remover ${alvo.rotulo} de Favoritos e Acessos Recentes? A última tela guardada é '
          'apagada. A Estação continua atendível pelo ID.',
      botoes: (fecha) {
        void tira() {
          _relePreservandoSituacao();
          setState(() {
            _estacoes.removeWhere((e) => e.id == alvo.id);
            _miniaturas.remove(alvo.motor);
          });
          _grava();
          if (alvo.motor.isNotEmpty) {
            try {
              final arquivo = File(izideskCaminhoDaMiniatura(alvo.motor));
              if (arquivo.existsSync()) arquivo.deleteSync();
            } catch (_) {
              // A miniatura some na próxima limpeza.
            }
          }
          fecha();
        }

        return [
          IzBotaoDoDialogo('Cancelar', fecha),
          IzBotaoDoDialogo('Remover', tira, tipo: IzTipoDeBotao.perigo),
        ];
      },
    );
  }

  // ------------------------------------------------------------------ desenho
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = IzCores.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: izideskEscala,
      builder: (context, z, _) => ValueListenableBuilder<bool>(
        valueListenable: izideskMiniaturasOcultas,
        builder: (context, semMiniaturas, _) => Material(
          color: c.chao,
          child: IzideskEscalaDaTela(
            z: z,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _cartaoDeConectar(c),
                  const SizedBox(height: 22),
                  _secao(
                    c,
                    semMiniaturas: semMiniaturas,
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
                    semMiniaturas: semMiniaturas,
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
        ),
      ),
    );
  }

  BoxDecoration _painel(IzCores c) {
    return BoxDecoration(
      color: c.surf,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: c.linha, width: 1),
      boxShadow: [
        BoxShadow(color: c.sombra, blurRadius: 34, spreadRadius: -26, offset: const Offset(0, 16)),
      ],
    );
  }

  Widget _cartaoDeConectar(IzCores c) {
    final ocupado = _conectando != null;
    final temErro = _erro.isNotEmpty;
    final texto = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            izIcone('tomada', 22, c.ciano),
            const SizedBox(width: 11),
            Flexible(
              child: Text('Conectar a uma Estação',
                  style: izTexto(25.6, c.texto, w: FontWeight.w800, ls: -0.8, lh: 30)),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text.rich(
          TextSpan(
            style: izTexto(13.4, c.apagado, lh: 21.5),
            children: [
              const TextSpan(
                  text:
                      'Digite o ID de 9 dígitos que o Cliente IZIDESK exibe na tela do computador atendido.\nPressione '),
              TextSpan(text: 'Enter', style: izTexto(13.4, c.texto2, w: FontWeight.w700, lh: 21.5)),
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
              Text('#', style: izTexto(19.2, c.fraco, w: FontWeight.w700, mono: true)),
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
                  style: izTexto(19.2, c.texto, w: FontWeight.w700, ls: 1.5, mono: true),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: '000 000 000',
                    hintStyle: izTexto(19.2, c.fraco, w: FontWeight.w500, ls: 1.5, mono: true),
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
                  child: izIcone('alerta', 14, c.ruim),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(_erro, style: izTexto(13.4, c.ruim, w: FontWeight.w600, lh: 19)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _botaoPrimario(IzCores c,
      {required String rotulo,
      required String icone,
      required VoidCallback? aoTocar,
      double altura = 38,
      double horizontal = 16,
      double tamanho = 14}) {
    final desligado = aoTocar == null;
    return IzSobre(
      aoTocar: aoTocar,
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
              izIcone(icone, tamanho + 2, c.cianoTinta),
              const SizedBox(width: 8),
              Text(rotulo, style: izTexto(tamanho, c.cianoTinta, w: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _secao(
    IzCores c, {
    required bool semMiniaturas,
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
                  miniatura: semMiniaturas ? null : _miniaturas[e.motor],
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
                      color: dourada ? kIzDourado.withOpacity(0.16) : c.cianoSuave,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: izIcone(icone, 18, dourada ? kIzDouradoEscuro : c.ciano),
                  ),
                  const SizedBox(width: 13),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(titulo,
                          style: izTexto(19.2, c.texto, w: FontWeight.w800, ls: -0.5, lh: 23)),
                      const SizedBox(height: 2),
                      Text(subtitulo, style: izTexto(13.4, c.apagado, lh: 17)),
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
                        style: izTexto(12, c.texto2, w: FontWeight.w700, mono: true)),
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
                    izIcone('buscar', 15, c.fraco),
                    const SizedBox(width: 9),
                    Expanded(
                      child: TextField(
                        controller: busca,
                        maxLines: 1,
                        cursorColor: c.ciano,
                        style: izTexto(13.4, c.texto),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: 'Buscar por nome ou ID...',
                          hintStyle: izTexto(13.4, c.fraco),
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

  Widget _vazio(IzCores c,
      {required String icone, required String titulo, required String texto}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      child: Column(
        children: [
          izIcone(icone, 32, c.fraco),
          const SizedBox(height: 11),
          Text(titulo,
              textAlign: TextAlign.center, style: izTexto(16, c.texto, w: FontWeight.w800, ls: -0.3)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Text(texto, textAlign: TextAlign.center, style: izTexto(13.4, c.apagado, lh: 21.5)),
          ),
        ],
      ),
    );
  }
}

/// O selo "Em atendimento" do cartão: a Estação já tem aba aberta (amostra atendimentos-v1).
class _SeloEmAtendimento extends StatelessWidget {
  const _SeloEmAtendimento({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: const Color(0xEB047857),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration:
                const BoxDecoration(color: Color(0xFFA7F3D0), shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text('Em atendimento',
              style: izTexto(11.4, Colors.white, w: FontWeight.w700, lh: 14)),
        ],
      ),
    );
  }
}

/// O cartão de Estação: miniatura (ou o monitor), estrela, Conectar por cima, nome, ID e o pé.
class _CartaoDaEstacao extends StatefulWidget {
  final IzCores cores;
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
                        child: IzSobre(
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
                                izIcone('conectar', 16, c.cianoTinta),
                                const SizedBox(width: 8),
                                Text(widget.conectando ? 'Conectando…' : 'Conectar',
                                    style: izTexto(14, c.cianoTinta, w: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    // A Estação já tem aba aberta (amostra atendimentos-v1, item 2).
                    if (e.motor.isNotEmpty)
                      Positioned(
                        top: 10,
                        left: 10,
                        child: ValueListenableBuilder<Set<String>>(
                          valueListenable: izideskAbasAbertas,
                          builder: (context, abas, _) => izideskAbasDaEstacao(e.motor).isEmpty
                              ? const SizedBox.shrink()
                              : const _SeloEmAtendimento(),
                        ),
                      ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Tooltip(
                        message: e.favorita ? 'Desfavoritar' : 'Favoritar',
                        waitDuration: const Duration(milliseconds: 500),
                        child: IzSobre(
                          aoTocar: widget.aoFavoritar,
                          builder: (sobre) => Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: sobre ? const Color(0xCC0B1420) : const Color(0x990B1420),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: izIcone('estrela', 16,
                                e.favorita ? kIzDourado : const Color(0xFFE2E8F0),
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
                        style: izTexto(15, c.texto, w: FontWeight.w700, lh: 20)),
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
                            style: izTexto(13.4, c.texto2, w: FontWeight.w600, ls: 0.6, mono: true)),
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
                          style: izTexto(12, c.apagado)),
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

  Widget _semTela(IzCores c) {
    return Container(
      color: c.surf3,
      alignment: Alignment.center,
      child: izIcone('monitor', 30, c.fraco),
    );
  }

  Widget _miniBotao(IzCores c, String icone, String dica, VoidCallback aoTocar,
      {bool perigo = false}) {
    return Tooltip(
      message: dica,
      waitDuration: const Duration(milliseconds: 500),
      child: IzSobre(
        aoTocar: aoTocar,
        builder: (sobre) => Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sobre ? (perigo ? c.ruimSuave : c.surf3) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: izIcone(icone, 15, sobre ? (perigo ? c.ruim : c.texto) : c.apagado),
        ),
      ),
    );
  }
}
