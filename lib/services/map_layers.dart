import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:maplibre_gl/maplibre_gl.dart';

/// Lines, circles and pins drawn on a MapLibre map.
///
/// Everything is pushed into ONE GeoJSON source and drawn by a few style
/// layers, so the native map renders it in the same frame as the tiles
/// (nothing lags behind while panning). Calling [MapOverlay.show] ~20×/s is
/// fine: updates are coalesced, so only the newest frame is ever sent.

enum LineStyle { solid, dotted, dashed }

class MapLine {
  const MapLine(
    this.points, {
    required this.color,
    this.width = 4,
    this.style = LineStyle.solid,
    this.z = 0,
  });

  final List<LatLng> points;
  final Color color;
  final double width; // logical pixels
  final LineStyle style;

  /// Draw order among solid lines. z >= [MapOverlay.topZ] draws above dashed lines.
  final int z;
}

class MapCircle {
  const MapCircle(
    this.center,
    this.radiusMeters, {
    this.fill = const Color(0x00000000),
    this.stroke = const Color(0x00000000),
    this.strokeWidth = 0,
    this.z = 0,
  });

  final LatLng center;
  final double radiusMeters;
  final Color fill;
  final Color stroke;
  final double strokeWidth;
  final int z;
}

class MapPin {
  const MapPin(this.point, this.icon,
      {this.rotation = 0, this.z = 0, this.tipAtPoint = false});

  final LatLng point;

  /// Name of an image added with [MapOverlay.addIcon].
  final String icon;

  /// Degrees clockwise from north; the icon turns with the map ("flat").
  final double rotation;
  final int z;

  /// true for drop pins: the bottom of the image sits on [point].
  final bool tipAtPoint;
}

class MapOverlay {
  MapOverlay(this.controller);

  final MapLibreMapController controller;

  static const topZ = 6;
  static const _src = 'borla-overlay';
  static const _empty = {'type': 'FeatureCollection', 'features': <dynamic>[]};

  bool _ready = false;
  bool _busy = false;
  Map<String, dynamic>? _pending;
  Map<String, dynamic>? _last;

  /// Adds the source and layers. Call from onStyleLoadedCallback (a new
  /// style wipes them, so call it again after every style load).
  Future<void> install() async {
    _ready = false;
    Future<void> attempt(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {} // already there (e.g. hot restart)
    }

    List<dynamic> kind(String k) => [
          '==',
          ['get', 'k'],
          k
        ];
    final solidLine = LineLayerProperties(
      lineColor: ['get', 'c'],
      lineWidth: ['get', 'w'],
      lineCap: 'round',
      lineJoin: 'round',
      lineSortKey: ['get', 'z'],
    );

    await attempt(() => controller.addGeoJsonSource(_src, _empty));
    await attempt(() => controller.addFillLayer(
          _src,
          'borla-fill',
          FillLayerProperties(
              fillColor: ['get', 'c'], fillSortKey: ['get', 'z']),
          filter: kind('fill'),
          enableInteraction: false,
        ));
    await attempt(() => controller.addLineLayer(
          _src,
          'borla-dotted',
          LineLayerProperties(
            lineColor: ['get', 'c'],
            lineWidth: ['get', 'w'],
            lineCap: 'round',
            lineDasharray: [0, 1.8],
          ),
          filter: kind('dotted'),
          enableInteraction: false,
        ));
    await attempt(() => controller.addLineLayer(_src, 'borla-solid', solidLine,
        filter: kind('solid'), enableInteraction: false));
    await attempt(() => controller.addLineLayer(
          _src,
          'borla-dashed',
          LineLayerProperties(
            lineColor: ['get', 'c'],
            lineWidth: ['get', 'w'],
            lineDasharray: [3.3, 5.3],
          ),
          filter: kind('dashed'),
          enableInteraction: false,
        ));
    await attempt(() => controller.addLineLayer(_src, 'borla-top', solidLine,
        filter: kind('top'), enableInteraction: false));
    await attempt(() => controller.addSymbolLayer(
          _src,
          'borla-pins',
          const SymbolLayerProperties(
            iconImage: ['get', 'i'],
            iconRotate: ['get', 'r'],
            iconRotationAlignment: 'map',
            iconAnchor: ['get', 'a'],
            iconAllowOverlap: true,
            iconIgnorePlacement: true,
            symbolSortKey: ['get', 'z'],
          ),
          filter: kind('pin'),
          enableInteraction: false,
        ));
    _ready = true;
    _pending ??= _last;
    _flush();
  }

  /// Registers a PNG for [MapPin.icon]. [pixelRatio] = the ratio it was drawn at.
  Future<void> addIcon(String name, Uint8List png, double pixelRatio) async {
    try {
      await controller.addImage(name, png, false, pixelRatio);
    } catch (_) {}
  }

  void show({
    Iterable<MapLine> lines = const [],
    Iterable<MapCircle> circles = const [],
    Iterable<MapPin> pins = const [],
  }) {
    final f = <Map<String, dynamic>>[];
    for (final c in circles) {
      final ring = _ring(c.center, c.radiusMeters);
      if (c.fill.a > 0) {
        f.add(_feature(
            'Polygon', [ring], {'k': 'fill', 'c': _css(c.fill), 'z': c.z}));
      }
      if (c.stroke.a > 0 && c.strokeWidth > 0) {
        f.add(_feature('LineString', ring,
            {'k': 'solid', 'c': _css(c.stroke), 'w': c.strokeWidth, 'z': c.z}));
      }
    }
    for (final l in lines) {
      if (l.points.length < 2) continue;
      final k = switch (l.style) {
        LineStyle.dotted => 'dotted',
        LineStyle.dashed => 'dashed',
        LineStyle.solid => l.z >= topZ ? 'top' : 'solid',
      };
      f.add(_feature('LineString', [for (final p in l.points) _xy(p)],
          {'k': k, 'c': _css(l.color), 'w': l.width, 'z': l.z}));
    }
    for (final p in pins) {
      f.add(_feature('Point', _xy(p.point), {
        'k': 'pin',
        'i': p.icon,
        'r': p.rotation,
        'z': p.z,
        'a': p.tipAtPoint ? 'bottom' : 'center',
      }));
    }
    _pending = {'type': 'FeatureCollection', 'features': f};
    _flush();
  }

  Future<void> _flush() async {
    if (!_ready || _busy || _pending == null) return;
    _busy = true;
    final data = _pending!;
    _pending = null;
    try {
      await controller.setGeoJsonSource(_src, data);
      _last = data;
    } catch (_) {}
    _busy = false;
    if (_pending != null) _flush();
  }

  static Map<String, dynamic> _feature(
          String type, dynamic coords, Map<String, dynamic> props) =>
      {
        'type': 'Feature',
        'properties': props,
        'geometry': {'type': type, 'coordinates': coords},
      };

  static List<double> _xy(LatLng p) => [p.longitude, p.latitude];

  static String _css(Color c) =>
      'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},'
      '${c.a.toStringAsFixed(3)})';

  /// Circle of [meters] around [c] as a closed polygon ring.
  static List<List<double>> _ring(LatLng c, double meters, {int n = 48}) {
    final dLat = meters / 111320;
    final dLng = meters / (111320 * math.cos(c.latitude * math.pi / 180));
    return [
      for (var i = 0; i <= n; i++)
        [
          c.longitude + dLng * math.sin(2 * math.pi * i / n),
          c.latitude + dLat * math.cos(2 * math.pi * i / n),
        ],
    ];
  }
}
