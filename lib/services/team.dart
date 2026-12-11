import 'dart:math' as math;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

/// Fleet / team management – used by fleet owners (tricycles, trucks and
/// their drivers) and by recycling companies (trucks and pickers).
///
///   Fleets/{owner}/vehicles/{vid}  type, plate, capacity, photoUrl,
///                                   status: active | needs_driver | parked,
///                                   memberId, memberName
///   Fleets/{owner}/members/{mid}   name, phone, ghanaCard, role
///                                   (driver|picker), vehicleId, inviteCode,
///                                   status: invited | active, linkedUid
///   FleetInvites/{code}             owner, memberId, vehicleId, role
///   DriverRequests/{owner_vid}      open requests for Borla to staff a
///                                   vehicle that has no driver yet
///
/// A driver/picker installs BorlaWMS, signs up and enters the invite code;
/// the `joinFleet` Cloud Function links the two accounts.
class Vehicle {
  Vehicle(this.id, this.m);
  final String id;
  final Map m;
  String get type => '${m['type'] ?? 'tricycle'}';
  String get plate => '${m['plate'] ?? ''}';
  String get capacity => '${m['capacity'] ?? ''}';
  String get status => '${m['status'] ?? 'active'}';
  String get memberId => '${m['memberId'] ?? ''}';
  String get memberName => '${m['memberName'] ?? ''}';
  String get photo => '${m['photoUrl'] ?? ''}';
  bool get needsDriver => memberId.isEmpty;
  bool get borlaFinding => m['borlaFindDriver'] == true;
}

class Member {
  Member(this.id, this.m);
  final String id;
  final Map m;
  String get name => '${m['name'] ?? ''}';
  String get phone => '${m['phone'] ?? ''}';
  String get role => '${m['role'] ?? 'driver'}';
  String get vehicleId => '${m['vehicleId'] ?? ''}';
  String get code => '${m['inviteCode'] ?? ''}';
  String get status => '${m['status'] ?? 'invited'}';
  bool get active => status == 'active';
  String get linkedUid => '${m['linkedUid'] ?? ''}';
}

class Team {
  Team._();
  static final _db = FirebaseDatabase.instance.ref();
  static String get _uid => FirebaseAuth.instance.currentUser!.uid;

  static Stream<List<Vehicle>> vehicles([String? owner]) =>
      _db.child('Fleets/${owner ?? _uid}/vehicles').onValue.map((e) {
        final v = e.snapshot.value;
        if (v is! Map) return <Vehicle>[];
        final l = [for (final x in v.entries) if (x.value is Map) Vehicle('${x.key}', x.value as Map)];
        l.sort((a, b) => a.plate.compareTo(b.plate));
        return l;
      });

  static Stream<List<Member>> members([String? owner]) =>
      _db.child('Fleets/${owner ?? _uid}/members').onValue.map((e) {
        final v = e.snapshot.value;
        if (v is! Map) return <Member>[];
        final l = [for (final x in v.entries) if (x.value is Map) Member('${x.key}', x.value as Map)];
        l.sort((a, b) => a.name.compareTo(b.name));
        return l;
      });

