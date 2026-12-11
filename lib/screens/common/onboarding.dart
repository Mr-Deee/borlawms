import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/borla_theme.dart';
import '../../ui/glass.dart';
import 'auth_screen.dart';

/// Story-style onboarding: four hand-drawn animated scenes, auto-advance
/// bars at the top (tap left/right like stories), swipeable.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _Slide {
  const _Slide(this.kicker, this.title, this.highlight, this.body, this.scene);
  final String kicker;
  final String title; // contains [highlight]
  final String highlight;
  final String body;
  final int scene;
}

const _slides = [
  _Slide('01 — COLLECT', 'Jobs come\nto you.', 'to you.',
      'Go online once. Pickups near you ring through — even with the app closed — with distance, bin and fare up front.', 0),
  _Slide('02 — FLEET', 'Run a whole\nfleet.', 'fleet.',
      'Add tricycles and trucks, attach drivers with an invite code, or ask Borla to find a driver for an idle vehicle.', 1),
  _Slide('03 — EARNINGS', 'Every cedi,\ncounted.', 'counted.',
      'Each pickup is logged with time taken and amount. See today, this week, this month — and where the month is heading.', 2),
  _Slide('04 — RECYCLE & BINS', 'Recycle it.\nSell the bins.', 'Sell',
      'Recyclers weigh, photograph and pay on the spot. Bin sellers list stock, prices and outlets customers can visit.', 3),
];

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  final _pager = PageController();
  late final AnimationController _scene =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))
        ..repeat();
  late final AnimationController _bar =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next(auto: true);
        });
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _bar.forward();
  }

  @override
  void dispose() {
    _pager.dispose();
    _scene.dispose();
    _bar.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0) return;
    if (i >= _slides.length) {
      _finish();
      return;
    }
    _pager.animateToPage(i,
        duration: const Duration(milliseconds: 520), curve: Curves.easeOutCubic);
  }

  void _next({bool auto = false}) {
    if (auto && _page == _slides.length - 1) return; // wait on last page
    _go(_page + 1);
  }

  void _finish() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 650),
      pageBuilder: (_, a, __) => const AuthScreen(startWithSignUp: true),
      transitionsBuilder: (_, a, __, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(
            scale: Tween(begin: 1.06, end: 1.0)
                .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BorlaColors.ink,
        body: LiquidBackground(
          dark: true,
          child: SafeArea(
            child: Stack(
              children: [
                PageView.builder(
                  controller: _pager,
                  itemCount: _slides.length,
                  onPageChanged: (i) {
                    HapticFeedback.selectionClick();
                    setState(() => _page = i);
                    _bar
                      ..reset()
                      ..forward();
                  },
                  itemBuilder: (_, i) => _SlideView(
                    slide: _slides[i],
                    scene: _scene,
                    sceneHeight: size.height * 0.46,
                    active: i == _page,
                  ),
                ),
                // tap zones like stories
                Positioned.fill(
                  top: 60,
                  bottom: 160,
                  child: Row(children: [
                    Expanded(
                        child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: () => _go(_page - 1))),
                    Expanded(
                        child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: () => _next())),
                  ]),
                ),
                // progress bars + skip
                Positioned(
                  left: 20,
                  right: 20,
                  top: 12,
                  child: Row(
                    children: [
                      for (var i = 0; i < _slides.length; i++) ...[
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: SizedBox(
                              height: 4,
                              child: AnimatedBuilder(
                                animation: _bar,
                                builder: (_, __) => LinearProgressIndicator(
                                  value: i < _page
                                      ? 1
                                      : i == _page
                                          ? _bar.value
                                          : 0,
                                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                                  valueColor: const AlwaysStoppedAnimation(BorlaColors.khaki),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (i < _slides.length - 1) const SizedBox(width: 6),
                      ],
                      const SizedBox(width: 14),
                      GestureDetector(
                        onTap: _finish,
                        child: Text('Skip',
                            style: BorlaText.bodyM.copyWith(
                                color: Colors.white70, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
                // CTA
                Positioned(
                  left: 22,
                  right: 22,
                  bottom: 24,
                  child: _Cta(
                    last: _page == _slides.length - 1,
                    onTap: () => _page == _slides.length - 1 ? _finish() : _next(),
                    onSignIn: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute(builder: (_) => const AuthScreen())),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView({
    required this.slide,
    required this.scene,
    required this.sceneHeight,
    required this.active,
  });
  final _Slide slide;
  final Animation<double> scene;
  final double sceneHeight;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 44, 22, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: sceneHeight,
            width: double.infinity,
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: scene,
                builder: (_, __) => CustomPaint(
                  painter: _ScenePainter(slide.scene, scene.value),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          AnimatedOpacity(
            opacity: active ? 1 : 0,
            duration: const Duration(milliseconds: 400),
            child: Text(slide.kicker,
                style: BorlaText.label.copyWith(color: BorlaColors.khaki)),
          ),
          const SizedBox(height: 10),
          _HighlightTitle(
              text: slide.title, highlight: slide.highlight, active: active),
          const SizedBox(height: 12),
          AnimatedSlide(
            offset: active ? Offset.zero : const Offset(0, 0.3),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: active ? 1 : 0,
              duration: const Duration(milliseconds: 600),
              child: Text(slide.body,
                  style: BorlaText.bodyM.copyWith(
                      color: Colors.white.withValues(alpha: 0.72), fontSize: 15)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Headline where one phrase gets a hand-drawn lime marker swipe.
class _HighlightTitle extends StatelessWidget {
  const _HighlightTitle(
      {required this.text, required this.highlight, required this.active});
  final String text;
  final String highlight;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final i = text.indexOf(highlight);
    final style = BorlaText.hero.copyWith(color: Colors.white, fontSize: 38);
    final before = i < 0 ? text : text.substring(0, i);
    final after = i < 0 ? '' : text.substring(i + highlight.length);
    return TweenAnimationBuilder<double>(
      key: ValueKey(active),
      tween: Tween(begin: 0, end: active ? 1 : 0),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Opacity(
        opacity: (v * 1.6).clamp(0.0, 1.0),
        child: Text.rich(
          TextSpan(style: style, children: [
            TextSpan(text: before),
            if (i >= 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: CustomPaint(
                  painter: _MarkerPainter(((v - 0.3) / 0.7).clamp(0.0, 1.0)),
                  child: Text(highlight,
                      style: style.copyWith(color: BorlaColors.ink)),
                ),
              ),
            TextSpan(text: after),
          ]),
        ),
      ),
    );
  }
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.p);
  final double p;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(-6, size.height * 0.12, (size.width + 12) * p,
        size.height * 0.82);
    final path = Path()
      ..moveTo(r.left + 4, r.top + 3)
      ..quadraticBezierTo(r.center.dx, r.top - 2, r.right, r.top + 1)
      ..lineTo(r.right - 3, r.bottom)
      ..quadraticBezierTo(r.center.dx, r.bottom + 3, r.left, r.bottom - 2)
      ..close();
    canvas.drawPath(path, Paint()..color = BorlaColors.khaki);
  }

  @override
  bool shouldRepaint(_MarkerPainter o) => o.p != p;
}

class _Cta extends StatelessWidget {
  const _Cta({required this.last, required this.onTap, required this.onSignIn});
  final bool last;
  final VoidCallback onTap;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: last
                ? const SizedBox.shrink()
                : TextButton(
                    key: const ValueKey('signin'),
                    onPressed: onSignIn,
                    style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        foregroundColor: Colors.white),
                    child: const Text('I already have an account',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
          ),
        ),
        Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutBack,
            height: 64,
            width: last ? MediaQuery.of(context).size.width - 44 : 64,
            decoration: BoxDecoration(
              color: BorlaColors.khaki,
              borderRadius: BorderRadius.circular(32),
              boxShadow: [
                BoxShadow(
                    color: BorlaColors.khaki.withValues(alpha: 0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 8)),
              ],
            ),
            child: ClipRect(
              child: Center(
                child: last
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text("Let's get rolling",
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                  fontFamily: BorlaText.display,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                  color: BorlaColors.ink)),
                          SizedBox(width: 10),
                          Icon(Icons.arrow_forward_rounded, color: BorlaColors.ink),
                        ],
                      )
                    : const Icon(Icons.arrow_forward_rounded,
                        color: BorlaColors.ink, size: 28),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── scenes ─────────────────────────

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene, this.t);
  final int scene;
  final double t;

  double _ease(double x) => 1 - math.pow(1 - x.clamp(0.0, 1.0), 3).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    switch (scene) {
      case 0:
        _jobs(canvas, size);
        break;
      case 1:
        _fleet(canvas, size);
        break;
      case 2:
        _money(canvas, size);
        break;
      default:
        _bins(canvas, size);
    }
  }

  // phone with a job card sliding up, ping rings behind
  void _jobs(Canvas c, Size s) {
    final center = Offset(s.width / 2, s.height * 0.52);
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1;
      c.drawCircle(center, 40 + p * s.width * 0.42,
          Paint()
            ..color = BorlaColors.khaki.withValues(alpha: 0.35 * (1 - p))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
    final phone = RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: s.width * 0.42, height: s.height * 0.86), const Radius.circular(26));
    c.drawRRect(phone, Paint()..color = const Color(0xFF0B1F17));
    c.drawRRect(phone,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    final screen = phone.deflate(8);
    c.save();
    c.clipRRect(screen);
    c.drawRRect(screen, Paint()..color = const Color(0xFF14523B));
    final street = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 8;
    for (var i = 1; i < 5; i++) {
      final y = screen.top + screen.height * i / 5;
      c.drawLine(Offset(screen.left, y), Offset(screen.right, y - 10), street);
    }
    // job card
    final up = _ease((t - 0.15) / 0.3) - _ease((t - 0.85) / 0.15);
    final cardTop = screen.bottom - (screen.height * 0.46) * up;
    final card = RRect.fromLTRBR(screen.left + 6, cardTop, screen.right - 6, cardTop + screen.height * 0.44,
        const Radius.circular(16));
    c.drawRRect(card, Paint()..color = BorlaColors.paper);
    final txt = TextPainter(
      text: const TextSpan(children: [
        TextSpan(
            text: 'NEW PICKUP\n',
            style: TextStyle(fontSize: 8, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: BorlaColors.khakiDeep)),
        TextSpan(
            text: '1.2 km · 240 L\n',
            style: TextStyle(fontFamily: BorlaText.display, fontSize: 14, fontWeight: FontWeight.w800, color: BorlaColors.ink)),
        TextSpan(text: 'GH₵ 55', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: BorlaColors.forest)),
      ]),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: card.width - 20);
    txt.paint(c, Offset(card.left + 10, card.top + 10));
    final btn = RRect.fromLTRBR(card.left + 10, card.bottom - 30, card.right - 10, card.bottom - 10, const Radius.circular(10));
    c.drawRRect(btn, Paint()..color = BorlaColors.forest);
    c.restore();
  }

  void _trike(Canvas c, Offset o, double scale, {bool driver = false}) {
    c.save();
    c.translate(o.dx, o.dy);
    c.scale(scale);
    final body = Paint()..color = BorlaColors.forest;
    c.drawRRect(RRect.fromLTRBR(-40, -34, 14, 0, const Radius.circular(6)), Paint()..color = BorlaColors.khaki);
    c.drawRRect(RRect.fromLTRBR(14, -26, 40, 0, const Radius.circular(8)), body);
    c.drawRect(const Rect.fromLTRB(20, -22, 34, -12), Paint()..color = Colors.white.withValues(alpha: 0.7));
    final wheel = Paint()..color = const Color(0xFF0B1F17);
    for (final x in [-28.0, 0.0, 32.0]) {
      c.drawCircle(Offset(x, 4), 8, wheel);
      c.drawCircle(Offset(x, 4), 3, Paint()..color = Colors.white54);
    }
    if (driver) {
      c.drawCircle(const Offset(27, -36), 7, Paint()..color = BorlaColors.amber);
    }
    c.restore();
  }

  void _fleet(Canvas c, Size s) {
    final ground = s.height * 0.78;
    c.drawLine(Offset(0, ground + 14), Offset(s.width, ground + 14),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.15)
          ..strokeWidth = 2);
    for (var i = 0; i < 3; i++) {
      final arrive = _ease((t - i * 0.15) / 0.35);
      final x = -80 + (s.width * (0.22 + i * 0.28) + 80) * arrive;
      _trike(c, Offset(x, ground), 1.1, driver: t > 0.55 + i * 0.1);
      if (t > 0.55 + i * 0.1) {
        final p = ((t - 0.55 - i * 0.1) / 0.15).clamp(0.0, 1.0);
        final tp = TextPainter(
            text: TextSpan(
                text: i == 2 ? 'Borla finding…' : 'Driver ✓',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: (i == 2 ? BorlaColors.amber : BorlaColors.khaki).withValues(alpha: p))),
            textDirection: TextDirection.ltr)
          ..layout();
        tp.paint(c, Offset(x - tp.width / 2, ground - 70 - 10 * p));
      }
    }
    // dashboard card
    final card = RRect.fromLTRBR(s.width * 0.08, s.height * 0.05, s.width * 0.92, s.height * 0.4, const Radius.circular(22));
    c.drawRRect(card, Paint()..color = Colors.white.withValues(alpha: 0.08));
    final n = (3 * _ease(t / 0.6)).round();
    final tp = TextPainter(
      text: TextSpan(children: [
        const TextSpan(
            text: 'MY FLEET\n',
            style: TextStyle(fontSize: 10, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: Colors.white60)),
        TextSpan(
            text: '$n vehicles · ${math.min(n, 2)} drivers',
            style: const TextStyle(fontFamily: BorlaText.display, fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
      ]),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: card.width - 32);
    tp.paint(c, Offset(card.left + 18, card.top + 18));
  }

  void _money(Canvas c, Size s) {
    final base = s.height * 0.86;
    const vals = [0.35, 0.5, 0.42, 0.66, 0.58, 0.92];
    final w = s.width * 0.11;
    for (var i = 0; i < vals.length; i++) {
      final grow = _ease((t - i * 0.06) / 0.4);
      final h = s.height * 0.5 * vals[i] * grow;
      final x = s.width * 0.1 + i * (w + s.width * 0.03);
      c.drawRRect(RRect.fromLTRBR(x, base - h, x + w, base, const Radius.circular(8)),
          Paint()..color = i == vals.length - 1 ? BorlaColors.khaki : Colors.white.withValues(alpha: 0.18));
    }
    final total = (2840 * _ease(t / 0.7)).round();
    final tp = TextPainter(
      text: TextSpan(children: [
        const TextSpan(
            text: 'THIS MONTH\n',
            style: TextStyle(fontSize: 10, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: Colors.white60)),
        TextSpan(
            text: 'GH₵ ${total.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}',
            style: const TextStyle(fontFamily: BorlaText.display, fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white)),
        const TextSpan(
            text: '\n52 pickups · avg 24 min',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white70)),
      ]),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: s.width * 0.9);
    tp.paint(c, Offset(s.width * 0.08, s.height * 0.04));
  }

  void _bins(Canvas c, Size s) {
    final base = s.height * 0.84;
    const sizes = [0.18, 0.26, 0.34, 0.44, 0.56];
    var x = s.width * 0.06;
    for (var i = 0; i < sizes.length; i++) {
      final pop = Curves.elasticOut.transform(((t - i * 0.08) / 0.4).clamp(0.0, 1.0));
      final h = s.height * sizes[i] * pop;
      final w = 26 + i * 9.0;
      final body = Path()
        ..moveTo(x, base - h)
        ..lineTo(x + w, base - h)
        ..lineTo(x + w * 0.9, base)
        ..lineTo(x + w * 0.1, base)
        ..close();
      c.drawPath(body, Paint()..color = i.isEven ? BorlaColors.forest : const Color(0xFF2BB34A));
      c.drawRRect(RRect.fromLTRBR(x - 3, base - h - 7, x + w + 3, base - h + 1, const Radius.circular(3)),
          Paint()..color = BorlaColors.khaki);
      x += w + 12;
    }
    // recycle arrows top-right
    final o = Offset(s.width * 0.78, s.height * 0.22);
    final p = Paint()
      ..color = BorlaColors.khaki
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final a = t * 2 * math.pi * 0.5 + i * 2 * math.pi / 3;
      c.drawArc(Rect.fromCircle(center: o, radius: 34), a, 1.5, false, p);
    }
  }

  @override
  bool shouldRepaint(_ScenePainter o) => o.t != t || o.scene != scene;
}
