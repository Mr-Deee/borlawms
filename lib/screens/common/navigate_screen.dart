import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../services/map_kit.dart';
import '../../services/map_layers.dart';
import '../../services/routing.dart';
import '../../theme/borla_theme.dart';
import '../../ui/borla_trail.dart';
import '../../ui/glass.dart';
import '../../ui/shimmer.dart';
import 'call_screen.dart';
import 'chat_screen.dart';

/// In-app directions to a customer (scheduled bookings and plans).
/// Same Borla trail as live jobs; no hand-off to Google Maps.
class NavigateScreen extends StatefulWidget {
  const NavigateScreen({
    super.key,
    required this.destination,
    required this.title,
    this.address = '',
    this.thread,
    this.otherUid,
    this.otherName = 'Customer',
    this.myName = 'Borla partner',
  });

  final LatLng destination;
  final String title;
  final String address;
  final String? thread;
  final String? otherUid;
  final String otherName;
  final String myName;

  @override
  State<NavigateScreen> createState() => _NavigateScreenState();
}

class _NavigateScreenState extends State<NavigateScreen> with TickerProviderStateMixin {
  StreamSubscription<Position>? _pos;
  MapLibreMapController? _map;
  MapOverlay? _overlay;
  bool _mapReady = false;
  LatLng? _me;
  double _bearing = 0;
  double _zoom = 15;
  List<LatLng> _route = const [];
  RouteResult? _info;
  DateTime _routeAt = DateTime.fromMillisecondsSinceEpoch(0);
  final List<LatLng> _cleared = [];
  bool _follow = true;
  late final AnimationController _reveal = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  final ValueNotifier<double> _tick = ValueNotifier(0);
  Timer? _frame;
  double _clock = 0;
  Widget? _mapStatic;

  bool get _arrived => _me != null && Routing.meters(_me!, widget.destination) < 60;

  @override
  void initState() {
    super.initState();
    _startGps();
    _frame = Timer.periodic(const Duration(milliseconds: 50), (_) {
      _clock += 0.05;
      _tick.value = _clock;
    });
  }

  @override
  void dispose() {
    _pos?.cancel();
    _frame?.cancel();
    _tick.dispose();
    _reveal.dispose();
    super.dispose();
  }

