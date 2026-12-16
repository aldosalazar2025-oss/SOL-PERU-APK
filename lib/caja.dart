// Inicio del cajero: cobros recibidos en la tienda. Solo lectura (se eliminan desde la web).
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'native.dart';
import 'theme.dart';

class CajaTab extends StatefulWidget {
  final Session session;
  const CajaTab({super.key, required this.session});
  @override
  State<CajaTab> createState() => _CajaTabState();
}

class _CajaTabState extends State<CajaTab> with WidgetsBindingObserver {
  List<Map<String, String>> pagos = [];
  String idToken = '', filtro = '', busca = '', error = '';
  DateTime tokenDe = DateTime(0), completa = DateTime(0);
  Timer? timer;
  bool ocupado = false, listo = false, pantalla = false, autoOk = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _revisarAutoinicio();
    _cargar(todo: true);
    _iniciarPantalla();
    _pedirSegundoPlano();
    // Cada 10 s pide solo lo nuevo, para cuidar el límite del plan gratuito.
    timer = Timer.periodic(const Duration(seconds: 10), (_) {
      final estado = WidgetsBinding.instance.lifecycleState;
      if (estado == null || estado == AppLifecycleState.resumed) _cargar();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    Native.keepScreenOn(false);
    super.dispose();
  }

  // Al volver de los ajustes del celular se vuelve a comprobar el permiso.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _revisarAutoinicio();
  }

  Future<void> _revisarAutoinicio() async {
    try {
      final ok = await Native.autostartAllowed();
      if (mounted && ok != autoOk) setState(() => autoOk = ok);
    } catch (_) {}
  }

  // Sin esta excepción de batería, Android corta la conexión con la pantalla apagada.
  Future<void> _pedirSegundoPlano() async {
    if (!await Native.batteryIgnored()) await Native.requestBatteryExemption();
  }

  Future<void> _iniciarPantalla() async {
    final on = await Native.getFlag('screen_on');
    await Native.keepScreenOn(on);
    if (mounted) setState(() => pantalla = on);
  }

  Future<void> _cambiarPantalla(bool on) async {
    setState(() => pantalla = on);
    await Native.setFlag('screen_on', on);
    await Native.keepScreenOn(on);
  }

  Future<void> _cargar({bool todo = false}) async {
    if (ocupado) return;
    ocupado = true;
    try {
      final ahora = DateTime.now();
      // La lista completa se renueva cada 5 min: así desaparece lo eliminado en la web.
      todo = todo || pagos.isEmpty && !listo || ahora.difference(completa).inMinutes >= 5;
      if (ahora.difference(tokenDe).inMinutes >= 45) {
        final t = await http.post(Uri.parse('https://securetoken.googleapis.com/v1/token?key=$kApiKey'),
            body: {'grant_type': 'refresh_token', 'refresh_token': widget.session.token});
        if (t.statusCode != 200) throw 'sesión';
        idToken = jsonDecode(t.body)['id_token'] as String;
        tokenDe = ahora;
      }
      final negocio = (await SharedPreferences.getInstance()).getString('negocio') ?? '';
      final consulta = <String, dynamic>{
        'from': [{'collectionId': 'pagos'}],
        'orderBy': [{'field': {'fieldPath': 'fecha_hora'}, 'direction': 'DESCENDING'}],
        'limit': 30,
      };
      if (!todo && pagos.isNotEmpty) {
        consulta['where'] = {'fieldFilter': {'field': {'fieldPath': 'fecha_hora'}, 'op': 'GREATER_THAN',
          'value': {'stringValue': pagos.first['fecha_hora']}}};
      }
      final r = await http.post(Uri.parse('$kDocs/negocios/$negocio:runQuery'),
          headers: {'Authorization': 'Bearer $idToken', 'Content-Type': 'application/json'},
          body: jsonEncode({'structuredQuery': consulta})).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw '${r.statusCode}';
      final nuevos = <Map<String, String>>[
        for (final fila in jsonDecode(r.body) as List)
          if (fila['document'] != null)
            {
              ...((fila['document']['fields'] ?? <String, dynamic>{}) as Map<String, dynamic>)
                  .map((k, v) => MapEntry(k, '${(v as Map).values.first}')),
              '_id': '${fila['document']['name']}'.split('/').last,
            }
      ];
      if (todo) completa = ahora;
      // Sin repetidos: un mismo pago nunca aparece dos veces en la lista.
      final vistos = <String>{};
      pagos = [
        for (final x in (todo ? nuevos : [...nuevos, ...pagos]))
          if (vistos.add(_clave(x))) x
      ].take(30).toList();
      listo = true;
      error = '';
    } catch (_) {
      error = 'Sin conexión o acceso pausado. Desliza para reintentar.';
      tokenDe = DateTime(0);
    } finally {
      ocupado = false;
      if (mounted) setState(() {});
    }
  }

