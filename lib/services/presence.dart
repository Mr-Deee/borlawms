import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_geofire/flutter_geofire.dart';
import 'package:geolocator/geolocator.dart';

/// Online / offline for collectors (and recycle pickers).
///
/// * availableWMS/{uid} holds ONLY the GeoFire fields (g, l). The old code
///   wrote a profile map over it, wiping the location the client app reads.
/// * Going online is sticky: closing the app keeps you online with your
///   last location so job notifications still arrive – unless the partner
///   switches off "Stay online when the app is closed" (then Firebase
///   removes the entry the moment the app disconnects).
/// * WMS/{uid}/presence keeps {online, since, lastSeen} for dispatch and
///   the admin side.
class Presence extends ChangeNotifier {
  Presence._();
  static final Presence I = Presence._();

  bool online = false;
  bool busy = false;
  StreamSubscription<Position>? _pos;
  StreamSubscription<DatabaseEvent>? _watch;
  Position? last;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;
  DatabaseReference get _avail => FirebaseDatabase.instance.ref('availableWMS/$_uid');
  DatabaseReference get _presence => FirebaseDatabase.instance.ref('WMS/$_uid/presence');

  /// Keeps [online] in sync with the database (e.g. after a restart, or if
  /// an admin takes you offline).
  void watch() {
    final u = _uid;
    if (u == null) return;
    _watch?.cancel();
    _watch = FirebaseDatabase.instance.ref('availableWMS/$u').onValue.listen((e) {
      final now = e.snapshot.value != null;
      if (now != online) {
        online = now;
        notifyListeners();
        if (now) _track();
      }
    });
  }

  Future<bool> goOnline({required bool stayWhenClosed}) async {
    final u = _uid;
    if (u == null) return false;
    busy = true;
    notifyListeners();
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return false;
      final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      last = p;
      Geofire.initialize('availableWMS');
      await Geofire.setLocation(u, p.latitude, p.longitude);
      if (stayWhenClosed) {
        await _avail.onDisconnect().cancel();
      } else {
        await _avail.onDisconnect().remove();
      }
      await _presence.update({
        'online': true,
        'since': ServerValue.timestamp,
        'lastSeen': ServerValue.timestamp,
        'stayWhenClosed': stayWhenClosed,
      });
      online = true;
      _track();
      return true;
    } catch (e) {
      debugPrint('goOnline: $e');
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> goOffline() async {
    final u = _uid;
    if (u == null) return;
    busy = true;
    notifyListeners();
    try {
      _pos?.cancel();
      Geofire.initialize('availableWMS');
      await Geofire.removeLocation(u);
      await _avail.remove();
      await _avail.onDisconnect().cancel();
      await _presence.update({'online': false, 'lastSeen': ServerValue.timestamp});
      online = false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Re-applies the "stay online" preference without toggling.
  Future<void> applyStayPreference(bool stay) async {
    if (!online) return;
    if (stay) {
      await _avail.onDisconnect().cancel();
    } else {
      await _avail.onDisconnect().remove();
    }
    await _presence.update({'stayWhenClosed': stay});
  }

  void _track() {
    _pos?.cancel();
    final u = _uid;
    if (u == null) return;
    _pos = Geolocator.getPositionStream(
            locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 40))
        .listen((p) {
      last = p;
      if (!online) return;
      Geofire.setLocation(u, p.latitude, p.longitude);
      _presence.update({'lastSeen': ServerValue.timestamp});
    });
  }

  void stopTracking() => _pos?.cancel();
}
