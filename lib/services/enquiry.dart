import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import 'account.dart';

/// "Are you available now?" for scheduled bookings and plan pickups.
///
/// The collector asks; the customer answers in their app. On "yes" the
/// pickup becomes a normal live request (same ClientRequest record, same
/// JobScreen, same live tracking on the customer's side).
///
///  * ClientRequest/{id}             – created here with status "enquiry",
///                                     already assigned to this collector.
///                                     Customer sets "accepted" or "declined".
///  * Clients/{uid}/pickupEnquiry    – what the customer app watches to show
///                                     the question (and what the push
///                                     trigger fires on).
///  * source / source_id             – which booking or plan it came from, so
///                                     closing the job also completes it.
class Enquiry {
  Enquiry._();
  static final _db = FirebaseDatabase.instance.ref();

  static String clientUidOf(Map m) => '${m['Requesterid'] ?? m['client_uid'] ?? m['uid'] ?? ''}';

  static LatLng? coordsOf(Map m) {
    final l = m['location'];
    if (l is Map && l['lat'] != null) {
      final lat = num.tryParse('${l['lat']}'), lng = num.tryParse('${l['lng']}');
      if (lat != null && lng != null) return LatLng(lat.toDouble(), lng.toDouble());
    }
    final lat = num.tryParse('${m['latitude']}'), lng = num.tryParse('${m['longitude']}');
    return lat == null || lng == null ? null : LatLng(lat.toDouble(), lng.toDouble());
  }

  /// Sends the question. [source] is "scheduled" (Request/ScheduledRequest)
  /// or "plan" (subscriptions). Returns the new ClientRequest id.
  static Future<String> send({
    required String source,
    required String sourceId,
    required Map m,
    required PartnerAccount acc,
    LatLng? me,
  }) async {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final client = clientUidOf(m);
    final at = coordsOf(m);
    if (client.isEmpty) throw StateError('This customer has no account to ask.');
    if (at == null) throw StateError('This booking has no map location.');

    final plan = source == 'plan';
    final bins = m['bins'] is List ? (m['bins'] as List).whereType<Map>().toList() : <Map>[];
    final fare = plan
        ? bins.fold<double>(0, (s, b) => s + (double.tryParse('${b['price']}') ?? 0))
        : (num.tryParse('${m['fare']}') ?? 0).toDouble();
    final bin = plan
        ? bins.map((b) => '${b['bintypename'] ?? 'Bin'}'.split(' - ').last).join(', ')
        : '${m['bin_type'] ?? 'Scheduled pickup'}';
    final address = '${m['location_name'] ?? m['address'] ?? (m['location'] is Map ? m['location']['address'] : null) ?? ''}';
    final name = '${m['client_name'] ?? m['name'] ?? 'Customer'}';
    final phone = '${m['client_phone'] ?? m['phone'] ?? ''}';
    final loc = {'latitude': '${at.latitude}', 'longitude': '${at.longitude}'};

    final ref = _db.child('ClientRequest').push();
    final id = ref.key!;
    await _db.update({
      'ClientRequest/$id': {
        'status': 'enquiry',
        'WMS_id': uid,
        'WMS_name': acc.name,
        'WMS_phone': acc.phone,
        'profilepicture': acc.photo,
        if (me != null) 'WMS_location': {'latitude': '${me.latitude}', 'longitude': '${me.longitude}'},
        'payment_method': '${m['payment_method'] ?? 'momo'}',
        'client_Coordinates': loc,
        'pickup': loc,
        'dropoff': loc,
        'finalClient_coordinates': loc,
        'fare': fare.round(),
        'client_name': name,
        'client_phone': phone,
        'client_uid': client,
        'Client_address': address,
        'finalClient_address': address,
        'bin_type': bin,
        'bin_summary': bin,
        'WMS_type': 'WMS',
        'source': source,
        'source_id': sourceId,
        'created_at': DateTime.now().toString(),
        'created_ts': ServerValue.timestamp,
        'enquiry_at': ServerValue.timestamp,
        'app': 'wms-enquiry',
      },
      'Clients/$client/pickupEnquiry': {
        'request_id': id,
        'wms_id': uid,
        'wms_name': acc.name,
        'wms_photo': acc.photo,
        'bin': bin,
        'fare': fare.round(),
        'address': address,
        'source': source,
        'at': ServerValue.timestamp,
      },
    });
    return id;
  }

  /// Collector withdraws the question (or gives up waiting).
  static Future<void> withdraw(String id, String clientUid) async {
    await _db.update({
      'ClientRequest/$id/status': 'cancelled',
      'ClientRequest/$id/cancelled_by': 'wms',
      'ClientRequest/$id/cancelled_at': ServerValue.timestamp,
      if (clientUid.isNotEmpty) 'Clients/$clientUid/pickupEnquiry': null,
    });
  }

  /// Customer said yes: this is now the collector's live job.
  static Future<void> takeOn(String id) async {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    await _db.update({
      'WMS/$uid/activeJob': id,
      'WMS/$uid/history/$id': true,
    });
  }

  /// When a job that came from a booking/plan is closed, mark the source done.
  static Future<void> completeSource(Map job, {required double fare, required String method}) async {
    final source = '${job['source'] ?? ''}';
    final sid = '${job['source_id'] ?? ''}';
    if (sid.isEmpty || RegExp(r'[.#$\[\]/]').hasMatch(sid)) return;
    if (source == 'scheduled') {
      await _db.child('Request/ScheduledRequest/$sid').update({
        'status': 'completed',
        'completed_at': ServerValue.timestamp,
        'amount_paid': fare,
        'payment_method': method,
        'live_request_id': job['__id'],
      });
    } else if (source == 'plan') {
      await _db.child('subscriptions/$sid').update({
        'last_pickup_at': ServerValue.timestamp,
        'visits/${job['__id']}': ServerValue.timestamp,
      });
    }
  }
}
