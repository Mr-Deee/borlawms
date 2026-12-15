import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/borla_theme.dart';
import '../ui/kit.dart';
import 'map_layers.dart';

/// Map helpers shared by every map in the app.
///
/// Maps are MapLibre (open source, native) with OpenFreeMap tiles: no API
/// key, no usage limits, free for commercial use. The only requirement is
/// the © OpenStreetMap attribution. The maps hide MapLibre's (i) button, so
/// [showCredits] (Profile → Map data & credits) is where it is shown.
/// Routes come from OSRM and addresses from Nominatim (services/routing.dart).
class MapKit {
  MapKit._();

  static const LatLng accra = LatLng(5.6031, -0.1858);

  static const _credits = [
    ('© OpenStreetMap contributors', 'Map data', 'https://www.openstreetmap.org/copyright'),
    ('OpenFreeMap', 'Map tiles', 'https://openfreemap.org'),
    ('OpenMapTiles', 'Map schema', 'https://openmaptiles.org'),
    ('MapLibre', 'Map engine', 'https://maplibre.org'),
    ('OSRM', 'Routes', 'https://project-osrm.org'),
    ('Nominatim', 'Addresses', 'https://nominatim.org'),
  ];

  /// The map attribution, which used to sit behind the (i) button on each map.
  static Future<void> showCredits(BuildContext context) => showBorlaSheet(
        context,
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Grabber(),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Text('Map data & credits', style: BorlaText.h2),
            ),
            for (final c in _credits)
              ListTile(
                title: Text(c.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(c.$2),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => launchUrl(Uri.parse(c.$3), mode: LaunchMode.externalApplication),
              ),
          ]),
        ),
      );

  static bool get isNight {
    final h = DateTime.now().hour;
    return h < 6 || h >= 19;
  }

  /// OpenFreeMap styles: Positron (clean white/grey, like the old Borla day
  /// style) and Dark for night.
  static String style({bool? night}) => (night ?? isNight)
      ? 'https://tiles.openfreemap.org/styles/dark'
      : 'https://tiles.openfreemap.org/styles/positron';

  /// Registers every Borla marker image on [overlay] (call after each style load).
  static Future<void> addIcons(MapOverlay overlay, double dpr) async {
    final icons = {
      'truck_active': truck(dpr, active: true),
      'truck': truck(dpr),
      'home': home(dpr),
      'spark': spark(dpr),
      'recycler': recycler(dpr),
      'dest': destination(dpr),
    };
    for (final e in icons.entries) {
      await overlay.addIcon(e.key, await e.value, dpr);
    }
  }

  static LatLngBounds bounds(Iterable<LatLng> pts) {
    double s = 90, w = 180, n = -90, e = -180;
    for (final p in pts) {
      if (p.latitude < s) s = p.latitude;
      if (p.latitude > n) n = p.latitude;
      if (p.longitude < w) w = p.longitude;
      if (p.longitude > e) e = p.longitude;
    }
    // avoid a zero-size box (would zoom to max)
    if ((n - s).abs() < 0.0008) {
      n += 0.0006;
      s -= 0.0006;
    }
    if ((e - w).abs() < 0.0008) {
      e += 0.0006;
      w -= 0.0006;
    }
    return LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e));
  }

  // ───────────── marker bitmaps, drawn once and cached ─────────────

  static final Map<String, Uint8List> _icons = {};

  static Future<Uint8List> _draw(String key, Size size, double dpr,
      void Function(Canvas, Size) paint) async {
    final cached = _icons[key];
    if (cached != null) return cached;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(dpr);
    paint(c, size);
    final img = await rec
        .endRecording()
        .toImage((size.width * dpr).ceil(), (size.height * dpr).ceil());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final d = bytes!.buffer.asUint8List();
    _icons[key] = d;
    return d;
  }

  /// Top-down Borla truck, nose up. Rotated with MapPin.rotation.
  static Future<Uint8List> truck(double dpr, {bool active = false}) => _draw(
          'truck$active', active ? const Size(34, 54) : const Size(24, 38), dpr,
          (c, s) {
        final w = s.width, h = s.height;
        final body =
            RRect.fromLTRBR(2, h * 0.3, w - 2, h - 2, const Radius.circular(6));
        c.drawShadow(Path()..addRRect(body), Colors.black, 4, true);
        c.drawRRect(body,
            Paint()..color = active ? BorlaColors.brand : BorlaColors.moss);
        for (var i = 1; i < 4; i++) {
          final y = h * 0.3 + (h * 0.7 - 2) * i / 4;
          c.drawLine(
              Offset(6, y),
              Offset(w - 6, y),
              Paint()
                ..color = Colors.white24
                ..strokeWidth = 1.5);
        }
        c.drawRRect(
            RRect.fromLTRBR(3, 2, w - 3, h * 0.3 - 2, const Radius.circular(7)),
            Paint()..color = Colors.white);
        c.drawRRect(
            RRect.fromLTRBR(6, 5, w - 6, h * 0.17, const Radius.circular(3)),
            Paint()..color = BorlaColors.sky.withValues(alpha: 0.85));
        if (active) {
          c.drawCircle(
              Offset(w / 2, h * 0.64), 5, Paint()..color = BorlaColors.lime);
        }
      });

  /// Round "home" pickup badge.
  static Future<Uint8List> home(double dpr) =>
      _draw('home', const Size(44, 44), dpr, (c, s) {
        final o = s.center(Offset.zero);
        c.drawCircle(
            o + const Offset(0, 2), 19, Paint()..color = Colors.black26);
        c.drawCircle(o, 19, Paint()..color = Colors.white);
        c.drawCircle(o, 15, Paint()..color = BorlaColors.ink);
        final p = Path()
          ..moveTo(o.dx - 7, o.dy + 6)
          ..lineTo(o.dx - 7, o.dy - 1)
          ..lineTo(o.dx, o.dy - 8)
          ..lineTo(o.dx + 7, o.dy - 1)
          ..lineTo(o.dx + 7, o.dy + 6)
          ..close();
        c.drawPath(p, Paint()..color = BorlaColors.amber);
      });

  /// Small glowing dot used for the comet head on the route.
  static Future<Uint8List> spark(double dpr) =>
      _draw('spark', const Size(22, 22), dpr, (c, s) {
        final o = s.center(Offset.zero);
        c.drawCircle(
            o, 10, Paint()..color = BorlaColors.lime.withValues(alpha: 0.35));
        c.drawCircle(o, 6, Paint()..color = BorlaColors.lime);
        c.drawCircle(o, 3, Paint()..color = Colors.white);
      });

  /// Recycling drop-off pin (Recycling screen).
  static Future<Uint8List> recycler(double dpr) =>
      _draw('recycler', const Size(40, 48), dpr, (c, s) {
        final p = Path()
          ..moveTo(s.width / 2, s.height)
          ..quadraticBezierTo(2, s.height * 0.55, 2, s.height * 0.4)
          ..arcToPoint(Offset(s.width - 2, s.height * 0.4),
              radius: Radius.circular(s.width / 2 - 2))
          ..quadraticBezierTo(
              s.width - 2, s.height * 0.55, s.width / 2, s.height)
          ..close();
        c.drawShadow(p, Colors.black, 3, true);
        c.drawPath(p, Paint()..color = BorlaColors.forest);
        c.drawCircle(Offset(s.width / 2, s.height * 0.4), 9,
            Paint()..color = BorlaColors.lime);
      });

  /// Green drop pin for a pickup destination (collector route preview).
  static Future<Uint8List> destination(double dpr) =>
      _draw('dest', const Size(36, 46), dpr, (c, s) {
        final p = Path()
          ..moveTo(s.width / 2, s.height)
          ..quadraticBezierTo(2, s.height * 0.55, 2, s.height * 0.4)
          ..arcToPoint(Offset(s.width - 2, s.height * 0.4),
              radius: Radius.circular(s.width / 2 - 2))
          ..quadraticBezierTo(
              s.width - 2, s.height * 0.55, s.width / 2, s.height)
          ..close();
        c.drawShadow(p, Colors.black, 3, true);
        c.drawPath(p, Paint()..color = BorlaColors.brand);
        c.drawCircle(Offset(s.width / 2, s.height * 0.4), 7,
            Paint()..color = Colors.white);
      });
}
