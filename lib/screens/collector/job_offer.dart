import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/jobs.dart';
import '../../services/ledger.dart';
import '../../services/presence.dart';
import '../../services/routing.dart';
import '../../services/sound_fx.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../../ui/slide_to_confirm.dart';
import 'job_screen.dart';

/// Full-screen incoming job with a 25-second ring. Slide to accept – the
/// claim is a database transaction, so if someone else got there first
/// you're told straight away instead of driving to a taken job.
class JobOfferScreen extends StatefulWidget {
  const JobOfferScreen({super.key, required this.requestId, this.push = const {}});
  final String requestId;
  final Map<String, dynamic> push;

  static bool showing = false;

  static Future<void> open(BuildContext context, String id, Map<String, dynamic> data) async {
    if (showing) return;
    showing = true;
    await Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (_, __, ___) => JobOfferScreen(requestId: id, push: data),
      transitionsBuilder: (_, a, __, c) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: c,
      ),
    ));
    showing = false;
  }

  @override
  State<JobOfferScreen> createState() => _JobOfferScreenState();
}

class _JobOfferScreenState extends State<JobOfferScreen> with SingleTickerProviderStateMixin {
  static const _window = 25;
  late final AnimationController _ring =
      AnimationController(vsync: this, duration: const Duration(seconds: _window))..forward();
  Job? _job;
  RouteResult? _route;
  bool _claiming = false;
  Timer? _ping;
  String? _gone;

  @override
  void initState() {
    super.initState();
    SoundFx.play(BorlaSound.offer);
    _ping = Timer.periodic(const Duration(seconds: 4), (_) => SoundFx.play(BorlaSound.offer, volume: 0.7));
    _ring.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted && !_claiming) Navigator.pop(context);
    });
    _load();
  }

  @override
  void dispose() {
    _ping?.cancel();
    _ring.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final j = await Jobs.load(widget.requestId);
    if (!mounted) return;
    if (j == null || (j.wmsId.isNotEmpty && j.wmsId != 'waiting') || j.status == 'cancelled') {
      setState(() => _gone = 'This pickup has already been taken or cancelled.');
      _ping?.cancel();
      return;
    }
    setState(() => _job = j);
    final me = Presence.I.last;
    final p = j.pickup;
    if (me != null && p != null) {
      final r = await Routing.route(LatLng(me.latitude, me.longitude), p);
      if (mounted) setState(() => _route = r);
    }
  }

  Future<void> _accept() async {
    final j = _job;
    if (j == null) return;
    setState(() => _claiming = true);
    _ping?.cancel();
    final acc = context.read<PartnerAccount>();
    final me = Presence.I.last;
    final won = await Jobs.claim(j.id,
        name: acc.name,
        phone: acc.phone,
        photo: acc.photo,
        at: me == null ? null : LatLng(me.latitude, me.longitude));
    if (!mounted) return;
    if (!won) {
      HapticFeedback.heavyImpact();
      setState(() {
        _claiming = false;
        _gone = 'Another collector accepted this one first.';
      });
      return;
    }
    SoundFx.play(BorlaSound.accepted);
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => JobScreen(requestId: j.id)));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.push;
    final j = _job;
    final km = _route != null
        ? _route!.distanceText
        : (d['distance_m'] != null && '${d['distance_m']}'.isNotEmpty
            ? '${((num.tryParse('${d['distance_m']}') ?? 0) / 1000).toStringAsFixed(1)} km'
            : '—');
    final eta = _route?.etaText ?? (('${d['eta_min'] ?? ''}').isEmpty ? '—' : '${d['eta_min']} min');
    final fare = j?.fare ?? (num.tryParse('${d['fare'] ?? ''}') ?? 0).toDouble();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            decoration: BoxDecoration(
              gradient: BorlaColors.night,
              borderRadius: BorderRadius.circular(32),
              boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 30, offset: Offset(0, 14))],
            ),
            child: _gone != null
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.timer_off_rounded, color: BorlaColors.khaki, size: 44),
                    const SizedBox(height: 10),
                    Text(_gone!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: BorlaColors.khaki, foregroundColor: BorlaColors.ink),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Back to map'),
                    ),
                  ])
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        const Text('NEW PICKUP',
                            style: TextStyle(color: BorlaColors.khaki, letterSpacing: 1.8, fontWeight: FontWeight.w900, fontSize: 12)),
                        const Spacer(),
                        SizedBox(
                          width: 46,
                          height: 46,
                          child: AnimatedBuilder(
                            animation: _ring,
                            builder: (_, __) => Stack(alignment: Alignment.center, children: [
                              CircularProgressIndicator(
                                value: 1 - _ring.value,
                                strokeWidth: 4,
                                backgroundColor: Colors.white12,
                                valueColor: AlwaysStoppedAnimation(_ring.value > 0.7 ? BorlaColors.clay : BorlaColors.khaki),
                              ),
                              Text('${(_window * (1 - _ring.value)).ceil()}',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                            ]),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Text(firstName(j?.clientName ?? '${d['client_name'] ?? 'Customer'}'),
                          style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 30, color: Colors.white)),
                      const SizedBox(height: 4),
                      Row(children: [
                        const Icon(Icons.place_rounded, color: Colors.white60, size: 16),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(j?.address ?? '${d['pickup_location'] ?? ''}',
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
                        ),
                      ]),
                      const SizedBox(height: 16),
                      Row(children: [
                        Expanded(child: StatTile(label: 'away', value: km, icon: Icons.near_me_rounded, dark: true)),
                        const SizedBox(width: 8),
                        Expanded(child: StatTile(label: 'drive', value: eta, icon: Icons.timer_rounded, dark: true)),
                        const SizedBox(width: 8),
                        Expanded(child: StatTile(label: 'fare', value: cedi(fare, decimals: false), icon: Icons.payments_rounded, dark: true)),
                      ]),
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        _chip(Icons.delete_outline_rounded, j?.bin ?? '${d['bin_type'] ?? 'Bin pickup'}'),
                        _chip(Icons.account_balance_wallet_outlined, (j?.method ?? 'cash').toUpperCase()),
                        if (j?.discounted ?? false) _chip(Icons.local_offer_outlined, 'Referral discount'),
                      ]),
                      if (j != null && j.photos.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 96,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: j.photos.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (_, i) => GestureDetector(
                              onTap: () => showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  clipBehavior: Clip.antiAlias,
                                  child: InteractiveViewer(child: Image.network(j.photos[i], fit: BoxFit.contain)),
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: Image.network(j.photos[i], width: 120, height: 96, fit: BoxFit.cover),
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      if (_claiming)
                        const Center(child: Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(color: BorlaColors.khaki)))
                      else ...[
                        SlideToConfirm(
                          label: 'Slide to accept',
                          accent: BorlaColors.khaki,
                          icon: Icons.local_shipping_rounded,
                          enabled: j != null,
                          onSubmit: _accept,
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Decline', style: TextStyle(color: Colors.white60, fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _chip(IconData i, String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 14, color: BorlaColors.khaki),
          const SizedBox(width: 6),
          Text(t, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}

