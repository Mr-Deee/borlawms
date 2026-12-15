import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

/// A pickup request as stored in ClientRequest/{id} by the client app.
class Job {
  Job(this.id, this.m);
  final String id;
  final Map m;

  String get status => '${m['status'] ?? ''}';
  String get clientName => '${m['client_name'] ?? 'Customer'}';
  String get clientPhone => '${m['client_phone'] ?? ''}';
  String get clientUid => '${m['client_uid'] ?? ''}';
  String get address => '${m['Client_address'] ?? m['finalClient_address'] ?? ''}';
  String get bin => '${m['bin_type'] ?? 'Bin pickup'}';
  String get method => '${m['payment_method'] ?? 'cash'}';
  double get fare => (num.tryParse('${m['fare']}') ?? 0).toDouble();
  bool get discounted => m['discount_applied'] == true;
  String get wmsId => '${m['WMS_id'] ?? ''}';
  Map get payment => m['payment'] is Map ? m['payment'] as Map : const {};
  String get payStatus => '${payment['status'] ?? 'unpaid'}';
  String get payMethod => '${payment['method'] ?? method}';
  bool get paid => payStatus == 'paid';

  /// Photos the customer snapped of odd-sized trash ("Custom bin" in the
  /// client app): `bins[].image` URLs on the request.
  List<String> get photos => [
        if (m['bins'] is List)
          for (final b in m['bins'] as List)
            if (b is Map && '${b['image'] ?? ''}'.startsWith('http')) '${b['image']}',
      ];

  LatLng? get pickup {
    final c = m['client_Coordinates'] ?? m['pickup'];
    if (c is! Map) return null;
    final lat = double.tryParse('${c['latitude']}');
    final lng = double.tryParse('${c['longitude']}');
    return lat == null || lng == null ? null : LatLng(lat, lng);
  }

  DateTime? _ts(String k) {
    final v = num.tryParse('${m[k]}');
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v.toInt());
  }

  DateTime? get acceptedAt => _ts('accepted_at');
  DateTime? get arrivedAt => _ts('arrived_at');
  DateTime? get pickedAt => _ts('picked_at');
  DateTime? get endedAt => _ts('ended_at');
}

class Jobs {
  Jobs._();
  static final _db = FirebaseDatabase.instance.ref();
  static String get _uid => FirebaseAuth.instance.currentUser!.uid;

  /// True if [id] can be used as a single Realtime Database key. The native
  /// iOS SDK aborts the whole app (uncatchable) on an invalid path, so every
  /// id that came from the database or a push must pass this first.
  static bool isValidId(String? id) =>
      id != null && id.trim().isNotEmpty && !RegExp(r'[.#$\[\]/]').hasMatch(id) && id.length <= 768;

  static DatabaseReference ref(String id) {
    if (!isValidId(id)) throw ArgumentError.value(id, 'id', 'Invalid request id');
    return _db.child('ClientRequest/$id');
  }

  static Future<Job?> load(String id) async {
    if (!isValidId(id)) return null;
    final s = await ref(id).get();
    return s.value is Map ? Job(id, s.value as Map) : null;
  }

  /// Claims a request atomically. Only one collector can win; the old app
  /// let several "accept" the same job.
  static Future<bool> claim(String id, {required String name, required String phone, required String photo, LatLng? at}) async {
    final uid = _uid;
    final result = await ref(id).runTransaction((cur) {
      if (cur == null) return Transaction.success(null);
      if (cur is! Map) return Transaction.abort();
      final wms = '${cur['WMS_id'] ?? 'waiting'}';
      final st = '${cur['status'] ?? ''}';
      if ((wms != 'waiting' && wms != '' && wms != uid) || (st.isNotEmpty && st != 'accepted')) {
        return Transaction.abort();
      }
      final next = Map<String, dynamic>.from(cur);
      next['WMS_id'] = uid;
      next['status'] = 'accepted';
      next['WMS_name'] = name;
      next['WMS_phone'] = phone;
      next['profilepicture'] = photo;
      next['accepted_at'] = DateTime.now().millisecondsSinceEpoch;
      if (at != null) {
        next['WMS_location'] = {'latitude': '${at.latitude}', 'longitude': '${at.longitude}'};
      }
      return Transaction.success(next);
    });
    final v = result.snapshot.value;
    final won = result.committed && v is Map && v['WMS_id'] == uid;
    if (won) {
      await _db.update({
        'WMS/$uid/activeJob': id,
        'WMS/$uid/history/$id': true,
      });
    }
    return won;
  }

  static Future<void> setStage(String id, String status) async {
    final stamp = switch (status) {
      'arrived' => 'arrived_at',
      'onride' => 'picked_at',
      'ended' => 'ended_at',
      _ => null,
    };
    await ref(id).update({
      'status': status,
      if (stamp != null) stamp: ServerValue.timestamp,
    });
  }

  static Future<void> pushLocation(String id, LatLng p) =>
      ref(id).child('WMS_location').set({'latitude': '${p.latitude}', 'longitude': '${p.longitude}'});

  /// Collector confirms money in hand (cash) or confirms a customer's
  /// "I paid cash" declaration.
  static Future<void> confirmCash(Job j) async {
    await ref(j.id).update({
      'payment/method': 'cash',
      'payment/status': 'paid',
      'payment/amount': j.fare,
      'payment/confirmed_by_wms': true,
      'payment/confirmed_at': ServerValue.timestamp,
      'payment_method': 'cash',
    });
  }

  /// Collector confirms a MoMo / wallet payment that reached their own
  /// phone (the customer sent it directly instead of through the app).
  static Future<void> confirmDigital(Job j) async {
    final method = j.payMethod.toLowerCase() == 'cash' ? 'momo' : j.payMethod;
    await ref(j.id).update({
      'payment/method': method,
      'payment/status': 'paid',
      'payment/amount': j.fare,
      'payment/confirmed_by_wms': true,
      'payment/confirmed_at': ServerValue.timestamp,
    });
  }

  static Future<void> cancel(String id) async {
    await ref(id).update({'status': 'cancelled', 'cancelled_by': 'wms', 'cancelled_at': ServerValue.timestamp});
    await _db.child('WMS/$_uid/activeJob').remove();
  }

  static Future<void> finish(String id) async {
    await ref(id).update({'job_closed_at': ServerValue.timestamp});
    await _db.child('WMS/$_uid/activeJob').remove();
  }

  static Future<String?> activeJob() async {
    final r = _db.child('WMS/$_uid/activeJob');
    final s = await r.get();
    final v = s.value;
    if (v == null) return null;
    final id = v is String ? v : null;
    if (!isValidId(id)) {
      // Corrupt value (e.g. a map or a key with '.'/'#'/'$'): clear it so it
      // can't crash the app on every launch.
      await r.remove();
      return null;
    }
    return id;
  }
}
