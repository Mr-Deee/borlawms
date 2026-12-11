import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/catalog.dart';
import '../../services/ledger.dart';
import '../../services/team.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../common/app_drawer.dart';

/// Fleet manager / partnership home: the yard at a glance.
class FleetHome extends StatefulWidget {
  const FleetHome({super.key});

  @override
  State<FleetHome> createState() => _FleetHomeState();
}

class _FleetHomeState extends State<FleetHome> {
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final uid = FirebaseAuth.instance.currentUser!.uid;
    return Scaffold(
      key: _scaffold,
      drawer: const AppDrawer(),
      backgroundColor: Colors.transparent,
      body: LiquidBackground(
        child: SafeArea(
          bottom: false,
          child: StreamBuilder<List<Vehicle>>(
            stream: Team.vehicles(),
            builder: (_, vs) => StreamBuilder<List<Member>>(
              stream: Team.members(),
              builder: (_, ms) => StreamBuilder<List<LedgerEntry>>(
                stream: Ledger.stream(fleetOwner: uid),
                builder: (_, es) {
                  final vehicles = vs.data ?? const <Vehicle>[];
                  final members = ms.data ?? const <Member>[];
                  final entries = es.data ?? const <LedgerEntry>[];
                  final sum = LedgerSummary(entries);
                  final idle = vehicles.where((v) => v.needsDriver).toList();
                  final active = vehicles.length - idle.length;
                  final pending = members.where((m) => !m.active).length;
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
                    Row(children: [
                      RoundGlassButton(icon: Icons.menu_rounded, onTap: () => _scaffold.currentState?.openDrawer()),
                      const Spacer(),
                      RoundGlassButton(icon: Icons.insights_rounded, onTap: () => Navigator.pushNamed(context, '/earnings')),
                    ]),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${acc.company} · FLEET'.toUpperCase(), style: BorlaText.label.copyWith(color: BorlaColors.khakiDeep)),
                        const SizedBox(height: 4),
                        const Text('The yard,\nat a glance.', style: BorlaText.hero),
                      ]),
                    ),
                    const SizedBox(height: 16),
                    _yardCard(vehicles.length, active, idle.length, sum),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: StatTile(label: 'drivers', value: '${members.length}', icon: Icons.badge_rounded, onTap: () => _team())),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'jobs this month', value: '${sum.jobsMonth}', icon: Icons.local_shipping_rounded)),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'awaiting sign-up', value: '$pending', icon: Icons.hourglass_top_rounded, onTap: () => _team())),
                    ]),
                    if (vehicles.isEmpty) ...[
                      const SizedBox(height: 16),
                      const HowTo(title: 'Getting your fleet on Borla', steps: [
                        'Add each tricycle or truck with its plate number.',
                        'Add its driver – they get a 6-letter code to join in BorlaWMS.',
                        'No driver yet? Switch on "Borla, find a driver" and we\'ll staff it.',
                        'Every job your drivers finish shows up here, per driver and per vehicle.',
                      ]),
                    ],
                    if (idle.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const SectionTitle('Waiting for a driver'),
                      for (final v in idle)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PaperCard(
                            onTap: _team,
                            child: Row(children: [
                              _vehicleBadge(v),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(v.plate.isEmpty ? vehicleLabel(v.type) : v.plate, style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
                                  Text(v.borlaFinding ? 'Borla is finding a driver' : 'Parked – no driver', style: BorlaText.bodyS),
                                ]),
                              ),
                              Tag(v.borlaFinding ? 'Searching' : 'Idle', color: v.borlaFinding ? BorlaColors.amber : BorlaColors.clay),
                            ]),
                          ),
                        ),
                    ],
                    const SizedBox(height: 20),
                    const SectionTitle('Driver leaderboard · this month'),
                    ..._leaders(entries, members),
                    const SizedBox(height: 20),
                    const SectionTitle('Latest jobs'),
                    if (entries.isEmpty)
                      const EmptyState(icon: Icons.receipt_rounded, title: 'No jobs yet', message: 'Jobs your drivers close appear here live.')
                    else
                      for (final e in entries.take(8))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(children: [
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(e.driverName.isEmpty ? 'Driver' : e.driverName, style: const TextStyle(fontWeight: FontWeight.w800)),
                                  Text('${e.customer} · ${e.duration == null ? '—' : durationText(e.duration!)}', style: BorlaText.bodyS),
                                ]),
                              ),
                              Text(cedi(e.amount), style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800)),
                            ]),
                          ),
                        ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _team,
                      icon: const Icon(Icons.garage_rounded),
                      label: const Text('Manage vehicles & drivers'),
                    ),
                  ]);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _team() => Navigator.pushNamed(context, '/team');

  Widget _vehicleBadge(Vehicle v) => Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(color: BorlaColors.khakiLight, borderRadius: BorderRadius.circular(14)),
        child: Icon(v.type == 'truck' ? Icons.local_shipping_rounded : Icons.electric_rickshaw_rounded, color: BorlaColors.khakiDeep),
      );

  Widget _yardCard(int total, int active, int idle, LedgerSummary sum) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: BorlaColors.night,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('FLEET EARNINGS · ${monthsShort[DateTime.now().month - 1].toUpperCase()}',
            style: BorlaText.label.copyWith(color: BorlaColors.khaki)),
        const SizedBox(height: 6),
        Text(cedi(sum.month), style: BorlaText.money.copyWith(color: Colors.white, fontSize: 38)),
        if (sum.vsLastMonth != null)
          Text('${sum.vsLastMonth! >= 0 ? '▲' : '▼'} ${(sum.vsLastMonth!.abs() * 100).toStringAsFixed(0)}% vs last month',
              style: TextStyle(color: sum.vsLastMonth! >= 0 ? BorlaColors.lime : BorlaColors.clay, fontWeight: FontWeight.w700)),
        const SizedBox(height: 18),
        // the yard: one slot per vehicle
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < total; i++)
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: i < active ? BorlaColors.lime : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: i < active ? BorlaColors.lime : BorlaColors.khaki, width: 1.5),
              ),
            ),
          if (total == 0) Text('No vehicles yet', style: TextStyle(color: Colors.white.withValues(alpha: 0.6))),
        ]),
        const SizedBox(height: 10),
        Text('$active on the road · $idle waiting', style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontWeight: FontWeight.w600)),
      ]),
    );
  }

  List<Widget> _leaders(List<LedgerEntry> entries, List<Member> members) {
    final now = DateTime.now();
    final per = <String, (double, int)>{};
    for (final e in entries.where((e) => e.at.year == now.year && e.at.month == now.month)) {
      final k = e.driverName.isEmpty ? 'Unassigned' : e.driverName;
      final c = per[k] ?? (0.0, 0);
      per[k] = (c.$1 + e.amount, c.$2 + 1);
    }
    if (per.isEmpty) {
      return [
        Text(members.isEmpty ? 'Add drivers to start the board.' : 'No jobs closed this month yet.', style: BorlaText.bodyS),
      ];
    }
    final rows = per.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    final top = rows.first.value.$1;
    return [
      for (final (i, r) in rows.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            SizedBox(
              width: 26,
              child: Text('${i + 1}', style: TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, color: i == 0 ? BorlaColors.khakiDeep : BorlaColors.slate)),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(r.key, style: const TextStyle(fontWeight: FontWeight.w800))),
                  Text('${cedi(r.value.$1, decimals: false)} · ${r.value.$2} jobs', style: BorlaText.bodyS),
                ]),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: top == 0 ? 0 : r.value.$1 / top,
                    minHeight: 7,
                    backgroundColor: BorlaColors.khakiLight,
                    color: i == 0 ? BorlaColors.forest : BorlaColors.moss,
                  ),
                ),
              ]),
            ),
          ]),
        ),
    ];
  }
}
