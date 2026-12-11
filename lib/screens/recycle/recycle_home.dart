import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/account.dart';
import '../../services/catalog.dart';
import '../../services/ledger.dart';
import '../../services/presence.dart';
import '../../services/routing.dart';
import '../../services/sound_fx.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../common/app_drawer.dart';
import 'recycle_collect.dart';

/// Recycle listings (recycle_items/{id}) as the client app writes them.
class Listing {
  Listing(this.id, this.m);
  final String id;
  final Map m;
  String get type => '${m['RecycleType'] ?? 'Plastic'}';
  String get size => '${m['size'] ?? ''}';
  String get desc => '${m['description'] ?? ''}';
  String get image => '${m['image_url'] ?? ''}';
  String get customer => '${m['UserName'] ?? ''}';
  String get phone => '${m['Phone'] ?? ''}';
  String get place => '${m['location'] ?? ''}';
  String get status => '${m['status'] ?? 'pending'}';
  String get wmsId => '${m['wms_id'] ?? ''}';
  DateTime get at => DateTime.fromMillisecondsSinceEpoch((num.tryParse('${m['timestamp']}') ?? 0).toInt());
  LatLng? get point {
    final a = double.tryParse('${m['latitude']}'), b = double.tryParse('${m['longitude']}');
    return a == null || b == null ? null : LatLng(a, b);
  }
}

class RecycleJobs {
  RecycleJobs._();

  static Future<bool> accept(Listing l, PartnerAccount acc) async {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final r = await FirebaseDatabase.instance.ref('recycle_items/${l.id}').runTransaction((cur) {
      if (cur == null) return Transaction.success(null);
      if (cur is! Map || '${cur['status'] ?? 'pending'}' != 'pending') return Transaction.abort();
      return Transaction.success({
        ...Map<String, dynamic>.from(cur),
        'status': 'accepted',
        'wms_id': uid,
        'wms_name': acc.company,
        'wms_phone': acc.phone,
        'company_uid': acc.fleetOwner ?? uid,
        'accepted_at': DateTime.now().millisecondsSinceEpoch,
      });
    });
    return r.committed && r.snapshot.child('wms_id').value == uid;
  }
}

Color materialColor(String t) => switch (t) {
      'Plastic' => BorlaColors.plastic,
      'Paper' => BorlaColors.paperStream,
      'Glass' => const Color(0xFF2BA6A0),
      'Organic' => BorlaColors.organic,
      'Metal' => BorlaColors.metalGlass,
      _ => BorlaColors.hazard,
    };

class RecycleHome extends StatefulWidget {
  const RecycleHome({super.key});

  @override
  State<RecycleHome> createState() => _RecycleHomeState();
}

class _RecycleHomeState extends State<RecycleHome> {
  final _scaffold = GlobalKey<ScaffoldState>();
  StreamSubscription<DatabaseEvent>? _sub;
  List<Listing> _all = [];
  int _tab = 0;
  String _filter = 'All';
  LatLng? _me;

  String get _uid => FirebaseAuth.instance.currentUser!.uid;

  @override
  void initState() {
    super.initState();
    _sub = FirebaseDatabase.instance.ref('recycle_items').onValue.listen((e) {
      final v = e.snapshot.value;
      final out = <Listing>[];
      if (v is Map) {
        v.forEach((k, m) {
          if (m is Map) out.add(Listing('$k', m));
        });
      }
      out.sort((a, b) => b.at.compareTo(a.at));
      if (mounted) setState(() => _all = out);
    });
    final p = Presence.I.last;
    if (p != null) _me = LatLng(p.latitude, p.longitude);
    currentPosition().then((v) {
      if (mounted && v != null) setState(() => _me = v);
    });
  }

