import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/borla_theme.dart';
import 'glass.dart';

export 'glass.dart';

/// Small building blocks used across the partner app.

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.dark = false,
    this.onTap,
    this.accent = BorlaColors.forest,
  });
  final String label;
  final String value;
  final IconData? icon;
  final bool dark;
  final VoidCallback? onTap;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final body = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: dark ? Colors.white12 : BorlaColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: dark ? BorlaColors.khaki : accent),
            const SizedBox(height: 8),
          ],
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: TextStyle(
                    fontFamily: BorlaText.display,
                    fontWeight: FontWeight.w800,
                    fontSize: 21,
                    color: dark ? Colors.white : BorlaColors.ink)),
          ),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: dark ? Colors.white60 : BorlaColors.slate)),
        ],
      ),
    );
    return onTap == null ? body : Pressable(onTap: onTap, child: body);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing, this.kicker});
  final String title;
  final String? kicker;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (kicker != null) Text(kicker!.toUpperCase(), style: BorlaText.label),
                Text(title, style: BorlaText.h2),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// One-paragraph "how this works" hint with a khaki stripe.
class HowTo extends StatelessWidget {
  const HowTo({super.key, required this.title, required this.steps, this.icon = Icons.lightbulb_rounded});
  final String title;
  final List<String> steps;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: BorlaColors.khakiLight.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
        border: const Border(left: BorderSide(color: BorlaColors.khakiDeep, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 18, color: BorlaColors.khakiDeep),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 8),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: const BoxDecoration(color: BorlaColors.khakiDeep, shape: BoxShape.circle),
                  child: Center(
                      child: Text('${i + 1}',
                          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900))),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(steps[i], style: BorlaText.bodyS.copyWith(color: BorlaColors.ink))),
              ]),
            ),
        ],
      ),
    );
  }
}

/// Plain vertical bar chart (no chart package). Values are drawn relative
/// to the max; the highlighted bar is the latest period.
class MiniBars extends StatelessWidget {
  const MiniBars({
    super.key,
    required this.values,
    required this.labels,
    this.height = 140,
    this.dark = false,
    this.format,
  });
  final List<double> values;
  final List<String> labels;
  final double height;
  final bool dark;
  final String Function(double)? format;

  @override
  Widget build(BuildContext context) {
    final maxV = values.isEmpty ? 1.0 : math.max(1.0, values.reduce(math.max));
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (values[i] > 0)
                      FittedBox(
                        child: Text(format?.call(values[i]) ?? values[i].toStringAsFixed(0),
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: dark ? Colors.white70 : BorlaColors.slate)),
                      ),
                    const SizedBox(height: 4),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: values[i] / maxV),
                      duration: Duration(milliseconds: 600 + i * 80),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => Container(
                        height: math.max(4.0, (height - 44) * v),
                        decoration: BoxDecoration(
                          color: i == values.length - 1
                              ? (dark ? BorlaColors.lime : BorlaColors.forest)
                              : (dark ? Colors.white24 : BorlaColors.khaki),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(labels[i],
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: dark ? Colors.white60 : BorlaColors.slate)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bottom-sheet container used everywhere.
Future<T?> showBorlaSheet<T>(BuildContext context, Widget child, {bool dismissible = true}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.92),
        decoration: const BoxDecoration(
          color: BorlaColors.paper,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: child,
      ),
    ),
  );
}

class Grabber extends StatelessWidget {
  const Grabber({super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          margin: const EdgeInsets.only(top: 10, bottom: 6),
          width: 44,
          height: 5,
          decoration: BoxDecoration(color: BorlaColors.line, borderRadius: BorderRadius.circular(3)),
        ),
      );
}

Future<bool> confirm(BuildContext context, String title, {String? body, String yes = 'Yes', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: BorlaColors.paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      title: Text(title, style: BorlaText.h2),
      content: body == null ? null : Text(body, style: BorlaText.bodyS),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(yes, style: TextStyle(color: danger ? BorlaColors.clay : BorlaColors.forest, fontWeight: FontWeight.w800))),
      ],
    ),
  );
  return r == true;
}

String durationText(Duration d) {
  if (d.inMinutes < 1) return '${d.inSeconds}s';
  if (d.inHours < 1) return '${d.inMinutes} min';
  return '${d.inHours} h ${d.inMinutes % 60} min';
}

const monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
