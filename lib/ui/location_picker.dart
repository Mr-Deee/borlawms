import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:geolocator/geolocator.dart';

import '../services/map_kit.dart';
import '../services/routing.dart';
import '../theme/borla_theme.dart';
import 'glass.dart';

class PickedLocation {
  const PickedLocation(this.point, this.address);
  final LatLng point;
  final String address;
}

/// Gets the device position once (null if not allowed).
Future<PickedLocation?> currentLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
    final pt = LatLng(pos.latitude, pos.longitude);
    final name = await Routing.reverseGeocode(pt);
    return PickedLocation(pt, name ?? 'Current location');
  } catch (_) {
    return null;
  }
}

/// Full-height sheet: drag the map under a fixed pin, address resolves when
/// the map settles. MapLibre + OpenFreeMap tiles (free) + Nominatim.
Future<PickedLocation?> pickLocation(BuildContext context, {LatLng? start}) {
  return showModalBottomSheet<PickedLocation>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _PickerSheet(start: start),
  );
}

class _PickerSheet extends StatefulWidget {
  const _PickerSheet({this.start});
  final LatLng? start;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  MapLibreMapController? _map;
  late LatLng _center = widget.start ?? const LatLng(5.6037, -0.1870);
  String _address = 'Move the map to place the pin';
  bool _moving = false;
  bool _resolving = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    setState(() => _resolving = true);
    final a = await Routing.reverseGeocode(_center);
    if (!mounted) return;
    setState(() {
      _address = a ?? 'Pinned location';
      _resolving = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.86,
      decoration: const BoxDecoration(
        color: BorlaColors.paper,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          MapLibreMap(
            styleString: MapKit.style(),
            initialCameraPosition: CameraPosition(target: _center, zoom: 16),
            onMapCreated: (c) => _map = c,
            annotationOrder: const [],
            trackCameraPosition: true,
            compassEnabled: false,
            logoEnabled: false,
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
            attributionEnabled: false, // credits live in Profile → Map data & credits
            onCameraMoveStarted: (_) {
              if (!_moving) setState(() => _moving = true);
            },
            onCameraMove: (pos) => _center = pos.target,
            onCameraIdle: () {
              if (_moving) setState(() => _moving = false);
              _resolve();
            },
          ),
          // pin that lifts while dragging
          IgnorePointer(
            child: Center(
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 180),
                offset: Offset(0, _moving ? -0.75 : -0.5),
                child: const Icon(Icons.location_on_rounded,
                    size: 54, color: BorlaColors.forest),
              ),
            ),
          ),
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                    color: BorlaColors.ink.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(3)),
              ),
            ),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 18 + MediaQuery.of(context).padding.bottom,
            child: Glass(
              radius: 26,
              opacity: 0.85,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('PICKUP POINT', style: BorlaText.label),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: Text(_address,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    if (_resolving)
                      const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    RoundGlassButton(
                      icon: Icons.my_location_rounded,
                      onTap: () async {
                        final here = await currentLocation();
                        if (here == null || !mounted) return;
                        _map?.animateCamera(CameraUpdate.newLatLngZoom(here.point, 17));
                        setState(() {
                          _center = here.point;
                          _address = here.address;
                        });
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _moving
                            ? null
                            : () => Navigator.pop(context, PickedLocation(_center, _address)),
                        child: const Text('Use this spot'),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
