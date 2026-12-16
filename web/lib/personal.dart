// Personal / Cajeros (solo dueño): misma lógica y mismos datos que la web.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';
import 'theme.dart';
import 'ui.dart';

const _cupos = {1: 1, 2: 2, 3: 3, 4: 10}; // trabajadores por plan
const _raiz = 'projects/solperu/databases/(default)/documents';
const _auth = 'https://identitytoolkit.googleapis.com/v1/accounts';

class PersonalCard extends StatefulWidget {
  final String refresh;
  const PersonalCard({super.key, required this.refresh});
  @override
  State<PersonalCard> createState() => _PersonalCardState();
}

class _PersonalCardState extends State<PersonalCard> {
  String negocio = '', idToken = '', codigo = '';
  int cupos = 1;
  List<Map<String, String>> lista = [];
  bool busy = true;

  @override
  void initState() {
    super.initState();
    _run(_cargar);
  }

  Future<void> _run(Future<void> Function() tarea) async {
    setState(() => busy = true);
    try {
      await tarea();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<Map<String, dynamic>> _json(Future<http.Response> pedido, {bool vacio = false}) async {
    final r = await pedido.timeout(const Duration(seconds: 20));
    if (vacio && r.statusCode == 404) return {};
    if (r.statusCode != 200) throw 'No se pudo completar (${r.statusCode})';
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Map<String, String> get _h => {'Authorization': 'Bearer $idToken', 'Content-Type': 'application/json'};

  Map<String, dynamic> _plano(Map<String, dynamic> d) => ((d['fields'] ?? <String, dynamic>{}) as Map<String, dynamic>)
      .map((k, v) => MapEntry(k, (v as Map).values.first));

  Future<Map<String, dynamic>> _leer(String ruta) async =>
      _plano(await _json(http.get(Uri.parse('$kDocs/$ruta'), headers: _h), vacio: true));

  Future<void> _commit(List<Map<String, dynamic>> writes) =>
      _json(http.post(Uri.parse('$kDocs:commit'), headers: _h, body: jsonEncode({'writes': writes})));

  Future<void> _cargar() async {
    negocio = (await SharedPreferences.getInstance()).getString('negocio') ?? '';
    final t = await _json(http.post(Uri.parse('https://securetoken.googleapis.com/v1/token?key=$kApiKey'),
        body: {'grant_type': 'refresh_token', 'refresh_token': widget.refresh}));
    idToken = t['id_token'] as String;
    final tienda = await _leer('negocios/$negocio');
    codigo = '${tienda['codigo_tienda']}';
    cupos = _cupos[int.tryParse('${tienda['plan_id']}')] ?? 1;
    final r = await _json(http.get(Uri.parse('$kDocs/negocios/$negocio/empleados?pageSize=50'), headers: _h));
    lista = [
      for (final d in (r['documents'] ?? []) as List)
        {..._plano(d).map((k, v) => MapEntry(k, '$v')), 'id': (d['name'] as String).split('/').last}
    ];
  }

  Future<void> _crear(String nombre, String dni, String pin) async {
    if (nombre.length < 3) throw 'Ingresa el nombre completo';
    if (dni.length != 8) throw 'El DNI debe tener 8 dígitos';
    if (pin.length != 4) throw 'El PIN debe tener 4 dígitos';
    await _cargar();
    if (lista.length >= cupos) throw 'Tu plan permite $cupos trabajador(es)';
    if (lista.any((e) => e['dni'] == dni)) throw 'Ya existe un trabajador con ese DNI';

    final previo = await _leer('accesos/${codigo}_$dni');
    final version = (int.tryParse('${previo['v']}') ?? 0) + 1;
    final cuenta = await _json(http.post(Uri.parse('$_auth:signUp?key=$kApiKey'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': '${codigo.toLowerCase()}.$dni.$version@emp.solperu.app',
          'password': 'pin-$pin-${codigo.toLowerCase()}',
          'returnSecureToken': true,
        })));
    final uid = cuenta['localId'] as String;
    Map<String, dynamic> s(String v) => {'stringValue': v};
    Map<String, dynamic> doc(String ruta, Map<String, dynamic> campos) =>
        {'update': {'name': '$_raiz/$ruta', 'fields': campos}};
    try {
      await _commit([
        doc('accesos/${codigo}_$dni', {'v': {'integerValue': '$version'}}),
        doc('negocios/$negocio/empleados/$uid', {
          'negocio_id': s(negocio),
          'nombre_completo': s(nombre),
          'dni': s(dni),
          'pin': s(pin),
          'activo': {'booleanValue': true},
          'creado_en': s(DateTime.now().toUtc().toIso8601String()),
        }),
        doc('users/$uid', {'rol': s('emp'), 'negocioId': s(negocio), 'codigo': s(codigo)}),
      ]);
    } catch (_) {
      // Si no se guardó, se elimina la cuenta recién creada.
      await http.post(Uri.parse('$_auth:delete?key=$kApiKey'),
          headers: {'Content-Type': 'application/json'}, body: jsonEncode({'idToken': cuenta['idToken']}));
      rethrow;
    }
    await _cargar();
  }

  Future<void> _nuevo() async {
    final nombre = TextEditingController(), dni = TextEditingController(), pin = TextEditingController();
    Widget campo(TextEditingController c, String texto, [int? largo]) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: c,
            maxLength: largo,
            keyboardType: largo == null ? TextInputType.name : TextInputType.number,
            textCapitalization: largo == null ? TextCapitalization.words : TextCapitalization.none,
            inputFormatters: largo == null ? null : [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: texto, counterText: '', border: const OutlineInputBorder()),
          ),
        );
    // Claro: fondo blanco con borde verde. Oscuro: fondo verde con negro.
    final oscuro = isDark(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => Theme(
        data: buildTheme(oscuro ? Brightness.dark : Brightness.light),
        child: Builder(
          // Dialog ya se ajusta al teclado; el ancho se limita para tablets y horizontal.
          builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            clipBehavior: Clip.antiAlias,
            backgroundColor: oscuro ? null : Colors.white,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
                side: BorderSide(color: oscuro ? kNeon.withOpacity(.55) : kGreen, width: oscuro ? 1 : 1.5)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Ink(
                decoration: oscuro ? const BoxDecoration(gradient: kHero) : const BoxDecoration(color: Colors.white),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Habilitar Trabajador',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 16),
                        campo(nombre, 'Nombre completo del cajero'),
                        campo(dni, 'DNI (8 dígitos)', 8),
                        campo(pin, 'PIN secreto (4 dígitos)', 4),
                        Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Crear')),
                        ]),
                      ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (ok == true) await _run(() => _crear(nombre.text.trim(), dni.text, pin.text));
  }

  Future<void> _quitar(Map<String, String> e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Quitar a ${e['nombre_completo']}?'),
        content: const Text('Ya no podrá ingresar a tu tienda.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitar')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await _commit([
        {'delete': '$_raiz/negocios/$negocio/empleados/${e['id']}'},
        {'delete': '$_raiz/users/${e['id']}'},
      ]);
      await _cargar();
    });
  }

