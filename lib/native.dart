import 'dart:convert';
import 'package:flutter/services.dart';

class AppInfo {
  final String name, package;
  final Uint8List? icon;
  AppInfo(this.name, this.package, this.icon);
}

class PaymentItem {
  final String op, wallet, issuer, code, status, text;
  final double amount;
  final int time;
  PaymentItem.fromMap(Map m)
      : op = m['op'] ?? '',
        wallet = m['wallet'] ?? '',
        issuer = m['issuer'] ?? '',
        code = m['code'] ?? '',
        status = m['status'] ?? 'pendiente',
        text = m['text'] ?? '',
        amount = (m['amount'] ?? 0).toDouble(),
        time = (m['time'] ?? 0) as int;
}

/// Puente con el código Kotlin (MethodChannel).
class Native {
  static const _ch = MethodChannel('solperu/native');

  /// Alto de la barra de estado en píxeles físicos (respaldo si Flutter no lo reporta).
  static Future<int> statusBarHeight() async =>
      (await _ch.invokeMethod<int>('statusBarHeight')) ?? 0;

  static Future<bool> listenerEnabled() async =>
      (await _ch.invokeMethod<bool>('isListenerEnabled')) ?? false;

  static Future<void> openListenerSettings() =>
      _ch.invokeMethod('openListenerSettings');

  static Future<List<AppInfo>> installedApps() async {
    final list = await _ch.invokeMethod<List>('getInstalledApps') ?? [];
    return list.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final b64 = m['icon'] as String?;
      return AppInfo(m['name'], m['package'],
          b64 == null ? null : base64Decode(b64));
    }).toList();
  }

  static Future<Set<String>> monitored() async =>
      ((await _ch.invokeMethod<List>('getMonitored')) ?? [])
          .cast<String>()
          .toSet();

  static Future<void> setMonitored(Set<String> s) =>
      _ch.invokeMethod('setMonitored', s.toList());

  static Future<void> setAuth(String? token, String baseUrl) =>
      _ch.invokeMethod('setAuth', {'token': token ?? '', 'baseUrl': baseUrl});

  static Future<List<PaymentItem>> history() async {
    final list = await _ch.invokeMethod<List>('getHistory') ?? [];
    return list.map((e) => PaymentItem.fromMap(Map.from(e as Map))).toList();
  }

  // ── Segundo plano / sobre otras apps ──
  static Future<bool> overlayGranted() async =>
      (await _ch.invokeMethod<bool>('hasOverlayPermission')) ?? false;
  static Future<void> openOverlaySettings() => _ch.invokeMethod('openOverlaySettings');
  static Future<bool> batteryIgnored() async =>
      (await _ch.invokeMethod<bool>('isBatteryIgnored')) ?? false;
  static Future<void> requestBatteryExemption() => _ch.invokeMethod('requestBatteryExemption');
  static Future<bool> autostartAllowed() async =>
      (await _ch.invokeMethod<bool>('isAutostartAllowed')) ?? false;
  static Future<void> openAutostart() => _ch.invokeMethod('openAutostart');
  static Future<bool> requestNotifPermission() async =>
      (await _ch.invokeMethod<bool>('requestNotifPermission')) ?? true;
  static Future<bool> consumeGoHome() async =>
      (await _ch.invokeMethod<bool>('consumeGoHome')) ?? false;
  static Future<bool> testVoice() async {
    try {
      return (await _ch.invokeMethod<bool>('testVoice')) ?? false;
    } catch (_) {
      return false;
    }
  }
  /// Datos del cupo de celulares para que los servicios en segundo plano también lo respeten.
  static Future<void> setCupo(String uid, String dispositivo, int limite, bool reiniciar) =>
      _ch.invokeMethod('setCupo', {'uid': uid, 'dispositivo': dispositivo, 'limite': limite, 'reiniciar': reiniciar});
  static Future<void> setCaja(String? token, String negocio) =>
      _ch.invokeMethod('setCaja', {'token': token ?? '', 'negocio': negocio});
  static Future<void> keepScreenOn(bool on) => _ch.invokeMethod('keepScreenOn', on);
  static Future<bool> getFlag(String k) async =>
      (await _ch.invokeMethod<bool>('getFlag', k)) ?? false;
  static Future<void> setFlag(String k, bool v) =>
      _ch.invokeMethod('setFlag', {'key': k, 'value': v});

  static Future<void> clearHistory() => _ch.invokeMethod('clearHistory');
}
