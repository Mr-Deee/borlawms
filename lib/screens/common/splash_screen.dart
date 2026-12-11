import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../theme/borla_theme.dart';
import '../../ui/glass.dart';

/// Borla WMS splash.
///
/// Plays a short brand animation (logo pops in, pulse rings, the wordmark
/// slides up, a green "trail" draws itself across) while it works out where
/// the partner should land. The animation always plays for at least
/// [_minShow] so it never flashes; if the network is slow it stays here with
/// a calm "still connecting" note and keeps retrying instead of freezing.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  static const _minShow = Duration(milliseconds: 1900);

  late final AnimationController _intro =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..forward();
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();

  bool _slow = false;
  int _attempt = 0;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    _attempt++;
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _slow = true);
    });
    final started = DateTime.now();
    final user = FirebaseAuth.instance.currentUser;
    final route = await PartnerAccount.routeFor(user);
    final wait = _minShow - DateTime.now().difference(started);
    if (wait > Duration.zero) await Future.delayed(wait);
    if (!mounted) return;
    if (route == '/splash') {
      // still timing out: try again (after a short pause) without leaving
      setState(() => _slow = true);
      await Future.delayed(Duration(seconds: math.min(2 * _attempt, 8)));
      if (mounted) _go();
      return;
    }
    _slowTimer?.cancel();
    if (user != null) context.read<PartnerAccount>().start();
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      settings: RouteSettings(name: route),
      transitionDuration: const Duration(milliseconds: 520),
      pageBuilder: (ctx, _, __) => _builderFor(ctx, route),
      transitionsBuilder: (_, a, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: ScaleTransition(
          scale: Tween(begin: 1.04, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    ));
  }

  Widget _builderFor(BuildContext ctx, String route) {
    final routes = (ctx.findAncestorWidgetOfExactType<MaterialApp>())?.routes ?? const {};
    final b = routes[route];
    return b == null ? const SizedBox() : b(ctx);
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  Animation<double> _seg(double a, double b, [Curve c = Curves.easeOutCubic]) =>
      CurvedAnimation(parent: _intro, curve: Interval(a, b, curve: c));

  @override
  Widget build(BuildContext context) {
    final logo = _seg(0.0, 0.55, Curves.elasticOut);
    final word = _seg(0.0, 0.35);
    final tag = _seg(0.50, 0.90);
    final trail = _seg(0.55, 1.0, Curves.easeInOutCubic);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BorlaColors.ink,
        body: LiquidBackground(
          dark: true,
          child: SafeArea(
            child: Column(children: [
              const Spacer(flex: 5),
              // Borla WMS logo (bwmslogo.png: white "BORLA" + green "WMS",
              // transparent background, made for dark screens). The PNG has
              // wide empty margins, so it is cropped to the logo band, and the
              // pulse rings sit behind the recycling globe (the "O").
              LayoutBuilder(builder: (_, c) {
                final w = math.min(c.maxWidth - 48, 360.0);
                const band = 0.36; // logo band height / image height
                final h = w * band;
                final globe = Offset(w * 0.37, h * 0.49); // centre of the globe in the cropped logo
                return SizedBox(
                  width: w,
                  height: h + 40,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_intro, _loop]),
                    builder: (_, __) => Stack(clipBehavior: Clip.none, children: [
                      Positioned.fill(
                        top: 20,
                        child: CustomPaint(painter: _RingsPainter(_loop.value, _intro.value, center: globe, base: w * 0.13)),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 20,
                        height: h,
                        child: Opacity(
                          opacity: word.value.clamp(0.0, 1.0),
                          child: Transform.scale(
                            scale: 0.6 + 0.4 * logo.value,
                            alignment: Alignment(globe.dx / w * 2 - 1, globe.dy / h * 2 - 1),
                            child: ClipRect(
                              child: OverflowBox(
                                maxWidth: w,
                                maxHeight: w,
                                alignment: const Alignment(0, 0.04),
                                child: Image.asset('assets/images/bwmslogo.png',
                                    width: w, height: w, fit: BoxFit.contain, filterQuality: FilterQuality.high),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                );
              }),
              const SizedBox(height: 10),
              AnimatedBuilder(
                animation: _intro,
                builder: (_, __) => Opacity(
                  opacity: tag.value.clamp(0.0, 1.0),
                  child: Text('COLLECT  ·  RECYCLE  ·  EARN',
                      style: BorlaText.label.copyWith(
                          color: BorlaColors.khaki, letterSpacing: 3.2 + 1.2 * (1 - tag.value))),
                ),
              ),
              const SizedBox(height: 26),
              // trail with a truck riding it
              SizedBox(
                width: 180,
                height: 26,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_intro, _loop]),
                  builder: (_, __) => CustomPaint(painter: _TrailPainter(trail.value, _loop.value)),
                ),
              ),
              const Spacer(flex: 4),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _slow
                    ? Padding(
                        key: const ValueKey('slow'),
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        child: Column(children: [
                          const Icon(Icons.wifi_tethering_error_rounded, color: BorlaColors.khaki, size: 20),
                          const SizedBox(height: 6),
                          Text('Slow connection — still trying…',
                              textAlign: TextAlign.center,
                              style: BorlaText.bodyS.copyWith(color: Colors.white70)),
                        ]),
                      )
                    : const SizedBox(key: ValueKey('ok'), height: 40),
              ),
              const SizedBox(height: 18),
              Text('© mLabs · Borla Gh',
                  style: BorlaText.bodyS.copyWith(color: Colors.white.withValues(alpha: 0.35), fontSize: 11)),
              const SizedBox(height: 14),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t, this.intro, {this.center, this.base = 56});
  final double t;
  final double intro;
  final Offset? center;
  final double base;

  @override
  void paint(Canvas canvas, Size size) {
    final c = center ?? size.center(Offset.zero);
    final fade = Curves.easeOut.transform(((intro - 0.3) / 0.7).clamp(0.0, 1.0));
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final r = base + p * base * 1.4;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = BorlaColors.lime.withValues(alpha: (1 - p) * 0.45 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter o) => o.t != t || o.intro != intro;
}

class _TrailPainter extends CustomPainter {
  _TrailPainter(this.reveal, this.t);
  final double reveal;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final w = size.width * reveal;
    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), track);
    if (w <= 0) return;
    canvas.drawLine(
      Offset(0, y),
      Offset(w, y),
      Paint()
        ..shader = const LinearGradient(colors: [BorlaColors.brand, BorlaColors.lime])
            .createShader(Rect.fromLTWH(0, 0, size.width, size.height))
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    if (reveal < 1) return;
    // a bright dot that keeps travelling once the trail is drawn
    final x = Curves.easeInOut.transform(t) * size.width;
    canvas.drawCircle(Offset(x, y), 7, Paint()..color = BorlaColors.lime.withValues(alpha: 0.25));
    canvas.drawCircle(Offset(x, y), 4, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_TrailPainter o) => o.reveal != reveal || o.t != t;
}
