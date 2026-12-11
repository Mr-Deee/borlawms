import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/account.dart';
import '../../services/catalog.dart';
import '../../services/ledger.dart';
import '../../services/sound_fx.dart';
import '../../services/uploads.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../../ui/location_picker.dart';
import '../common/app_drawer.dart';

/// Bin seller dashboard: stock, orders and outlets.
///
/// Stock stays at WMS/{uid}/wasteManagementInfo/SoldBins (a list of
/// {bintypename, price, image, …}) – the exact shape the client shop reads.
/// Orders come from WMS/{uid}/RequestedBins and are mirrored to
/// RequestBins/{id} so the customer sees the status.
class BinSaleHome extends StatefulWidget {
  const BinSaleHome({super.key});

  @override
  State<BinSaleHome> createState() => _BinSaleHomeState();
}

class _BinSaleHomeState extends State<BinSaleHome> {
  final _scaffold = GlobalKey<ScaffoldState>();
  int _tab = 0;
  StreamSubscription<DatabaseEvent>? _orders;
  List<MapEntry<String, Map>> _orderList = [];

  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  DatabaseReference get _info => FirebaseDatabase.instance.ref('WMS/$_uid/wasteManagementInfo');

  @override
  void initState() {
    super.initState();
    _orders = FirebaseDatabase.instance.ref('WMS/$_uid/RequestedBins').onValue.listen((e) {
      final v = e.snapshot.value;
      final out = <MapEntry<String, Map>>[];
      if (v is Map) {
        v.forEach((k, m) {
          if (m is Map) out.add(MapEntry('$k', m));
        });
      }
      out.sort((a, b) => '${b.value['timestamp']}'.compareTo('${a.value['timestamp']}'));
      if (mounted) setState(() => _orderList = out);
    });
  }

