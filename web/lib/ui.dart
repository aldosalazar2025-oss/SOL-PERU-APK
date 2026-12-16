import 'package:flutter/material.dart';
import 'theme.dart';

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color brandGreen(BuildContext c) => isDark(c) ? kNeon : kGreen;
String two(int n) => n.toString().padLeft(2, '0');

/// Tarjeta base de toda la app (bordes redondeados, borde verde suave).
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Gradient? gradient;
  final Color? borderColor;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.gradient,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (dark ? kInk2 : Colors.white) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: borderColor ?? brandGreen(context).withOpacity(dark ? .28 : .2)),
      ),
      child: child,
    );
  }
}

/// Lista de página: se adapta al ancho (teléfono, tablet) con contenido centrado.
class PageList extends StatelessWidget {
  final List<Widget> children;
  const PageList({super.key, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final side = c.maxWidth > 760 ? (c.maxWidth - 720) / 2 : 16.0;
        return ListView(
            padding: EdgeInsets.fromLTRB(side, 16, side, 24), children: children);
      });
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final double top;
  const SectionHeader(this.title,
      {super.key, this.subtitle, this.icon, this.trailing, this.top = 20});

  @override
  Widget build(BuildContext context) {
    final g = brandGreen(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(2, top, 2, 10),
      child: Row(children: [
        if (icon != null) ...[
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
                color: g.withOpacity(.14), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 18, color: g),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          if (subtitle != null)
            Text(subtitle!,
                style: TextStyle(
                    fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ])),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

class InfoChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? color;
  const InfoChip(this.icon, this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: c.withOpacity(.12), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: c),
        const SizedBox(width: 5),
        Text(text,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
      ]),
    );
  }
}

class StatusPill extends StatelessWidget {
  final bool active;
  const StatusPill({super.key, required this.active});

  @override
  Widget build(BuildContext context) {
    final c = active ? brandGreen(context) : kOrange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: c.withOpacity(.14), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(active ? 'Activo' : 'Inactivo',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
      ]),
    );
  }
}

/// Encabezado fijo con el nombre de la app en verde (visible en Inicio, Apps y Tienda).
class BrandHeader extends StatelessWidget {
  final bool enabled;
  final VoidCallback onToggleTheme;
  final bool voiceOn;
  final VoidCallback? onToggleVoice; // solo se muestra al cajero
  const BrandHeader(
      {super.key,
      required this.enabled,
      required this.onToggleTheme,
      this.voiceOn = true,
      this.onToggleVoice});

  @override
  Widget build(BuildContext context) {
    final g = brandGreen(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: g.withOpacity(.35), width: 1.5))),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset('assets/icon.png', width: 36, height: 36),
        ),
        const SizedBox(width: 10),
        // Expanded + FittedBox: en pantallas angostas el nombre se reduce y nada se desborda.
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('SolPerú',
                style: TextStyle(
                    color: g, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: .3)),
          ),
        ),
        StatusPill(active: enabled),
        const SizedBox(width: 4),
        if (onToggleVoice != null)
          IconButton(
            tooltip: voiceOn ? 'Silenciar voz de pagos' : 'Leer pagos en voz alta',
            visualDensity: VisualDensity.compact,
            onPressed: onToggleVoice,
            icon: Icon(voiceOn ? Icons.volume_up_outlined : Icons.volume_off_outlined, color: g),
          ),
        IconButton(
          tooltip: isDark(context) ? 'Modo claro' : 'Modo oscuro',
          visualDensity: VisualDensity.compact,
          onPressed: onToggleTheme,
          icon: Icon(isDark(context) ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              color: g),
        ),
      ]),
    );
  }
}

InputDecoration fieldDeco(BuildContext c, String label,
    {Widget? suffix, IconData? icon}) {
  final g = brandGreen(c);
  OutlineInputBorder b(Color col, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: col, width: w));
  return InputDecoration(
    labelText: label,
    prefixIcon: icon == null ? null : Icon(icon),
    suffixIcon: suffix,
    counterText: '',
    filled: true,
    fillColor: isDark(c) ? kInk2 : Colors.white,
    border: b(g.withOpacity(.3)),
    enabledBorder: b(g.withOpacity(.3)),
    focusedBorder: b(g, 2),
  );
}
