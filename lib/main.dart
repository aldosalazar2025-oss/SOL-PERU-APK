import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';
import 'caja.dart';
import 'native.dart';
import 'personal.dart';
import 'splash.dart';
import 'theme.dart';
import 'ui.dart';

final themeMode = ValueNotifier<ThemeMode>(ThemeMode.light);

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: themeMode,
        builder: (_, mode, __) => MaterialApp(
          title: kAppName,
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          home: const SplashGate(),
        ),
      );
}

/// Muestra la animación de entrada y luego la pantalla principal.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key});
  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool done = false;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: done
            ? const Home(key: ValueKey('home'))
            : IntroSplash(key: const ValueKey('splash'), onDone: () => setState(() => done = true)),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  bool enabled = false, batteryOk = false, voiceOn = true;
  Session? session;
  List<PaymentItem> history = [];
  Timer? timer, cupoTimer;
  bool dialogOpen = false, revisandoCupo = false;
  double fallbackTop = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Al iniciar la app: si falta el permiso, pedirlo con el diálogo de 2 opciones.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try { await Native.requestNotifPermission(); } catch (_) {}
      try {
        final px = await Native.statusBarHeight();
        if (mounted) setState(() => fallbackTop = px / MediaQuery.of(context).devicePixelRatio);
      } catch (_) {}
      await _goHome();
      await refresh();
      await _revisarCupo();
      if (mounted && !enabled && session?.role != 'worker') await askPermission();
    });
    timer = Timer.periodic(const Duration(seconds: 3), (_) => refresh());
    cupoTimer = Timer.periodic(const Duration(seconds: 30), (_) => _revisarCupo());
  }

  @override
  void dispose() {
    timer?.cancel();
    cupoTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) { refresh(); _goHome(); _revisarCupo(); }
  }

  /// Si otro celular ocupó el lugar de este (cupo de dispositivos), se cierra la sesión.
  Future<void> _revisarCupo() async {
    if (revisandoCupo || session == null) return;
    revisandoCupo = true;
    try {
      if (await Api.cupoVigente()) return;
      await Api.logout(liberar: false);
      await refresh();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Sesión cerrada'),
          content: const Text('Tu sesión se cerró porque se inició en otro celular.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendido'))],
        ),
      );
    } finally {
      revisandoCupo = false;
    }
  }

  /// Botón "Inicio" de la barra: lleva a la pestaña Inicio.
  Future<void> _goHome() async {
    try { if (await Native.consumeGoHome() && mounted) setState(() => tab = 0); } catch (_) {}
  }

  Future<void> refresh() async {
    try {
      final e = await Native.listenerEnabled();
      final s = await Api.load();
      final h = await Native.history();
      bool b = batteryOk, v = voiceOn;
      try { b = await Native.batteryIgnored(); } catch (_) {}
      try { v = !(await Native.getFlag('voice_off')); } catch (_) {}
      if (mounted) setState(() { if (session?.role == 'worker' && s == null) tab = 2; enabled = e; session = s; history = h; batteryOk = b; voiceOn = v; });
    } catch (_) {
      // Si falla una consulta nativa, no bloquear el diálogo de permiso.
    }
  }

  Future<void> askPermission() async {
    if (dialogOpen) return;
    dialogOpen = true;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Permiso de lectura de notificaciones'),
        content: const Text(
            'Para validar cobros en tiempo real, esta aplicación necesita leer únicamente las notificaciones de las apps que tú selecciones en la pestaña Apps.\n\n'
            'Los datos del pago validado (billetera, monto, emisor y código) se envían de forma cifrada (HTTPS) a tu cuenta de tienda en solperu.web.app.\n\n'
            'Puedes desactivar este permiso o borrar tu historial local en cualquier momento.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ahora no')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Aceptar y configurar')),
        ],
      ),
    );
    dialogOpen = false;
    if (ok == true) {
      try {
        await Native.openListenerSettings();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('No se pudo abrir la configuración. Ve a Ajustes > Notificaciones > Acceso a notificaciones y activa SolPerú.')));
        }
      }
    }
  }

  Future<void> confirmClear() async {
    if (history.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No hay pagos para limpiar.')));
      return;
    }
    final pend = history.where((p) => p.status != 'enviado').length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, size: 36, color: Color(0xFFE53935)),
        title: const Text('¿Limpiar pagos validados?'),
        content: Text(
            'Se borrarán ${history.length} registro(s) guardados en este teléfono. Esta acción no se puede deshacer.\n\n'
            '${pend > 0 ? '⚠ $pend pago(s) todavía NO se enviaron a solperu.web.app y se perderán.\n\n' : ''}'
            'Los pagos ya enviados a solperu.web.app no se verán afectados. '
            'Los códigos de operación (OP000001, OP000002…) continúan en orden y nunca se repiten.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE53935)),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Sí, borrar')),
        ],
      ),
    );
    if (ok == true) { await Native.clearHistory(); await refresh(); }
  }

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    // El cajero solo ve Inicio y Tienda.
    final s = session;
    final worker = s != null && s.role == 'worker';
    final index = worker && tab > 1 ? 1 : tab;
    final pages = [
      if (worker) CajaTab(key: ValueKey(s.token), session: s) else
      InicioTab(enabled: enabled, session: session, history: history,
          batteryOk: batteryOk, voiceOn: voiceOn,
          onVoice: (v) async { setState(() => voiceOn = v); await Native.setFlag('voice_off', !v); },
          onBattery: () => Native.requestBatteryExemption(),
          onAutostart: () => Native.openAutostart(),
          onActivate: askPermission, onClear: confirmClear),
      if (!worker) const AppsTab(),
      TiendaTab(session: session, onChanged: refresh),
    ];
    // Encabezado fijo con el nombre de la app + contenido de la pestaña activa.
    final content = Column(children: [
      BrandHeader(
        enabled: enabled,
        voiceOn: voiceOn,
        onToggleVoice: !worker
            ? null
            : () async {
                final v = !voiceOn;
                setState(() => voiceOn = v);
                await Native.setFlag('voice_off', !v);
                // Al activar suena una prueba, igual que en el Inicio del dueño.
                if (v && !await Native.testVoice() && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Este celular no tiene voz instalada. Actívala en Ajustes > Salida de texto a voz.')));
                }
              },
        onToggleTheme: () =>
            themeMode.value = dark ? ThemeMode.light : ThemeMode.dark,
      ),
      Expanded(child: IndexedStack(index: index, children: pages)),
    ]);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        // Si Flutter no reporta el alto de la barra de estado, usa el del sistema.
        body: MediaQuery.of(context).padding.top > 0
            ? SafeArea(child: content)
            : Padding(padding: EdgeInsets.only(top: fallbackTop), child: content),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: [
            const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Inicio'),
            if (!worker) const NavigationDestination(icon: Icon(Icons.apps_outlined), selectedIcon: Icon(Icons.apps), label: 'Apps'),
            const NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront), label: 'Tienda'),
          ],
        ),
      ),
    );
  }
}