  static String _code() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = math.Random.secure();
    return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
  }

  static Future<String> saveVehicle(Map<String, dynamic> data, {String? id}) async {
    final ref = id == null ? _db.child('Fleets/$_uid/vehicles').push() : _db.child('Fleets/$_uid/vehicles/$id');
    await ref.update({...data, 'updatedAt': ServerValue.timestamp, if (id == null) 'createdAt': ServerValue.timestamp});
    return ref.key!;
  }

  static Future<void> deleteVehicle(Vehicle v) async {
    final updates = <String, dynamic>{
      'Fleets/$_uid/vehicles/${v.id}': null,
      'DriverRequests/${_uid}_${v.id}': null,
    };
    if (v.memberId.isNotEmpty) updates['Fleets/$_uid/members/${v.memberId}/vehicleId'] = null;
    await _db.update(updates);
  }

  /// Adds a driver/picker and returns their invite code.
  static Future<String> addMember({
    required String name,
    required String phone,
    required String role,
    String ghanaCard = '',
    String? vehicleId,
    String vehicleLabel = '',
  }) async {
    final ref = _db.child('Fleets/$_uid/members').push();
    final code = _code();
    final updates = <String, dynamic>{
      'Fleets/$_uid/members/${ref.key}': {
        'name': name,
        'phone': phone,
        'role': role,
        'ghanaCard': ghanaCard,
        'vehicleId': vehicleId ?? '',
        'inviteCode': code,
        'status': 'invited',
        'createdAt': ServerValue.timestamp,
      },
      'FleetInvites/$code': {
        'owner': _uid,
        'memberId': ref.key,
        'vehicleId': vehicleId ?? '',
        'role': role,
        'createdAt': ServerValue.timestamp,
      },
    };
    if (vehicleId != null && vehicleId.isNotEmpty) {
      updates['Fleets/$_uid/vehicles/$vehicleId/memberId'] = ref.key;
      updates['Fleets/$_uid/vehicles/$vehicleId/memberName'] = name;
      updates['Fleets/$_uid/vehicles/$vehicleId/status'] = 'active';
      updates['Fleets/$_uid/vehicles/$vehicleId/borlaFindDriver'] = false;
      updates['DriverRequests/${_uid}_$vehicleId'] = null;
    }
    await _db.update(updates);
    return code;
  }

  static Future<void> assign(Member m, Vehicle? v, {List<Vehicle> all = const []}) async {
    final updates = <String, dynamic>{};
    // free previous vehicle
    for (final old in all.where((x) => x.memberId == m.id)) {
      updates['Fleets/$_uid/vehicles/${old.id}/memberId'] = null;
      updates['Fleets/$_uid/vehicles/${old.id}/memberName'] = null;
      updates['Fleets/$_uid/vehicles/${old.id}/status'] = 'needs_driver';
    }
    updates['Fleets/$_uid/members/${m.id}/vehicleId'] = v?.id ?? '';
    if (v != null) {
      updates['Fleets/$_uid/vehicles/${v.id}/memberId'] = m.id;
      updates['Fleets/$_uid/vehicles/${v.id}/memberName'] = m.name;
      updates['Fleets/$_uid/vehicles/${v.id}/status'] = 'active';
      updates['Fleets/$_uid/vehicles/${v.id}/borlaFindDriver'] = false;
      updates['DriverRequests/${_uid}_${v.id}'] = null;
    }
    if (m.code.isNotEmpty) updates['FleetInvites/${m.code}/vehicleId'] = v?.id ?? '';
    if (m.linkedUid.isNotEmpty) updates['WMS/${m.linkedUid}/fleet/vehicleId'] = v?.id ?? '';
    await _db.update(updates);
  }

  static Future<void> removeMember(Member m, {List<Vehicle> all = const []}) async {
    final updates = <String, dynamic>{
      'Fleets/$_uid/members/${m.id}': null,
      if (m.code.isNotEmpty) 'FleetInvites/${m.code}': null,
    };
    for (final v in all.where((x) => x.memberId == m.id)) {
      updates['Fleets/$_uid/vehicles/${v.id}/memberId'] = null;
      updates['Fleets/$_uid/vehicles/${v.id}/memberName'] = null;
      updates['Fleets/$_uid/vehicles/${v.id}/status'] = 'needs_driver';
    }
    await _db.update(updates);
  }

  /// "Borla, find me a driver" for a vehicle with no driver.
  static Future<void> requestDriver(Vehicle v, {required bool on, String area = '', String ownerName = '', String ownerPhone = ''}) async {
    await _db.update({
      'Fleets/$_uid/vehicles/${v.id}/borlaFindDriver': on,
      'Fleets/$_uid/vehicles/${v.id}/status': 'needs_driver',
      'DriverRequests/${_uid}_${v.id}': on
          ? {
              'owner': _uid,
              'ownerName': ownerName,
              'ownerPhone': ownerPhone,
              'vehicleId': v.id,
              'vehicleType': v.type,
              'plate': v.plate,
              'area': area,
              'status': 'open',
              'createdAt': ServerValue.timestamp,
            }
          : null,
    });
  }

  /// Driver / picker side: join a fleet or company with an invite code.
  static Future<String?> join(String code) async {
    try {
      final r = await FirebaseFunctions.instance
          .httpsCallable('joinFleet')
          .call({'code': code.trim().toUpperCase()});
      return ((r.data as Map?)?['ownerName'] ?? '').toString();
    } on FirebaseFunctionsException catch (e) {
      throw e.message ?? 'Could not join';
    }
  }

  static Future<void> leave() async {
    await FirebaseFunctions.instance.httpsCallable('leaveFleet').call({});
  }
}
