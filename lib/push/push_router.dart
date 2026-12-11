import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../main.dart' show navigatorKey;
import '../screens/collector/job_offer.dart';
import '../services/account.dart';
import '../services/jobs.dart';
import '../services/sound_fx.dart';
import '../theme/borla_theme.dart';
import '../ui/kit.dart';

/// One place that turns FCM data messages into screens.
///
///   type=immediate  + wms_request_id   → full-screen job offer (collectors)
///   type=recycling  + recycle_item_id  → recycling listing nudge
///   type=scheduled                     → bookings
///   type=bin_order                     → bin shop orders
///   type=fleet                         → team screen
class PushRouter {
  PushRouter._();
  static bool _started = false;
  static StreamSubscription<User?>? _auth;
  static final Set<String> _seen = {};

  static Future<void> init() async {
    if (_started) return;
    _started = true;
    final fm = FirebaseMessaging.instance;
    try {
      await fm.requestPermission(alert: true, badge: true, sound: true);
      if (Platform.isIOS) {
        await fm.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false);
      }
    } catch (_) {}

    _auth = FirebaseAuth.instance.authStateChanges().listen((u) {
      if (u != null) _saveToken();
    });
    fm.onTokenRefresh.listen((_) => _saveToken());

    FirebaseMessaging.onMessage.listen((m) => _handle(m, foreground: true));
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _handle(m, foreground: false));
    final initial = await fm.getInitialMessage();
    if (initial != null) {
      // wait for the first route to settle
      Future.delayed(const Duration(milliseconds: 900), () => _handle(initial, foreground: false));
    }
  }

  static Future<void> _saveToken() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final t = await FirebaseMessaging.instance.getToken();
      if (t == null || t.isEmpty) return;
      await FirebaseDatabase.instance.ref('WMS/$uid').update({
        'token': t,
        'tokenUpdatedAt': ServerValue.timestamp,
        'platform': Platform.isIOS ? 'ios' : 'android',
      });
    } catch (_) {}
  }

  static Future<void> clearToken() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await FirebaseDatabase.instance.ref('WMS/$uid/token').remove();
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static Future<void> _handle(RemoteMessage m, {required bool foreground}) async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final d = Map<String, dynamic>.from(m.data);
    final type = '${d['type'] ?? ''}';
    final key = m.messageId ?? '${type}_${d['wms_request_id'] ?? d['recycle_item_id'] ?? ''}';
    if (_seen.contains(key)) return;
    _seen.add(key);

    final acc = PartnerAccount.I;
    final pType = acc?.type;

    switch (type) {
      case 'immediate':
        final id = '${d['wms_request_id'] ?? ''}';
        if (!Jobs.isValidId(id)) return;
        if (pType != null && pType != PartnerType.collector) return;
        // still open? (another collector may have taken it already)
        final snap = await FirebaseDatabase.instance.ref('ClientRequest/$id').get();
        final cur = snap.value;
        final uid = FirebaseAuth.instance.currentUser?.uid;
        final taken = cur is! Map ||
            !['waiting', '', uid].contains('${cur['WMS_id'] ?? 'waiting'}') ||
            ('${cur['status'] ?? ''}').isNotEmpty;
        if (taken) {
          if (!foreground) _toast('That pickup has already been taken.');
          return;
        }
        final c = navigatorKey.currentContext;
        if (c != null && c.mounted) await JobOfferScreen.open(c, id, d);
        return;
      case 'recycling':
        if (pType != null && pType != PartnerType.recycler) return;
        if (foreground) {
          SoundFx.play(BorlaSound.offer);
          _banner(
            title: 'New ${d['recycle_type'] ?? 'recycling'} listing',
            body: '${d['pickup_location'] ?? 'Near you'}',
            icon: Icons.recycling_rounded,
            action: () => _go('/recycle'),
          );
        } else {
          _go('/recycle');
        }
        return;
      case 'scheduled':
        if (foreground) {
          SoundFx.play(BorlaSound.tick);
          _banner(
            title: 'Booking request',
            body: '${d['scheduled_time'] ?? ''} · ${d['pickup_location'] ?? ''}',
            icon: Icons.event_rounded,
            action: () => _go('/bookings'),
          );
        } else {
          _go('/bookings');
        }
        return;
      case 'bin_order':
        if (foreground) {
          SoundFx.play(BorlaSound.coin);
          _banner(title: 'New bin order', body: '${d['client_name'] ?? ''}', icon: Icons.shopping_bag_rounded, action: () => _go('/binsale'));
        } else {
          _go('/binsale');
        }
        return;
      case 'fleet':
        if (foreground) {
          _banner(title: m.notification?.title ?? 'Team update', body: m.notification?.body ?? '', icon: Icons.groups_rounded, action: () => _go('/team'));
        } else {
          _go('/team');
        }
        return;
      default:
        if (foreground && m.notification != null) {
          _banner(title: m.notification!.title ?? 'Borla', body: m.notification!.body ?? '', icon: Icons.notifications_rounded);
        }
    }
  }

  static void _go(String route) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    var already = false;
    nav.popUntil((r) {
      if (r.settings.name == route) already = true;
      return true;
    });
    if (!already) nav.pushNamed(route);
  }

  static void _toast(String msg) {
    final c = navigatorKey.currentContext;
    if (c != null) borlaToast(c, msg);
  }

  static void _banner({required String title, required String body, required IconData icon, VoidCallback? action}) {
    final c = navigatorKey.currentContext;
    if (c == null) return;
    final messenger = ScaffoldMessenger.maybeOf(c);
    if (messenger == null) return;
    messenger
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(MaterialBanner(
        backgroundColor: BorlaColors.ink,
        leading: CircleAvatar(backgroundColor: BorlaColors.khaki, child: Icon(icon, color: BorlaColors.ink)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          if (body.isNotEmpty) Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: 0.7))),
        ]),
        actions: [
          TextButton(onPressed: messenger.hideCurrentMaterialBanner, child: const Text('Later', style: TextStyle(color: BorlaColors.khaki))),
          if (action != null)
            TextButton(
              onPressed: () {
                messenger.hideCurrentMaterialBanner();
                action();
              },
              child: const Text('Open', style: TextStyle(color: BorlaColors.lime, fontWeight: FontWeight.w800)),
            ),
        ],
      ));
    Future.delayed(const Duration(seconds: 8), () {
      try {
        messenger.hideCurrentMaterialBanner();
      } catch (_) {}
    });
  }

  static void dispose() => _auth?.cancel();
}