// ───────────── INICIO ─────────────
class InicioTab extends StatelessWidget {
  final bool enabled;
  final Session? session;
  final List<PaymentItem> history;
  final bool batteryOk, voiceOn;
  final ValueChanged<bool> onVoice;
  final VoidCallback onActivate, onClear, onBattery, onAutostart;
  const InicioTab({super.key, required this.enabled, required this.session,
      required this.history, required this.onActivate, required this.onClear,
      required this.batteryOk, required this.voiceOn, required this.onVoice,
      required this.onBattery, required this.onAutostart});

  bool _isToday(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms), n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  String _dayLabel(DateTime t) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final d = DateTime(t.year, t.month, t.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Hoy';
    if (diff == 1) return 'Ayer';
    return '${two(t.day)}/${two(t.month)}/${t.year}';
  }

  Widget _storeLine() {
    final txt = session == null
        ? 'Tienda sin vincular · inicia sesión en la pestaña Tienda'
        : 'Tienda: ${session!.store.isEmpty ? 'Vinculada' : session!.store} '
          '(${session!.role == 'owner' ? 'Dueño' : 'Trabajador'})';
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.storefront_outlined, color: Colors.white70, size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(txt, style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.3))),
    ]);
  }

  Widget _statusCard(BuildContext context) => AppCard(
        gradient: kHero,
        borderColor: (enabled ? kNeon : kOrange).withOpacity(.55),
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                    colors: enabled ? const [kNeon, kGreen] : const [kGold, kOrange]),
              ),
              child: Icon(enabled ? Icons.check_rounded : Icons.notifications_off_outlined,
                  color: Colors.white, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(enabled ? 'Receptor de pagos activo' : 'Receptor desactivado',
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(enabled ? 'Escuchando cobros en tiempo real' : 'Falta el permiso de notificaciones',
                  style: TextStyle(color: enabled ? kNeon : kGold, fontSize: 13, fontWeight: FontWeight.w600)),
            ])),
          ]),
          const SizedBox(height: 14),
          Divider(color: Colors.white.withOpacity(.12), height: 1),
          const SizedBox(height: 12),
          _storeLine(),
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.volume_up_outlined, color: Colors.white70, size: 20),
            const SizedBox(width: 10),
            const Expanded(child: Text('Avisar pagos por voz', style: TextStyle(color: Colors.white70, fontSize: 14))),
            TextButton(onPressed: () async {
              final ok = await Native.testVoice();
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(
                    'Este celular no tiene voz instalada. Actívala en Ajustes > Salida de texto a voz.')));
              }
            }, child: const Text('Probar', style: TextStyle(color: kNeon))),
            Switch(value: voiceOn, onChanged: onVoice),
          ]),
          if (!enabled) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onActivate,
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Activar permiso de notificaciones'),
              ),
            ),
          ],
        ]),
      );

  Widget _bgRow(String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
          const SizedBox(width: 8),
          FilledButton.tonal(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8)),
              onPressed: onTap,
              child: const Text('Activar')),
        ]),
      );

  Widget _bgCard() => AppCard(
        borderColor: kGold.withOpacity(.6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.battery_alert, color: kGold),
            SizedBox(width: 10),
            Expanded(child: Text('Para que funcione con la app cerrada',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          ]),
          _bgRow('Sin restricciones de batería', onBattery),
          _bgRow('Inicio automático (Xiaomi / MIUI)', onAutostart),
        ]),
      );

  Widget _statTile(BuildContext context, IconData icon, String label, String value) {
    final g = brandGreen(context);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 18, color: g),
          const SizedBox(width: 6),
          Expanded(child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .8,
                  color: Theme.of(context).colorScheme.onSurfaceVariant))),
        ]),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: g)),
        ),
      ]),
    );
  }

  List<Widget> _paymentList(BuildContext context) {
    if (history.isEmpty) {
      return [
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
          child: Column(children: [
            Icon(Icons.receipt_long_outlined, size: 48, color: brandGreen(context).withOpacity(.7)),
            const SizedBox(height: 12),
            const Text('Listo para recibir pagos',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('Los cobros validados aparecerán aquí al instante.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        ),
      ];
    }
    final out = <Widget>[];
    String? last;
    for (final p in history) {
      final label = _dayLabel(DateTime.fromMillisecondsSinceEpoch(p.time));
      if (label != last) {
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text(label.toUpperCase(),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ));
        last = label;
      }
      out.add(PaymentCard(p: p));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final today = history.where((p) => _isToday(p.time)).toList();
    final total = today.fold<double>(0, (a, p) => a + p.amount);
    return PageList(children: [
      _statusCard(context),
      if (enabled && !batteryOk) ...[const SizedBox(height: 12), _bgCard()],
      const SizedBox(height: 12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 3, child: _statTile(context, Icons.payments_outlined, 'RECAUDADO HOY', 'S/ ${total.toStringAsFixed(2)}')),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: _statTile(context, Icons.receipt_long_outlined, 'OPERACIONES', '${today.length}')),
        ]),
      ),
      SectionHeader('Pagos validados',
          icon: Icons.verified_outlined,
          subtitle: history.isEmpty ? null : '${history.length} registro(s) en este teléfono',
          trailing: TextButton.icon(
            onPressed: onClear,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Limpiar'),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFE53935)),
          )),
      ..._paymentList(context),
    ]);
  }
}

