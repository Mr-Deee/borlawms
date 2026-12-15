import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/enquiry.dart';
import '../../services/jobs.dart';
import '../../services/ledger.dart';
import '../../services/map_kit.dart';
import '../../services/map_layers.dart';
import '../../services/routing.dart';
import '../../services/sound_fx.dart';
import '../../theme/borla_theme.dart';
import '../../ui/borla_trail.dart';
import '../../ui/kit.dart';
import '../../ui/shimmer.dart';
import '../../ui/slide_to_confirm.dart';
import '../common/call_screen.dart';
import '../common/chat_screen.dart';
import '../../services/comms.dart';

/// The live job: drive → arrive → pick up → get paid → close.
///
/// A job can't be closed until the money is settled:
///  * wallet / MoMo – the server marks it paid, we just show ✓
///  * customer tapped "I've paid cash" – collector confirms receipt
///  * nothing yet – collector taps "Cash received" once money is in hand
/// Test-only payment override: on in debug/profile builds, or in a release
/// build made with `--dart-define=BORLA_TEST=true`. Never on in the store build.
const bool kPaymentOverride = !kReleaseMode || bool.fromEnvironment('BORLA_TEST');

class JobScreen extends StatefulWidget {
  const JobScreen({super.key, required this.requestId});
  final String requestId;

  @override
  State<JobScreen> createState() => _JobScreenState();
}

class _JobScreenState extends State<JobScreen> with TickerProviderStateMixin {
  StreamSubscription<DatabaseEvent>? _sub;
  StreamSubscription<Position>? _pos;
  Job? _job;
  LatLng? _me;
  double _bearing = 0;
  MapLibreMapController? _map;
  MapOverlay? _overlay;
  bool _mapReady = false;
  double _zoom = 15;
  List<LatLng> _route = const [];
  RouteResult? _info;
  DateTime _routeAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _pushedAt = DateTime.fromMillisecondsSinceEpoch(0);
  final List<LatLng> _cleared = [];
  late final AnimationController _reveal =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  final ValueNotifier<double> _tick = ValueNotifier(0);
  Timer? _frame;
  double _clock = 0;
  bool _closing = false;
  bool _checking = false;
  bool _follow = true;
  String _lastStatus = '';
  String _lastPay = '';

