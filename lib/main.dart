import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'Assistant/helper.dart';
import 'Model/RequestModel.dart';
import 'Model/Users.dart';
import 'Model/WMSDB.dart';
import 'Model/appstate.dart';
import 'Model/otherUserModel.dart';
import 'appData.dart';
import 'firebase_options.dart';
import 'pages/Aboutpage.dart';
import 'pages/CustomerSupportService.dart';
import 'push/push_router.dart';
import 'screens/binsale/binsale_home.dart';
import 'screens/collector/collector_home.dart';
import 'screens/common/account_type_screen.dart';
import 'screens/common/auth_screen.dart';
import 'screens/common/bookings_screen.dart';
import 'screens/common/earnings_screen.dart';
import 'screens/common/onboarding.dart';
import 'screens/common/profile_screen.dart';
import 'screens/common/splash_screen.dart';
import 'screens/fleet/fleet_home.dart';
import 'screens/fleet/team_screen.dart';
import 'screens/recycle/recycle_home.dart';
import 'services/account.dart';
import 'services/presence.dart';
import 'theme/borla_theme.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

final FirebaseAuth auth = FirebaseAuth.instance;

// ── database shortcuts kept for older helpers (Assistant/*) ──
DatabaseReference get clientRequestRef => FirebaseDatabase.instance.ref().child("ClientRequest");

DatabaseReference get WastemanagementRef {
  final user = FirebaseAuth.instance.currentUser;
  return FirebaseDatabase.instance.ref().child("WMS").child(user?.uid ?? '_').child("new WMS");
}

DatabaseReference get clients => FirebaseDatabase.instance.ref().child("Clients");

DatabaseReference get WMSDB => FirebaseDatabase.instance.ref().child("WMS");

DatabaseReference get WMSDBtoken {
  final user = FirebaseAuth.instance.currentUser;
  return FirebaseDatabase.instance.ref().child("WMS").child(user?.uid ?? '_');
}

DatabaseReference get WMSAvailable {
  final user = FirebaseAuth.instance.currentUser;
  return FirebaseDatabase.instance.ref().child("availableWMS").child(user?.uid ?? '_');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  _requestNotificationPermissions();

  // Don't block runApp on the database: the splash screen decides where to
  // go while its animation plays (and retries if the network is slow).
  final account = PartnerAccount()..start();

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider<AppData>(create: (_) => AppData()),
      ChangeNotifierProvider<Users>(create: (_) => Users()),
      ChangeNotifierProvider<ReqModel>(create: (_) => ReqModel()),
      ChangeNotifierProvider<WMS>(create: (_) => WMS()),
      ChangeNotifierProvider<helper>(create: (_) => helper()),
      ChangeNotifierProvider<otherUsermodel>(create: (_) => otherUsermodel()),
      ChangeNotifierProvider<AppState>(create: (_) => AppState()),
      ChangeNotifierProvider<PartnerAccount>.value(value: account),
      ChangeNotifierProvider<Presence>.value(value: Presence.I),
    ],
    child: const BorlaWmsApp(initialRoute: '/splash'),
  ));
}

Future<void> _requestNotificationPermissions() async {
  try {
    await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
    if (Platform.isIOS) {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
    }
    if (Platform.isAndroid) await Permission.notification.request();
  } catch (_) {}
}

class BorlaWmsApp extends StatefulWidget {
  const BorlaWmsApp({super.key, required this.initialRoute});
  final String initialRoute;

  @override
  State<BorlaWmsApp> createState() => _BorlaWmsAppState();
}

class _BorlaWmsAppState extends State<BorlaWmsApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => PushRouter.init());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Borla Partner',
      debugShowCheckedModeBanner: false,
      theme: BorlaTheme.light(),
      initialRoute: widget.initialRoute,
      routes: {
        '/splash': (_) => const SplashScreen(),
        '/Onboarding': (_) => const OnboardingScreen(),
        '/SignIn': (_) => const AuthScreen(),
        '/SignUP': (_) => const AuthScreen(startWithSignUp: true),
        '/type': (_) => const AccountTypeScreen(),
        '/addmoredetails': (_) => const AccountTypeScreen(),
        '/Homepage': (_) => const CollectorHome(),
        '/recycle': (_) => const RecycleHome(),
        '/binsale': (_) => const BinSaleHome(),
        '/fleet': (_) => const FleetHome(),
        '/team': (_) => const TeamScreen(),
        '/earnings': (_) => const EarningsScreen(),
        '/bookings': (_) => const BookingsScreen(),
        '/Profile': (_) => const ProfileScreen(),
        '/About': (_) => AboutPage(),
        '/support': (_) => CustomerSupportService(),
      },
    );
  }
}