  @override
  void dispose() {
    _orders?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> _bins(PartnerAccount acc) {
    final raw = acc.info['SoldBins'];
    final list = raw is List ? raw : (raw is Map ? raw.values.toList() : const []);
    return [for (final b in list) if (b is Map) Map<String, dynamic>.from(b)];
  }

  Future<void> _saveBins(List<Map<String, dynamic>> bins) => _info.child('SoldBins').set(bins);

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final bins = _bins(acc);
    final stock = bins.fold<int>(0, (s, b) => s + ((num.tryParse('${b['stock'] ?? 0}') ?? 0).toInt()));
    final openOrders = _orderList.where((o) => !['delivered', 'cancelled'].contains('${o.value['status'] ?? 'requested'}')).length;
    return Scaffold(
      key: _scaffold,
      drawer: const AppDrawer(),
      backgroundColor: Colors.transparent,
      floatingActionButton: _tab == 2
          ? FloatingActionButton.extended(
              backgroundColor: BorlaColors.ink,
              foregroundColor: Colors.white,
              onPressed: () => _editOutlet(acc, null),
              icon: const Icon(Icons.add_business_rounded, color: BorlaColors.khaki),
              label: const Text('Add outlet', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : _tab == 0
              ? FloatingActionButton.extended(
                  backgroundColor: BorlaColors.ink,
                  foregroundColor: Colors.white,
                  onPressed: () => _editBin(bins, null),
                  icon: const Icon(Icons.add_rounded, color: BorlaColors.khaki),
                  label: const Text('Add a bin', style: TextStyle(fontWeight: FontWeight.w800)),
                )
              : null,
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
                  RoundGlassButton(icon: Icons.insights_rounded, onTap: () => Navigator.pushNamed(context, '/earnings')),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(acc.company.toUpperCase(), style: BorlaText.label.copyWith(color: BorlaColors.khakiDeep)),
                  const SizedBox(height: 4),
                  const Text('Your bin\nshop.', style: BorlaText.hero),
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
                      Expanded(child: StatTile(label: 'in stock', value: '$stock', icon: Icons.inventory_2_rounded)),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'open orders', value: '$openOrders', icon: Icons.receipt_long_rounded, onTap: () => setState(() => _tab = 1))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: StatTile(
                              label: 'sales this month',
                              value: cedi(sum.month, decimals: false),
                              icon: Icons.payments_rounded,
                              onTap: () => Navigator.pushNamed(context, '/earnings'))),
                    ]);
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(children: [
                  for (final (i, l) in [(0, 'Stock ${bins.length}'), (1, 'Orders ${_orderList.length}'), (2, 'Outlets')]) ...[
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
                          child: Center(child: Text(l, style: TextStyle(fontWeight: FontWeight.w800, color: _tab == i ? Colors.white : BorlaColors.ink))),
                        ),
                      ),
                    ),
                    if (i < 2) const SizedBox(width: 8),
                  ],
                ]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
              sliver: switch (_tab) {
                0 => _stockSliver(bins),
                1 => _ordersSliver(acc, bins),
                _ => _outletsSliver(acc),
              },
            ),
          ]),
        ),
      ),
    );
  }

  // ───────────────────────── stock ─────────────────────────

  Widget _img(dynamic src) {
    final s = '${src ?? ''}';
    if (s.startsWith('http')) return Image.network(s, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Image.asset('assets/images/bin.png'));
    if (s.startsWith('assets/')) return Image.asset(s, fit: BoxFit.contain);
    return Image.asset('assets/images/bin.png', fit: BoxFit.contain);
  }

  Widget _stockSliver(List<Map<String, dynamic>> bins) {
    if (bins.isEmpty) {
      return const SliverToBoxAdapter(
        child: HowTo(title: 'List your first bin', steps: [
          'Tap "Add a bin" – pick a size from bag to 1100 L or create your own.',
          'Set the price and how many you have.',
          'Customers in the Borla app see it in "Get a bin" with your outlet.',
        ]),
      );
    }
    return SliverGrid(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.7),
      delegate: SliverChildBuilderDelegate(
        childCount: bins.length,
        (_, i) {
          final b = bins[i];
          final stock = (num.tryParse('${b['stock'] ?? 0}') ?? 0).toInt();
          return Stagger(
            index: i,
            child: Pressable(
              onTap: () => _editBin(bins, i),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: stock == 0 ? BorlaColors.clay.withValues(alpha: 0.5) : BorlaColors.line),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: BorlaColors.khakiLight.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(18)),
                      child: _img(b['image']),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('${b['bintypename'] ?? 'Bin'}',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 2),
                  Text(cedi(num.tryParse('${b['price']}') ?? 0, decimals: false),
                      style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 17)),
                  const SizedBox(height: 6),
                  Row(children: [
                    _qty(Icons.remove_rounded, () => _setStock(bins, i, stock - 1)),
                    Expanded(
                      child: Text(stock == 0 ? 'Out' : '$stock',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.w900, color: stock == 0 ? BorlaColors.clay : BorlaColors.ink)),
                    ),
                    _qty(Icons.add_rounded, () => _setStock(bins, i, stock + 1)),
                  ]),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _qty(IconData i, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: BorlaColors.forest, borderRadius: BorderRadius.circular(10)),
          child: Icon(i, color: Colors.white, size: 18),
        ),
      );

  Future<void> _setStock(List<Map<String, dynamic>> bins, int i, int v) async {
    final next = [...bins];
    next[i] = {...next[i], 'stock': v < 0 ? 0 : v};
    await _saveBins(next);
  }

  Future<void> _editBin(List<Map<String, dynamic>> bins, int? index) async {
    final b = index == null ? <String, dynamic>{} : bins[index];
    final name = TextEditingController(text: '${b['bintypename'] ?? ''}');
    final price = TextEditingController(text: '${b['price'] ?? ''}');
    final stock = TextEditingController(text: '${b['stock'] ?? 10}');
    final litres = TextEditingController(text: '${b['litres'] ?? ''}');
    final desc = TextEditingController(text: '${b['description'] ?? ''}');
    var image = '${b['image'] ?? 'assets/images/bin.png'}';
    var uploading = false;
    final result = await showBorlaSheet<String>(
      context,
      StatefulBuilder(
        builder: (ctx, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
          const Grabber(),
          Text(index == null ? 'Add a bin' : 'Edit bin', style: BorlaText.h1),
          const SizedBox(height: 12),
          if (index == null) ...[
            const Text('START FROM A SIZE', style: BorlaText.label),
            const SizedBox(height: 8),
            SizedBox(
              height: 86,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final p in kBinPresets)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Pressable(
                      onTap: () => set(() {
                        name.text = p.name;
                        price.text = p.suggestedPrice.toStringAsFixed(0);
                        litres.text = '${p.litres}';
                        image = p.image;
                      }),
                      child: Container(
                        width: 70,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: name.text == p.name ? BorlaColors.ink : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: BorlaColors.line),
                        ),
                        child: Column(children: [
                          Expanded(child: Image.asset(p.image)),
                          Text(p.size,
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: name.text == p.name ? Colors.white : BorlaColors.ink)),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          Row(children: [
            Pressable(
              onTap: () async {
                final f = await Uploads.pick(ctx);
                if (f == null) return;
                set(() => uploading = true);
                try {
                  final url = await Uploads.upload(f, 'bin_photos');
                  set(() => image = url);
                } finally {
                  set(() => uploading = false);
                }
              },
              child: Container(
                width: 80,
                height: 80,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: BorlaColors.khakiLight, borderRadius: BorderRadius.circular(18)),
                child: uploading ? const Center(child: CircularProgressIndicator()) : _img(image),
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Text('Tap the picture to use a real photo of your bin.', style: BorlaText.bodyS)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name (e.g. Borla Large - 240L)')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Price', prefixText: '₵ '))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'In stock'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: litres, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Litres'))),
          ]),
          const SizedBox(height: 10),
          TextField(controller: desc, maxLines: 2, decoration: const InputDecoration(labelText: 'Description (colour, wheels, lid…)')),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Save bin')),
          if (index != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: const Text('Remove this bin', style: TextStyle(color: BorlaColors.clay)),
            ),
        ]),
      ),
    );
    if (result == null) return;
    final next = [...bins];
    if (result == 'delete' && index != null) {
      next.removeAt(index);
    } else {
      if (name.text.trim().isEmpty || double.tryParse(price.text.trim()) == null) {
        if (mounted) borlaToast(context, 'Name and a valid price are needed.', error: true);
        return;
      }
      final entry = {
        'bintypename': name.text.trim(),
        'price': price.text.trim(),
        'image': image,
        'stock': int.tryParse(stock.text.trim()) ?? 0,
        'litres': int.tryParse(litres.text.trim()) ?? 0,
        'description': desc.text.trim(),
      };
      if (index == null) {
        next.add(entry);
      } else {
        next[index] = entry;
      }
    }
    await _saveBins(next);
    await _info.child('sellsBins').set(next.isNotEmpty);
  }

  // ───────────────────────── orders ─────────────────────────

  static const _flow = ['requested', 'confirmed', 'out_for_delivery', 'delivered'];
  static const _flowLabel = {
    'requested': 'New',
    'confirmed': 'Confirmed',
    'out_for_delivery': 'On the way',
    'delivered': 'Delivered',
    'cancelled': 'Cancelled',
  };

  Widget _ordersSliver(PartnerAccount acc, List<Map<String, dynamic>> bins) {
    if (_orderList.isEmpty) {
      return const SliverToBoxAdapter(
        child: EmptyState(icon: Icons.receipt_long_rounded, title: 'No orders yet', message: 'When a customer orders from your shop it lands here.'),
      );
    }
    return SliverList(
      delegate: SliverChildBuilderDelegate(childCount: _orderList.length, (_, i) {
        final id = _orderList[i].key, o = _orderList[i].value;
        final items = o['bins'] is List ? (o['bins'] as List).whereType<Map>().toList() : <Map>[];
        final total = items.fold<double>(0, (s, b) => s + (num.tryParse('${b['price']}') ?? 0));
        final status = '${o['status'] ?? 'requested'}';
        final step = _flow.indexOf(status);
        final when = DateTime.tryParse('${o['timestamp']}');
        final grouped = <String, int>{};
        for (final b in items) {
          final k = '${b['binType'] ?? b['bintypename'] ?? 'Bin'}';
          grouped[k] = (grouped[k] ?? 0) + 1;
        }
        return Stagger(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PaperCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(firstName('${o['ClientName'] ?? ''}'),
                        style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
                  Tag(_flowLabel[status] ?? status, color: status == 'delivered' ? BorlaColors.brand : status == 'cancelled' ? BorlaColors.clay : BorlaColors.amber),
                ]),
                if (when != null) Text(DateFormat('EEE d MMM, h:mm a').format(when), style: BorlaText.bodyS),
                const SizedBox(height: 8),
                for (final g in grouped.entries)
                  Text('${g.value} × ${g.key}', style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Row(children: [
                  const Icon(Icons.place_rounded, size: 16, color: BorlaColors.moss),
                  const SizedBox(width: 4),
                  Expanded(child: Text('${o['address'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS)),
                  Text(cedi(total, decimals: false), style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 17)),
                ]),
                if (step >= 0) ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    for (var k = 0; k < _flow.length; k++) ...[
                      Expanded(
                        child: Container(
                          height: 5,
                          decoration: BoxDecoration(
                            color: k <= step ? BorlaColors.forest : BorlaColors.line,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      if (k < _flow.length - 1) const SizedBox(width: 4),
                    ],
                  ]),
                ],
                const SizedBox(height: 12),
                Row(children: [
                  OutlinedButton(
                    onPressed: '${o['ClientPhone'] ?? ''}'.isEmpty ? null : () => launchUrl(Uri.parse('tel:${o['ClientPhone']}')),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(52, 48)),
                    child: const Icon(Icons.call_rounded),
                  ),
                  const SizedBox(width: 8),
                  if (status != 'delivered' && status != 'cancelled')
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        onPressed: () => _advanceOrder(id, o, status, total, items.length, bins, grouped),
                        child: Text(switch (status) {
                          'requested' => 'Confirm order',
                          'confirmed' => 'Out for delivery',
                          _ => 'Delivered & paid',
                        }),
                      ),
                    ),
                  if (status == 'requested') ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => _setOrder(id, 'cancelled'),
                      child: const Text('Decline', style: TextStyle(color: BorlaColors.clay)),
                    ),
                  ],
                ]),
              ]),
            ),
          ),
        );
      }),
    );
  }

  Future<void> _setOrder(String id, String status, [Map<String, dynamic> extra = const {}]) async {
    await FirebaseDatabase.instance.ref().update({
      'WMS/$_uid/RequestedBins/$id/status': status,
      'RequestBins/$id/status': status,
      for (final e in extra.entries) 'WMS/$_uid/RequestedBins/$id/${e.key}': e.value,
      for (final e in extra.entries) 'RequestBins/$id/${e.key}': e.value,
    });
  }

  Future<void> _advanceOrder(String id, Map o, String status, double total, int units, List<Map<String, dynamic>> bins,
      Map<String, int> grouped) async {
    if (status == 'requested') {
      await _setOrder(id, 'confirmed', {'confirmed_at': ServerValue.timestamp});
      SoundFx.play(BorlaSound.accepted);
      return;
    }
    if (status == 'confirmed') {
      await _setOrder(id, 'out_for_delivery', {'dispatched_at': ServerValue.timestamp});
      return;
    }
    var method = 'cash';
    final amount = TextEditingController(text: total.toStringAsFixed(0));
    final ok = await showBorlaSheet<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Grabber(),
            const Text('Delivered – confirm payment', style: BorlaText.h1),
            const SizedBox(height: 6),
            const Text('Only confirm once the money is with you.', style: BorlaText.bodyS),
            const SizedBox(height: 14),
            TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount received', prefixText: 'GH₵ ')),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final m in const ['cash', 'momo'])
                ChoiceChip(
                  label: Text(m.toUpperCase()),
                  selected: method == m,
                  showCheckmark: false,
                  selectedColor: BorlaColors.forest,
                  labelStyle: TextStyle(fontWeight: FontWeight.w800, color: method == m ? Colors.white : BorlaColors.ink),
                  onSelected: (_) => set(() => method = m),
                ),
            ]),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Payment received')),
          ]),
        ),
      ),
    );
    if (ok != true) return;
    final paid = double.tryParse(amount.text.trim()) ?? total;
    await _setOrder(id, 'delivered', {
      'delivered_at': ServerValue.timestamp,
      'payment': {'status': 'paid', 'method': method, 'amount': paid},
    });
    // take sold units out of stock
    final next = [
      for (final b in bins)
        {
          ...b,
          'stock': ((num.tryParse('${b['stock'] ?? 0}') ?? 0).toInt() - (grouped['${b['bintypename']}'] ?? 0)).clamp(0, 1 << 30),
        }
    ];
    await _saveBins(next);
    final placed = DateTime.tryParse('${o['timestamp']}');
    await Ledger.record(
      jobId: 'bin_$id',
      kind: 'binsale',
      amount: paid,
      customerFullName: '${o['ClientName'] ?? ''}',
      method: method,
      label: grouped.keys.join(', '),
      units: units,
      duration: placed == null ? null : DateTime.now().difference(placed),
    );
    SoundFx.play(BorlaSound.coin);
  }

  // ───────────────────────── outlets ─────────────────────────

  List<Map<String, dynamic>> _outlets(PartnerAccount acc) {
    final raw = acc.info['outlets'];
    final list = raw is List ? raw : (raw is Map ? raw.values.toList() : const []);
    return [for (final o in list) if (o is Map) Map<String, dynamic>.from(o)];
  }

  Widget _outletsSliver(PartnerAccount acc) {
    final outlets = _outlets(acc);
    if (outlets.isEmpty) {
      return const SliverToBoxAdapter(
        child: HowTo(title: 'Add where customers can buy', steps: [
          'Tap "Add outlet" and pin the shop on the map.',
          'Add a landmark and opening hours – it shows to customers.',
        ]),
      );
    }
    return SliverList(
      delegate: SliverChildBuilderDelegate(childCount: outlets.length, (_, i) {
        final o = outlets[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PaperCard(
            onTap: () => _editOutlet(acc, i),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: BorlaColors.khakiLight, borderRadius: BorderRadius.circular(16)),
                child: const Icon(Icons.storefront_rounded, color: BorlaColors.khakiDeep),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${o['name'] ?? 'Outlet'}', style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
                  Text('${o['landmark'] ?? o['address'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS),
                  if ('${o['hours'] ?? ''}'.isNotEmpty) Text('${o['hours']}', style: BorlaText.bodyS.copyWith(color: BorlaColors.moss)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded),
            ]),
          ),
        );
      }),
    );
  }

  Future<void> _editOutlet(PartnerAccount acc, int? index) async {
    final outlets = _outlets(acc);
    final o = index == null ? <String, dynamic>{} : outlets[index];
    final name = TextEditingController(text: '${o['name'] ?? ''}');
    final landmark = TextEditingController(text: '${o['landmark'] ?? ''}');
    final gps = TextEditingController(text: '${o['gps'] ?? ''}');
    final hours = TextEditingController(text: '${o['hours'] ?? 'Mon–Sat, 8am–6pm'}');
    final phone = TextEditingController(text: '${o['phone'] ?? acc.phone}');
    var address = '${o['address'] ?? ''}';
    double? lat = (num.tryParse('${o['lat']}'))?.toDouble(), lng = (num.tryParse('${o['lng']}'))?.toDouble();
    final res = await showBorlaSheet<String>(
      context,
      StatefulBuilder(
        builder: (ctx, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
          const Grabber(),
          Text(index == null ? 'New outlet' : 'Edit outlet', style: BorlaText.h1),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Outlet name')),
          const SizedBox(height: 10),
          PaperCard(
            onTap: () async {
              final p = await pickLocation(ctx);
              if (p == null) return;
              set(() {
                address = p.address;
                lat = p.point.latitude;
                lng = p.point.longitude;
                if (landmark.text.isEmpty) landmark.text = p.address;
              });
            },
            child: Row(children: [
              const Icon(Icons.place_rounded, color: BorlaColors.forest),
              const SizedBox(width: 10),
              Expanded(child: Text(address.isEmpty ? 'Pin on the map' : address, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
          const SizedBox(height: 10),
          TextField(controller: landmark, decoration: const InputDecoration(labelText: 'Landmark / directions')),
          const SizedBox(height: 10),
          TextField(controller: gps, decoration: const InputDecoration(labelText: 'Ghana Post GPS')),
          const SizedBox(height: 10),
          TextField(controller: hours, decoration: const InputDecoration(labelText: 'Opening hours')),
          const SizedBox(height: 10),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Outlet phone')),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Save outlet')),
          if (index != null)
            TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: const Text('Remove outlet', style: TextStyle(color: BorlaColors.clay))),
        ]),
      ),
    );
    if (res == null) return;
    final next = [...outlets];
    if (res == 'delete' && index != null) {
      next.removeAt(index);
    } else {
      final entry = {
        'name': name.text.trim(),
        'address': address,
        'landmark': landmark.text.trim(),
        'gps': gps.text.trim(),
        'hours': hours.text.trim(),
        'phone': phone.text.trim(),
        'lat': lat,
        'lng': lng,
      };
      if (index == null) {
        next.add(entry);
      } else {
        next[index] = entry;
      }
    }
    await _info.child('outlets').set(next);
    if (next.isNotEmpty) {
      await _info.update({'landmark': next.first['landmark'], 'location': next.first['address'], 'gps': next.first['gps']});
    }
  }
}