/// Tarjeta ordenada de un pago: remitente + billetera/hora, monto, y datos en etiquetas.
class PaymentCard extends StatelessWidget {
  final PaymentItem p;
  const PaymentCard({super.key, required this.p});

  @override
  Widget build(BuildContext context) {
    final g = brandGreen(context);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final sent = p.status == 'enviado';
    final t = DateTime.fromMillisecondsSinceEpoch(p.time);
    final name = p.issuer.isEmpty ? 'Remitente no identificado' : p.issuer;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: g.withOpacity(.14),
              child: Icon(Icons.account_balance_wallet_rounded, color: g),
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 2),
              Text('${p.wallet.isEmpty ? 'Billetera' : p.wallet} · ${two(t.hour)}:${two(t.minute)}',
                  style: TextStyle(color: muted, fontSize: 13)),
            ])),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('S/ ${p.amount.toStringAsFixed(2)}',
                    style: TextStyle(color: g, fontSize: 22, fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (p.op.isNotEmpty) InfoChip(Icons.tag, 'Op. ${p.op}'),
            if (p.code.isNotEmpty) InfoChip(Icons.confirmation_number_outlined, 'Cód. ${p.code}'),
            InfoChip(sent ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                sent ? 'Sincronizado' : 'Pendiente de enviar',
                color: sent ? g : kOrange),
          ]),
          if (p.issuer.isEmpty && p.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(p.text, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 12)),
          ],
        ]),
      ),
    );
  }
}

