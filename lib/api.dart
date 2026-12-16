import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'native.dart';

/// Cambia esto por la URL real de tu backend.
const kAppName = 'SolPerú';
const kAppVersion = '2.0.6'; // mantener igual que pubspec.yaml
const kDeveloper = 'Grupo Salazar';
const kApiKey = 'AIzaSyBUx5J1AJi_cXFRRTgC5ze0LTdcOGD8RyM'; // clave web (pública) de Firebase
const kDocs = 'https://firestore.googleapis.com/v1/projects/solperu/databases/(default)/documents';

class Session {
  final String token, role, store;
  Session(this.token, this.role, this.store);
}

/// Estado del cupo de celulares guardado en negocios/{id}/sesiones/{uid}_app.
class _Cupo {
  final String? updateTime; // null = el documento aún no existe
  final List<String> lista; // el primero es el más reciente
  _Cupo(this.updateTime, this.lista);
}

class _Tok {
  final String idToken, uid;
  _Tok(this.idToken, this.uid);
}

class Api {
  // ───────── Cupo de dispositivos ─────────
  // La web lleva su propio cupo (clave "_web"). En la app: dueño 1 celular (3 en plan Franquicia)
  // y cada trabajador 1 celular. Al iniciar sesión en otro celular, se cierra el más antiguo.

  static Future<String> _deviceId() async {
    final p = await SharedPreferences.getInstance();
    var id = p.getString('dispositivo');
    if (id == null || id.isEmpty) {
      final r = Random.secure();
      final azar = List.generate(8, (_) => r.nextInt(36).toRadixString(36)).join();
      id = '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-$azar';
      await p.setString('dispositivo', id);
    }
    return id;
  }

  static Future<_Tok> _renovar(String refresh) async {
    final r = await http
        .post(Uri.parse('https://securetoken.googleapis.com/v1/token?key=$kApiKey'),
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: 'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(refresh)}')
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw 'token ${r.statusCode}';
    final j = jsonDecode(r.body);
    return _Tok(j['id_token'] as String, j['user_id'] as String);
  }

  static Uri _sesionUri(String negocio, String clave, [Map<String, String>? q]) =>
      Uri.parse('$kDocs/negocios/$negocio/sesiones/$clave').replace(queryParameters: q);

  static Future<_Cupo> _leerCupo(String negocio, String clave, String idToken) async {
    final r = await http
        .get(_sesionUri(negocio, clave), headers: {'Authorization': 'Bearer $idToken'})
        .timeout(const Duration(seconds: 20));
    if (r.statusCode == 404) return _Cupo(null, []);
    if (r.statusCode != 200) throw 'cupo ${r.statusCode}';
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final campos = (j['fields'] ?? {}) as Map;
    final arreglo = ((campos['dispositivos'] ?? {}) as Map)['arrayValue'] as Map?;
    final valores = (arreglo?['values'] ?? []) as List;
    return _Cupo(j['updateTime'] as String?, valores.map((v) => '${(v as Map)['stringValue']}').toList());
  }

  /// Escribe la lista solo si el documento no cambió desde que se leyó. Devuelve el código HTTP.
  static Future<int> _escribirCupo(String negocio, String clave, String idToken, List<String> lista, String? updateTime) async {
    final r = await http
        .patch(
          _sesionUri(negocio, clave, {
            'updateMask.fieldPaths': 'dispositivos',
            if (updateTime == null) 'currentDocument.exists': 'false' else 'currentDocument.updateTime': updateTime,
          }),
          headers: {'Authorization': 'Bearer $idToken', 'Content-Type': 'application/json'},
          body: jsonEncode({
            'fields': {
              'dispositivos': {
                'arrayValue': {
                  'values': [for (final d in lista) {'stringValue': d}]
                }
              }
            }
          }),
        )
        .timeout(const Duration(seconds: 20));
    return r.statusCode;
  }

