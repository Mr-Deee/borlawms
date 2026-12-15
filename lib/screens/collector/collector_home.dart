import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/jobs.dart';
import '../../services/ledger.dart';
import '../../services/map_kit.dart';
import '../../services/map_layers.dart';
import '../../services/presence.dart';
import '../../theme/borla_theme.dart';
import '../../ui/borla_trail.dart';
import '../../ui/kit.dart';
import '../../ui/shimmer.dart';
import '../common/app_drawer.dart';
import 'job_screen.dart';

/// Collector home: the map, one big Online/Offline switch, today's numbers.
class CollectorHome extends StatefulWidget {
  const CollectorHome({super.key});

  @override
  State<CollectorHome> createState() => _CollectorHomeState();
}

class _CollectorHomeState extends State<CollectorHome> {
  final _scaffold = GlobalKey<ScaffoldState>();
  MapLibreMapController? _map;
  MapOverlay? _overlay;
  bool _mapReady = false;
  Timer? _frame;
  final ValueNotifier<double> _tick = ValueNotifier(0);
  double _clock = 0;
  DateTime? _onlineSince;
  LatLng? _here; // where the partner is right now, even while offline
  bool _centred = false;

  @override
  void initState() {
    super.initState();
    Presence.I.watch();
    Presence.I.addListener(_onPresence);
    _frame = Timer.periodic(const Duration(milliseconds: 60), (_) {
      if (!Presence.I.online) return;
      _clock += 0.06;
      _tick.value = _clock;
    });
    _locate();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final active = await Jobs.activeJob();
      if (active != null && mounted) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => JobScreen(requestId: active)));
      }
      if (mounted) setState(() {});
    });
  }

  /// Finds the partner as soon as the app opens and moves the camera there,
  /// so the map never sits on the Accra default.
  Future<void> _locate() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) _centre(LatLng(last.latitude, last.longitude));
      final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)));
      _centre(LatLng(p.latitude, p.longitude));
    } catch (_) {}
  }

  void _centre(LatLng at) {
    if (!mounted) return;
    _here = at;
    if (_mapReady) {
      _map?.animateCamera(CameraUpdate.newLatLngZoom(at, 15));
      _centred = true;
    }
    setState(() {});
  }

  void _onPresence() {
    if (!mounted) return;
    if (Presence.I.online && _onlineSince == null) _onlineSince = DateTime.now();
    if (!Presence.I.online) _onlineSince = null;
    final p = Presence.I.last;
    if (p != null && _mapReady) _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.latitude, p.longitude), 14.5));
    setState(() {});
  }

  @override
  void dispose() {
    Presence.I.removeListener(_onPresence);
    _frame?.cancel();
    _tick.dispose();
    super.dispose();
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
    await c.setPadding(top: MediaQuery.of(context).padding.top + 70, bottom: 300);
    _mapReady = true;
    final p = Presence.I.last;
    final at = p != null ? LatLng(p.latitude, p.longitude) : _here;
    if (at != null && !_centred) {
      c.animateCamera(CameraUpdate.newLatLngZoom(at, 15));
      _centred = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggle(bool on) async {
    HapticFeedback.mediumImpact();
    final acc = context.read<PartnerAccount>();
    if (on) {
      final ok = await Presence.I.goOnline(stayWhenClosed: acc.stayOnlineWhenClosed);
      if (!ok && mounted) borlaToast(context, 'Allow location so customers can find you.', error: true);
    } else {
      await Presence.I.goOffline();
    }
  }

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final online = context.watch<Presence>().online;
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      key: _scaffold,
      drawer: const AppDrawer(),
      body: Stack(children: [
        ValueListenableBuilder<double>(
          valueListenable: _tick,
          builder: (_, __, child) {
            final p = Presence.I.last;
            final me = p == null ? _here : LatLng(p.latitude, p.longitude);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _overlay?.show(
                circles: online && me != null ? BorlaTrail.radar(me, _clock, 2.5) : const [],
                pins: [if (me != null) MapPin(me, 'truck_active', z: 10)],
              );
            });
            return child!;
          },
          child: MapLibreMap(
            styleString: MapKit.style(),
            initialCameraPosition: CameraPosition(target: MapKit.accra, zoom: 14),
            annotationOrder: const [],
            myLocationEnabled: false,
            compassEnabled: false,
            logoEnabled: false,
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
            attributionEnabled: false, // credits live in Profile → Map data & credits
            onMapCreated: (c) => _map = c,
            onStyleLoadedCallback: _onStyleLoaded,
          ),
        ),
        Positioned(
          top: top + 10,
          left: 14,
          right: 14,
          child: Row(children: [
            RoundGlassButton(icon: Icons.menu_rounded, onTap: () => _scaffold.currentState?.openDrawer()),
            const SizedBox(width: 10),
            Expanded(
              child: Glass(
                radius: 23,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: online ? BorlaColors.brand : BorlaColors.slate,
                      shape: BoxShape.circle,
                      boxShadow: online ? [BoxShadow(color: BorlaColors.brand.withValues(alpha: 0.6), blurRadius: 8)] : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(online ? 'Online · receiving pickups' : 'Offline',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 10),
            RoundGlassButton(icon: Icons.event_note_rounded, onTap: () => Navigator.pushNamed(context, '/bookings')),
          ]),
        ),
        Positioned(
          left: 10,
          right: 10,
          bottom: 10 + MediaQuery.of(context).padding.bottom,
          child: Glass(
            radius: 30,
            opacity: 0.88,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: acc.loaded
                          ? Text('Hi ${firstName(acc.name)}',
                              key: const ValueKey('n'), style: BorlaText.h1.copyWith(fontSize: 22))
                          : const Padding(
                              key: ValueKey('s'),
                              padding: EdgeInsets.symmetric(vertical: 5),
                              child: Shimmer(child: SkeletonBox(width: 130, height: 20)),
                            ),
                    ),
                    Text(
                      online
                          ? (acc.stayOnlineWhenClosed
                              ? 'You stay online even if you close the app.'
                              : 'You go offline when you close the app.')
                          : 'Go online to start getting pickups.',
                      style: BorlaText.bodyS,
                    ),
                  ]),
                ),
                if (acc.fleetOwner != null)
                  const Tag('Fleet driver', icon: Icons.groups_rounded, color: BorlaColors.olive),
              ]),
              const SizedBox(height: 14),
              _OnlineSwitch(online: online, busy: context.watch<Presence>().busy, onChanged: _toggle),
              const SizedBox(height: 14),
              StreamBuilder<List<LedgerEntry>>(
                stream: Ledger.stream(),
                builder: (_, s) {
                  if (!s.hasData) {
                    return const Shimmer(
                      child: Row(children: [
                        Expanded(child: SkeletonBox(height: 62, radius: 18)),
                        SizedBox(width: 8),
                        Expanded(child: SkeletonBox(height: 62, radius: 18)),
                        SizedBox(width: 8),
                        Expanded(child: SkeletonBox(height: 62, radius: 18)),
                      ]),
                    );
                  }
                  final sum = LedgerSummary(s.data!);
                  return Row(children: [
                    Expanded(child: StatTile(label: 'today', value: cedi(sum.today, decimals: false), onTap: () => Navigator.pushNamed(context, '/earnings'))),
                    const SizedBox(width: 8),
                    Expanded(child: StatTile(label: 'jobs today', value: '${sum.jobsToday}')),
                    const SizedBox(width: 8),
                    Expanded(child: StatTile(label: 'this month', value: cedi(sum.month, decimals: false), onTap: () => Navigator.pushNamed(context, '/earnings'))),
                  ]);
                },
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Big two-state switch. The knob slides with a spring and the track
/// fills green when online.
class _OnlineSwitch extends StatelessWidget {
  const _OnlineSwitch({required this.online, required this.busy, required this.onChanged});
  final bool online;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: busy ? null : () => onChanged(!online),
      onHorizontalDragEnd: busy
          ? null
          : (d) {
              final v = d.primaryVelocity ?? 0;
              if (v > 100 && !online) onChanged(true);
              if (v < -100 && online) onChanged(false);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 350),
        height: 66,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          gradient: online ? BorlaColors.night : null,
          color: online ? null : BorlaColors.khakiLight,
          borderRadius: BorderRadius.circular(33),
        ),
        child: LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth / 2;
          return Stack(children: [
            Row(children: [
              Expanded(
                child: Center(
                  child: Text('OFFLINE',
                      style: TextStyle(
                          letterSpacing: 1.6,
                          fontWeight: FontWeight.w900,
                          color: online ? Colors.white38 : Colors.transparent)),
                ),
              ),
              Expanded(
                child: Center(
                  child: Text('GO ONLINE',
                      style: TextStyle(
                          letterSpacing: 1.6,
                          fontWeight: FontWeight.w900,
                          color: online ? Colors.transparent : BorlaColors.khakiDeep)),
                ),
              ),
            ]),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutBack,
              left: online ? w : 0,
              top: 0,
              bottom: 0,
              width: w,
              child: Container(
                decoration: BoxDecoration(
                  color: online ? BorlaColors.khaki : Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 10, offset: const Offset(0, 4))],
                ),
                child: Center(
                  child: busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: BorlaColors.ink))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(online ? Icons.wifi_tethering_rounded : Icons.power_settings_new_rounded,
                              color: BorlaColors.ink, size: 20),
                          const SizedBox(width: 8),
                          Text(online ? 'ONLINE' : 'OFFLINE',
                              style: const TextStyle(letterSpacing: 1.4, fontWeight: FontWeight.w900, color: BorlaColors.ink)),
                        ]),
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}