  // Identificador único del pago (el id del documento en Firestore).
  String _clave(Map<String, String> p) =>
      p['_id'] ?? '${p['fecha_hora']}|${p['codigo_aprobacion']}|${p['emisor']}|${p['monto']}';

  String _monto(Map<String, String> p) => '+ S/ ${(double.tryParse(p['monto'] ?? '') ?? 0).toStringAsFixed(2)}';

  String _detalle(Map<String, String> p) {
    final f = DateTime.tryParse(p['fecha_hora'] ?? '')?.toLocal();
    String d(int n) => n.toString().padLeft(2, '0');
    final hora = f == null ? '' : ' • ${d(f.day)}/${d(f.month)} ${d(f.hour)}:${d(f.minute)}';
    return '${p['billetera']} • ${p['codigo_aprobacion']}$hora';
  }

  // Tarjeta con fondo verde y negro.
  Widget _oscura({required EdgeInsetsGeometry margin, required Widget child}) => Card(
        margin: margin,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20), side: BorderSide(color: kNeon.withOpacity(.55))),
        child: Ink(decoration: const BoxDecoration(gradient: kHero), child: child),
      );

  @override
  Widget build(BuildContext context) {
    const verde = kNeon; // resalta sobre el fondo oscuro
    final visibles = pagos.where((p) =>
        (filtro.isEmpty || p['billetera'] == filtro) &&
        '${p['emisor']} ${p['monto']} ${p['codigo_aprobacion']}'.toLowerCase().contains(busca)).toList();
    // El nombre y el interruptor se esconden al deslizar; en cuanto se ven los tres últimos pagos,
    // lo de arriba queda fijo y solo se desliza la lista de pagos.
    return NestedScrollView(
      headerSliverBuilder: (_, __) => [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(widget.session.store, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mantener pantalla encendida'),
              value: pantalla,
              onChanged: _cambiarPantalla,
            ),
            ]),
          ),
        ),
      ],
      body: Column(children: [
      ConstrainedBox(
        // En pantallas pequeñas la parte fija nunca ocupa más de la mitad.
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .45),
        child: SingleChildScrollView(
          primary: false, // la lista de pagos es la que se coordina con el deslizado de arriba
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Solo aparece mientras el permiso no esté activado.
        if (!autoOk)
          TextButton.icon(
            onPressed: Native.openAutostart,
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Permitir inicio en segundo plano'),
          ),
        if (error.isNotEmpty) Text(error, style: const TextStyle(color: Colors.red)),
        if (pagos.isNotEmpty)
          _oscura(
            margin: const EdgeInsets.symmetric(vertical: 12),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('ÚLTIMO PAGO',
                    textAlign: TextAlign.center, style: TextStyle(color: verde, fontWeight: FontWeight.w800)),
                FittedBox(
                    fit: BoxFit.scaleDown, // montos largos se reducen sin cortarse
                    child: Text(_monto(pagos.first),
                        style: const TextStyle(color: verde, fontSize: 40, fontWeight: FontWeight.w900))),
                Text('${pagos.first['emisor']}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                Text(_detalle(pagos.first),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              ]),
            ),
          ),
        TextField(
          onChanged: (v) => setState(() => busca = v.toLowerCase()),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar cliente, monto o código'),
        ),
        Wrap(spacing: 8, children: [
          for (final f in const [['', 'Todos'], ['YAPE', 'Yape'], ['PLIN', 'Plin'], ['BANCO', 'Bancos']])
            ChoiceChip(
              label: Text(f[1]),
              selected: filtro == f[0],
              onSelected: (_) => setState(() => filtro = f[0]),
              // Fondo oscuro; el filtro elegido resalta en verde.
              color: WidgetStateProperty.resolveWith(
                  (estados) => estados.contains(WidgetState.selected) ? kGreen : kInk2),
              labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
              checkmarkColor: Colors.white,
              side: BorderSide(color: kNeon.withOpacity(.55)),
            ),
        ]),
          ]),
        ),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => _cargar(todo: true),
          child: ListView(
              primary: true,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
        if (!listo && error.isEmpty) const LinearProgressIndicator(),
        if (listo && visibles.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Aún no hay pagos.'))),
        for (final p in visibles)
          // Al deslizar, la tarjeta que se corta por arriba o por abajo se desvanece y se encoge;
          // al entrar, aparece creciendo suavemente (en vez de verse cortada).
          _EfectoBorde(
            key: ValueKey(_clave(p)),
            child: _oscura(
              margin: const EdgeInsets.only(top: 8),
              child: ListTile(
                textColor: Colors.white,
                title: Text('${p['emisor']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(_detalle(p), style: const TextStyle(color: Colors.white70)),
                trailing: Text(_monto(p),
                    style: const TextStyle(color: verde, fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
              ]),
        ),
      ),
    ]),
    );
  }
}

