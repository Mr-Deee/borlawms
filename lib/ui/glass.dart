import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/borla_theme.dart';

/// Frosted "liquid glass" surface: blur + translucent fill + hairline
/// highlight border + soft inner sheen.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.blur = 18,
    this.tint = Colors.white,
    this.opacity = 0.62,
    this.padding = const EdgeInsets.all(16),
    this.borderOpacity = 0.55,
    this.shadow = true,
  });

  final Widget child;
  final double radius;
  final double blur;
  final Color tint;
  final double opacity;
  final EdgeInsetsGeometry padding;
  final double borderOpacity;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: BorlaColors.ink.withValues(alpha: 0.14),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                  spreadRadius: -8,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  tint.withValues(alpha: math.min(1.0, opacity + 0.12)),
                  tint.withValues(alpha: opacity),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: borderOpacity),
                width: 1.1,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Slow-moving organic blobs behind a page. Cheap: one painter, one ticker.
class LiquidBackground extends StatefulWidget {
  const LiquidBackground({
    super.key,
    this.dark = false,
    this.child,
    this.colors,
  });

  final bool dark;
  final Widget? child;
  final List<Color>? colors;

  @override
  State<LiquidBackground> createState() => _LiquidBackgroundState();
}

class _LiquidBackgroundState extends State<LiquidBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 18))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors ??
        (widget.dark
            ? const [Color(0xFF1F6B4A), Color(0xFF5BC236), Color(0xFF0F3D2E)]
            : const [Color(0xFFC9B98F), Color(0xFF9EDDB5), Color(0xFFE9E0C8)]);
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: widget.dark ? BorlaColors.night : null,
            color: widget.dark ? null : BorlaColors.paper,
          ),
        ),
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => CustomPaint(
              painter: _BlobPainter(_c.value, colors, widget.dark),
            ),
          ),
        ),
        if (widget.child != null) widget.child!,
      ],
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.t, this.colors, this.dark);
  final double t;
  final List<Color> colors;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final a = t * 2 * math.pi;
    final blobs = <(Offset, double, Color)>[
      (
        Offset(size.width * (0.15 + 0.1 * math.sin(a)),
            size.height * (0.12 + 0.05 * math.cos(a * 2))),
        size.width * 0.55,
        colors[0],
      ),
      (
        Offset(size.width * (0.95 + 0.08 * math.cos(a)),
            size.height * (0.45 + 0.07 * math.sin(a))),
        size.width * 0.5,
        colors[1],
      ),
      (
        Offset(size.width * (0.3 + 0.12 * math.sin(a + 1.4)),
            size.height * (0.95 + 0.04 * math.cos(a))),
        size.width * 0.6,
        colors[2],
      ),
    ];
    for (final b in blobs) {
      final paint = Paint()
        ..shader = RadialGradient(colors: [
          b.$3.withValues(alpha: dark ? 0.45 : 0.55),
          b.$3.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: b.$1, radius: b.$2));
      canvas.drawCircle(b.$1, b.$2, paint);
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) => old.t != t;
}

/// Shrinks slightly while pressed and fires a light haptic.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _down = false);
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Standard page shell for every secondary screen: paper background with
/// drifting blobs, oversized editorial title, round glass back button.
class BorlaPage extends StatelessWidget {
  const BorlaPage({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const [],
    this.dark = false,
    this.floating,
    this.showBack = true,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final bool dark;
  final Widget? floating;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.white : BorlaColors.ink;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: floating,
        body: LiquidBackground(
          dark: dark,
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      if (showBack && Navigator.of(context).canPop())
                        RoundGlassButton(
                          icon: Icons.arrow_back_rounded,
                          dark: dark,
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                      const Spacer(),
                      ...actions,
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 22, 4),
                  child: Text(title,
                      style: BorlaText.hero.copyWith(color: fg)),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 2, 22, 8),
                    child: Text(subtitle!,
                        style: BorlaText.bodyM.copyWith(
                            color: fg.withValues(alpha: 0.65))),
                  ),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RoundGlassButton extends StatelessWidget {
  const RoundGlassButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.dark = false,
    this.badge,
    this.size = 46,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool dark;
  final String? badge;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: Glass(
              radius: size / 2,
              padding: EdgeInsets.zero,
              tint: dark ? BorlaColors.ink : Colors.white,
              opacity: dark ? 0.35 : 0.7,
              borderOpacity: dark ? 0.18 : 0.7,
              child: Center(
                child: Icon(icon,
                    size: size * 0.46,
                    color: dark ? Colors.white : BorlaColors.ink),
              ),
            ),
          ),
          if (badge != null)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: BorlaColors.amber,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(badge!,
                    style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: BorlaColors.ink)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Small rounded tag, e.g. "PENDING", "PAID".
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = BorlaColors.moss, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(text.toUpperCase(),
              style: TextStyle(
                  fontFamily: BorlaText.body,
                  fontSize: 10.5,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w800,
                  color: color)),
        ],
      ),
    );
  }
}

/// Paper card with hairline border, used for list rows.
class PaperCard extends StatelessWidget {
  const PaperCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color = BorlaColors.card,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BorlaColors.line),
        boxShadow: [
          BoxShadow(
            color: BorlaColors.ink.withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: BorlaColors.mint,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Icon(icon, size: 40, color: BorlaColors.moss),
              ),
            ),
            const SizedBox(height: 18),
            Text(title, style: BorlaText.h2, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(message,
                style: BorlaText.bodyS, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// Fades + slides children in one after another.
class Stagger extends StatelessWidget {
  const Stagger({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + math.min(index, 8) * 70),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: c),
      ),
      child: child,
    );
  }
}

void borlaToast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      backgroundColor: error ? BorlaColors.clay : BorlaColors.ink,
      content: Row(children: [
        Icon(error ? Icons.error_outline_rounded : Icons.check_circle_rounded,
            color: error ? Colors.white : BorlaColors.lime, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(msg)),
      ]),
    ));
}
