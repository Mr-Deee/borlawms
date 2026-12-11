import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

/// Free, key-less routing and geocoding.
///
/// * Routes: OSRM (router.project-osrm.org) – same server the app already
///   used, now with a timeout and a straight-line fallback so the UI never
///   hangs if the demo server is busy.
/// * Reverse geocoding: OpenStreetMap Nominatim, max 1 req/sec, with a
///   proper User-Agent as their usage policy requires.
///
/// For production volume, point [osrmBase] at a self-hosted OSRM (one
/// Docker container with the Ghana extract is enough) – no code changes.
class RouteResult {
  RouteResult(this.points, this.distanceMeters, this.durationSeconds,
      {this.approximate = false});
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final bool approximate;

  String get distanceText => distanceMeters >= 1000
      ? '${(distanceMeters / 1000).toStringAsFixed(1)} km'
      : '${distanceMeters.round()} m';

  String get etaText {
    final m = (durationSeconds / 60).ceil();
    if (m < 1) return '<1 min';
    if (m < 60) return '$m min';
    return '${m ~/ 60} h ${m % 60} min';
  }
}

class Routing {
  Routing._();

  static String osrmBase = 'https://router.project-osrm.org';
  static const _ua = {'User-Agent': 'BorlaWMS/2.0 (support@borlagh.com)'};
  static double _rad(double d) => d * math.pi / 180;

  /// Great-circle distance in metres (haversine).
  static double meters(LatLng a, LatLng b) {
    const r = 6371008.8;
    final dLat = _rad(b.latitude - a.latitude);
    final dLng = _rad(b.longitude - a.longitude);
    final h = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_rad(a.latitude)) *
            math.cos(_rad(b.latitude)) *
            math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
  }

  /// Keeps at most [max] points (evenly spaced) – animated polylines are
  /// re-sent to the native map every frame, so fewer points = smoother.
  static List<LatLng> decimate(List<LatLng> pts, {int max = 140}) {
    if (pts.length <= max) return pts;
    final step = (pts.length - 1) / (max - 1);
    return [for (var i = 0; i < max; i++) pts[(i * step).round()]];
  }

  /// Point at fraction [t] (0..1) along the polyline, by length.
  static LatLng pointAt(List<LatLng> pts, double t) {
    final s = slice(pts, 0, t);
    return s.isEmpty ? pts.first : s.last;
  }

  /// Compass bearing from [a] to [b] in degrees (0 = north).
  static double bearing(LatLng a, LatLng b) {
    final lat1 = _rad(a.latitude), lat2 = _rad(b.latitude);
    final dLon = (b.longitude - a.longitude) * math.pi / 180;
    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  static Future<RouteResult> route(LatLng from, LatLng to) async {
    final url = '$osrmBase/route/v1/driving/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
        '?overview=full&geometries=polyline';
    try {
      final res = await http
          .get(Uri.parse(url), headers: _ua)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        final routes = body['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final r = routes.first;
          return RouteResult(
            decodePolyline(r['geometry'] as String),
            (r['distance'] as num).toDouble(),
            (r['duration'] as num).toDouble(),
          );
        }
      }
    } catch (_) {}
    // Fallback: straight line at ~25 km/h city speed.
    final d = meters(from, to);
    return RouteResult([from, to], d * 1.3, d * 1.3 / 7, approximate: true);
  }

  /// Road durations (seconds) from many sources to one destination using a
  /// single OSRM table call. Returns null when the server is unavailable.
  static Future<List<double?>?> durationsTo(
      List<LatLng> sources, LatLng dest) async {
    if (sources.isEmpty) return const [];
    final coords = [...sources, dest]
        .map((p) => '${p.longitude},${p.latitude}')
        .join(';');
    final srcIdx = List.generate(sources.length, (i) => i).join(';');
    final url = '$osrmBase/table/v1/driving/$coords'
        '?sources=$srcIdx&destinations=${sources.length}';
    try {
      final res = await http
          .get(Uri.parse(url), headers: _ua)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body);
      final rows = body['durations'] as List?;
      if (rows == null) return null;
      return rows
          .map<double?>((r) =>
              (r as List).first == null ? null : (r.first as num).toDouble())
          .toList();
    } catch (_) {
      return null;
    }
  }

  static DateTime _lastGeocode = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<String?> reverseGeocode(LatLng p) async {
    final wait = const Duration(milliseconds: 1100) -
        DateTime.now().difference(_lastGeocode);
    if (!wait.isNegative) await Future.delayed(wait);
    _lastGeocode = DateTime.now();
    final url = 'https://nominatim.openstreetmap.org/reverse?format=json'
        '&lat=${p.latitude}&lon=${p.longitude}&zoom=18&addressdetails=1';
    try {
      final res = await http
          .get(Uri.parse(url), headers: _ua)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final a = (jsonDecode(res.body)['address'] ?? {}) as Map;
      final parts = <String>[
        (a['road'] ?? a['pedestrian'] ?? a['house_number'] ?? '').toString(),
        (a['suburb'] ?? a['neighbourhood'] ?? a['quarter'] ?? '').toString(),
        (a['city'] ?? a['town'] ?? a['village'] ?? '').toString(),
      ].where((s) => s.isNotEmpty).toList();
      return parts.isEmpty ? null : parts.join(', ');
    } catch (_) {
      return null;
    }
  }

  /// Google/OSRM encoded polyline (precision 5) decoder.
  static List<LatLng> decodePolyline(String encoded) {
    final pts = <LatLng>[];
    int index = 0, lat = 0, lng = 0;
    while (index < encoded.length) {
      int shift = 0, result = 0, b;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      pts.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return pts;
  }

  /// Returns the leading fraction [t] (0..1) of a polyline, measured by
  /// length – used to "draw" the route in.
  static List<LatLng> slice(List<LatLng> pts, double from, double to) {
    if (pts.length < 2) return pts;
    final seg = <double>[];
    double total = 0;
    for (var i = 1; i < pts.length; i++) {
      final d = meters(pts[i - 1], pts[i]);
      seg.add(d);
      total += d;
    }
    if (total == 0) return pts;
    final a = from.clamp(0.0, 1.0) * total, b = to.clamp(0.0, 1.0) * total;
    final out = <LatLng>[];
    double run = 0;
    for (var i = 0; i < seg.length; i++) {
      final s0 = run, s1 = run + seg[i];
      if (s1 >= a && s0 <= b) {
        LatLng lerp(double at) {
          final f = seg[i] == 0 ? 0.0 : (at - s0) / seg[i];
          return LatLng(
            pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * f,
            pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * f,
          );
        }

        if (out.isEmpty) out.add(a > s0 ? lerp(a) : pts[i]);
        out.add(b < s1 ? lerp(b) : pts[i + 1]);
      }
      run = s1;
      if (run > b) break;
    }
    return out;
  }
}