  /// Este celular entra primero en la lista; los que sobren del límite quedan fuera.
  static Future<void> _ocuparCupo(String negocio, String uid, String idToken, int limite) async {
    final yo = await _deviceId();
    final clave = '${uid}_app';
    for (var i = 0; i < 4; i++) {
      final actual = await _leerCupo(negocio, clave, idToken);
      final lista = [yo, ...actual.lista.where((d) => d != yo)].take(limite).toList();
      final codigo = await _escribirCupo(negocio, clave, idToken, lista, actual.updateTime);
      if (codigo == 200) return;
      if (codigo != 409 && codigo != 400) throw 'cupo $codigo'; // 409/400: alguien escribió a la vez, se reintenta
    }
    throw 'No se pudo registrar el dispositivo';
  }

  /// Al cerrar sesión libera el lugar para que otro celular pueda usarlo (mejor esfuerzo).
  static Future<void> _liberarCupo() async {
    try {
      final p = await SharedPreferences.getInstance();
      final refresh = p.getString('token'), negocio = p.getString('negocio');
      if (refresh == null || refresh.isEmpty || negocio == null) return;
      final t = await _renovar(refresh);
      final uid = p.getString('uid') ?? t.uid;
      final yo = await _deviceId();
      for (var i = 0; i < 3; i++) {
        final actual = await _leerCupo(negocio, '${uid}_app', t.idToken);
        if (actual.updateTime == null || !actual.lista.contains(yo)) return;
        final codigo = await _escribirCupo(negocio, '${uid}_app', t.idToken,
            actual.lista.where((d) => d != yo).toList(), actual.updateTime);
        if (codigo == 200) return;
      }
    } catch (_) {}
  }

  /// false = otro celular ocupó el lugar de este: hay que cerrar la sesión.
  /// Ante cualquier error de red devuelve true (nunca se expulsa por un fallo de conexión).
  static Future<bool> cupoVigente() async {
    try {
      final p = await SharedPreferences.getInstance();
      final refresh = p.getString('token'), negocio = p.getString('negocio');
      if (refresh == null || refresh.isEmpty || negocio == null) return true;
      final yo = await _deviceId();
      final t = await _renovar(refresh);
      var limite = p.getInt('cupo');
      if (limite == null) {
        // Sesión abierta antes de esta versión: se calcula el límite y se registra sin quitarle el lugar a nadie.
        final tienda = await _doc('negocios/$negocio', t.idToken);
        if (tienda == null) return true;
        final plan = int.tryParse('${tienda['plan_id']}') ?? 1;
        limite = (p.getString('role') != 'worker' && plan == 4) ? 3 : 1;
        await p.setString('uid', t.uid);
        await p.setInt('cupo', limite);
        await Native.setCupo(t.uid, yo, limite, false);
      }
      final uid = p.getString('uid') ?? t.uid;
      final actual = await _leerCupo(negocio, '${uid}_app', t.idToken);
      if (actual.updateTime == null) {
        await _ocuparCupo(negocio, uid, t.idToken, limite);
        return true;
      }
      return actual.lista.take(limite).contains(yo);
    } catch (_) {
      return true;
    }
  }

  static Future<Session?> load() async {
    final p = await SharedPreferences.getInstance();
    final t = p.getString('token');
    final negocio = p.getString('negocio');
    if (t == null || t.isEmpty || negocio == null) {
      await Native.setCaja(null, '');
      return null;
    }
    final cajero = p.getString('role') == 'worker';
    await Native.setAuth(cajero ? null : t, cajero ? '' : negocio);
    await Native.setCaja(cajero ? t : null, cajero ? negocio : '');
    final uid = p.getString('uid');
    if (uid != null && uid.isNotEmpty) await Native.setCupo(uid, await _deviceId(), p.getInt('cupo') ?? 1, false);
    return Session(t, p.getString('role') ?? 'owner', p.getString('store') ?? '');
  }