  Future<void> _startGps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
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
    if (!mounted) return;
    setState(() => _me = next);
    _maybeRoute();
    _fit();
  }

  Future<void> _maybeRoute() async {
    final me = _me;
    if (me == null) return;
    if (DateTime.now().difference(_routeAt) < const Duration(seconds: 30) && _route.isNotEmpty) return;
    _routeAt = DateTime.now();
    final first = _route.isEmpty;
    final r = await Routing.route(me, widget.destination);
    if (!mounted) return;
    setState(() {
      _route = Routing.decimate(r.points);
      _info = r;
    });
    if (first) _reveal.forward(from: 0);
  }

  void _fit() {
    final me = _me;
    final c = _map;
    if (!_follow || !_mapReady || c == null) return;
    if (me == null) {
      c.animateCamera(CameraUpdate.newLatLngZoom(widget.destination, 15));
    } else if (_arrived) {
      c.animateCamera(CameraUpdate.newLatLngZoom(me, 17));
    } else {
      c.animateCamera(CameraUpdate.newLatLngBounds(MapKit.bounds([me, widget.destination]),
          left: 70, top: 110, right: 70, bottom: 70));
    }
  }

  Future<void> _onStyleLoaded() async {
    final c = _map;
    if (c == null || !mounted) return;
    final o = _overlay = MapOverlay(c);
    await MapKit.addIcons(o, MediaQuery.of(context).devicePixelRatio);
    await o.install();
    if (!mounted) return;
    await c.setPadding(top: 100, bottom: 240);
    _mapReady = true;
    _fit();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final canTalk = widget.thread != null && widget.otherUid != null && widget.otherUid!.isNotEmpty;
    return Scaffold(
      body: Stack(children: [
        ValueListenableBuilder<double>(valueListenable: _tick, builder: (_, __, ___) => _mapView()),
        Positioned(
          top: top + 10,
          left: 14,
          right: 14,
          child: Row(children: [
            RoundGlassButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.pop(context)),
            const Spacer(),
            if (_info != null && !_arrived)
              Glass(
                radius: 20,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text('${_info!.etaText} · ${_info!.distanceText}', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            const SizedBox(width: 8),
            RoundGlassButton(
                icon: Icons.center_focus_strong_rounded,
                onTap: () {
                  _follow = true;
                  _fit();
                }),
          ]),
        ),
        Positioned(
          left: 10,
          right: 10,
          bottom: 10 + MediaQuery.of(context).padding.bottom,
          child: Glass(
            radius: 28,
            opacity: 0.9,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                      color: (_arrived ? BorlaColors.brand : BorlaColors.khaki).withValues(alpha: 0.18), shape: BoxShape.circle),
                  child: Icon(_arrived ? Icons.where_to_vote_rounded : Icons.navigation_rounded,
                      color: _arrived ? BorlaColors.brand : BorlaColors.khakiDeep),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_arrived ? 'You\'ve arrived' : widget.title, style: BorlaText.h2),
                    if (_info == null && !_arrived)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Shimmer(child: SkeletonBox(width: 150, height: 11)),
                      )
                    else
                      Text(
                        _arrived
                            ? widget.address.isEmpty
                                ? 'At the pickup point'
                                : widget.address
                            : widget.address.isEmpty
                                ? '${_info!.distanceText} to go'
                                : widget.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: BorlaText.bodyS,
                      ),
                  ]),
                ),
              ]),
              if (canTalk) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ChatScreen(
                                    thread: widget.thread!,
                                    otherUid: widget.otherUid,
                                    otherName: widget.otherName,
                                    myName: widget.myName,
                                    quickReplies: const ['I\'m on my way', 'I\'ve arrived', 'Please bring the bin out', 'Where exactly are you?'],
                                  ))),
                      icon: const Icon(Icons.chat_bubble_rounded, size: 18),
                      label: const Text('Message'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => CallScreen.start(context,
                          thread: widget.thread!, toUid: widget.otherUid!, otherName: widget.otherName, myName: widget.myName),
                      icon: const Icon(Icons.call_rounded, size: 18),
                      label: const Text('Call'),
                    ),
                  ),
                ]),
              ],
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _mapView() {
    final night = MapKit.isNight;
    final lines = _arrived
        ? const <MapLine>[]
        : BorlaTrail.route(
            points: _route,
            cleared: [..._cleared, if (_me != null) _me!],
            clock: _clock,
            reveal: _reveal.value,
            zoom: _zoom,
            dpr: MediaQuery.of(context).devicePixelRatio,
            night: night,
          );
    final spark = !_arrived && _reveal.value >= 1 && _route.length > 1 ? BorlaTrail.cometHead(_route, _clock) : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _overlay?.show(
        lines: lines,
        circles: BorlaTrail.pickupPulse(widget.destination, _clock, arrived: _arrived),
        pins: [
          MapPin(widget.destination, 'home', z: 8),
          if (spark != null) MapPin(spark, 'spark', z: 9),
          if (_me != null) MapPin(_me!, 'truck_active', rotation: _bearing, z: 10),
        ],
      );
    });
    return _mapStatic ??= MapLibreMap(
      styleString: MapKit.style(night: night),
      initialCameraPosition: CameraPosition(target: widget.destination, zoom: 14),
      annotationOrder: const [],
      trackCameraPosition: true,
      myLocationEnabled: false,
      compassEnabled: false,
      logoEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      attributionButtonPosition: AttributionButtonPosition.bottomLeft,
      attributionButtonMargins: math.Point(10, 250 + MediaQuery.of(context).padding.bottom),
      onMapCreated: (c) => _map = c,
      onStyleLoadedCallback: _onStyleLoaded,
      onCameraMoveStarted: (reason) {
        if (reason == CameraMoveReason.gesture) _follow = false;
      },
      onCameraMove: (pos) => _zoom = pos.zoom,
    );
  }
}