  Future<LatLng?> currentPosition() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
      final p = await Geolocator.getCurrentPosition();
      return LatLng(p.latitude, p.longitude);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String _dist(Listing l) {
    final p = l.point;
    if (p == null || _me == null) return '';
    final m = Routing.meters(_me!, p);
    return m >= 1000 ? '${(m / 1000).toStringAsFixed(1)} km' : '${m.round()} m';
  }

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final companyId = acc.fleetOwner ?? _uid;
    final materials = acc.info['materials'] is List ? (acc.info['materials'] as List).map((e) => '$e').toSet() : <String>{};
    final open = _all
        .where((l) => l.status == 'pending')
        .where((l) => _filter == 'All' ? true : l.type == _filter)
        .toList();
    if (_me != null) {
      open.sort((a, b) {
        final pa = a.point, pb = b.point;
        if (pa == null) return 1;
        if (pb == null) return -1;
        return Routing.meters(_me!, pa).compareTo(Routing.meters(_me!, pb));
      });
    }
    final mine = _all.where((l) => l.status == 'accepted' && l.wmsId == _uid).toList();
    final done = _all
        .where((l) => (l.status == 'collected' || l.status == 'completed') &&
            (l.wmsId == _uid || (acc.role == 'owner' && '${l.m['company_uid'] ?? ''}' == companyId)))
        .toList();
    return Scaffold(
      key: _scaffold,
      drawer: const AppDrawer(),
      backgroundColor: Colors.transparent,
      body: LiquidBackground(
        child: SafeArea(
          bottom: false,
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(children: [
                  RoundGlassButton(icon: Icons.menu_rounded, onTap: () => _scaffold.currentState?.openDrawer()),
                  const Spacer(),
                  if (acc.role == 'owner')
                    RoundGlassButton(icon: Icons.groups_rounded, onTap: () => Navigator.pushNamed(context, '/team')),
                  const SizedBox(width: 8),
                  RoundGlassButton(icon: Icons.insights_rounded, onTap: () => Navigator.pushNamed(context, '/earnings')),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(acc.role == 'picker' ? 'Picker · ${acc.fleet['ownerName'] ?? 'your company'}' : acc.company,
                      style: BorlaText.label.copyWith(color: BorlaColors.khakiDeep)),
                  const SizedBox(height: 4),
                  const Text('Recyclables\nnear you.', style: BorlaText.hero),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: StreamBuilder<List<LedgerEntry>>(
                  stream: Ledger.stream(),
                  builder: (_, s) {
                    final sum = LedgerSummary(s.data ?? const []);
                    return Row(children: [
                      Expanded(child: StatTile(label: 'open nearby', value: '${open.length}', icon: Icons.inbox_rounded)),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'kg this month', value: sum.kgMonth.toStringAsFixed(0), icon: Icons.scale_rounded)),
                      const SizedBox(width: 8),
                      Expanded(
                          child: StatTile(
                              label: 'value this month',
                              value: cedi(sum.month, decimals: false),
                              icon: Icons.payments_rounded,
                              onTap: () => Navigator.pushNamed(context, '/earnings'))),
                    ]);
                  },
                ),
              ),
            ),
            if (_all.isEmpty || (open.isEmpty && mine.isEmpty))
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: HowTo(title: 'How recycling pickups work', steps: [
                    'Customers list bags of plastic, paper, glass or metal with a photo.',
                    'Accept a listing – it\'s yours, no one else can take it.',
                    'On site: snap the items, weigh them, agree the amount, pay. Done.',
                  ]),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(children: [
                  for (final (i, l) in [(0, 'Open ${open.length}'), (1, 'Mine ${mine.length}'), (2, 'Done ${done.length}')]) ...[
                    Expanded(
                      child: Pressable(
                        onTap: () => setState(() => _tab = i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          height: 42,
                          decoration: BoxDecoration(
                            color: _tab == i ? BorlaColors.ink : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: _tab == i ? BorlaColors.ink : BorlaColors.line),
                          ),
                          child: Center(
                              child: Text(l, style: TextStyle(fontWeight: FontWeight.w800, color: _tab == i ? Colors.white : BorlaColors.ink))),
                        ),
                      ),
                    ),
                    if (i < 2) const SizedBox(width: 8),
                  ],
                ]),
              ),
            ),
            if (_tab == 0)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 44,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final f in ['All', ...kMaterials])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(f + (materials.contains(f) ? ' ★' : '')),
                            selected: _filter == f,
                            showCheckmark: false,
                            selectedColor: f == 'All' ? BorlaColors.forest : materialColor(f),
                            labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _filter == f ? Colors.white : BorlaColors.ink),
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  ...switch (_tab) {
                    0 => open.isEmpty
                        ? [const EmptyState(icon: Icons.inbox_rounded, title: 'No open listings', message: 'New listings ring through as notifications.')]
                        : [for (var i = 0; i < open.length; i++) Stagger(index: i, child: _card(open[i], acc))],
                    1 => mine.isEmpty
                        ? [const EmptyState(icon: Icons.assignment_turned_in_rounded, title: 'Nothing accepted', message: 'Accept an open listing to start.')]
                        : [for (var i = 0; i < mine.length; i++) Stagger(index: i, child: _card(mine[i], acc))],
                    _ => done.isEmpty
                        ? [const EmptyState(icon: Icons.history_rounded, title: 'No collections yet', message: 'Completed collections are listed here.')]
                        : [for (var i = 0; i < done.length; i++) Stagger(index: i, child: _card(done[i], acc))],
                  },
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _card(Listing l, PartnerAccount acc) {
    final c = materialColor(l.type);
    final collected = l.m['collection'] is Map ? l.m['collection'] as Map : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PaperCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: SizedBox(
              height: 150,
              child: Stack(fit: StackFit.expand, children: [
                l.image.startsWith('http')
                    ? Image.network(l.image, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: c.withValues(alpha: 0.15)))
                    : Container(color: c.withValues(alpha: 0.15), child: Icon(Icons.recycling_rounded, size: 48, color: c)),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(20)),
                    child: Text(l.type.toUpperCase(),
                        style: const TextStyle(color: Colors.white, fontSize: 10.5, letterSpacing: 0.8, fontWeight: FontWeight.w900)),
                  ),
                ),
                if (_dist(l).isNotEmpty)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Glass(
                      radius: 14,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      child: Text(_dist(l), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(l.size, style: BorlaText.h2)),
                Text(firstName(l.customer), style: BorlaText.bodyS.copyWith(fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 4),
              Text(l.desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS),
              const SizedBox(height: 6),
              Row(children: [
                const Icon(Icons.place_rounded, size: 16, color: BorlaColors.moss),
                const SizedBox(width: 4),
                Expanded(child: Text(l.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS)),
              ]),
              if (collected != null) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, children: [
                  Tag('${collected['weightKg']} kg', color: BorlaColors.forest),
                  Tag(cedi(num.tryParse('${collected['amount']}') ?? 0), color: BorlaColors.khakiDeep),
                  if (collected['collector_name'] != null) Tag('${collected['collector_name']}', color: BorlaColors.slate),
                ]),
              ],
              const SizedBox(height: 12),
              if (l.status == 'pending')
                FilledButton(
                  onPressed: () async {
                    final ok = await RecycleJobs.accept(l, acc);
                    if (!mounted) return;
                    if (ok) {
                      SoundFx.play(BorlaSound.accepted);
                      setState(() => _tab = 1);
                    } else {
                      borlaToast(context, 'Someone else just took this one.', error: true);
                    }
                  },
                  child: const Text('Accept pickup'),
                )
              else if (l.status == 'accepted' && l.wmsId == _uid)
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        final p = l.point;
                        if (p != null) {
                          launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${p.latitude},${p.longitude}'),
                              mode: LaunchMode.externalApplication);
                        }
                      },
                      child: const Icon(Icons.navigation_rounded),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: l.phone.isEmpty ? null : () => launchUrl(Uri.parse('tel:${l.phone}')),
                      child: const Icon(Icons.call_rounded),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RecycleCollectScreen(listing: l))),
                      child: const Text('Collect'),
                    ),
                  ),
                ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
