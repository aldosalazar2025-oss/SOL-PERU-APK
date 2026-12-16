import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'native.dart';

/// Cambia esto por la URL real de tu backend.
const kAppName = 'SolPerú';
const kAppVersion = '2.0.1'; // mantener igual que pubspec.yaml
const kDeveloper = 'Grupo Salazar';
const kBaseUrl = 'https://solperu.store/api';

class Session {
  final String token, role, store;
  Session(this.token, this.role, this.store);
}

class Api {
  static Future<Session?> load() async {
    final p = await SharedPreferences.getInstance();
    final t = p.getString('token');
    if (t == null || t.isEmpty) return null;
    await Native.setAuth(t, kBaseUrl);
    return Session(t, p.getString('role') ?? 'owner', p.getString('store') ?? '');
  }

  /// POST /auth/login
  ///  Dueño:      {role:'owner',  whatsapp, password}
  ///  Trabajador: {role:'worker', store_code, dni, pin}
  /// Respuesta esperada: {token, store_name}
  /// (Los datos y contraseñas se obtienen de la web; el backend se conecta después.)
  static Future<Session> login(String role, Map<String, String> fields) async {
    final r = await http
        .post(Uri.parse('$kBaseUrl/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'role': role, ...fields}))
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) {
      throw Exception('Datos incorrectos (${r.statusCode})');
    }
    final d = jsonDecode(r.body);
    final p = await SharedPreferences.getInstance();
    await p.setString('token', d['token']);
    await p.setString('role', role);
    await p.setString('store', d['store_name'] ?? '');
    await Native.setAuth(d['token'], kBaseUrl);
    return Session(d['token'], role, d['store_name'] ?? '');
  }

  static Future<void> logout() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    await Native.setAuth(null, kBaseUrl);
  }
}
