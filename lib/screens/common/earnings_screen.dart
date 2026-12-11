import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/ledger.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../../ui/shimmer.dart';

/// Earnings for every partner type. Each completed job/collection/order
/// is one row: customer first name, what it was, how long it took, amount.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  String _range = 'Month';

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final type = acc.type ?? PartnerType.collector;
    final owner = type == PartnerType.fleet || (type == PartnerType.recycler && acc.role == 'owner');
    return BorlaPage(
      title: 'Earnings',
      subtitle: switch (type) {
        PartnerType.collector => 'Every pickup, what it paid and how long it took.',
        PartnerType.recycler => 'Collections, weight and value – yours and your pickers\'.',
        PartnerType.binSeller => 'Bins sold and what they brought in.',
        PartnerType.fleet => 'What each vehicle and driver brought in.',
      },
      body: StreamBuilder<List<LedgerEntry>>(
        stream: Ledger.stream(),
        builder: (_, mine) => StreamBuilder<List<LedgerEntry>>(
          stream: owner && acc.uid != null ? Ledger.stream(fleetOwner: acc.uid) : Stream.value(const <LedgerEntry>[]),
          builder: (_, team) {
            final seen = <String>{};
            final all = [...?mine.data, ...?team.data].where((e) => seen.add(e.id)).toList()
              ..sort((a, b) => b.at.compareTo(a.at));
            return _body(all, type, owner, mine.connectionState == ConnectionState.waiting && all.isEmpty);
          },
        ),
      ),
    );
  }

  Widget _body(List<LedgerEntry> all, PartnerType type, bool owner, bool loading) {
    final s = LedgerSummary(all);
    final now = DateTime.now();
    final from = switch (_range) {
      'Today' => DateTime(now.year, now.month, now.day),
      'Week' => DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1)),
      'Month' => DateTime(now.year, now.month),
      _ => DateTime(2000),
    };
    final rows = all.where((e) => !e.at.isBefore(from)).toList();
    final vs = s.vsLastMonth;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(gradient: BorlaColors.night, borderRadius: BorderRadius.circular(28)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(DateFormat('MMMM').format(now).toUpperCase(),
                  style: const TextStyle(color: BorlaColors.khaki, letterSpacing: 1.6, fontWeight: FontWeight.w900, fontSize: 11)),
              const Spacer(),
              if (vs != null)
                Tag('${vs >= 0 ? '▲' : '▼'} ${(vs.abs() * 100).toStringAsFixed(0)}% vs last month',
                    color: vs >= 0 ? BorlaColors.lime : const Color(0xFFFF9A7A)),
            ]),
            const SizedBox(height: 6),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: s.month),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => Text(cedi(v), style: BorlaText.money.copyWith(color: Colors.white, fontSize: 38)),
            ),
            Text('On pace for about ${cedi(s.projectedMonth, decimals: false)} this month',
                style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            const SizedBox(height: 18),
            MiniBars(
              dark: true,
              values: s.monthly,
              labels: [for (final m in s.months) monthsShort[m.month - 1]],
              format: (v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(0),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: StatTile(label: 'today', value: cedi(s.today, decimals: false), icon: Icons.today_rounded)),
          const SizedBox(width: 8),
          Expanded(child: StatTile(label: 'this week', value: cedi(s.week, decimals: false), icon: Icons.date_range_rounded)),
          const SizedBox(width: 8),
          Expanded(child: StatTile(label: 'all time', value: cedi(s.total, decimals: false), icon: Icons.savings_rounded)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
              child: StatTile(
                  label: switch (type) {
                    PartnerType.binSeller => 'orders this month',
                    PartnerType.recycler => 'collections',
                    _ => 'pickups this month',
                  },
                  value: '${s.jobsMonth}',
                  icon: Icons.task_alt_rounded)),
          const SizedBox(width: 8),
          Expanded(
              child: StatTile(
                  label: type == PartnerType.recycler
                      ? 'kg collected'
                      : type == PartnerType.binSeller
                          ? 'bins sold'
                          : 'avg per job',
                  value: type == PartnerType.recycler
                      ? s.kgMonth.toStringAsFixed(0)
                      : type == PartnerType.binSeller
                          ? '${s.unitsMonth}'
                          : cedi(s.avgPerJob, decimals: false),
                  icon: Icons.analytics_rounded)),
          const SizedBox(width: 8),
          Expanded(
              child: StatTile(
                  label: 'avg time',
                  value: s.avgDuration == null ? '—' : durationText(s.avgDuration!),
                  icon: Icons.timer_rounded)),
        ]),
        if (owner && all.any((e) => e.driverName.isNotEmpty)) ...[
          const SectionTitle('By driver', kicker: 'This month'),
          ..._byDriver(all),
        ],
        const SectionTitle('Activity'),
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final r in const ['Today', 'Week', 'Month', 'All'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(r),
                  selected: _range == r,
                  showCheckmark: false,
                  selectedColor: BorlaColors.forest,
                  labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _range == r ? Colors.white : BorlaColors.ink),
                  onSelected: (_) => setState(() => _range = r),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        if (loading)
          Shimmer(
            child: Column(children: [
              for (var i = 0; i < 5; i++)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(children: [
                    SkeletonBox(height: 42, circle: true),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SkeletonBox(width: 140, height: 14),
                        SizedBox(height: 6),
                        SkeletonBox(width: 90, height: 11),
                      ]),
                    ),
                    SkeletonBox(width: 60, height: 18),
                  ]),
                ),
            ]),
          )
        else if (rows.isEmpty)
          const EmptyState(icon: Icons.receipt_long_rounded, title: 'Nothing here yet', message: 'Completed jobs appear here the moment you close them.')
        else
          for (var i = 0; i < rows.length; i++) Stagger(index: i, child: _Row(e: rows[i], owner: owner)),
      ],
    );
  }

  List<Widget> _byDriver(List<LedgerEntry> all) {
    final start = DateTime(DateTime.now().year, DateTime.now().month);
    final map = <String, (double, int)>{};
    for (final e in all.where((e) => !e.at.isBefore(start) && e.driverName.isNotEmpty)) {
      final k = '${e.driverName}${e.vehicle.isEmpty ? '' : ' · ${e.vehicle}'}';
      final cur = map[k] ?? (0.0, 0);
      map[k] = (cur.$1 + e.amount, cur.$2 + 1);
    }
    final list = map.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    final top = list.isEmpty ? 1.0 : list.first.value.$1;
    return [
      for (final x in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PaperCard(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(x.key, style: const TextStyle(fontWeight: FontWeight.w800))),
                Text(cedi(x.value.$1, decimals: false), style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: top == 0 ? 0 : x.value.$1 / top,
                  minHeight: 6,
                  backgroundColor: BorlaColors.line,
                  valueColor: const AlwaysStoppedAnimation(BorlaColors.khakiDeep),
                ),
              ),
              const SizedBox(height: 4),
              Text('${x.value.$2} jobs', style: BorlaText.bodyS),
            ]),
          ),
        ),
    ];
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.e, required this.owner});
  final LedgerEntry e;
  final bool owner;

  @override
  Widget build(BuildContext context) {
    final icon = switch (e.kind) {
      'recycle' => Icons.recycling_rounded,
      'binsale' => Icons.delete_outline_rounded,
      _ => Icons.local_shipping_rounded,
    };
    final sub = [
      DateFormat('d MMM, h:mm a').format(e.at),
      if (e.duration != null) durationText(e.duration!),
      if (e.kg > 0) '${e.kg.toStringAsFixed(1)} kg',
      if (e.units > 0) '${e.units} bin${e.units == 1 ? '' : 's'}',
      if (owner && e.driverName.isNotEmpty) e.driverName,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PaperCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: BorlaColors.khakiLight, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: BorlaColors.khakiDeep, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${e.customer}${e.label.isEmpty ? '' : ' · ${e.label.split(' - ').last}'}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(cedi(e.amount), style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 15)),
            if (e.method.isNotEmpty) Text(e.method.toUpperCase(), style: BorlaText.bodyS.copyWith(fontSize: 10)),
          ]),
        ]),
      ),
    );
  }
}