  static Future<Map<String, dynamic>?> _doc(String path, [String? idToken]) async {
    final r = await http.get(Uri.parse('$kDocs/$path'), headers: {
      if (idToken != null) 'Authorization': 'Bearer $idToken',
    }).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return null;
    final campos = (jsonDecode(r.body)['fields'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    return campos.map((k, v) => MapEntry(k, (v as Map).values.first));
  }

  /// Datos de la cuenta para pedir ayuda cuando se olvidó la contraseña o el PIN.
  /// No requiere sesión y es de mejor esfuerzo: lo que no se pueda consultar simplemente no se incluye.
  static Future<Map<String, String>> datosRecuperacion(String role, Map<String, String> f) async {
    final out = <String, String>{};
    try {
      if (role == 'owner') {
        out['Correo de acceso (Firebase)'] = '${f['whatsapp']}@solperu.app';
        final c = await _doc('celulares/${f['whatsapp']}');
        if (c?['negocioId'] != null) out['ID de la tienda (UID del dueño)'] = '${c!['negocioId']}';
      } else {
        final codigo = f['store_code']!;
        final a = await _doc('accesos/${codigo}_${f['dni']}');
        if (a != null) {
          out['Correo de acceso (Firebase)'] = '${codigo.toLowerCase()}.${f['dni']}.${a['v']}@emp.solperu.app';
        }
        final c = await _doc('codigos/$codigo');
        if (c?['negocioId'] != null) out['ID de la tienda (UID del dueño)'] = '${c!['negocioId']}';
      }
    } catch (_) {}
    return out;
  }

  /// Inicia sesión con la misma cuenta de la web (Firebase Authentication).
  static Future<Session> login(String role, Map<String, String> fields) async {
    final String email, password;
    if (role == 'owner') {
      email = '${fields['whatsapp']}@solperu.app';
      password = fields['password']!;
    } else {
      final codigo = fields['store_code']!;
      final acceso = await _doc('accesos/${codigo}_${fields['dni']}');
      if (acceso == null) throw 'Datos incorrectos';
      email = '${codigo.toLowerCase()}.${fields['dni']}.${acceso['v']}@emp.solperu.app';
      password = 'pin-${fields['pin']}-${codigo.toLowerCase()}';
    }
    final r = await http
        .post(Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$kApiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password, 'returnSecureToken': true}))
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw 'Datos incorrectos';
    final cuenta = jsonDecode(r.body);
    final idToken = cuenta['idToken'] as String;
    final perfil = await _doc('users/${cuenta['localId']}', idToken);
    if (perfil == null) throw 'Cuenta sin tienda';
    final negocio = perfil['negocioId'] as String;
    final tienda = await _doc('negocios/$negocio', idToken);
    if (tienda == null) throw 'Acceso pausado o tienda no disponible';
    final vence = DateTime.tryParse('${tienda['fecha_vencimiento']}');
    if (tienda['estado'] == 'pendiente_pago' || tienda['estado'] == 'vencido' ||
        (vence != null && vence.isBefore(DateTime.now()))) {
      throw 'La tienda no tiene un plan activo';
    }
    final plan = int.tryParse('${tienda['plan_id']}') ?? 1;
    final limite = (role == 'owner' && plan == 4) ? 3 : 1; // Franquicia: 3 celulares del dueño
    final uid = cuenta['localId'] as String;
    try {
      await _ocuparCupo(negocio, uid, idToken, limite);
    } catch (_) {} // sin conexión o sin regla publicada: no bloquea el ingreso
    final token = cuenta['refreshToken'] as String;
    var nombre = '${tienda['nombre_negocio'] ?? ''}';
    if (role != 'owner') {
      final yo = await _doc('negocios/$negocio/empleados/${cuenta['localId']}', idToken);
      if (yo != null) nombre = '$nombre (Cajero: ${yo['nombre_completo']})';
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('token', token);
    await p.setString('negocio', negocio);
    await p.setString('role', role);
    await p.setString('store', nombre);
    await p.setString('uid', uid);
    await p.setInt('cupo', limite);
    await Native.setCupo(uid, await _deviceId(), limite, true);
    await Native.setAuth(role == 'owner' ? token : null, role == 'owner' ? negocio : '');
    await Native.setCaja(role == 'owner' ? null : token, role == 'owner' ? '' : negocio);
    return Session(token, role, nombre);
  }

  static Future<void> logout({bool liberar = true}) async {
    if (liberar) await _liberarCupo().timeout(const Duration(seconds: 10), onTimeout: () {});
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    await p.remove('negocio');
    await p.remove('uid');
    await p.remove('cupo');
    await Native.setCupo('', '', 1, true);
    await Native.setAuth(null, '');
    await Native.setCaja(null, '');
  }
}