// ───────────── APPS ─────────────
class AppsTab extends StatefulWidget {
  const AppsTab({super.key});
  @override
  State<AppsTab> createState() => _AppsTabState();
}

enum _Filter { todas, activas }

class _AppsTabState extends State<AppsTab> {
  List<AppInfo> apps = [];
  Set<String> sel = {};
  String q = '';
  bool loading = true;
  _Filter filter = _Filter.todas;

  // Apps de pago/bancos habituales en Perú (se reconocen por nombre) para mostrarlas primero.
  static const _payWords = ['yape', 'plin', 'bcp', 'interbank', 'bbva', 'scotia', 'banco', 'bn ',
      'agora', 'tunki', 'izipay', 'niubiz', 'mercado pago', 'bim', 'lukita', 'caja', 'bitel', 'pago'];
  bool _isPay(AppInfo a) {
    final n = a.name.toLowerCase();
    return _payWords.any(n.contains);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final a = await Native.installedApps();
      final s = await Native.monitored();
      if (mounted) setState(() { apps = a; sel = s; loading = false; });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _toggle(AppInfo a, bool v) async {
    setState(() => v ? sel.add(a.package) : sel.remove(a.package));
    await Native.setMonitored(sel);
  }

  Widget _chip(String label, _Filter f) {
    final on = filter == f;
    final g = brandGreen(context);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => filter = f),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: on ? g : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? g : g.withOpacity(.45)),
        ),
        child: Text(label,
            style: TextStyle(
                color: on
                    ? (isDark(context) ? kInk : Colors.white)
                    : Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _appRow(AppInfo a) {
    final on = sel.contains(a.package);
    final g = brandGreen(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        borderColor: on ? g.withOpacity(.7) : null,
        child: Row(children: [
          a.icon == null
              ? const Icon(Icons.android, size: 44)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(a.icon!, width: 44, height: 44, gaplessPlayback: true)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text(a.package, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ])),
          Switch(value: on, onChanged: (v) => _toggle(a, v)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var list = apps.where((a) => a.name.toLowerCase().contains(q.toLowerCase())).toList();
    if (filter == _Filter.activas) list = list.where((a) => sel.contains(a.package)).toList();
    // Activadas primero, luego apps de pago, luego el resto A-Z
    int rank(AppInfo a) => sel.contains(a.package) ? 0 : (_isPay(a) ? 1 : 2);
    list.sort((x, y) {
      final r = rank(x).compareTo(rank(y));
      return r != 0 ? r : x.name.toLowerCase().compareTo(y.name.toLowerCase());
    });

    return LayoutBuilder(builder: (context, c) {
      final side = c.maxWidth > 760 ? (c.maxWidth - 720) / 2 : 16.0;
      return Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, 12, side, 8),
          child: AppCard(
            gradient: kHero,
            borderColor: kNeon.withOpacity(.5),
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: [kNeon, kGreen])),
                  child: const Icon(Icons.notifications_active_outlined, color: Colors.white),
                ),
                const SizedBox(width: 14),
                const Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Apps a monitorear',
                      style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                  SizedBox(height: 2),
                  Text('Activa solo las apps de pagos que quieres validar. '
                      'Únicamente se leen las notificaciones de las apps activadas.',
                      style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.3)),
                ])),
              ]),
            ]),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(side, 4, side, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              decoration: fieldDeco(context, 'Buscar aplicación...', icon: Icons.search),
              onChanged: (v) => setState(() => q = v),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 4, children: [
              _chip('Todas (${apps.length})', _Filter.todas),
              _chip('Activadas (${sel.length})', _Filter.activas),
            ]),
          ]),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: load,
                  child: list.isEmpty
                      ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
                          Padding(padding: EdgeInsets.all(48),
                              child: Center(child: Text('No hay apps para mostrar.')))])
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(side, 4, side, 16),
                          itemCount: list.length,
                          itemBuilder: (_, i) => _appRow(list[i]),
                        )),
        ),
      ]);
    });
  }
}

