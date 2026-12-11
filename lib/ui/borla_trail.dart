import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../services/map_layers.dart';

import '../services/routing.dart';
import '../theme/borla_theme.dart';

/// The "Borla Trail" – how a live pickup route is drawn on the map.
///
/// The layers below are rebuilt ~20 times a second and pushed to the map
/// through [MapOverlay]:
///
///   1. glow      – wide, soft lime halo that slowly "breathes"
///   2. casing    – crisp white (day) / ink (night) outline
///   3. core      – forest-green road line that draws itself in on first show
///   4. conveyor  – small dashes marching truck → door, like a belt carrying
///                  the bin; the dash phase is tied to zoom so speed looks
///                  the same at every zoom level
///   5. comet     – a bright lime streak with a glowing head that shoots
///                  along the route every couple of seconds
///   6. cleared   – a dotted grey trail of where the truck has already been
///
/// Plus pulsing rings at the pickup point (amber on the way, lime on
/// arrival) and a radar of expanding circles while searching.
class BorlaTrail {
  BorlaTrail._();

  /// Metres per logical pixel (MapLibre uses 512-px tiles).
  static double metersPerPixel(double lat, double zoom) =>
      78271.51696 * math.cos(lat * math.pi / 180) / math.pow(2, zoom);

  static List<MapLine> route({
    required List<LatLng> points, // truck → door, decimated
    required List<LatLng> cleared, // breadcrumbs behind the truck
    required double clock, // seconds, monotonically increasing
    required double reveal, // 0..1 draw-in
    required double zoom,
    required double dpr,
    required bool night,
  }) {
    final out = <MapLine>[];
    if (cleared.length > 1) {
      out.add(MapLine(
        cleared,
        width: 5,
        color:
            (night ? Colors.white : BorlaColors.slate).withValues(alpha: 0.55),
        style: LineStyle.dotted,
        z: 1,
      ));
    }
    if (points.length < 2) return out;

    final drawn = reveal >= 1
        ? points
        : Routing.slice(points, 0, Curves.easeOutCubic.transform(reveal));
    if (drawn.length < 2) return out;

    final breathe = (math.sin(clock * 2.2) + 1) / 2; // 0..1
    out.add(MapLine(
      drawn,
      width: (16 + breathe * 8),
      color: BorlaColors.lime.withValues(alpha: 0.16 + breathe * 0.14),
      z: 2,
    ));
    out.add(MapLine(
      drawn,
      width: 11,
      color: night ? BorlaColors.ink : Colors.white,
      z: 3,
    ));
    out.add(MapLine(
      drawn,
      width: 6,
      color: night ? BorlaColors.leaf : BorlaColors.forest,
      z: 4,
    ));
    if (reveal < 1) return out;

    // conveyor: shift the dash pattern's start along the line
    final total = _length(points);
    if (total > 0) {
      const periodPx =
          26.0; // dash + gap of the dashed layer (3.3 + 5.3) × width 3
      final periodM = periodPx * metersPerPixel(points.first.latitude, zoom);
      final phaseM = (clock * 1.6 % 1) * periodM; // ~1.6 dash-cycles per second
      final belt = Routing.slice(points, phaseM / total, 1);
      if (belt.length > 1) {
        out.add(MapLine(
          belt,
          width: 3,
          color:
              (night ? BorlaColors.ink : Colors.white).withValues(alpha: 0.9),
          style: LineStyle.dashed,
          z: 5,
        ));
      }
    }

    // comet: 1.8 s run, 0.7 s rest
    final cycle = clock % 2.5;
    if (cycle < 1.8) {
      final head = Curves.easeInOut.transform(cycle / 1.8);
      final tail = Routing.slice(points, head - 0.12, head);
      if (tail.length > 1) {
        out.add(MapLine(
          tail,
          width: 8,
          color: BorlaColors.lime,
          z: 6,
        ));
      }
    }
    return out;
  }

  /// Position of the comet head (for the spark marker), or null when resting.
  static LatLng? cometHead(List<LatLng> points, double clock) {
    if (points.length < 2) return null;
    final cycle = clock % 2.5;
    if (cycle >= 1.8) return null;
    return Routing.pointAt(points, Curves.easeInOut.transform(cycle / 1.8));
  }

  static List<MapCircle> pickupPulse(LatLng home, double clock,
      {bool arrived = false}) {
    final color = arrived ? BorlaColors.lime : BorlaColors.amber;
    return [
      for (var i = 0; i < 2; i++)
        () {
          final p = (clock * (arrived ? 0.9 : 0.55) + i * 0.5) % 1;
          return MapCircle(
            home,
            12 + p * (arrived ? 90 : 60),
            strokeWidth: 2,
            stroke: color.withValues(alpha: 0.7 * (1 - p)),
            fill: color.withValues(alpha: 0.22 * (1 - p)),
            z: 1,
          );
        }(),
    ];
  }

  /// Radar while searching: three rings sweeping out to the current
  /// dispatch radius, plus a faint boundary at that radius.
  static List<MapCircle> radar(LatLng home, double clock, double radiusKm) {
    final r = math.max(600.0, radiusKm * 1000);
    return [
      MapCircle(
        home,
        r,
        strokeWidth: 1,
        stroke: BorlaColors.brand.withValues(alpha: 0.35),
        fill: BorlaColors.brand.withValues(alpha: 0.04),
      ),
      for (var i = 0; i < 3; i++)
        () {
          final p = (clock * 0.45 + i / 3) % 1;
          return MapCircle(
            home,
            r * p,
            strokeWidth: 3,
            stroke: BorlaColors.leaf.withValues(alpha: 0.8 * (1 - p)),
            fill: BorlaColors.leaf.withValues(alpha: 0.10 * (1 - p)),
          );
        }(),
    ];
  }

  static double _length(List<LatLng> pts) {
    var t = 0.0;
    for (var i = 1; i < pts.length; i++) {
      t += Routing.meters(pts[i - 1], pts[i]);
    }
    return t;
  }
}
