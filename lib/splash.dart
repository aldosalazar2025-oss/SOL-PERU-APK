import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'theme.dart';
import 'api.dart';

/// Animación de entrada: aparece el icono, luego el nombre y un check que se dibuja.
class IntroSplash extends StatefulWidget {
  final VoidCallback onDone;
  const IntroSplash({super.key, required this.onDone});
  @override
  State<IntroSplash> createState() => _IntroSplashState();
}

class _IntroSplashState extends State<IntroSplash> with SingleTickerProviderStateMixin {
  late final AnimationController c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void initState() {
    super.initState();
    c.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  Animation<double> _iv(double a, double b, Curve cv) =>
      CurvedAnimation(parent: c, curve: Interval(a, b, curve: cv));

  double _op(double v) => v.clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    final logo = _iv(0.0, 0.35, Curves.easeOutBack);
    final name = _iv(0.25, 0.5, Curves.easeOut);
    final check = _iv(0.5, 0.88, Curves.easeInOut);
    final w = MediaQuery.of(context).size.width;
    final size = math.min(w * 0.45, 200.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: AnimatedBuilder(
          animation: c,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: size,
                height: size,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(
                    child: Opacity(
                      opacity: _op(logo.value),
                      child: Transform.scale(
                        scale: 0.6 + 0.4 * logo.value,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(size * 0.22),
                          child: Image.asset('assets/icon.png'),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -size * 0.06,
                    bottom: -size * 0.06,
                    child: CustomPaint(
                      size: Size(size * 0.38, size * 0.38),
                      painter: _CheckBadgePainter(check.value),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 30),
              Opacity(
                opacity: _op(name.value),
                child: Transform.translate(
                  offset: Offset(0, 16 * (1 - name.value)),
                  child: Column(children: [
                    const Text('SolPerú',
                        style: TextStyle(
                            color: kNeon,
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .5)),
                    const SizedBox(height: 6),
                    Text('Valida tus cobros al instante',
                        style: TextStyle(color: Colors.white.withOpacity(.65), fontSize: 15)),
                    const SizedBox(height: 4),
                    Text('v$kAppVersion · $kDeveloper',
                        style: TextStyle(color: Colors.white.withOpacity(.35), fontSize: 12)),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckBadgePainter extends CustomPainter {
  final double t;
  _CheckBadgePainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final center = Offset(r, r);
    final pop = Curves.easeOutBack.transform((t * 3).clamp(0.0, 1.0));
    if (pop <= 0) return;
    // borde negro para separar el check del icono
    canvas.drawCircle(center, r * pop, Paint()..color = Colors.black);
    canvas.drawCircle(
      center,
      r * pop * 0.88,
      Paint()
        ..shader = const RadialGradient(colors: [kNeon, kGreen])
            .createShader(Rect.fromCircle(center: center, radius: r)),
    );
    final draw = ((t - 0.3) / 0.7).clamp(0.0, 1.0);
    final path = Path()
      ..moveTo(size.width * .27, size.height * .52)
      ..lineTo(size.width * .43, size.height * .67)
      ..lineTo(size.width * .74, size.height * .35);
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * .1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * draw), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _CheckBadgePainter old) => old.t != t;
}
