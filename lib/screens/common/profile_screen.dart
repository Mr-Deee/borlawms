import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../push/push_router.dart';
import '../../services/account.dart';
import '../../services/catalog.dart';
import '../../services/ledger.dart';
import '../../services/map_kit.dart';
import '../../services/presence.dart';
import '../../services/sound_fx.dart';
import '../../services/team.dart';
import '../../services/uploads.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../../widgets/PrivacyPolicy.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _uploading = false;

  DatabaseReference get _me => FirebaseDatabase.instance.ref('WMS/${FirebaseAuth.instance.currentUser!.uid}');

  Future<void> _changePhoto() async {
    final f = await Uploads.pick(context);
    if (f == null) return;
    setState(() => _uploading = true);
    try {
      final url = await Uploads.upload(f, 'partner_photos');
      await _me.update({'riderImageUrl': url, 'wasteManagementInfo/logoUrl': url});
    } catch (_) {
      if (mounted) borlaToast(context, 'Upload failed.', error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _editDetails(PartnerAccount acc) async {
    final c = {
      'Username': TextEditingController(text: acc.name),
      'phone': TextEditingController(text: acc.phone),
      'company': TextEditingController(text: acc.company),
      'landmark': TextEditingController(text: '${acc.info['landmark'] ?? ''}'),
      'gps': TextEditingController(text: '${acc.info['GPSAddress'] ?? acc.info['gps'] ?? ''}'),
      'card': TextEditingController(text: '${acc.info['ghanaCardNumber'] ?? ''}'),
    };
    const labels = {
      'Username': ('Full name', Icons.person_outline_rounded),
      'phone': ('Phone (MoMo)', Icons.phone_iphone_rounded),
      'company': ('Business name', Icons.storefront_rounded),
      'landmark': ('Landmark / area', Icons.signpost_rounded),
      'gps': ('Ghana Post GPS', Icons.pin_drop_rounded),
      'card': ('Ghana Card number', Icons.badge_outlined),
    };
    final ok = await showBorlaSheet<bool>(
      context,
      ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
        const Grabber(),
        const Text('Edit details', style: BorlaText.h1),
        const SizedBox(height: 14),
        for (final k in c.keys)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: c[k],
              decoration: InputDecoration(labelText: labels[k]!.$1, prefixIcon: Icon(labels[k]!.$2, color: BorlaColors.moss)),
            ),
          ),
        const SizedBox(height: 6),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
      ]),
    );
    if (ok != true) return;
    final company = c['company']!.text.trim();
    await _me.update({
      'Username': c['Username']!.text.trim(),
      'phone': c['phone']!.text.trim(),
      'wasteManagementInfo/ghMobileNumber': c['phone']!.text.trim(),
      'wasteManagementInfo/CompanyName': company,
      if (acc.type == PartnerType.recycler && acc.role == 'owner') 'wasteManagementInfo/FullName': company,
      'wasteManagementInfo/landmark': c['landmark']!.text.trim(),
      'wasteManagementInfo/GPSAddress': c['gps']!.text.trim(),
      'wasteManagementInfo/ghanaCardNumber': c['card']!.text.trim(),
    });
    if (mounted) borlaToast(context, 'Saved.');
  }

  Future<void> _editPayout(PartnerAccount acc) async {
    final p = acc.data['payout'] is Map ? acc.data['payout'] as Map : const {};
    var network = '${p['network'] ?? 'MTN'}';
    final number = TextEditingController(text: '${p['number'] ?? acc.phone}');
    final name = TextEditingController(text: '${p['name'] ?? acc.name}');
    final ok = await showBorlaSheet<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
          const Grabber(),
          const Text('Payout account', style: BorlaText.h1),
          const SizedBox(height: 4),
          const Text('Where Borla sends money for jobs customers paid by wallet or MoMo.', style: BorlaText.bodyS),
          const SizedBox(height: 14),
          Wrap(spacing: 8, children: [
            for (final n in const ['MTN', 'Telecel', 'AirtelTigo'])
              ChoiceChip(
                label: Text(n),
                selected: network == n,
                showCheckmark: false,
                selectedColor: BorlaColors.forest,
                labelStyle: TextStyle(fontWeight: FontWeight.w800, color: network == n ? Colors.white : BorlaColors.ink),
                onSelected: (_) => set(() => network = n),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(controller: number, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'MoMo number')),
          const SizedBox(height: 10),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name on the account')),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save payout account')),
        ]),
      ),
    );
    if (ok != true) return;
    await _me.child('payout').set({'network': network, 'number': number.text.trim(), 'name': name.text.trim()});
  }

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final type = acc.type ?? PartnerType.collector;
    final verification = '${acc.data['verification'] ?? 'not_submitted'}';
    final created = DateTime.tryParse('${acc.data['createdAt'] ?? ''}');
    final ratings = acc.data['ratings'] is Map ? (acc.data['ratings'] as Map).values.whereType<Map>().toList() : <Map>[];
    final avg = ratings.isEmpty
        ? null
        : ratings.fold<double>(0, (s, r) => s + (num.tryParse('${r['rating']}') ?? 0)) / ratings.length;
    final payout = acc.data['payout'] is Map ? acc.data['payout'] as Map : null;
    return BorlaPage(
      title: 'Profile',
      actions: [RoundGlassButton(icon: Icons.edit_rounded, onTap: () => _editDetails(acc))],
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: BorlaColors.night, borderRadius: BorderRadius.circular(28)),
          child: Row(children: [
            Pressable(
              onTap: _changePhoto,
              child: Stack(children: [
                Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    color: BorlaColors.khaki,
                    borderRadius: BorderRadius.circular(26),
                    image: acc.photo.startsWith('http') ? DecorationImage(image: NetworkImage(acc.photo), fit: BoxFit.cover) : null,
                  ),
                  child: _uploading
                      ? const Center(child: CircularProgressIndicator(color: BorlaColors.ink))
                      : acc.photo.startsWith('http')
                          ? null
                          : Icon(type.icon, size: 34, color: BorlaColors.ink),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(color: BorlaColors.lime, shape: BoxShape.circle),
                    child: const Icon(Icons.photo_camera_rounded, size: 13, color: BorlaColors.ink),
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(acc.name, style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 22, color: Colors.white)),
                if (acc.company != acc.name) Text(acc.company, style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  Tag(type.title, color: BorlaColors.khaki),
                  Tag(
                    switch (verification) {
                      'verified' => 'Verified',
                      'pending' => 'Under review',
                      _ => 'Not verified',
                    },
                    icon: verification == 'verified' ? Icons.verified_rounded : Icons.shield_outlined,
                    color: verification == 'verified' ? BorlaColors.lime : const Color(0xFFFFC98A),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        StreamBuilder<List<LedgerEntry>>(
          stream: Ledger.stream(),
          builder: (_, s) {
            final sum = LedgerSummary(s.data ?? const []);
            return Row(children: [
              Expanded(child: StatTile(label: 'rating', value: avg == null ? '—' : '${avg.toStringAsFixed(1)} ★', icon: Icons.star_rounded)),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'jobs done', value: '${s.data?.length ?? 0}', icon: Icons.task_alt_rounded)),
              const SizedBox(width: 8),
              Expanded(
                  child: StatTile(
                      label: 'this month',
                      value: cedi(sum.month, decimals: false),
                      icon: Icons.insights_rounded,
                      onTap: () => Navigator.pushNamed(context, '/earnings'))),
            ]);
          },
        ),
        if (created != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 4),
            child: Text('Partner since ${DateFormat('MMMM yyyy').format(created)}', style: BorlaText.bodyS),
          ),
        const SectionTitle('Your work'),
        PaperCard(
          padding: EdgeInsets.zero,
          child: Column(children: _workRows(acc, type)),
        ),
        const SectionTitle('Money'),
        PaperCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.account_balance_wallet_rounded, color: BorlaColors.forest),
            title: const Text('Payout account', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(payout == null ? 'Not set – needed for wallet & MoMo jobs' : '${payout['network']} · ${payout['number']}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _editPayout(acc),
          ),
        ),
        const SectionTitle('Settings'),
        PaperCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            if (type == PartnerType.collector || acc.role == 'picker')
              SwitchListTile.adaptive(
                value: acc.stayOnlineWhenClosed,
                activeColor: BorlaColors.forest,
                secondary: const Icon(Icons.wifi_tethering_rounded, color: BorlaColors.forest),
                title: const Text('Stay online when the app is closed', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Keep getting pickup alerts in your pocket'),
                onChanged: (v) async {
                  await acc.updateSettings({'stayOnlineWhenClosed': v});
                  await Presence.I.applyStayPreference(v);
                },
              ),
            if (type == PartnerType.collector)
              SwitchListTile.adaptive(
                value: acc.info['acceptScheduledRequests'] != false,
                activeColor: BorlaColors.forest,
                secondary: const Icon(Icons.event_available_rounded, color: BorlaColors.forest),
                title: const Text('Take booked & plan pickups', style: TextStyle(fontWeight: FontWeight.w700)),
                onChanged: (v) => _me.child('wasteManagementInfo/acceptScheduledRequests').set(v),
              ),
            StatefulBuilder(
              builder: (ctx, set) => SwitchListTile.adaptive(
                value: !SoundFx.muted,
                activeColor: BorlaColors.forest,
                secondary: const Icon(Icons.music_note_rounded, color: BorlaColors.forest),
                title: const Text('Job sounds', style: TextStyle(fontWeight: FontWeight.w700)),
                onChanged: (v) {
                  set(() => SoundFx.muted = !v);
                  if (v) SoundFx.play(BorlaSound.offer);
                },
              ),
            ),
          ]),
        ),
        if (ratings.isNotEmpty) ...[
          const SectionTitle('What customers say'),
          for (final r in ratings.reversed.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PaperCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    for (var i = 1; i <= 5; i++)
                      Icon(i <= (num.tryParse('${r['rating']}') ?? 0) ? Icons.star_rounded : Icons.star_outline_rounded,
                          size: 18, color: BorlaColors.amber),
                  ]),
                  if (r['tags'] is List && (r['tags'] as List).isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [for (final t in r['tags'] as List) Tag('$t', color: BorlaColors.forest)]),
                  ],
                  if ('${r['comment'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('"${r['comment']}"', style: BorlaText.bodyM),
                  ],
                ]),
              ),
            ),
        ],
        const SectionTitle('More'),
        PaperCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            _link(Icons.support_agent_rounded, 'Help & complaints', () => Navigator.pushNamed(context, '/support')),
            _link(Icons.privacy_tip_outlined, 'Privacy policy',
                () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Privacypolicy()))),
            _link(Icons.map_outlined, 'Map data & credits', () => MapKit.showCredits(context)),
            _link(Icons.info_outline_rounded, 'About Borla', () => Navigator.pushNamed(context, '/About')),
          ]),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
            if (Presence.I.online) await Presence.I.goOffline();
            acc.stop();
            await PushRouter.clearToken();
            await FirebaseAuth.instance.signOut();
            if (!context.mounted) return;
            Navigator.of(context).pushNamedAndRemoveUntil('/SignIn', (_) => false);
          },
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Log out'),
        ),
      ]),
    );
  }

  List<Widget> _workRows(PartnerAccount acc, PartnerType type) {
    final info = acc.info;
    final rows = <Widget>[];
    switch (type) {
      case PartnerType.collector:
        rows.add(_info(Icons.local_shipping_rounded, 'Vehicle',
            '${vehicleLabel('${info['vehicleType'] ?? 'tricycle'}')}${'${info['plate'] ?? ''}'.isEmpty ? '' : ' · ${info['plate']}'}'));
        final bins = info['pickupBins'] is List ? (info['pickupBins'] as List).map((e) => '$e'.split(' - ').last).join(', ') : '—';
        rows.add(_info(Icons.delete_outline_rounded, 'Bins you empty', bins));
        break;
      case PartnerType.recycler:
        rows.add(_info(Icons.category_rounded, 'Materials',
            info['materials'] is List ? (info['materials'] as List).join(', ') : (acc.role == 'picker' ? 'As your company' : '—')));
        break;
      case PartnerType.binSeller:
        final outlets = info['outlets'] is List ? (info['outlets'] as List).whereType<Map>().toList() : <Map>[];
        rows.add(_info(Icons.store_mall_directory_rounded, 'Outlets',
            outlets.isEmpty ? '—' : outlets.map((o) => '${o['name']}').join(', ')));
        rows.add(_info(Icons.inventory_2_rounded, 'Bins listed', '${info['SoldBins'] is List ? (info['SoldBins'] as List).length : 0}'));
        break;
      case PartnerType.fleet:
        rows.add(_info(Icons.map_rounded, 'Area', '${info['area'] ?? '—'}'));
        rows.add(_info(Icons.handshake_rounded, 'Partnership',
            info['partnership'] is List ? (info['partnership'] as List).join(', ') : '—'));
        break;
    }
    rows.add(_info(Icons.place_rounded, 'Base', '${info['landmark'] ?? info['location'] ?? '—'}'));
    if (type == PartnerType.collector || type == PartnerType.recycler) {
      final owner = acc.fleetOwner;
      rows.add(ListTile(
        leading: const Icon(Icons.groups_rounded, color: BorlaColors.forest),
        title: Text(owner == null ? 'Join a fleet or company' : 'You work for ${acc.fleet['ownerName'] ?? 'a fleet owner'}',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(owner == null ? 'Have an invite code from an owner?' : 'Your jobs show on their dashboard'),
        trailing: owner == null
            ? const Icon(Icons.chevron_right_rounded)
            : TextButton(
                onPressed: () async {
                  if (await confirm(context, 'Leave this fleet?', yes: 'Leave', danger: true)) {
                    await Team.leave();
                  }
                },
                child: const Text('Leave', style: TextStyle(color: BorlaColors.clay))),
        onTap: owner != null ? null : _joinWithCode,
      ));
    }
    return rows;
  }

  Future<void> _joinWithCode() async {
    final c = TextEditingController();
    final ok = await showBorlaSheet<bool>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Grabber(),
          const Text('Enter invite code', style: BorlaText.h1),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: '6-character code', prefixIcon: Icon(Icons.key_rounded)),
          ),
          const SizedBox(height: 14),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Join')),
        ]),
      ),
    );
    if (ok != true) return;
    try {
      final owner = await Team.join(c.text);
      if (mounted) borlaToast(context, 'You\'re now with ${owner ?? 'the fleet'}.');
    } catch (e) {
      if (mounted) borlaToast(context, '$e', error: true);
    }
  }

  Widget _info(IconData i, String t, String v) => ListTile(
        leading: Icon(i, color: BorlaColors.forest),
        title: Text(t, style: BorlaText.bodyS),
        subtitle: Text(v, style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
      );

  Widget _link(IconData i, String t, VoidCallback onTap) => ListTile(
        leading: Icon(i, color: BorlaColors.forest),
        title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      );
}
