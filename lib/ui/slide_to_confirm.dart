import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/borla_theme.dart';

/// Slide-to-confirm track. The thumb is a little Borla truck that leaves a
/// lime trail; the label shimmers; past 85% it snaps, the truck "drives off"
/// the end and [onSubmit] fires.
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.onSubmit,
    this.enabled = true,
    this.accent = BorlaColors.lime,
    this.icon = Icons.local_shipping_rounded,
  });

  final String label;
  final VoidCallback onSubmit;
  final bool enabled;
  final Color accent;
  final IconData icon;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm>
    with TickerProviderStateMixin {
  double _drag = 0; // 0..1
  bool _done = false;
  int _lastTick = 0;
  late final AnimationController _shimmer =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))
        ..repeat();
  late final AnimationController _settle =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 380))
        ..addListener(() => setState(() => _drag = (_from +
                (_to - _from) * Curves.easeOutBack.transform(_settle.value))
            .clamp(0.0, 1.0)));
  double _from = 0, _to = 0;

  @override
  void dispose() {
    _shimmer.dispose();
    _settle.dispose();
    super.dispose();
  }

  void _animateTo(double target, {VoidCallback? then}) {
    _from = _drag;
    _to = target;
    _settle
      ..reset()
      ..forward().whenComplete(() => then?.call());
  }

  @override
  Widget build(BuildContext context) {
    const h = 64.0, pad = 6.0, thumb = h - pad * 2;
    return LayoutBuilder(builder: (context, c) {
      final travel = c.maxWidth - thumb - pad * 2;
      final x = _drag * travel;
      return Opacity(
        opacity: widget.enabled ? 1 : 0.45,
        child: Container(
          height: h,
          decoration: BoxDecoration(
            color: BorlaColors.ink,
            borderRadius: BorderRadius.circular(h / 2),
            boxShadow: [
              BoxShadow(
                  color: BorlaColors.ink.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 8)),
            ],
          ),
          child: Stack(
            children: [
              // trail
              Positioned(
                left: pad,
                top: pad,
                bottom: pad,
                width: x + thumb,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(h),
                    gradient: LinearGradient(colors: [
                      widget.accent.withValues(alpha: 0.15),
                      widget.accent.withValues(alpha: 0.55),
                    ]),
                  ),
                ),
              ),
              // shimmering label
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.only(left: thumb + 18, right: 18),
                  child: Center(
                    child: Opacity(
                      opacity: (1 - _drag * 1.6).clamp(0.0, 1.0),
                      child: AnimatedBuilder(
                        animation: _shimmer,
                        builder: (_, child) => ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: (r) {
                            final p = _shimmer.value * 2 - 0.5;
                            return LinearGradient(
                              colors: const [
                                Colors.white54,
                                Colors.white,
                                Colors.white54
                              ],
                              stops: [
                                (p - 0.2).clamp(0.0, 1.0),
                                p.clamp(0.0, 1.0),
                                (p + 0.2).clamp(0.0, 1.0)
                              ],
                            ).createShader(r);
                          },
                          child: child,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontFamily: BorlaText.body,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                      color: Colors.white)),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.keyboard_double_arrow_right_rounded,
                                color: Colors.white, size: 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // thumb
              Positioned(
                left: pad + x,
                top: pad,
                child: GestureDetector(
                  onHorizontalDragUpdate: !widget.enabled || _done
                      ? null
                      : (d) {
                          setState(() =>
                              _drag = (_drag + d.delta.dx / travel).clamp(0.0, 1.0));
                          final tick = (_drag * 8).floor();
                          if (tick != _lastTick) {
                            _lastTick = tick;
                            HapticFeedback.selectionClick();
                          }
                        },
                  onHorizontalDragEnd: !widget.enabled || _done
                      ? null
                      : (_) {
                          if (_drag > 0.85) {
                            _done = true;
                            HapticFeedback.heavyImpact();
                            _animateTo(1, then: () {
                              widget.onSubmit();
                              Future.delayed(const Duration(milliseconds: 900), () {
                                if (!mounted) return;
                                _done = false;
                                _animateTo(0);
                              });
                            });
                          } else {
                            _animateTo(0);
                          }
                        },
                  child: Container(
                    width: thumb,
                    height: thumb,
                    decoration: BoxDecoration(
                      color: widget.accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                            color: widget.accent.withValues(alpha: 0.6),
                            blurRadius: 16),
                      ],
                    ),
                    child: Transform.rotate(
                      angle: math.sin(_drag * math.pi * 6) * 0.08,
                      child: Icon(
                        _done ? Icons.check_rounded : widget.icon,
                        color: BorlaColors.ink,
                        size: 26,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
