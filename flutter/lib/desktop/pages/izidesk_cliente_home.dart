// IZIDESK — janela da edição Cliente (suporte rápido).
//
// Cópia da tela do IZIDESK 1.23 (ui/app.html do cliente antigo): mesmas medidas,
// cores e textos. A amostra aprovada está em docs/amostras/izidesk-cliente-v1.html.
// A janela tem 420 x 576 e desenha a própria barra de título.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

/// Versão do IZIDESK mostrada no rodapé (a linha 1.x é do programa antigo).
const String kIzideskVersao = '2.0';
const String _kPainel = 'dashboard.izitech.net.br';

// Cores da identidade (as mesmas da tela 1.23).
const Color _navy = Color(0xFF0F4C81);
const Color _ink = Color(0xFF0F172A);
const Color _ink2 = Color(0xFF475569);
const Color _borda = Color(0x1F0F172A);
const Color _verde = Color(0xFF16A34A);
const Color _verdeClaro = Color(0xFFE7F6EC);
const Color _verdeBorda = Color(0xFFBFE6C9);
const Color _vermelho = Color(0xFFE5484D);
const Color _ciano = Color(0xFF2AA8D8);

TextStyle _t(
  double tamanho, {
  FontWeight w = FontWeight.w400,
  Color c = _ink,
  double? lh,
  double ls = 0,
  bool tabular = false,
}) {
  return TextStyle(
    fontFamily: 'Segoe UI Variable Text',
    fontFamilyFallback: const ['Segoe UI'],
    fontSize: tamanho,
    fontWeight: w,
    color: c,
    height: lh == null ? null : lh / tamanho,
    letterSpacing: ls,
    decoration: TextDecoration.none,
    leadingDistribution: TextLeadingDistribution.even,
    fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
  );
}

// Ícones (os mesmos traços da tela 1.23).
const String _icMinimizar = '<line x1="5" y1="12" x2="19" y2="12"/>';
const String _icFechar =
    '<line x1="6" y1="6" x2="18" y2="18"/><line x1="18" y1="6" x2="6" y2="18"/>';
const String _icCopiar =
    '<rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>';
const String _icEscudo =
    '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/>';
const String _icLink =
    '<path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/>';
const String _icBaixar =
    '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="M7 10l5 5 5-5M12 15V3"/>';
const String _icCerto = '<path d="M20 6 9 17l-5-5"/>';
const String _icAlerta =
    '<path d="M12 9v4M12 17h.01"/><path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/>';

Widget _icone(String corpo, double tamanho, Color cor, {double traco = 2}) {
  return SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" '
    'fill="none" stroke="#000000" stroke-width="$traco" stroke-linecap="round" '
    'stroke-linejoin="round">$corpo</svg>',
    width: tamanho,
    height: tamanho,
    colorFilter: ColorFilter.mode(cor, BlendMode.srcIn),
  );
}

enum _Tipo { neutro, ok, ocupado, erro }

class _Aviso {
  final _Tipo tipo;
  final String texto;

  /// A segunda linha, menor (só no aviso da sessão de acesso remoto).
  final String? detalhe;
  const _Aviso(this.tipo, this.texto, {this.detalhe});
}

class _CoresDoAviso {
  final Color fundo;
  final Color borda;
  final Color ponto;
  final Color texto;
  const _CoresDoAviso(this.fundo, this.borda, this.ponto, this.texto);
}

_CoresDoAviso _coresDo(_Tipo tipo) {
  switch (tipo) {
    case _Tipo.ok:
      return const _CoresDoAviso(Color(0xFFF4F9F5), Color(0xFFDCEFE0),
          Color(0xFF16A34A), Color(0xFF1C7A3E));
    case _Tipo.ocupado:
      return const _CoresDoAviso(Color(0xFFEFF8FC), Color(0xFFCDE9F5),
          Color(0xFF2AA8D8), Color(0xFF0E6B93));
    case _Tipo.erro:
      return const _CoresDoAviso(Color(0xFFFDF1F1), Color(0xFFF6D5D5),
          Color(0xFFE5484D), Color(0xFFB42D31));
    case _Tipo.neutro:
      return const _CoresDoAviso(Color(0xFFFBF6EC), Color(0xFFF0E2C4),
          Color(0xFFF0A020), Color(0xFF8A6D1F));
  }
}

