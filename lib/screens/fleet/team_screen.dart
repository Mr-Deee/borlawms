import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/account.dart';
import '../../services/catalog.dart';
import '../../services/team.dart';
import '../../services/uploads.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';

/// Vehicles and the people who run them. Fleet owners manage tricycles /
/// trucks and drivers; recycling companies manage trucks and pickers.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<PartnerAccount>();
    final recycler = acc.type == PartnerType.recycler;
    final person = recycler ? 'picker' : 'driver';
    return StreamBuilder<List<Vehicle>>(
      stream: Team.vehicles(),
      builder: (_, vs) => StreamBuilder<List<Member>>(
        stream: Team.members(),
        builder: (_, ms) {
          final vehicles = vs.data ?? const <Vehicle>[];
          final members = ms.data ?? const <Member>[];
          return BorlaPage(
            title: recycler ? 'Trucks & pickers' : 'Vehicles & drivers',
            subtitle: recycler
                ? 'Pickers sign in with their own code and collect under your company.'
                : 'Every tricycle needs a driver. No driver? Borla can find one.',
            floating: FloatingActionButton.extended(
              backgroundColor: BorlaColors.ink,
              foregroundColor: Colors.white,
              onPressed: () => _tab == 0 ? _editVehicle(null, acc) : _addMember(vehicles, person),
              icon: const Icon(Icons.add_rounded, color: BorlaColors.khaki),
              label: Text(_tab == 0 ? 'Add vehicle' : 'Add $person', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(children: [
                  for (final (i, l) in [(0, 'Vehicles ${vehicles.length}'), (1, '${person[0].toUpperCase()}${person.substring(1)}s ${members.length}')]) ...[
                    Expanded(
                      child: Pressable(
                        onTap: () => setState(() => _tab = i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          height: 44,
                          decoration: BoxDecoration(
                            color: _tab == i ? BorlaColors.ink : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: _tab == i ? BorlaColors.ink : BorlaColors.line),
                          ),
                          child: Center(child: Text(l, style: TextStyle(fontWeight: FontWeight.w800, color: _tab == i ? Colors.white : BorlaColors.ink))),
                        ),
                      ),
                    ),
                    if (i == 0) const SizedBox(width: 8),
                  ],
                ]),
              ),
              Expanded(child: _tab == 0 ? _vehicles(vehicles, members, acc, person) : _members(members, vehicles, person)),
            ]),
          );
        },
      ),
    );
  }

  // ───────────────────────── vehicles ─────────────────────────

  Widget _vehicles(List<Vehicle> vehicles, List<Member> members, PartnerAccount acc, String person) {
    if (vehicles.isEmpty) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        HowTo(title: 'Add your first vehicle', steps: [
          'Tap "Add vehicle" – type, plate and what it carries.',
          'Pick its $person, or add one from the next tab.',
          'No $person yet? Turn on "Borla, find a $person" on the vehicle.',
        ]),
      ]);
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
      itemCount: vehicles.length,
      itemBuilder: (_, i) {
        final v = vehicles[i];
        return Stagger(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PaperCard(
              onTap: () => _editVehicle(v, acc),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 60,
                      height: 60,
                      color: BorlaColors.khakiLight,
                      child: v.photo.startsWith('http')
                          ? Image.network(v.photo, fit: BoxFit.cover)
                          : Icon(v.type == 'truck' ? Icons.local_shipping_rounded : Icons.electric_rickshaw_rounded, color: BorlaColors.khakiDeep, size: 30),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      // number-plate styling
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: BorlaColors.ink, width: 1.4),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(v.plate.isEmpty ? 'NO PLATE' : v.plate.toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.4, fontSize: 13)),
                      ),
                      const SizedBox(height: 4),
                      Text('${vehicleLabel(v.type)}${v.capacity.isEmpty ? '' : ' · ${v.capacity}'}', style: BorlaText.bodyS),
                    ]),
                  ),
                ]),
                const SizedBox(height: 12),
                if (!v.needsDriver)
                  Row(children: [
                    const Icon(Icons.badge_rounded, size: 18, color: BorlaColors.moss),
                    const SizedBox(width: 6),
                    Expanded(child: Text(v.memberName, style: const TextStyle(fontWeight: FontWeight.w800))),
                    TextButton(onPressed: () => _assignTo(v, members), child: const Text('Change')),
                  ])
                else
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                    decoration: BoxDecoration(
                      color: v.borlaFinding ? BorlaColors.amber.withValues(alpha: 0.15) : BorlaColors.paper,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(children: [
                      Row(children: [
                        Expanded(
                          child: Text(v.borlaFinding ? 'Borla is looking for a $person for this one.' : 'Borla, find a $person',
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                        Switch(
                          value: v.borlaFinding,
                          activeColor: BorlaColors.forest,
                          onChanged: (on) => Team.requestDriver(v,
                              on: on,
                              area: '${acc.info['location'] ?? acc.info['landmark'] ?? ''}',
                              ownerName: acc.company,
                              ownerPhone: acc.phone),
                        ),
                      ]),
                      Row(children: [
                        TextButton.icon(
                          onPressed: () => _assignTo(v, members),
                          icon: const Icon(Icons.person_add_alt_rounded, size: 18),
                          label: Text('I have a $person'),
                        ),
                      ]),
                    ]),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }

  Future<void> _assignTo(Vehicle v, List<Member> members) async {
    final pick = await showBorlaSheet<Object>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Grabber(),
          Text('Who runs ${v.plate.isEmpty ? 'this vehicle' : v.plate}?', style: BorlaText.h1),
          const SizedBox(height: 10),
          if (members.isEmpty) const Text('Add someone in the next tab first.', style: BorlaText.bodyS),
          for (final m in members)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(backgroundColor: BorlaColors.khakiLight, child: Text(m.name.isEmpty ? '?' : m.name[0])),
              title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(m.active ? 'Active' : 'Invited · code ${m.code}'),
              trailing: v.memberId == m.id ? const Icon(Icons.check_circle_rounded, color: BorlaColors.brand) : null,
              onTap: () => Navigator.pop(context, m),
            ),
          if (v.memberId.isNotEmpty)
            TextButton(onPressed: () => Navigator.pop(context, 'none'), child: const Text('Leave without a driver')),
        ]),
      ),
    );
    if (pick == null) return;
    final vehicles = await Team.vehicles().first;
    if (pick is Member) {
      await Team.assign(pick, v, all: vehicles);
    } else if (pick == 'none') {
      final cur = (await Team.members().first).where((m) => m.id == v.memberId);
      if (cur.isNotEmpty) await Team.assign(cur.first, null, all: vehicles);
    }
  }

  Future<void> _editVehicle(Vehicle? v, PartnerAccount acc) async {
    var type = v?.type ?? (acc.type == PartnerType.recycler ? 'truck' : 'tricycle');
    final plate = TextEditingController(text: v?.plate ?? '');
    final cap = TextEditingController(text: v?.capacity ?? '');
    var photo = v?.photo ?? '';
    var busy = false;
    final res = await showBorlaSheet<String>(
      context,
      StatefulBuilder(
        builder: (ctx, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
          const Grabber(),
          Text(v == null ? 'Add a vehicle' : 'Edit vehicle', style: BorlaText.h1),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in kVehicleTypes)
              ChoiceChip(
                label: Text(t.$2),
                selected: type == t.$1,
                showCheckmark: false,
                selectedColor: BorlaColors.forest,
                labelStyle: TextStyle(fontWeight: FontWeight.w700, color: type == t.$1 ? Colors.white : BorlaColors.ink),
                onSelected: (_) => set(() => type = t.$1),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: plate,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Number plate (e.g. M-24-GR 1234)'),
          ),
          const SizedBox(height: 10),
          TextField(controller: cap, decoration: const InputDecoration(labelText: 'Capacity (e.g. 3 m³, 1.5 t, 20 bins)')),
          const SizedBox(height: 10),
          PaperCard(
            onTap: () async {
              final f = await Uploads.pick(ctx);
              if (f == null) return;
              set(() => busy = true);
              try {
                final url = await Uploads.upload(f, 'fleet_vehicles');
                set(() => photo = url);
              } finally {
                set(() => busy = false);
              }
            },
            child: Row(children: [
              busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(photo.isEmpty ? Icons.add_a_photo_rounded : Icons.check_circle_rounded, color: BorlaColors.forest),
              const SizedBox(width: 10),
              Text(photo.isEmpty ? 'Add a photo (optional)' : 'Photo added', style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: busy ? null : () => Navigator.pop(ctx, 'save'), child: const Text('Save vehicle')),
          if (v != null)
            TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: const Text('Remove vehicle', style: TextStyle(color: BorlaColors.clay))),
        ]),
      ),
    );
    if (res == 'delete' && v != null) {
      if (await confirm(context, 'Remove ${v.plate.isEmpty ? 'this vehicle' : v.plate}?', body: 'Its driver stays on your team.', yes: 'Remove', danger: true)) {
        await Team.deleteVehicle(v);
      }
      return;
    }
    if (res != 'save') return;
    await Team.saveVehicle({
      'type': type,
      'plate': plate.text.trim().toUpperCase(),
      'capacity': cap.text.trim(),
      'photoUrl': photo,
      if (v == null) 'status': 'needs_driver',
    }, id: v?.id);
  }

  // ───────────────────────── people ─────────────────────────

  Widget _members(List<Member> members, List<Vehicle> vehicles, String person) {
    if (members.isEmpty) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        HowTo(title: 'Bring your ${person}s on', steps: [
          'Add their name and phone.',
          'Send them the 6-letter code (WhatsApp or SMS).',
          'They install BorlaWMS, sign up and enter the code in Profile → Join a team.',
        ]),
      ]);
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
      itemCount: members.length,
      itemBuilder: (_, i) {
        final m = members[i];
        final v = vehicles.where((x) => x.id == m.vehicleId).firstOrNull;
        return Stagger(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PaperCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: m.active ? BorlaColors.forest : BorlaColors.khakiLight,
                    child: Text(m.name.isEmpty ? '?' : m.name[0].toUpperCase(),
                        style: TextStyle(fontWeight: FontWeight.w900, color: m.active ? Colors.white : BorlaColors.khakiDeep)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.name, style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w800)),
                      Text(v == null ? 'No vehicle' : '${vehicleLabel(v.type)} · ${v.plate}', style: BorlaText.bodyS),
                    ]),
                  ),
                  Tag(m.active ? 'Active' : 'Invited', color: m.active ? BorlaColors.brand : BorlaColors.amber),
                ]),
                if (!m.active) ...[
                  const SizedBox(height: 12),
                  _codeStrip(m, person),
                ],
                const SizedBox(height: 6),
                Row(children: [
                  IconButton(
                    onPressed: m.phone.isEmpty ? null : () => launchUrl(Uri.parse('tel:${m.phone}')),
                    icon: const Icon(Icons.call_rounded),
                  ),
                  TextButton(
                    onPressed: vehicles.isEmpty ? null : () => _pickVehicle(m, vehicles),
                    child: Text(v == null ? 'Assign vehicle' : 'Change vehicle'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      if (await confirm(context, 'Remove ${m.name}?', body: 'Their invite code stops working and they leave your team.', yes: 'Remove', danger: true)) {
                        await Team.removeMember(m, all: vehicles);
                      }
                    },
                    child: const Text('Remove', style: TextStyle(color: BorlaColors.clay)),
                  ),
                ]),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _codeStrip(Member m, String person) {
    final msg = 'Hi ${m.name.split(' ').first}, you\'ve been added as a $person on Borla. '
        'Install BorlaWMS, sign up, then enter this code: ${m.code}';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      decoration: BoxDecoration(
        color: BorlaColors.khakiLight.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BorlaColors.khaki, style: BorderStyle.solid),
      ),
      child: Row(children: [
        Text(m.code, style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 22, letterSpacing: 4)),
        const Spacer(),
        IconButton(
          tooltip: 'Copy',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: m.code));
            borlaToast(context, 'Code copied');
          },
          icon: const Icon(Icons.copy_rounded),
        ),
        IconButton(
          tooltip: 'WhatsApp',
          onPressed: () {
            final phone = m.phone.replaceAll(RegExp(r'[^0-9]'), '').replaceFirst(RegExp(r'^0'), '233');
            launchUrl(Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(msg)}'), mode: LaunchMode.externalApplication);
          },
          icon: const Icon(Icons.chat_rounded, color: BorlaColors.brand),
        ),
        IconButton(
          tooltip: 'SMS',
          onPressed: () => launchUrl(Uri.parse('sms:${m.phone}?body=${Uri.encodeComponent(msg)}')),
          icon: const Icon(Icons.sms_rounded),
        ),
      ]),
    );
  }

  Future<void> _pickVehicle(Member m, List<Vehicle> vehicles) async {
    final v = await showBorlaSheet<Vehicle>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Grabber(),
          Text('Vehicle for ${m.name}', style: BorlaText.h1),
          const SizedBox(height: 8),
          for (final v in vehicles)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(v.type == 'truck' ? Icons.local_shipping_rounded : Icons.electric_rickshaw_rounded, color: BorlaColors.khakiDeep),
              title: Text(v.plate.isEmpty ? vehicleLabel(v.type) : v.plate, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(v.needsDriver ? 'Free' : 'With ${v.memberName}'),
              onTap: () => Navigator.pop(context, v),
            ),
        ]),
      ),
    );
    if (v != null) await Team.assign(m, v, all: vehicles);
  }

  Future<void> _addMember(List<Vehicle> vehicles, String person) async {
    final name = TextEditingController(), phone = TextEditingController(), card = TextEditingController();
    String? vid;
    final ok = await showBorlaSheet<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
          const Grabber(),
          Text('Add a $person', style: BorlaText.h1),
          const SizedBox(height: 4),
          const Text('They\'ll get a code to link their BorlaWMS account to yours.', style: BorlaText.bodyS),
          const SizedBox(height: 12),
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Full name')),
          const SizedBox(height: 10),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          const SizedBox(height: 10),
          TextField(controller: card, decoration: const InputDecoration(labelText: 'Ghana Card no. (optional)')),
          if (vehicles.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('VEHICLE', style: BorlaText.label),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(label: const Text('None yet'), selected: vid == null, onSelected: (_) => set(() => vid = null)),
              for (final v in vehicles)
                ChoiceChip(
                  label: Text(v.plate.isEmpty ? vehicleLabel(v.type) : v.plate),
                  selected: vid == v.id,
                  onSelected: (_) => set(() => vid = v.id),
                ),
            ]),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create invite')),
        ]),
      ),
    );
    if (ok != true) return;
    if (name.text.trim().isEmpty || phone.text.trim().length < 9) {
      if (mounted) borlaToast(context, 'Name and a valid phone are needed.', error: true);
      return;
    }
    final v = vehicles.where((x) => x.id == vid).firstOrNull;
    final code = await Team.addMember(
      name: name.text.trim(),
      phone: phone.text.trim(),
      role: person,
      ghanaCard: card.text.trim(),
      vehicleId: vid,
      vehicleLabel: v == null ? '' : v.plate,
    );
    if (!mounted) return;
    setState(() => _tab = 1);
    borlaToast(context, 'Invite code $code created – send it to ${name.text.trim().split(' ').first}.');
  }
}
