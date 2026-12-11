import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';

import '../theme/borla_theme.dart';

/// The four kinds of Borla partner. `wmsType` is the exact string the
/// client app and Cloud Functions read from WMS/{uid}/wasteManagementInfo/WMSTYPE.
enum PartnerType { collector, recycler, binSeller, fleet }

extension PartnerTypeX on PartnerType {
  String get wmsType => switch (this) {
        PartnerType.collector => 'WMS',
        PartnerType.recycler => 'Recycle',
        PartnerType.binSeller => 'BinSale',
        PartnerType.fleet => 'Fleet',
      };

  String get title => switch (this) {
        PartnerType.collector => 'Waste collector',
        PartnerType.recycler => 'Recycler',
        PartnerType.binSeller => 'Bin seller',
        PartnerType.fleet => 'Fleet & partnerships',
      };

  String get pitch => switch (this) {
        PartnerType.collector => 'Pick up household and business waste around you. Go online, accept jobs, get paid per pickup.',
        PartnerType.recycler => 'Collect plastics, paper, glass and metal that customers list. Add your pickers and trucks.',
        PartnerType.binSeller => 'List the bins you sell — from bags to 660 L — and where customers can buy them.',
        PartnerType.fleet => 'Own tricycles or trucks? Add them with their drivers, or let Borla find drivers for you.',
      };

  IconData get icon => switch (this) {
        PartnerType.collector => Icons.local_shipping_rounded,
        PartnerType.recycler => Icons.recycling_rounded,
        PartnerType.binSeller => Icons.delete_outline_rounded,
        PartnerType.fleet => Icons.dashboard_customize_rounded,
      };

  Color get color => switch (this) {
        PartnerType.collector => BorlaColors.forest,
        PartnerType.recycler => BorlaColors.plastic,
        PartnerType.binSeller => BorlaColors.khakiDeep,
        PartnerType.fleet => BorlaColors.olive,
      };

  String get homeRoute => switch (this) {
        PartnerType.collector => '/Homepage',
        PartnerType.recycler => '/recycle',
        PartnerType.binSeller => '/binsale',
        PartnerType.fleet => '/fleet',
      };

  static PartnerType? fromWms(String? s) => switch (s) {
        'WMS' => PartnerType.collector,
        'Recycle' => PartnerType.recycler,
        'BinSale' => PartnerType.binSeller,
        'Fleet' => PartnerType.fleet,
        _ => null,
      };
}

/// Live view of WMS/{uid}. Provided app-wide.
class PartnerAccount extends ChangeNotifier {
  PartnerAccount() {
    I = this;
  }

  /// The app-wide instance (for code that runs outside the widget tree).
  static PartnerAccount? I;

  StreamSubscription<DatabaseEvent>? _sub;
  Map<String, dynamic> data = {};
  bool loaded = false;

  String? get uid => FirebaseAuth.instance.currentUser?.uid;
  Map<String, dynamic> get info =>
      data['wasteManagementInfo'] is Map ? Map<String, dynamic>.from(data['wasteManagementInfo']) : {};
  Map<String, dynamic> get fleet => data['fleet'] is Map ? Map<String, dynamic>.from(data['fleet']) : {};
  Map<String, dynamic> get settings =>
      data['settings'] is Map ? Map<String, dynamic>.from(data['settings']) : {};

  PartnerType? get type => PartnerTypeX.fromWms('${info['WMSTYPE'] ?? data['WMSTYPE'] ?? ''}');
  bool get detailsComplete => data['detailsComp'] == true;

  String get name => '${data['Username'] ?? FirebaseAuth.instance.currentUser?.displayName ?? 'Partner'}';
  String get phone => '${data['phone'] ?? info['ghMobileNumber'] ?? ''}';
  String get email => '${data['email'] ?? FirebaseAuth.instance.currentUser?.email ?? ''}';
  String get photo => '${data['riderImageUrl'] ?? info['logoUrl'] ?? ''}';
  String get company => '${info['CompanyName'] ?? info['FullName'] ?? name}';

  /// 'owner' (runs a company/fleet), 'driver' / 'picker' (joined someone's
  /// fleet with an invite code) or 'solo'.
  String get role => '${data['role'] ?? (fleet['owner'] != null ? 'driver' : 'solo')}';
  String? get fleetOwner => fleet['owner']?.toString();

  bool get stayOnlineWhenClosed => settings['stayOnlineWhenClosed'] != false;

  void start() {
    final u = uid;
    _sub?.cancel();
    if (u == null) return;
    _sub = FirebaseDatabase.instance.ref('WMS/$u').onValue.listen((e) {
      data = e.snapshot.value is Map ? Map<String, dynamic>.from(e.snapshot.value as Map) : {};
      loaded = true;
      notifyListeners();
    });
  }

  Future<void> updateSettings(Map<String, dynamic> v) async {
    final u = uid;
    if (u == null) return;
    await FirebaseDatabase.instance.ref('WMS/$u/settings').update(v);
  }

  void stop() {
    _sub?.cancel();
    data = {};
    loaded = false;
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// Decides which screen a signed-in partner should land on.
  ///
  /// Never hangs: `.get()` on the Realtime Database can stall for a long time
  /// on some Android builds (the old "login keeps loading" bug), so it races a
  /// one-shot listener and gives up after a few seconds. On a timeout it
  /// reuses the last type this device saw, so a returning partner still lands
  /// on their own home.
  static Future<String> routeFor(User? user) async {
    if (user == null) return '/Onboarding';
    try {
      final ref = FirebaseDatabase.instance.ref('WMS/${user.uid}');
      final s = await Future.any<DataSnapshot>([
        ref.get(),
        ref.once().then((e) => e.snapshot),
      ]).timeout(const Duration(seconds: 8));
      final m = s.value is Map ? s.value as Map : const {};
      if (m['detailsComp'] != true) return '/type';
      final info = m['wasteManagementInfo'] is Map ? m['wasteManagementInfo'] as Map : const {};
      final t = PartnerTypeX.fromWms('${info['WMSTYPE'] ?? m['WMSTYPE'] ?? ''}');
      return t?.homeRoute ?? '/type';
    } on TimeoutException {
      // Signed in but the database is slow: use the live listener's copy if
      // it already arrived, otherwise go to the splash, which keeps retrying
      // with a "slow connection" note instead of a frozen button.
      final t = I?.loaded == true ? I?.type : null;
      return t?.homeRoute ?? '/splash';
    } catch (_) {
      return '/Onboarding';
    }
  }
}