  void _enviar(Map<String, String> e) {
    final texto = 'Acceso a la caja\nCódigo: $codigo\nDNI: ${e['dni']}\nPIN: ${e['pin']}\n'
        'https://solperu.web.app/#/terminal';
    launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(texto)}'),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: buildTheme(Brightness.dark), // textos claros sobre el fondo verde con negro
        child: Card(
          margin: const EdgeInsets.only(top: 16),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(gradient: kHero),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // Wrap: en pantallas angostas el botón baja de línea en vez de aplastarse.
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Personal / Cajeros',
                            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                        Text('${lista.length} / $cupos cupos utilizados',
                            style: const TextStyle(color: Colors.white70)),
                      ]),
                      FilledButton(
                          onPressed: busy || codigo.isEmpty || lista.length >= cupos ? null : _nuevo,
                          child: const Text('+ Nuevo')),
                    ]),
                if (busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                for (final e in lista)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${e['nombre_completo']}',
                                style: const TextStyle(color: Colors.white, fontSize: 16)),
                            Text('DNI: ${e['dni']}', style: const TextStyle(color: Colors.white70)),
                          ]),
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            TextButton(onPressed: busy ? null : () => _enviar(e), child: const Text('Enviar')),
                            TextButton(
                                onPressed: busy ? null : () => _quitar(e),
                                child: const Text('Quitar', style: TextStyle(color: Colors.redAccent))),
                          ]),
                        ]),
                  ),
              ]),
            ),
          ),
        ),
      );
}
