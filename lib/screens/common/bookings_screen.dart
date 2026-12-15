import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../../services/account.dart';
import '../../services/ledger.dart';
import '../../services/sound_fx.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../collector/enquiry_wait.dart';
import '../../ui/shimmer.dart';
import '../../services/comms.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'navigate_screen.dart';

/// Scheduled one-off pickups and recurring customer plans.
class BookingsScreen extends StatefulWidget {
  const BookingsScreen({super.key});

  @override
  State<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends State<BookingsScreen> {
  final _db = FirebaseDatabase.instance.ref();
  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  int _tab = 0;
  StreamSubscription<DatabaseEvent>? _a, _b;
  List<MapEntry<String, Map>> _sched = [];
  List<MapEntry<String, Map>> _plans = [];
  bool _schedLoaded = false, _plansLoaded = false;

  @override
  void initState() {
    super.initState();
    _a = _db.child('Request/ScheduledRequest').onValue.listen((e) {
      final v = e.snapshot.value;
      final out = <MapEntry<String, Map>>[];
      if (v is Map) {
        v.forEach((k, m) {
          if (m is! Map) return;
          final st = '${m['status'] ?? 'pending'}';
          final mine = m['wms_id'] == _uid;
          if (st == 'pending' || (mine && st != 'completed')) out.add(MapEntry('$k', m));
        });
      }
      out.sort((x, y) => '${x.value['dateTime']}'.compareTo('${y.value['dateTime']}'));
      if (mounted) {
        setState(() {
          _sched = out;
          _schedLoaded = true;
        });
      }
    });
    _b = _db.child('subscriptions').onValue.listen((e) {
      final v = e.snapshot.value;
      final out = <MapEntry<String, Map>>[];
      if (v is Map) {
        v.forEach((k, m) {
          if (m is Map && m['status'] != 'paused') out.add(MapEntry('$k', m));
        });
      }
      if (mounted) {
        setState(() {
          _plans = out;
          _plansLoaded = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _a?.cancel();
    _b?.cancel();
    super.dispose();
  }

  (double, double)? _coords(Map m) {
    final l = m['location'];
    if (l is Map && l['lat'] != null) return ((num.tryParse('${l['lat']}') ?? 0).toDouble(), (num.tryParse('${l['lng']}') ?? 0).toDouble());
    final lat = num.tryParse('${m['latitude']}'), lng = num.tryParse('${m['longitude']}');
    return lat == null || lng == null ? null : (lat.toDouble(), lng.toDouble());
  }

  String _clientUid(Map m) => '${m['Requesterid'] ?? m['client_uid'] ?? m['uid'] ?? ''}';
  String _addr(Map m) => '${m['location_name'] ?? (m['location'] is Map ? m['location']['address'] : null) ?? m['address'] ?? ''}';
  String _clientName(Map m) => firstName('${m['client_name'] ?? m['name'] ?? ''}');

  /// In-app directions (no hand-off to Google Maps).
  void _navigate(Map m, {String? thread}) {
    final c = _coords(m);
    if (c == null) {
      borlaToast(context, 'This booking has no map location.', error: true);
      return;
    }
    final uid = _clientUid(m);
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => NavigateScreen(
                  destination: LatLng(c.$1, c.$2),
                  title: 'To ${_clientName(m)}',
                  address: _addr(m),
                  thread: thread,
                  otherUid: uid.isEmpty ? null : uid,
                  otherName: _clientName(m),
                  myName: context.read<PartnerAccount>().name,
                )));
  }

  void _chat(String thread, Map m) {
    final uid = _clientUid(m);
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ChatScreen(
                  thread: thread,
                  otherUid: uid.isEmpty ? null : uid,
                  otherName: _clientName(m),
                  myName: context.read<PartnerAccount>().name,
                  subtitle: _addr(m).isEmpty ? null : _addr(m),
                  quickReplies: const ['I\'m on my way', 'I\'ve arrived', 'Running a little late', 'Please bring the bin out'],
                )));
  }

  void _call(String thread, Map m) {
    final uid = _clientUid(m);
    if (uid.isEmpty) {
      borlaToast(context, 'This customer can\'t take in-app calls yet. Send a message instead.', error: true);
      return;
    }
    CallScreen.start(context, thread: thread, toUid: uid, otherName: _clientName(m), myName: context.read<PartnerAccount>().name);
  }

  Future<void> _accept(String id) async {
    final acc = context.read<PartnerAccount>();
    final r = await _db.child('Request/ScheduledRequest/$id').runTransaction((cur) {
      if (cur == null) return Transaction.success(null);
      if (cur is! Map || (cur['status'] ?? 'pending') != 'pending') return Transaction.abort();
      return Transaction.success({
        ...Map<String, dynamic>.from(cur),
        'status': 'accepted',
        'wms_id': _uid,
        'wms_name': acc.name,
        'wms_phone': acc.phone,
        'accepted_at': DateTime.now().millisecondsSinceEpoch,
      });
    });
    if (!mounted) return;
    if (r.committed && r.snapshot.child('wms_id').value == _uid) {
      SoundFx.play(BorlaSound.accepted);
      borlaToast(context, 'Booked in. The customer has been notified.');
    } else {
      borlaToast(context, 'Someone else took this booking.', error: true);
    }
  }

  Future<void> _complete(String id, Map m) async {
    final amount = TextEditingController(text: '${m['fare'] ?? ''}');
    var method = '${m['payment_method'] ?? 'cash'}'.toLowerCase() == 'cash' ? 'cash' : 'momo';
    var checked = false;
    final ok = await showBorlaSheet<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 28 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Grabber(),
            const Text('Finish this booking', style: BorlaText.h1),
            const SizedBox(height: 6),
            const Text('How did the customer pay?', style: BorlaText.bodyS),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'cash', icon: Icon(Icons.payments_rounded), label: Text('Cash')),
                ButtonSegment(value: 'momo', icon: Icon(Icons.phone_android_rounded), label: Text('MoMo')),
              ],
              selected: {method},
              onSelectionChanged: (v) => set(() {
                method = v.first;
                checked = false;
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount received', prefixText: 'GH₵ '),
            ),
            if (method == 'momo') ...[
              const SizedBox(height: 10),
              CheckboxListTile(
                value: checked,
                onChanged: (v) => set(() => checked = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: BorlaColors.forest,
                title: const Text('I checked my MoMo SMS / balance and the money is there',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: method == 'momo' && !checked ? null : () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              child: const Text('Done – payment received', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final fare = double.tryParse(amount.text.trim()) ?? 0;
    final acc = context.read<PartnerAccount>();
    // Take it off the list right away; the writes are queued by Firebase.
    setState(() => _sched.removeWhere((e) => e.key == id));
    SoundFx.play(BorlaSound.completed);
    borlaToast(context, 'Booking completed · +${cedi(fare)}');
    unawaited(_db.child('Request/ScheduledRequest/$id').update({
      'status': 'completed',
      'completed_at': ServerValue.timestamp,
      'amount_paid': fare,
      'payment_method': method,
      'payment': {'status': 'paid', 'method': method, 'amount': fare, 'confirmed_by_wms': true},
    }).catchError((_) {}));
    unawaited(Ledger.record(
      jobId: 'sched_$id',
      kind: 'pickup',
      amount: fare,
      customerFullName: '${m['client_name'] ?? ''}',
      method: method,
      label: '${m['bin_type'] ?? 'Scheduled pickup'}',
      duration: null,
      fleetOwner: acc.fleetOwner,
      driverName: acc.name,
    ).catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) {
    return BorlaPage(
      title: 'Bookings',
      subtitle: 'Pickups customers scheduled ahead, and their weekly plans.',
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            for (final (i, l) in [(0, 'Scheduled (${_sched.length})'), (1, 'Plans (${_plans.length})')]) ...[
              Expanded(
                child: Pressable(
                  onTap: () => setState(() => _tab = i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    height: 44,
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
              if (i == 0) const SizedBox(width: 8),
            ],
          ]),
        ),
        Expanded(child: _tab == 0 ? _schedList() : _planList()),
      ]),
    );
  }

  Widget _schedList() {
    if (!_schedLoaded) return const SkeletonList();
    if (_sched.isEmpty) {
      return const EmptyState(
          icon: Icons.event_available_rounded, title: 'No bookings right now', message: 'When customers book a time near you, it shows here.');
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
      itemCount: _sched.length,
      itemBuilder: (_, i) {
        final id = _sched[i].key, m = _sched[i].value;
        final when = DateTime.tryParse('${m['dateTime']}'.replaceFirst(' ', 'T'));
        final mine = m['wms_id'] == _uid;
        return Stagger(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PaperCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 56,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: mine ? BorlaColors.forest : BorlaColors.khakiLight, borderRadius: BorderRadius.circular(16)),
                    child: Column(children: [
                      Text(when == null ? '--' : DateFormat('MMM').format(when).toUpperCase(),
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: mine ? BorlaColors.khaki : BorlaColors.khakiDeep)),
                      Text(when == null ? '?' : '${when.day}',
                          style: TextStyle(fontFamily: BorlaText.display, fontSize: 22, fontWeight: FontWeight.w800, color: mine ? Colors.white : BorlaColors.ink)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                          '${when == null ? m['dateTime'] : DateFormat('EEE · h:mm a').format(when)}${m['slot_window'] != null ? ' (${m['slot_window']})' : ''}',
                          style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
                      Text('${firstName('${m['client_name'] ?? ''}')} · ${m['location_name'] ?? (m['location'] is Map ? m['location']['address'] : '') ?? ''}',
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS),
                    ]),
                  ),
                ]),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  if (m['bin_type'] != null) Tag('${m['bin_type']}'.split(' - ').last, color: BorlaColors.forest),
                  if (m['fare'] != null) Tag(cedi(num.tryParse('${m['fare']}') ?? 0, decimals: false), color: BorlaColors.khakiDeep),
                  Tag(mine ? 'Yours' : 'Open', color: mine ? BorlaColors.brand : BorlaColors.amber),
                ]),
                if ('${m['notes'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('"${m['notes']}"', style: BorlaText.bodyS.copyWith(fontStyle: FontStyle.italic)),
                ],
                const SizedBox(height: 12),
                if (mine) ...[
                  Row(children: [
                    Expanded(
                      child: StreamBuilder<int>(
                        stream: Comms.unread('sched_$id'),
                        builder: (_, s) => OutlinedButton.icon(
                          onPressed: () => _chat('sched_$id', m),
                          icon: Badge(
                            isLabelVisible: (s.data ?? 0) > 0,
                            label: Text('${s.data ?? 0}'),
                            backgroundColor: BorlaColors.clay,
                            child: const Icon(Icons.chat_bubble_rounded, size: 18),
                          ),
                          label: const Text('Message'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _call('sched_$id', m),
                        icon: const Icon(Icons.call_rounded, size: 18),
                        label: const Text('Call'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => EnquiryWait.start(context, source: 'scheduled', sourceId: id, m: m),
                    style: FilledButton.styleFrom(backgroundColor: BorlaColors.forest, minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.notifications_active_rounded, size: 18),
                    label: const Text('Ask if ready now – start live pickup', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _navigate(m, thread: mine ? 'sched_$id' : null),
                      icon: const Icon(Icons.navigation_rounded, size: 18),
                      label: const Text('Directions'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => mine ? _complete(id, m) : _accept(id),
                      child: Text(mine ? 'Complete' : 'Accept'),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _planList() {
    if (!_plansLoaded) return const SkeletonList();
    if (_plans.isEmpty) {
      return const EmptyState(icon: Icons.autorenew_rounded, title: 'No active plans', message: 'Customer weekly plans appear here.');
    }
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
      itemCount: _plans.length,
      itemBuilder: (_, i) {
        final m = _plans[i].value;
        final d = m['days'] is List
            ? (m['days'] as List).map((e) => int.tryParse('$e') ?? 0).where((e) => e > 0 && e < 8).map((e) => days[e - 1]).join(' & ')
            : '';
        final bins = m['bins'] is List ? (m['bins'] as List).whereType<Map>().toList() : <Map>[];
        final per = bins.fold<double>(0, (s, b) => s + (double.tryParse('${b['price']}') ?? 0));
        return Stagger(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PaperCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${m['plan'] ?? 'Plan'}'.toUpperCase(), style: BorlaText.label.copyWith(color: BorlaColors.khakiDeep))),
                  Text('${cedi(per, decimals: false)} / pickup', style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 6),
                Text(d.isEmpty ? 'From ${'${m['date']}'.split('T').first}' : 'Every $d · ${m['time'] ?? ''}', style: BorlaText.h2),
                Text('${firstName('${m['name'] ?? ''}')} · ${m['address'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final b in bins) Tag('${b['bintypename'] ?? 'Bin'}'.split(' - ').last, color: BorlaColors.forest),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _navigate(m),
                      icon: const Icon(Icons.navigation_rounded, size: 18),
                      label: const Text('Directions'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => EnquiryWait.start(context, source: 'plan', sourceId: _plans[i].key, m: m),
                      icon: const Icon(Icons.notifications_active_rounded, size: 18),
                      label: const Text('Ask if ready'),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        );
      },
    );
  }
}
