import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'jobs.dart' show Jobs;

/// Earnings ledger.
///
///   WMS/{uid}/earnings/{jobId}      – every completed job of this partner
///   Fleets/{owner}/earnings/{jobId} – copy for the fleet/company owner when
///                                     the job was done by one of their
///                                     drivers or pickers
///
/// Customer information is limited to the first name on purpose.
class LedgerEntry {
  LedgerEntry({
    required this.id,
    required this.kind,
    required this.amount,
    required this.at,
    this.customer = '',
    this.duration,
    this.method = '',
    this.label = '',
    this.kg = 0,
    this.units = 0,
    this.driverName = '',
    this.vehicle = '',
  });

  final String id;
  final String kind; // pickup | recycle | binsale
  final double amount;
  final DateTime at;
  final String customer;
  final Duration? duration;
  final String method;
  final String label;
  final double kg;
  final int units;
  final String driverName;
  final String vehicle;

  static LedgerEntry fromMap(String id, Map m) => LedgerEntry(
        id: id,
        kind: '${m['kind'] ?? 'pickup'}',
        amount: (num.tryParse('${m['amount']}') ?? 0).toDouble(),
        at: DateTime.fromMillisecondsSinceEpoch((num.tryParse('${m['at']}') ?? 0).toInt()),
        customer: '${m['customer'] ?? ''}',
        duration: m['duration_s'] == null ? null : Duration(seconds: (num.tryParse('${m['duration_s']}') ?? 0).toInt()),
        method: '${m['method'] ?? ''}',
        label: '${m['label'] ?? ''}',
        kg: (num.tryParse('${m['kg']}') ?? 0).toDouble(),
        units: (num.tryParse('${m['units']}') ?? 0).toInt(),
        driverName: '${m['driver_name'] ?? ''}',
        vehicle: '${m['vehicle'] ?? ''}',
      );
}

String firstName(String full) {
  final t = full.trim();
  if (t.isEmpty) return 'Customer';
  return t.split(RegExp(r'\s+')).first;
}

class Ledger {
  Ledger._();

  static final _db = FirebaseDatabase.instance.ref();

  static Future<void> record({
    required String jobId,
    required String kind,
    required double amount,
    required String customerFullName,
    String method = '',
    String label = '',
    Duration? duration,
    double kg = 0,
    int units = 0,
    String? fleetOwner,
    String driverName = '',
    String vehicle = '',
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final entry = <String, dynamic>{
      'kind': kind,
      'amount': amount,
      'at': ServerValue.timestamp,
      'customer': firstName(customerFullName),
      'method': method,
      'label': label,
      if (duration != null) 'duration_s': duration.inSeconds,
      if (kg > 0) 'kg': kg,
      if (units > 0) 'units': units,
    };
    final updates = <String, dynamic>{'WMS/$uid/earnings/$jobId': entry};
    if (fleetOwner != null && fleetOwner.isNotEmpty && fleetOwner != uid) {
      updates['Fleets/$fleetOwner/earnings/$jobId'] = {
        ...entry,
        'driver_uid': uid,
        'driver_name': driverName,
        'vehicle': vehicle,
      };
    }
    await _db.update(updates);
  }

  static Stream<List<LedgerEntry>> stream({String? fleetOwner}) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(const []);
    if (fleetOwner != null && !Jobs.isValidId(fleetOwner)) return Stream.value(const []);
    final path = fleetOwner != null ? 'Fleets/$fleetOwner/earnings' : 'WMS/$uid/earnings';
    return _db.child(path).orderByChild('at').limitToLast(500).onValue.map((e) {
      final v = e.snapshot.value;
      if (v is! Map) return <LedgerEntry>[];
      final out = <LedgerEntry>[];
      v.forEach((k, m) {
        if (m is Map) out.add(LedgerEntry.fromMap('$k', m));
      });
      out.sort((a, b) => b.at.compareTo(a.at));
      return out;
    });
  }
}

/// Totals for the overview cards and the 6-month chart.
class LedgerSummary {
  LedgerSummary(List<LedgerEntry> all, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final startToday = DateTime(n.year, n.month, n.day);
    final startWeek = startToday.subtract(Duration(days: n.weekday - 1));
    final startMonth = DateTime(n.year, n.month);
    final startLastMonth = DateTime(n.year, n.month - 1);
    for (final e in all) {
      if (!e.at.isBefore(startToday)) {
        today += e.amount;
        jobsToday++;
      }
      if (!e.at.isBefore(startWeek)) week += e.amount;
      if (!e.at.isBefore(startMonth)) {
        month += e.amount;
        jobsMonth++;
        kgMonth += e.kg;
        unitsMonth += e.units;
        if (e.duration != null) {
          _durSum += e.duration!.inSeconds;
          _durN++;
        }
      } else if (!e.at.isBefore(startLastMonth)) {
        lastMonth += e.amount;
      }
      total += e.amount;
    }
    for (var i = 5; i >= 0; i--) {
      final m = DateTime(n.year, n.month - i);
      final next = DateTime(m.year, m.month + 1);
      months.add(m);
      monthly.add(all
          .where((e) => !e.at.isBefore(m) && e.at.isBefore(next))
          .fold<double>(0, (s, e) => s + e.amount));
    }
    // simple projection: month-to-date average per day × days in month
    final daysIn = DateTime(n.year, n.month + 1, 0).day;
    projectedMonth = n.day == 0 ? month : month / n.day * daysIn;
  }

  double today = 0, week = 0, month = 0, lastMonth = 0, total = 0, projectedMonth = 0;
  int jobsToday = 0, jobsMonth = 0, unitsMonth = 0;
  double kgMonth = 0;
  int _durSum = 0, _durN = 0;
  final List<DateTime> months = [];
  final List<double> monthly = [];

  Duration? get avgDuration => _durN == 0 ? null : Duration(seconds: _durSum ~/ _durN);
  double get avgPerJob => jobsMonth == 0 ? 0 : month / jobsMonth;
  double? get vsLastMonth => lastMonth == 0 ? null : (month - lastMonth) / lastMonth;
}