// ───────────── TIENDA ─────────────
class TiendaTab extends StatefulWidget {
  final Session? session;
  final VoidCallback onChanged;
  const TiendaTab({super.key, required this.session, required this.onChanged});
  @override
  State<TiendaTab> createState() => _TiendaTabState();
}

class _TiendaTabState extends State<TiendaTab> {
  bool owner = true, hide = true, hidePin = true, busy = false;
  // Dueño
  final phone = TextEditingController(), pass = TextEditingController();
  // Trabajador
  final storeCode = TextEditingController(), dni = TextEditingController(), pin = TextEditingController();

  // Tarjeta de prueba: la primera vez siempre se muestra abierta; después recuerda si se minimizó.
  bool? pruebaAbierta;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => pruebaAbierta = !(p.getBool('prueba_minimizada') ?? false));
    }).catchError((_) {
      if (mounted) setState(() => pruebaAbierta = true);
    });
  }

  Future<void> _alternarPrueba() async {
    final abrir = !(pruebaAbierta ?? true);
    setState(() => pruebaAbierta = abrir);
    try {
      (await SharedPreferences.getInstance()).setBool('prueba_minimizada', !abrir);
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final c in [phone, pass, storeCode, dni, pin]) { c.dispose(); }
    super.dispose();
  }

  Future<void> connect() async {
    final Map<String, String> fields;
    if (owner) {
      if (phone.text.trim().length != 9) return _msg('El WhatsApp debe tener 9 dígitos');
      if (pass.text.isEmpty) return _msg('Ingresa tu contraseña');
      fields = {'whatsapp': phone.text.trim(), 'password': pass.text};
    } else {
      if (storeCode.text.trim().isEmpty) return _msg('Ingresa el código de tienda (ej. SOL-1234)');
      if (dni.text.trim().length != 8) return _msg('El DNI debe tener 8 dígitos');
      if (pin.text.trim().length != 4) return _msg('El PIN debe tener 4 dígitos');
      fields = {'store_code': storeCode.text.trim().toUpperCase(), 'dni': dni.text.trim(), 'pin': pin.text.trim()};
    }
    setState(() => busy = true);
    try {
      await Api.login(owner ? 'owner' : 'worker', fields);
      widget.onChanged();
      _msg('Tienda vinculada');
    } catch (e) {
      _msg('$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _eye(bool hidden, VoidCallback onTap) => IconButton(
      icon: Icon(hidden ? Icons.visibility : Icons.visibility_off), onPressed: onTap);

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  // "¿Olvidaste tu contraseña?" (solo dueño): abre WhatsApp de soporte con un mensaje simple.
  static const _wspAyuda =
      'https://api.whatsapp.com/send/?phone=51900725974&text=Hola+soporte+SOL+PER%C3%9A%2C+olvid%C3%A9+mi+contrase%C3%B1a+de+acceso.&type=phone_number&app_absent=0';

  // Página de registro y prueba gratuita.
  static const _urlPrueba = 'https://solperu.web.app/';

  Widget _trialMini() => AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: const Icon(Icons.rocket_launch_outlined),
          title: const Text('Empieza tu prueba de 7 días'),
          trailing: const Icon(Icons.keyboard_arrow_down),
          onTap: _alternarPrueba,
        ),
      );

  Widget _trialCard() {
    final abierta = pruebaAbierta;
    if (abierta == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: KeyedSubtree(
            key: ValueKey(abierta),
            child: abierta ? _trialGrande() : _trialMini(),
          ),
        ),
      ),
    );
  }

  Widget _trialGrande() {
    return Container(
        decoration: BoxDecoration(
          gradient: kHero, // verde con negro
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: kNeon, width: 1.6),
          boxShadow: [BoxShadow(color: kNeon.withOpacity(.45), blurRadius: 22, spreadRadius: 1)],
        ),
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const SizedBox(width: 40),
            Expanded(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(color: kNeon, borderRadius: BorderRadius.circular(20)),
                  child: const Text('GRATIS · SIN TARJETA',
                      style: TextStyle(color: kInk, fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: .8)),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Minimizar',
              visualDensity: VisualDensity.compact,
              onPressed: _alternarPrueba,
              icon: const Icon(Icons.keyboard_arrow_up, color: kNeon, size: 30),
            ),
          ]),
          const SizedBox(height: 14),
          const Text('Empieza tu prueba de 7 días',
              textAlign: TextAlign.center,
              style: TextStyle(color: kNeon, fontSize: 24, fontWeight: FontWeight.w900, height: 1.15)),
          const SizedBox(height: 8),
          const Text('Comienza con 7 días de prueba sin tarjeta.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 15)),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: kNeon,
              foregroundColor: kInk,
              padding: const EdgeInsets.symmetric(vertical: 14),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            onPressed: () => _open(_urlPrueba),
            icon: const Icon(Icons.rocket_launch),
            label: const Text('Crear mi cuenta de Dueño'),
          ),
        ]),
    );
  }

  Widget _linkTile(IconData icon, String text, String url) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Icon(icon),
        title: Text(text),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(url),
      );

  Widget _sessionCard(Session s) {
    return AppCard(
      gradient: kHero,
      borderColor: kNeon.withOpacity(.5),
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration: const BoxDecoration(
              shape: BoxShape.circle, gradient: LinearGradient(colors: [kNeon, kGreen])),
          child: const Icon(Icons.storefront, color: Colors.white),
        ),
        const SizedBox(width: 14),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.store.isEmpty ? 'Tienda vinculada' : s.store,
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          InfoChip(Icons.verified_user_outlined, s.role == 'owner' ? 'Dueño' : 'Trabajador', color: kNeon),
        ])),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38)),
          onPressed: () async { await Api.logout(); widget.onChanged(); },
          child: const Text('Salir'),
        ),
      ]),
    );
  }

  Widget _loginCard() => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Inicia sesión con tu cuenta de SolPerú para sincronizar los pagos validados.',
              style: TextStyle(fontSize: 14)),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Dueño'), icon: Icon(Icons.person_outline)),
                ButtonSegment(value: false, label: Text('Trabajador'), icon: Icon(Icons.badge_outlined)),
              ],
              selected: {owner},
              onSelectionChanged: (v) => setState(() => owner = v.first),
            ),
          ),
          const SizedBox(height: 16),
          if (owner) ...[
            TextField(
              controller: phone,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 9,
              decoration: fieldDeco(context, 'WhatsApp registrado (9 dígitos)', icon: Icons.phone_outlined),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pass,
              obscureText: hide,
              decoration: fieldDeco(context, 'Contraseña',
                  icon: Icons.lock_outline,
                  suffix: _eye(hide, () => setState(() => hide = !hide))),
            ),
          ] else ...[
            TextField(
              controller: storeCode,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-]'))],
              decoration: fieldDeco(context, 'Código de Tienda (ej. SOL-1234)', icon: Icons.storefront_outlined),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: dni,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 8,
              decoration: fieldDeco(context, 'Tu DNI (8 dígitos)', icon: Icons.badge_outlined),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pin,
              keyboardType: TextInputType.number,
              obscureText: hidePin,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 4,
              decoration: fieldDeco(context, 'PIN secreto (4 dígitos)',
                  icon: Icons.pin_outlined,
                  suffix: _eye(hidePin, () => setState(() => hidePin = !hidePin))),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: busy ? null : connect,
              child: busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(owner ? 'Conectar como Dueño' : 'Ingresar como Trabajador'),
            ),
          ),
          // Solo el dueño puede pedir ayuda con su contraseña; el trabajador la pide a su dueño.
          if (owner)
            Center(child: TextButton(
                onPressed: () => _open(_wspAyuda),
                child: const Text('¿Olvidaste tu contraseña?'))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return PageList(children: [
      SectionHeader(s == null ? 'Vincular mi tienda' : 'Mi tienda',
          icon: Icons.storefront_outlined, top: 4),
      s != null ? _sessionCard(s) : _loginCard(),
      if (s != null && s.role == 'owner') PersonalCard(key: ValueKey(s.token), refresh: s.token),
      // Para quien aún no tiene usuario de Dueño.
      if (s == null) _trialCard(),
      const SectionHeader('Información legal', icon: Icons.policy_outlined),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(children: [
          _linkTile(Icons.privacy_tip_outlined, 'Política de privacidad', 'https://solperu.web.app/privacidad'),
          const Divider(height: 1),
          _linkTile(Icons.delete_forever_outlined, 'Solicitar eliminación de cuenta y datos',
              'https://solperu.web.app/eliminar-cuenta'),
        ]),
      ),
      const SizedBox(height: 24),
      Center(child: Column(children: [
        ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset('assets/icon.png', width: 48, height: 48)),
        const SizedBox(height: 8),
        Text('$kAppName · v$kAppVersion\nDesarrollado por $kDeveloper',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.4, color: muted)),
      ])),
    ]);
  }
}