class IzideskClienteHome extends StatefulWidget {
  const IzideskClienteHome({Key? key}) : super(key: key);

  @override
  State<IzideskClienteHome> createState() => _IzideskClienteHomeState();
}

class _IzideskClienteHomeState extends State<IzideskClienteHome>
    with TickerProviderStateMixin {
  Timer? _relogio;
  int _tique = 0;

  String _id = '';
  bool _leuEstado = false;
  int _estadoDoServico = 0; // -1 sem conexão, 0 iniciando, 1 pronto
  // O que a Plataforma respondeu: '' iniciando, 'ok', 'sem-plataforma' ou 'atualizar'.
  String _plataforma = '';
  int _sessoes = 0;
  bool _instalado = false;
  // "atualizar": esta cópia é mais nova que o IZIDESK instalado (ela não atende; oferece Atualizar).
  String _copia = '';
  // O serviço do IZIDESK instalado: '' (não lido), 'rodando' ou 'parado'.
  String _servico = '';
  // Esta janela está numa sessão de acesso remoto e o IZIDESK instalado atende a tela principal:
  // a ID que ele gravou para as outras sessões (amostra aprovada repaginacao-v1, item 10), ou ''.
  String _idDeOutraSessao = '';
  // A pergunta antes de fechar com o suporte conectado.
  bool _confirmaFechar = false;

  bool _copiado = false;
  Timer? _copiadoTimer;

  // Instalação: '' (fechado), 'instalando', 'feito' ou 'erro'.
  String _fase = '';
  int _passo = 0;
  String _erro = '';
  // A janela do Windows está pedindo permissão (a pessoa precisa clicar em Sim), e a instalação
  // foi pedida pelo suporte, pelo Operador (amostra aprovada teste7-v1).
  bool _esperandoSim = false;
  bool _pedidoPeloSuporte = false;
  Timer? _passoTimer;
  Timer? _instalacaoTimer;

  late final AnimationController _pulso = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800));
  late final AnimationController _giro = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void initState() {
    super.initState();
    _instalado = bind.mainIsInstalled();
    // O anel que gira só anda durante a instalação (girando o tempo todo, gastava processador).
    _pulso.repeat();
    () async {
      final copia = await bind.mainGetCommon(key: 'izidesk-copia');
      if (mounted && copia != _copia) setState(() => _copia = copia);
    }();
    _relogio =
        Timer.periodic(const Duration(seconds: 1), (_) => _atualizar());
    _atualizar();
  }

  @override
  void dispose() {
    _relogio?.cancel();
    _copiadoTimer?.cancel();
    _passoTimer?.cancel();
    _instalacaoTimer?.cancel();
    _pulso.dispose();
    _giro.dispose();
    super.dispose();
  }

  Future<void> _atualizar() async {
    _tique++;
    // O técnico pediu a instalação pelo Operador (amostra teste7-v1): a janela acompanha, com o
    // mesmo cartão do botão Instalar. Também quando o cartão ainda mostra o "não deu" de antes
    // (a pessoa clicou em Não e o técnico pediu de novo).
    if ((_fase.isEmpty || _fase == 'erro') && !_instalado) {
      try {
        final estado = await bind.mainGetCommon(key: 'izidesk-install-state');
        if (mounted &&
            (_fase.isEmpty || _fase == 'erro') &&
            (estado == 'esperando-sim' || estado == 'running')) {
          _acompanharInstalacao();
        }
      } catch (_) {}
    }
    try {
      // A ID da tela é a da Estação na Plataforma (9 dígitos, em três grupos), a mesma
      // que o Console usa. A ID do motor fica só por dentro.
      final plataforma = await bind.mainGetOption(key: 'izidesk-plataforma');
      final cru = await bind.mainGetOption(key: 'izidesk-estacao-id');
      final id = plataforma == 'ok' && RegExp(r'^[0-9]{9}$').hasMatch(cru)
          ? '${cru.substring(0, 3)} ${cru.substring(3, 6)} ${cru.substring(6)}'
          : '';
      final estado = jsonDecode(await bind.mainGetConnectStatus())
          as Map<String, dynamic>;
      final n = (estado['status_num'] as int?) ?? -1;
      var sessoes = _sessoes;
      if (_tique % 2 == 0) {
        sessoes = int.tryParse(
                await bind.mainGetCommon(key: 'izidesk-session-count')) ??
            0;
      }
      // Instalado só vale com o serviço no ar; sem ele, volta o botão para reinstalar.
      var servico = _servico;
      if (_instalado &&
          _copia != 'atualizar' &&
          (_tique % 5 == 1 || servico.isEmpty)) {
        servico = await bind.mainGetCommon(key: 'izidesk-servico');
      }
      // Sem resposta do IZIDESK instalado, com o serviço no ar: se ele está atendendo outra
      // sessão (esta janela foi aberta numa sessão de acesso remoto), a ID vem do arquivo que ele
      // grava a cada minuto.
      var outra = _idDeOutraSessao;
      if (n == 1 && id.isNotEmpty) {
        outra = '';
      } else if (_instalado && servico == 'rodando' && _tique % 2 == 0) {
        outra = '';
        final partes =
            (await bind.mainGetCommon(key: 'izidesk-estacao-publica')).split('|');
        if (partes.length == 4) {
          final idade = int.tryParse(partes[2]) ?? 9999;
          final atendida = partes[1];
          if (idade <= 180 && atendida.isNotEmpty && atendida != '0' && atendida != partes[3]) {
            final cru = partes[0];
            outra = '${cru.substring(0, 3)} ${cru.substring(3, 6)} ${cru.substring(6)}';
          }
        }
      }
      if (!mounted) return;
      if (id != _id ||
          n != _estadoDoServico ||
          plataforma != _plataforma ||
          !_leuEstado ||
          sessoes != _sessoes ||
          servico != _servico ||
          outra != _idDeOutraSessao) {
        setState(() {
          _id = id;
          _estadoDoServico = n;
          _plataforma = plataforma;
          _leuEstado = true;
          _sessoes = sessoes;
          _servico = servico;
          _idDeOutraSessao = outra;
        });
      }
    } catch (_) {
      // Mantém o último estado; a próxima leitura corrige.
    }
  }

  /// O IZIDESK instalado, com o serviço de pé.
  bool get _instaladoNoAr =>
      _instalado && _copia != 'atualizar' && _servico != 'parado';

  _Aviso get _aviso {
    // Esta cópia é mais nova que a instalada: quem atende é a instalada, até atualizar.
    if (_copia == 'atualizar') {
      return const _Aviso(
          _Tipo.neutro, 'Há uma versão nova do IZIDESK. Clique em Atualizar.');
    }
    if (_instalado && _servico == 'parado') {
      return const _Aviso(
          _Tipo.erro, 'O serviço do IZIDESK está parado. Clique em Instalar.');
    }
    // Aberto numa sessão de acesso remoto: o IZIDESK atende a tela principal.
    if (_idDeOutraSessao.isNotEmpty) {
      return const _Aviso(_Tipo.ocupado, 'Atendendo a tela principal deste computador',
          detalhe: 'Você está numa sessão de acesso remoto. O suporte conecta pela ID acima.');
    }
    if (!_leuEstado || _estadoDoServico == 0) {
      return const _Aviso(_Tipo.neutro, 'Iniciando…');
    }
    // O Token deste programa não vale mais: a frase é a mesma do IZIDESK 1.23.
    if (_plataforma == 'atualizar') {
      return const _Aviso(_Tipo.erro,
          'Este instalador precisa ser atualizado. Avise o suporte.');
    }
    if (_estadoDoServico != 1 || _plataforma == 'sem-plataforma') {
      return const _Aviso(_Tipo.erro, 'Sem conexão com o Servidor');
    }
    // Conectado ao servidor de conexão, mas a Plataforma ainda não devolveu a ID.
    if (_plataforma != 'ok') {
      return const _Aviso(_Tipo.neutro, 'Iniciando…');
    }
    if (_sessoes > 0) {
      return const _Aviso(_Tipo.ok, 'Suporte Conectado');
    }
    return const _Aviso(_Tipo.ok, 'Pronto para Conexão');
  }

  void _copiar() {
    final id = _id.isNotEmpty ? _id : _idDeOutraSessao;
    if (id.isEmpty) return;
    Clipboard.setData(ClipboardData(text: id.replaceAll(' ', '')));
    _copiadoTimer?.cancel();
    setState(() => _copiado = true);
    _copiadoTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiado = false);
    });
  }

  void _abrirPainel() {
    launchUrl(Uri.parse('https://$_kPainel'));
  }

  void _instalar({bool soOServico = false}) {
    if (_fase == 'instalando') return;
    if (soOServico) {
      // O IZIDESK está instalado, mas o serviço não: recria só o serviço.
      bind.mainGetCommon(key: 'izidesk-reparar-servico');
    } else {
      bind.installInstallMe(
          options: ' startmenu desktopicon', path: bind.installInstallPath());
    }
    _acompanharInstalacao();
  }

  /// O cartão de instalação acompanha o andamento: esperando o Sim na janela do Windows (os passos
  /// não andam), instalando, instalado ou não deu. Serve ao botão Instalar e à instalação pedida
  /// pelo suporte.
  void _acompanharInstalacao() {
    setState(() {
      _fase = 'instalando';
      _passo = 0;
      _erro = '';
      _esperandoSim = false;
      _pedidoPeloSuporte = false;
    });
    () async {
      final origem = await bind.mainGetCommon(key: 'izidesk-install-origem');
      if (mounted && _fase == 'instalando') {
        setState(() => _pedidoPeloSuporte = origem == 'suporte');
      }
    }();
    _giro.repeat();
    _passoTimer?.cancel();
    _passoTimer = Timer.periodic(const Duration(milliseconds: 900), (t) {
      if (!mounted || _fase != 'instalando' || _passo >= 3) {
        t.cancel();
        return;
      }
      // Enquanto a janela do Windows pede permissão, nada está sendo instalado ainda.
      if (_esperandoSim) return;
      setState(() => _passo++);
    });
    _instalacaoTimer?.cancel();
    _instalacaoTimer =
        Timer.periodic(const Duration(milliseconds: 400), (t) async {
      final estado = await bind.mainGetCommon(key: 'izidesk-install-state');
      if (!mounted) {
        t.cancel();
        return;
      }
      // A faixa "Clique em Sim" e os passos parados são da instalação pedida pelo suporte; quem
      // instala pelo próprio botão vê o cartão de sempre.
      final esperando = estado == 'esperando-sim' && _pedidoPeloSuporte;
      if (esperando != _esperandoSim && _fase == 'instalando') {
        setState(() => _esperandoSim = esperando);
      }
      if (estado == 'done') {
        t.cancel();
        _passoTimer?.cancel();
        _giro.stop();
        setState(() {
          _passo = 3;
          _fase = 'feito';
          _esperandoSim = false;
        });
      } else if (estado == 'cancelled' || estado == 'error') {
        t.cancel();
        _passoTimer?.cancel();
        _giro.stop();
        setState(() {
          _fase = 'erro';
          _esperandoSim = false;
          _erro = estado == 'cancelled'
              ? 'Instalação cancelada (permissão negada).'
              : 'Erro ao instalar. Avise o suporte.';
        });
      }
    });
  }

  void _fecharInstalacao() {
    _passoTimer?.cancel();
    _instalacaoTimer?.cancel();
    _giro.stop();
    setState(() => _fase = '');
  }

  /// O X da janela. No IZIDESK portátil, fechar encerra o programa e derruba o atendimento:
  /// com o suporte conectado, pergunta antes. No instalado, o serviço continua; fecha direto.
  void _fechar() {
    if (!_instalado && _sessoes > 0) {
      setState(() => _confirmaFechar = true);
      return;
    }
    windowManager.close();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              _barraDeTitulo(),
              Expanded(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Image.asset(
                          'assets/izidesk_logo.png',
                          width: 256,
                          height: 87,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text('Permitir controle remoto',
                          style: _t(18,
                              w: FontWeight.w800, c: _navy, lh: 24, ls: 0.18)),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 36,
                        child: Text(
                          'Passe a ID abaixo ao seu suporte para que ele controle esta área de trabalho.',
                          maxLines: 2,
                          style: _t(13, c: _ink2, lh: 18),
                        ),
                      ),
                      const SizedBox(height: 24),
                      _cartaoDaId(),
                      const SizedBox(height: 16),
                      _selo(),
                      // O aviso de duas linhas (sessão de acesso remoto) ganha 16 px de altura;
                      // os espaços em volta cedem o mesmo tanto, e a janela não muda.
                      SizedBox(height: _aviso.detalhe == null ? 24 : 16),
                      _avisoDeEstado(),
                      SizedBox(height: _aviso.detalhe == null ? 16 : 8),
                      _rodape(),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_fase.isNotEmpty) Positioned.fill(child: _cartaoDeInstalacao()),
          if (_confirmaFechar && _fase.isEmpty)
            Positioned.fill(child: _veu(_perguntaDeFechar())),
        ],
      ),
    );
  }

  Widget _barraDeTitulo() {
    return Container(
      height: 44,
      padding: const EdgeInsets.only(left: 16, right: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _borda, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => windowManager.startDragging(),
              child: SizedBox(
                height: 43,
                child: Row(
                  children: [
                    Image.asset(
                      'assets/izidesk_symbol.webp',
                      width: 20,
                      height: 20,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                    const SizedBox(width: 9),
                    Text('IZIDESK',
                        style:
                            _t(14, w: FontWeight.w800, c: _navy, ls: 0.28)),
                  ],
                ),
              ),
            ),
          ),
          _Sobre(
            onTap: () => windowManager.minimize(),
            builder: (sobre) => Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sobre ? const Color(0xFFEEF2F7) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: _icone(_icMinimizar, 15, _ink2),
            ),
          ),
          const SizedBox(width: 2),
          _Sobre(
            onTap: _fechar,
            builder: (sobre) => Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sobre ? const Color(0xFFFDECEC) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: _icone(_icFechar, 15, sobre ? _vermelho : _ink2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cartaoDaId() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      decoration: BoxDecoration(
        border: Border.all(color: _borda, width: 1),
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFBFDFF), Color(0xFFF4F9FD)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('SUA ID',
              style: _t(11, w: FontWeight.w700, c: _ink2, lh: 15, ls: 1.76)),
          const SizedBox(height: 8),
          Row(
            children: [
              // A ID diminui sozinha até caber ao lado do Copiar (10 dígitos).
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _id.isNotEmpty
                          ? _id
                          : (_idDeOutraSessao.isNotEmpty ? _idDeOutraSessao : '— — —'),
                      maxLines: 1,
                      softWrap: false,
                      style: _t(38,
                          w: FontWeight.w800,
                          c: _navy,
                          lh: 38,
                          ls: 0.76,
                          tabular: true),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _Sobre(
                onTap: _copiar,
                builder: (sobre) {
                  final cor = _copiado ? _verde : _navy;
                  return Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: _copiado
                          ? _verdeClaro
                          : (sobre ? const Color(0xFFEEF6FC) : Colors.white),
                      border: Border.all(
                        color: _copiado
                            ? _verdeBorda
                            : (sobre ? const Color(0x590F4C81) : _borda),
                        width: 1,
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _icone(_icCopiar, 15, cor),
                        const SizedBox(width: 7),
                        Text(_copiado ? 'Copiado' : 'Copiar',
                            style: _t(13, w: FontWeight.w600, c: cor)),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _selo() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _borda, width: 1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _verdeClaro,
              borderRadius: BorderRadius.circular(10),
            ),
            child: _icone(_icEscudo, 20, _verde),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Conexão Autenticada por Token',
                    maxLines: 1,
                    style: _t(13.5, w: FontWeight.w700, c: _navy, lh: 18)),
                const SizedBox(height: 2),
                Text('Você não precisa informar nenhuma senha.',
                    maxLines: 1, style: _t(12, c: _ink2, lh: 16)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _avisoDeEstado() {
    final aviso = _aviso;
    final cores = _coresDo(aviso.tipo);
    final pulsa = aviso.tipo == _Tipo.ok || aviso.tipo == _Tipo.neutro;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: aviso.detalhe == null ? 44 : 60,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: cores.fundo,
        border: Border.all(color: cores.borda, width: 1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 10,
            height: 10,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (pulsa)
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
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                  color: cores.ponto, shape: BoxShape.circle),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                      color: cores.ponto, shape: BoxShape.circle),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            // Duas linhas: só a frase do programa vencido precisa da segunda.
            child: aviso.detalhe == null
                ? Text(aviso.texto,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _t(13.5, w: FontWeight.w600, c: cores.texto, lh: 18))
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aviso.texto,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(13.5, w: FontWeight.w700, c: cores.texto, lh: 18)),
                      Text(aviso.detalhe!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _t(11.6, c: const Color(0xFF2F6F8C), lh: 15)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _rodape() {
    return SizedBox(
      height: 38,
      child: Row(
        children: [
          _Sobre(
            onTap: _abrirPainel,
            builder: (sobre) {
              final cor = sobre ? _ciano : _navy;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _icone(_icLink, 14, cor),
                  const SizedBox(width: 6),
                  Text(_kPainel, style: _t(12.5, w: FontWeight.w600, c: cor)),
                ],
              );
            },
          ),
          const SizedBox(width: 8),
          Text('·', style: _t(11.5, c: const Color(0xFFCBD5E1))),
          const SizedBox(width: 7),
          Text('v$kIzideskVersao',
              style: _t(11.5, c: const Color(0xFF94A3B8), tabular: true)),
          const Spacer(),
          if (_instaladoNoAr)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 14),
              decoration: BoxDecoration(
                color: _verdeClaro,
                border: Border.all(color: _verdeBorda, width: 1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _icone(_icCerto, 13, _verde, traco: 3),
                  const SizedBox(width: 7),
                  Text('Instalado',
                      style: _t(12.5, w: FontWeight.w700, c: _verde)),
                ],
              ),
            )
          else
            _Sobre(
              onTap: () =>
                  _instalar(soOServico: _instalado && _copia != 'atualizar'),
              builder: (sobre) => Transform.translate(
                offset: Offset(0, sobre ? -1 : 0),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: sobre
                          ? const [Color(0xFF1669AD), Color(0xFF12568F)]
                          : const [Color(0xFF1461A0), Color(0xFF0F4C81)],
                    ),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x590F4C81),
                          blurRadius: 18,
                          offset: Offset(0, 8)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _icone(_icBaixar, 15, Colors.white, traco: 2.2),
                      const SizedBox(width: 8),
                      Text(_copia == 'atualizar' ? 'Atualizar' : 'Instalar',
                          style:
                              _t(13, w: FontWeight.w700, c: Colors.white)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── cartão de instalação (o mesmo da tela 1.23) ──

  Widget _cartaoDeInstalacao() {
    Widget conteudo;
    if (_fase == 'feito') {
      conteudo = _instalacaoConcluida();
    } else if (_fase == 'erro') {
      conteudo = _instalacaoComErro();
    } else {
      conteudo = _instalacaoEmAndamento();
    }
    return _veu(conteudo);
  }

  /// O véu escuro com o cartão branco no meio (instalação e pergunta de fechar).
  Widget _veu(Widget conteudo) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
        child: Container(
          color: const Color(0x9E06111D),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(20),
          child: Container(
            width: 320,
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFFFFF), Color(0xFFF6FBFF)],
              ),
              border: Border.all(color: _borda, width: 1),
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x80000000),
                    blurRadius: 70,
                    offset: Offset(0, 28)),
              ],
            ),
            child: conteudo,
          ),
        ),
      ),
    );
  }

  Widget _instalacaoEmAndamento() {
    final double cheio = _esperandoSim
        ? 0.08
        : (_passo < 3 ? (18 + ((_passo + 1) / 3 * 72).round()) / 100 : 0.9);
    const passos = [
      'Copiando para Arquivos de Programas',
      'Configurando o acesso em segundo plano',
      'Configurando a inicialização automática',
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/izidesk_symbol.webp',
            width: 52,
            height: 52,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high),
        const SizedBox(height: 12),
        Text('Instalando o IZIDESK',
            style: _t(16, w: FontWeight.w800, c: _navy)),
        const SizedBox(height: 4),
        Text(
            _pedidoPeloSuporte
                ? 'O seu suporte pediu a instalação. O atendimento volta sozinho em seguida.'
                : 'Deixando tudo pronto para o suporte remoto.',
            textAlign: TextAlign.center,
            style: _t(12.5, c: _ink2, lh: 17)),
        // A janela do Windows pedindo permissão (amostra teste7-v1).
        if (_esperandoSim) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFBF6EC),
              border: Border.all(color: const Color(0xFFF0E2C4), width: 1),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: _icone(_icEscudo, 16, const Color(0xFF8A6D1F)),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: 'Clique em '),
                      TextSpan(
                          text: 'Sim',
                          style: _t(12.5,
                              w: FontWeight.w800, c: const Color(0xFF8A6D1F), lh: 17)),
                      const TextSpan(text: ' na janela do Windows para continuar.'),
                    ]),
                    style: _t(12.5, w: FontWeight.w600, c: const Color(0xFF8A6D1F), lh: 17),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: Container(
            height: 7,
            color: const Color(0xFFE8EEF5),
            alignment: Alignment.centerLeft,
            child: AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 800),
              curve: Curves.ease,
              alignment: Alignment.centerLeft,
              widthFactor: cheio,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: const LinearGradient(colors: [_navy, _ciano]),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        for (var i = 0; i < passos.length; i++) ...[
          if (i > 0) const SizedBox(height: 11),
          _passoDaInstalacao(
              passos[i], !_esperandoSim && i < _passo, !_esperandoSim && i == _passo),
        ],
      ],
    );
  }

  Widget _passoDaInstalacao(String texto, bool feito, bool rodando) {
    Widget marca;
    if (feito) {
      marca = Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration:
            const BoxDecoration(color: _verde, shape: BoxShape.circle),
        child: _icone(_icCerto, 12, Colors.white, traco: 4),
      );
    } else if (rodando) {
      marca = RotationTransition(
        turns: _giro,
        child: const SizedBox(
          width: 22,
          height: 22,
          child: CustomPaint(painter: _ArcoGirando()),
        ),
      );
    } else {
      marca = Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFCBD5E1), width: 2),
        ),
      );
    }
    final ativo = feito || rodando;
    return Row(
      children: [
        marca,
        const SizedBox(width: 11),
        Expanded(
          child: Text(texto,
              style: _t(12.5,
                  w: ativo ? FontWeight.w600 : FontWeight.w400,
                  c: ativo ? _navy : const Color(0xFF94A3B8))),
        ),
      ],
    );
  }

  Widget _instalacaoConcluida() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF22C55E), Color(0xFF16A34A)],
              ),
              boxShadow: [
                BoxShadow(
                    color: Color(0x6616A34A),
                    blurRadius: 24,
                    offset: Offset(0, 10)),
              ],
            ),
            child: _icone(_icCerto, 30, Colors.white, traco: 3),
          ),
          const SizedBox(height: 10),
          Text('Instalado com sucesso',
              style: _t(15, w: FontWeight.w700, c: _navy)),
          const SizedBox(height: 10),
          Text('Abrindo a versão instalada…', style: _t(12, c: _ink2)),
        ],
      ),
    );
  }

  /// Amostra aprovada (suporte-conectado-v1): "O suporte está conectado".
  Widget _perguntaDeFechar() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
              color: Color(0xFFFDECEC), shape: BoxShape.circle),
          child: _icone(_icAlerta, 24, const Color(0xFFD93D43), traco: 2.2),
        ),
        const SizedBox(height: 12),
        Text('O suporte está conectado',
            style: _t(16, w: FontWeight.w800, c: _navy)),
        const SizedBox(height: 4),
        Text(
            'Se fechar o IZIDESK agora, o atendimento é encerrado e o técnico deixa de ver este computador.',
            textAlign: TextAlign.center,
            style: _t(12.5, c: _ink2, lh: 17)),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _Sobre(
                onTap: () => setState(() => _confirmaFechar = false),
                builder: (sobre) => Container(
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sobre ? const Color(0xFFEEF6FC) : Colors.white,
                    border: Border.all(color: _borda, width: 1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('Cancelar',
                      style: _t(13, w: FontWeight.w700, c: _navy)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Sobre(
                onTap: () => windowManager.close(),
                builder: (sobre) => Container(
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: sobre
                          ? const [Color(0xFFEF6A6E), Color(0xFFDE474D)]
                          : const [Color(0xFFEC5A5F), Color(0xFFD93D43)],
                    ),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x47D93D43),
                          blurRadius: 18,
                          offset: Offset(0, 8)),
                    ],
                  ),
                  child: Text('Encerrar e fechar',
                      style: _t(13, w: FontWeight.w700, c: Colors.white)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _instalacaoComErro() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
                color: Color(0xFFFDECEC), shape: BoxShape.circle),
            child: _icone(_icAlerta, 26, _vermelho, traco: 2.4),
          ),
          const SizedBox(height: 8),
          Text('Não foi possível instalar',
              style: _t(14, w: FontWeight.w700, c: _navy)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(_erro,
                textAlign: TextAlign.center, style: _t(12, c: _ink2)),
          ),
          const SizedBox(height: 16),
          _Sobre(
            onTap: _fecharInstalacao,
            builder: (sobre) => Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sobre ? const Color(0xFFEEF6FC) : Colors.white,
                border: Border.all(color: _borda, width: 1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Fechar',
                      style: _t(12.5, w: FontWeight.w600, c: _navy)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Área clicável que sabe quando o ponteiro está em cima (para o realce).
class _Sobre extends StatefulWidget {
  final VoidCallback onTap;
  final Widget Function(bool sobre) builder;
  const _Sobre({Key? key, required this.onTap, required this.builder})
      : super(key: key);

  @override
  State<_Sobre> createState() => _SobreState();
}

class _SobreState extends State<_Sobre> {
  bool _sobre = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _sobre = true),
      onExit: (_) => setState(() => _sobre = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.builder(_sobre),
      ),
    );
  }
}

/// O anel do passo em andamento: um arco ciano girando (três quartos de volta).
class _ArcoGirando extends CustomPainter {
  const _ArcoGirando();

  @override
  void paint(Canvas canvas, Size size) {
    final tinta = Paint()
      ..color = _ciano
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final area = Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);
    canvas.drawArc(area, 0, math.pi * 1.5, false, tinta);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