  @override
  void initState() {
    super.initState();
    if (!Jobs.isValidId(widget.requestId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
      return;
    }
    _sub = Jobs.ref(widget.requestId).onValue.listen(_onJob);
    _startGps();
    _frame = Timer.periodic(const Duration(milliseconds: 50), (_) {
      _clock += 0.05;
      _tick.value = _clock;
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _pos?.cancel();
    _frame?.cancel();
    _tick.dispose();
    _reveal.dispose();
    super.dispose();
  }

  void _onJob(DatabaseEvent e) {
    final v = e.snapshot.value;
    if (v is! Map) {
      _gone('The customer cancelled this pickup.');
      return;
    }
    final j = Job(widget.requestId, v);
    if (j.status == 'cancelled' && v['cancelled_by'] != 'wms') {
      _gone('The customer cancelled this pickup.');
      return;
    }
    if (j.status != _lastStatus) {
      _lastStatus = j.status;
      if (j.status == 'arrived') SoundFx.play(BorlaSound.arrived);
      if (j.status == 'onride') SoundFx.play(BorlaSound.pickedUp);
    }
    if (j.payStatus != _lastPay) {
      if (_lastPay.isNotEmpty && (j.payStatus == 'paid' || j.payStatus == 'cash_declared')) {
        SoundFx.play(BorlaSound.coin);
      }
      _lastPay = j.payStatus;
    }
    setState(() => _job = j);
    _maybeRoute();
  }

  Future<void> _gone(String why) async {
    _sub?.cancel();
    await FirebaseDatabase.instance.ref('WMS/${context.read<PartnerAccount>().uid}/activeJob').remove();
    if (!mounted) return;
    await showBorlaSheet(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Grabber(),
          const Icon(Icons.cancel_outlined, size: 44, color: BorlaColors.clay),
          const SizedBox(height: 10),
          Text(why, textAlign: TextAlign.center, style: BorlaText.h2),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Back to map')),
        ]),
      ),
    );
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _startGps() async {
    try {
      final p = await Geolocator.getCurrentPosition();
      _onPos(p);
    } catch (_) {}
    _pos = Geolocator.getPositionStream(
            locationSettings: const LocationSettings(accuracy: LocationAccuracy.bestForNavigation, distanceFilter: 8))
        .listen(_onPos);
  }

  void _onPos(Position p) {
    final next = LatLng(p.latitude, p.longitude);
    if (_me != null && Routing.meters(_me!, next) > 4) _bearing = Routing.bearing(_me!, next);
    if (_me != null && (_cleared.isEmpty || Routing.meters(_cleared.last, _me!) > 15)) _cleared.add(_me!);
    setState(() => _me = next);
    if (DateTime.now().difference(_pushedAt) > const Duration(seconds: 4)) {
      _pushedAt = DateTime.now();
      Jobs.pushLocation(widget.requestId, next);
    }
    _maybeRoute();
    _fit();
  }

  Future<void> _maybeRoute() async {
    final me = _me, dest = _job?.pickup;
    if (me == null || dest == null) return;
    final st = _job?.status ?? '';
    if (st != 'accepted' && st != '') {
      if (_route.isNotEmpty) setState(() => _route = const []);
      return;
    }
    if (DateTime.now().difference(_routeAt) < const Duration(seconds: 30) && _route.isNotEmpty) return;
    _routeAt = DateTime.now();
    final first = _route.isEmpty;
    final r = await Routing.route(me, dest);
    if (!mounted) return;
    setState(() {
      _route = Routing.decimate(r.points);
      _info = r;
    });
    if (first) _reveal.forward(from: 0);
  }

  void _fit() {
    final me = _me, dest = _job?.pickup;
    final c = _map;
    if (!_follow || !_mapReady || c == null || me == null) return;
    if (dest == null || _job?.status != 'accepted') {
      c.animateCamera(CameraUpdate.newLatLngZoom(me, 17));
    } else {
      c.animateCamera(
          CameraUpdate.newLatLngBounds(MapKit.bounds([me, dest]), left: 80, top: 80, right: 80, bottom: 80));
    }
  }

  /// Runs on every style load (a new style drops our layers and images).
  Future<void> _onStyleLoaded() async {
    final c = _map;
    if (c == null || !mounted) return;
    final o = _overlay = MapOverlay(c);
    await MapKit.addIcons(o, MediaQuery.of(context).devicePixelRatio);
    await o.install();
    if (!mounted) return;
    // keep the truck in the clear area between the top bar and the panel
    await c.setPadding(top: 90, bottom: 330);
    _mapReady = true;
    _fit();
  }

  Future<void> _advance() async {
    final j = _job;
    if (j == null) return;
    HapticFeedback.mediumImpact();
    switch (j.status) {
      case 'accepted':
        await Jobs.setStage(j.id, 'arrived');
        break;
      case 'arrived':
        await Jobs.setStage(j.id, 'onride');
        break;
      case 'onride':
      case 'onjob':
        await Jobs.setStage(j.id, 'ended');
        break;
    }
  }

  /// "Done": the job is closed and the partner goes straight back to the
  /// map. The writes are queued by the Firebase SDK (they sync even if the
  /// network drops), so nothing here can leave the button stuck.
  Future<void> _close() async {
    final j = _job;
    if (j == null || _closing) return;
    setState(() => _closing = true);
    HapticFeedback.mediumImpact();
    _sub?.cancel(); // stop listening so the close doesn't look like a cancel
    final acc = context.read<PartnerAccount>();
    final dur = (j.acceptedAt != null) ? (j.endedAt ?? DateTime.now()).difference(j.acceptedAt!) : null;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    SoundFx.play(BorlaSound.completed);

    // fire-and-forget, each guarded on its own
    unawaited(Jobs.finish(j.id).timeout(const Duration(seconds: 10)).catchError((_) {}));
    // A pickup that started from a booking or plan also completes that booking.
    unawaited(Enquiry.completeSource({...j.m, '__id': j.id}, fare: j.fare, method: j.payMethod)
        .timeout(const Duration(seconds: 10))
        .catchError((_) {}));
    unawaited(Ledger.record(
      jobId: j.id,
      kind: 'pickup',
      amount: j.fare,
      customerFullName: j.clientName,
      method: j.payMethod,
      label: j.bin,
      duration: dur,
      fleetOwner: acc.fleetOwner,
      driverName: acc.name,
      vehicle: '${acc.info['plate'] ?? ''}',
    ).timeout(const Duration(seconds: 10)).catchError((_) {}));

    nav.popUntil((r) => r.isFirst);
    messenger?.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: BorlaColors.forest,
      content: Row(children: [
        const Icon(Icons.check_circle_rounded, color: BorlaColors.lime),
        const SizedBox(width: 10),
        Expanded(
          child: Text('Job closed · +${cedi(j.fare)} · ${firstName(j.clientName)}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ]),
    ));
  }

  /// Re-reads the payment from the server so the partner can check whether a
  /// MoMo / wallet payment has landed, instead of waiting and guessing.
  Future<void> _checkPayment() async {
    final j = _job;
    if (j == null || _checking) return;
    setState(() => _checking = true);
    HapticFeedback.selectionClick();
    try {
      final fresh = await Jobs.ref(j.id).child('payment').get().timeout(const Duration(seconds: 8));
      final v = fresh.value;
      final st = v is Map ? '${v['status'] ?? 'unpaid'}' : 'unpaid';
      if (!mounted) return;
      if (st == 'paid') {
        borlaToast(context, 'Payment confirmed — ${cedi(j.fare)} received.');
      } else if (st == 'processing') {
        borlaToast(context, 'Still processing on the network. Check again in a moment.');
      } else if (st == 'failed') {
        borlaToast(context, 'The payment failed. Ask the customer to try again or pay cash.', error: true);
      } else {
        borlaToast(context, 'No payment has arrived yet.', error: true);
      }
    } catch (_) {
      if (mounted) borlaToast(context, 'Couldn\'t check right now. Check your connection.', error: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _openChat(Job j) {
    final acc = context.read<PartnerAccount>();
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ChatScreen(
                  thread: j.id,
                  otherUid: j.clientUid.isEmpty ? null : j.clientUid,
                  otherName: firstName(j.clientName),
                  myName: acc.name,
                  subtitle: j.address.isEmpty ? null : j.address,
                  quickReplies: const [
                    'I\'m on my way',
                    'I\'ve arrived',
                    'Please bring the bin out',
                    'Where exactly are you?',
                    'Please send the payment',
                  ],
                )));
  }

  void _call(Job j) {
    if (j.clientUid.isEmpty) {
      borlaToast(context, 'This customer can\'t take in-app calls yet. Send a message instead.', error: true);
      return;
    }
    CallScreen.start(context,
        thread: j.id,
        toUid: j.clientUid,
        otherName: firstName(j.clientName),
        myName: context.read<PartnerAccount>().name);
  }

  @override
  Widget build(BuildContext context) {
    final j = _job;
    // A live job must not be left by the system back button / swipe-back:
    // the only ways out are Cancel, Done, or the customer cancelling.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        borlaToast(context, 'Finish or cancel this pickup before leaving.', error: true);
      },
      child: IncomingCallListener(
        thread: widget.requestId,
        myName: context.watch<PartnerAccount>().name,
        child: Scaffold(
          body: Stack(children: [
            ValueListenableBuilder<double>(
              valueListenable: _tick,
              builder: (_, __, ___) => _mapView(),
            ),
            Positioned(
              top: MediaQuery.of(context).padding.top + 10,
              left: 14,
              right: 14,
              child: Row(children: [
                if (j != null && (j.status == 'accepted' || j.status == 'arrived'))
                  RoundGlassButton(icon: Icons.close_rounded, onTap: _cancel),
                const Spacer(),
                if (_info != null && j?.status == 'accepted')
                  Glass(
                    radius: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Text('${_info!.etaText} · ${_info!.distanceText}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                const SizedBox(width: 10),
                if (j != null)
                  StreamBuilder<int>(
                    stream: Comms.unread(j.id),
                    builder: (_, s) => Badge(
                      isLabelVisible: (s.data ?? 0) > 0,
                      label: Text('${s.data ?? 0}'),
                      backgroundColor: BorlaColors.clay,
                      child: RoundGlassButton(icon: Icons.chat_bubble_rounded, onTap: () => _openChat(j)),
                    ),
                  ),
                const SizedBox(width: 8),
                RoundGlassButton(
                  icon: Icons.center_focus_strong_rounded,
                  onTap: () {
                    _follow = true;
                    _fit();
                  },
                ),
              ]),
            ),
            Positioned(left: 10, right: 10, bottom: 10 + MediaQuery.of(context).padding.bottom, child: _panel()),
          ]),
        ),
      ),
    );
  }

  Widget _mapView() {
    final j = _job;
    final home = j?.pickup;
    final night = MapKit.isNight;
    final accepted = j?.status == 'accepted';
    final lines = accepted
        ? BorlaTrail.route(
            points: _route,
            cleared: [..._cleared, if (_me != null) _me!],
            clock: _clock,
            reveal: _reveal.value,
            zoom: _zoom,
            dpr: MediaQuery.of(context).devicePixelRatio,
            night: night,
          )
        : const <MapLine>[];
    final spark = accepted && _reveal.value >= 1 ? BorlaTrail.cometHead(_route, _clock) : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _overlay?.show(
        lines: lines,
        circles: home == null ? const [] : BorlaTrail.pickupPulse(home, _clock, arrived: j?.status == 'arrived'),
        pins: [
          if (home != null) MapPin(home, 'home', z: 8),
          if (spark != null) MapPin(spark, 'spark', z: 9),
          if (_me != null) MapPin(_me!, 'truck_active', rotation: _bearing, z: 10),
        ],
      );
    });
    return _mapStatic ??= _buildMapWidget(night);
  }

  Widget? _mapStatic;

  // Built once: the overlay is updated through the controller, so the
  // platform view never needs rebuilding.
  Widget _buildMapWidget(bool night) => MapLibreMap(
        styleString: MapKit.style(night: night),
        initialCameraPosition: CameraPosition(target: _me ?? _job?.pickup ?? MapKit.accra, zoom: 15),
        annotationOrder: const [],
        trackCameraPosition: true,
        myLocationEnabled: false,
        compassEnabled: false,
        logoEnabled: false,
        rotateGesturesEnabled: false,
        tiltGesturesEnabled: false,
        attributionEnabled: false, // credits live in Profile → Map data & credits
        onMapCreated: (c) => _map = c,
        onStyleLoadedCallback: _onStyleLoaded,
        onCameraMoveStarted: (reason) {
          if (reason == CameraMoveReason.gesture) _follow = false;
        },
        onCameraMove: (pos) => _zoom = pos.zoom,
      );

  Widget _panel() {
    final j = _job;
    if (j == null) {
      return const Glass(
        radius: 30,
        padding: EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Shimmer(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: SkeletonBox(height: 5)),
              SizedBox(width: 6),
              Expanded(child: SkeletonBox(height: 5)),
              SizedBox(width: 6),
              Expanded(child: SkeletonBox(height: 5)),
              SizedBox(width: 6),
              Expanded(child: SkeletonBox(height: 5)),
            ]),
            SizedBox(height: 18),
            Row(children: [
              SkeletonBox(height: 44, circle: true),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SkeletonBox(width: 110, height: 15),
                  SizedBox(height: 7),
                  SkeletonBox(width: 190, height: 11),
                ]),
              ),
            ]),
            SizedBox(height: 18),
            SkeletonBox(height: 60, radius: 30),
          ]),
        ),
      );
    }
    final stage = switch (j.status) {
      'accepted' => 0,
      'arrived' => 1,
      'onride' || 'onjob' => 2,
      'ended' => 3,
      _ => 0,
    };
    return Glass(
      radius: 30,
      opacity: 0.86,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Steps(stage: stage),
        const SizedBox(height: 14),
        Row(children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: BorlaColors.khakiLight,
            child: Text(firstName(j.clientName)[0].toUpperCase(),
                style: const TextStyle(
                    fontFamily: BorlaText.display, fontWeight: FontWeight.w800, color: BorlaColors.khakiDeep)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(firstName(j.clientName), style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(j.address, maxLines: 1, overflow: TextOverflow.ellipsis, style: BorlaText.bodyS),
            ]),
          ),
          _round(Icons.call_rounded, BorlaColors.forest, () => _call(j)),
          const SizedBox(width: 8),
          StreamBuilder<int>(
            stream: Comms.unread(j.id),
            builder: (_, s) => Badge(
              isLabelVisible: (s.data ?? 0) > 0,
              label: Text('${s.data ?? 0}'),
              backgroundColor: BorlaColors.clay,
              child: _round(Icons.chat_bubble_rounded, BorlaColors.khakiDeep, () => _openChat(j)),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Tag(j.bin.split(' - ').last, icon: Icons.delete_outline_rounded, color: BorlaColors.forest),
          const SizedBox(width: 6),
          Tag(j.payMethod, icon: Icons.account_balance_wallet_outlined, color: BorlaColors.khakiDeep),
          const Spacer(),
          Text(cedi(j.fare, decimals: false), style: BorlaText.money.copyWith(fontSize: 22)),
        ]),
        const SizedBox(height: 14),
        if (stage < 3)
          SlideToConfirm(
            label: switch (stage) {
              0 => 'Slide when you arrive',
              1 => 'Slide when the bin is on board',
              _ => 'Done – ask for payment',
            },
            icon: switch (stage) {
              0 => Icons.place_rounded,
              1 => Icons.delete_sweep_rounded,
              _ => Icons.payments_rounded,
            },
            accent: stage == 2 ? BorlaColors.khaki : BorlaColors.lime,
            onSubmit: _advance,
          )
        else
          _paymentBlock(j),
      ]),
    );
  }

  Widget _paymentBlock(Job j) {
    final status = j.payStatus;
    final digital = j.payMethod.toLowerCase() != 'cash';
    late final Widget body;
    if (status == 'paid') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _banner(
            Icons.verified_rounded,
            BorlaColors.brand,
            'Paid ${cedi(j.fare)} by ${j.payMethod}',
            j.payment['confirmed_by_wms'] == true
                ? (j.payMethod == 'cash' ? 'You confirmed the cash.' : 'You confirmed the ${j.payMethod} payment.')
                : 'Confirmed by Borla.'),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _closing ? null : _close,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          icon: const Icon(Icons.done_all_rounded),
          label: const Text('Done – close job', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
      ]);
    } else if (status == 'cash_declared') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _banner(
            Icons.payments_rounded,
            BorlaColors.amber,
            '${firstName(j.clientName)} says they paid ${cedi(j.fare)} cash',
            'Only confirm once the money is in your hand.'),
        const SizedBox(height: 12),
        SlideToConfirm(
          label: 'Slide – I received ${cedi(j.fare, decimals: false)}',
          icon: Icons.check_rounded,
          accent: BorlaColors.khaki,
          onSubmit: () => Jobs.confirmCash(j),
        ),
        TextButton(
          onPressed: () => borlaToast(context, 'Ask the customer to pay, or report it from Help if there\'s a dispute.',
              error: true),
          child: const Text('I didn\'t receive it', style: TextStyle(color: BorlaColors.clay)),
        ),
      ]);
    } else if (digital || status == 'processing' || status == 'failed') {
      // MoMo / wallet: let the partner check whether it landed, and confirm
      // it themselves if the MoMo arrived straight on their own phone.
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (status == 'processing')
          _banner(
              Icons.hourglass_top_rounded,
              BorlaColors.sky,
              '${firstName(j.clientName)} is paying by ${j.payMethod}…',
              'This updates by itself when the payment goes through.')
        else if (status == 'failed')
          _banner(Icons.error_outline_rounded, BorlaColors.clay, 'The ${j.payMethod} payment failed',
              'Ask the customer to try again, or take cash.')
        else
          _banner(Icons.phone_android_rounded, BorlaColors.khakiDeep, 'Collect ${cedi(j.fare)} by ${j.payMethod}',
              'Waiting for the customer to pay in the app.'),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _checking ? null : _checkPayment,
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: _checking
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.manage_search_rounded),
          label: Text(_checking ? 'Checking…' : 'Check if the money has arrived'),
        ),
        const SizedBox(height: 10),
        SlideToConfirm(
          label: 'Slide – MoMo received on my phone',
          icon: Icons.mark_email_read_rounded,
          accent: BorlaColors.lime,
          onSubmit: () => _confirmDigital(j),
        ),
        TextButton(
          onPressed: () => Jobs.confirmCash(j),
          child: const Text('Customer paid cash instead', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ]);
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _banner(Icons.receipt_long_rounded, BorlaColors.khakiDeep, 'Collect ${cedi(j.fare)}', 'Customer chose cash.'),
        const SizedBox(height: 12),
        SlideToConfirm(
          label: 'Slide – cash received',
          icon: Icons.payments_rounded,
          accent: BorlaColors.khaki,
          onSubmit: () => Jobs.confirmCash(j),
        ),
      ]);
    }
    final block = AnimatedSwitcher(
        duration: const Duration(milliseconds: 300), child: KeyedSubtree(key: ValueKey(status), child: body));
    if (!kPaymentOverride || status == 'paid') return block;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      block,
      const SizedBox(height: 6),
      OutlinedButton.icon(
        onPressed: _closing ? null : () => _overridePayment(j),
        style: OutlinedButton.styleFrom(
          foregroundColor: BorlaColors.clay,
          side: const BorderSide(color: BorlaColors.clay),
        ),
        icon: const Icon(Icons.bug_report_rounded),
        label: const Text('TEST: override payment & close', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
    ]);
  }

  /// Test override: marks the job paid without waiting for the server, then
  /// closes it. The write is fire-and-forget so a slow network can't hang it.
  Future<void> _overridePayment(Job j) async {
    final ok = await confirm(context, 'Override payment?',
        body: 'For testing only. Marks ${cedi(j.fare)} as paid and closes the job.', yes: 'Override & close', danger: true);
    if (!ok || !mounted) return;
    unawaited(Jobs.ref(j.id).update({
      'payment/status': 'paid',
      'payment/amount': j.fare,
      'payment/confirmed_by_wms': true,
      'payment/test_override': true,
      'payment/confirmed_at': ServerValue.timestamp,
    }).timeout(const Duration(seconds: 10)).catchError((_) {}));
    await _close();
  }

  Future<void> _confirmDigital(Job j) async {
    final ok = await confirm(context, 'Did ${cedi(j.fare)} arrive on your MoMo?',
        body: 'Check your MoMo SMS or wallet balance first. Only confirm money you can see.', yes: 'Yes, it arrived');
    if (!ok) return;
    await Jobs.confirmDigital(j);
  }

  Widget _banner(IconData i, Color c, String title, String sub) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          Icon(i, color: c, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
              Text(sub, style: BorlaText.bodyS),
            ]),
          ),
        ]),
      );

  Widget _round(IconData i, Color c, VoidCallback? onTap) => Pressable(
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: c.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: Icon(i, color: c, size: 20),
        ),
      );

  Future<void> _cancel() async {
    if (!await confirm(context, 'Cancel this pickup?',
        body:
            'The customer is notified and the job goes back to other collectors. Frequent cancellations lower your priority.',
        yes: 'Cancel pickup',
        danger: true)) {
      return;
    }
    await Jobs.cancel(widget.requestId);
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.stage});
  final int stage;

  @override
  Widget build(BuildContext context) {
    const labels = ['To pickup', 'Arrived', 'Loading', 'Payment'];
    return Row(children: [
      for (var i = 0; i < labels.length; i++) ...[
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 350),
              height: 5,
              decoration: BoxDecoration(
                color: i < stage
                    ? BorlaColors.forest
                    : i == stage
                        ? BorlaColors.khaki
                        : BorlaColors.line,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 5),
            Text(labels[i],
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: i == stage ? FontWeight.w900 : FontWeight.w600,
                    color: i <= stage ? BorlaColors.ink : BorlaColors.slate)),
          ]),
        ),
        if (i < labels.length - 1) const SizedBox(width: 6),
      ],
    ]);
  }
}
