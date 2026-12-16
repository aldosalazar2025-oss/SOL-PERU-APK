import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'native.dart';

/// Cambia esto por la URL real de tu backend.
const kAppName = 'SolPerú';
const kAppVersion = '2.0.5'; // mantener igual que pubspec.yaml
const kDeveloper = 'Grupo Salazar';
const kApiKey = 'AIzaSyBUx5J1AJi_cXFRRTgC5ze0LTdcOGD8RyM'; // clave web (pública) de Firebase
const kDocs = 'https://firestore.googleapis.com/v1/projects/solperu/databases/(default)/documents';

class Session {
  final String token, role, store;
  Session(this.token, this.role, this.store);
}

class Api {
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
    await Native.setAuth(role == 'owner' ? token : null, role == 'owner' ? negocio : '');
    await Native.setCaja(role == 'owner' ? null : token, role == 'owner' ? '' : negocio);
    return Session(token, role, nombre);
  }

  static Future<void> logout() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    await p.remove('negocio');
    await Native.setAuth(null, '');
    await Native.setCaja(null, '');
  }
}