/// Anima su hijo según cuánto se ve dentro de la lista que lo contiene.
/// Visible >= 60 %: normal. Entre 60 % y 25 %: se desvanece y se encoge hacia el borde.
/// Menos de 25 %: invisible. Al deslizar de vuelta hace la animación inversa (entrada).
/// La medición se hace después de dibujar y protegida: si algo falla, la tarjeta se ve normal.
class _EfectoBorde extends StatefulWidget {
  final Widget child;
  const _EfectoBorde({super.key, required this.child});
  @override
  State<_EfectoBorde> createState() => _EfectoBordeState();
}

class _EfectoBordeState extends State<_EfectoBorde> {
  ScrollPosition? _pos;
  double _op = 1, _esc = 1, _al = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pos?.removeListener(_medir);
    _pos = Scrollable.maybeOf(context)?.position;
    _pos?.addListener(_medir);
  }

  @override
  void dispose() {
    _pos?.removeListener(_medir);
    super.dispose();
  }

  void _medir() {
    if (!mounted) return;
    double op = 1, esc = 1, al = 0;
    try {
      final caja = context.findRenderObject();
      final vista = Scrollable.maybeOf(context)?.context.findRenderObject();
      if (caja is RenderBox && vista is RenderBox && caja.attached && vista.attached && caja.hasSize && vista.hasSize) {
        final arriba = caja.localToGlobal(Offset.zero, ancestor: vista).dy;
        final alto = caja.size.height;
        if (alto > 0 && arriba.isFinite) {
          final visible = ((math.min(arriba + alto, vista.size.height) - math.max(arriba, 0)) / alto);
          if (visible.isFinite) {
            final t = ((visible.clamp(0.0, 1.0) - .25) / .35).clamp(0.0, 1.0);
            op = Curves.easeOut.transform(t);
            esc = .9 + .1 * t;
            al = arriba < 0 ? -1 : 1; // se encoge hacia el borde por el que sale/entra
          }
        }
      }
    } catch (_) {
      op = 1; esc = 1; al = 0;
    }
    if ((op - _op).abs() > .01 || (esc - _esc).abs() > .001 || al != _al) {
      setState(() { _op = op; _esc = esc; _al = al; });
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _medir());
    return Opacity(
      opacity: _op.clamp(0.0, 1.0),
      child: Transform.scale(
        scale: _esc,
        alignment: Alignment(0, _al),
        child: widget.child,
      ),
    );
  }
}
