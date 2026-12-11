import 'package:flutter/material.dart';

import '../theme/borla_theme.dart';

/// A soft light sweep over grey placeholder shapes, shown while data loads
/// instead of a spinner. Wrap any tree of [SkeletonBox]es in one [Shimmer].
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.dark = false});
  final Widget child;
  final bool dark;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.dark ? Colors.white.withValues(alpha: 0.10) : BorlaColors.line.withValues(alpha: 0.75);
    final hi = widget.dark ? Colors.white.withValues(alpha: 0.28) : Colors.white;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) {
        final t = _c.value * 2 - 0.5; // -0.5 → 1.5 so the sweep fully enters and leaves
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [base, hi, base],
            stops: [(t - 0.25).clamp(0.0, 1.0), t.clamp(0.0, 1.0), (t + 0.25).clamp(0.0, 1.0)],
          ).createShader(r),
          child: child,
        );
      },
    );
  }
}

/// A grey placeholder block. Put several inside a [Shimmer].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = 8, this.circle = false});
  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) => Container(
        width: circle ? height : width,
        height: height,
        decoration: BoxDecoration(
          color: BorlaColors.line,
          shape: circle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: circle ? null : BorderRadius.circular(radius),
        ),
      );
}

/// A list of card-shaped skeletons, for list screens while they load.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 4, this.padding = const EdgeInsets.fromLTRB(16, 6, 16, 40)});
  final int count;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Shimmer(
        child: ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          itemCount: count,
          itemBuilder: (_, __) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: BorlaColors.card, borderRadius: BorderRadius.circular(22)),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                SkeletonBox(width: 56, height: 56, radius: 16),
                SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SkeletonBox(width: 160, height: 16),
                    SizedBox(height: 8),
                    SkeletonBox(width: 220, height: 12),
                  ]),
                ),
              ]),
              SizedBox(height: 14),
              Row(children: [
                SkeletonBox(width: 70, height: 24, radius: 12),
                SizedBox(width: 6),
                SkeletonBox(width: 60, height: 24, radius: 12),
              ]),
              SizedBox(height: 14),
              Row(children: [
                Expanded(child: SkeletonBox(height: 44, radius: 14)),
                SizedBox(width: 8),
                Expanded(child: SkeletonBox(height: 44, radius: 14)),
              ]),
            ]),
          ),
        ),
      );
}
