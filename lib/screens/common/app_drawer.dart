import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../push/push_router.dart';
import '../../services/account.dart';
import '../../services/presence.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';

const String kBorlaCopyright = '© mLabs by Daniel Narterh\nLicensed solely to Borla Engraved Lights';

/// Side menu – items depend on the partner type and role.
class AppDrawer extends StatefulWidget {
  const AppDrawer({super.key});

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _version = 'v${p.version} (${p.buildNumber})');
    }).catchError((_) {});
  }

  void _go(String route) {
    Navigator.pop(context);
    if (ModalRoute.of(context)?.settings.name == route) return;
    Navigator.pushNamed(context, route);
  }

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final type = acc.type ?? PartnerType.collector;
    final verified = acc.data['verification'] == 'verified';
    final items = <(IconData, String, String)>[
      (Icons.home_rounded, type == PartnerType.fleet ? 'Fleet dashboard' : 'Home', type.homeRoute),
      if (type == PartnerType.collector) (Icons.event_note_rounded, 'Bookings & plans', '/bookings'),
      if (type == PartnerType.fleet || (type == PartnerType.recycler && acc.role == 'owner'))
        (Icons.groups_rounded, type == PartnerType.fleet ? 'Vehicles & drivers' : 'Pickers & trucks', '/team'),
      (Icons.insights_rounded, 'Earnings', '/earnings'),
      (Icons.person_rounded, 'Profile & settings', '/Profile'),
      (Icons.support_agent_rounded, 'Help & complaints', '/support'),
      (Icons.info_outline_rounded, 'About Borla', '/About'),
    ];
    return Drawer(
      width: MediaQuery.of(context).size.width * 0.84,
      backgroundColor: Colors.transparent,
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(32)),
        child: LiquidBackground(
          dark: true,
          colors: const [Color(0xFF7D6E45), Color(0xFF1F6B4A), Color(0xFF0F3D2E)],
          child: SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Pressable(
                  onTap: () => _go('/Profile'),
                  child: Row(children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: BorlaColors.khaki,
                        borderRadius: BorderRadius.circular(20),
                        image: acc.photo.startsWith('http')
                            ? DecorationImage(image: NetworkImage(acc.photo), fit: BoxFit.cover)
                            : null,
                      ),
                      child: acc.photo.startsWith('http')
                          ? null
                          : Center(
                              child: Text(acc.name.isEmpty ? 'B' : acc.name[0].toUpperCase(),
                                  style: const TextStyle(
                                      fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 24, color: BorlaColors.ink)),
                            ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(acc.company,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 19, color: Colors.white)),
                        const SizedBox(height: 4),
                        Row(children: [
                          Tag(type.title, color: BorlaColors.khaki),
                          const SizedBox(width: 6),
                          if (verified) const Icon(Icons.verified_rounded, color: BorlaColors.lime, size: 18),
                        ]),
                      ]),
                    ),
                  ]),
                ),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(10, 14, 10, 8), children: [
                  for (final it in items)
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      leading: Icon(it.$1, color: Colors.white.withValues(alpha: 0.88)),
                      title: Text(it.$2,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                      onTap: () => _go(it.$3),
                    ),
                  const SizedBox(height: 8),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.logout_rounded, color: Color(0xFFFF9A7A)),
                    title: const Text('Log out', style: TextStyle(color: Color(0xFFFF9A7A), fontWeight: FontWeight.w800)),
                    onTap: () async {
                      if (!await confirm(context, 'Log out?',
                          body: 'You\'ll be taken offline and stop receiving jobs on this phone.', yes: 'Log out', danger: true)) {
                        return;
                      }
                      if (Presence.I.online) await Presence.I.goOffline();
                      acc.stop();
                      await PushRouter.clearToken();
                      await FirebaseAuth.instance.signOut();
                      if (!context.mounted) return;
                      Navigator.of(context).pushNamedAndRemoveUntil('/SignIn', (_) => false);
                    },
                  ),
                ]),
              ),
              Container(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: LinearGradient(colors: [Colors.black.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0.05)]),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Row(children: [
                  Image.asset('assets/images/logo.png', width: 22, color: Colors.white.withValues(alpha: 0.35)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        kBorlaCopyright.toUpperCase(),
                        style: TextStyle(
                          fontSize: 9.5,
                          height: 1.5,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w800,
                          color: Colors.white.withValues(alpha: 0.42),
                          shadows: [
                            Shadow(color: Colors.black.withValues(alpha: 0.6), offset: const Offset(0, -1)),
                            Shadow(color: Colors.white.withValues(alpha: 0.12), offset: const Offset(0, 1)),
                          ],
                        ),
                      ),
                      if (_version.isNotEmpty)
                        Text(_version, style: TextStyle(fontSize: 9.5, color: Colors.white.withValues(alpha: 0.28))),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
