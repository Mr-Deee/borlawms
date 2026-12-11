import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/catalog.dart';
import '../../services/team.dart';
import '../../services/uploads.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../../ui/location_picker.dart';

/// Step-by-step registration for each partner type. Writes the same
/// wasteManagementInfo fields the client app already reads (WMSTYPE,
/// CompanyName / FullName, DirectorName, GPSAddress, landmark, location,
/// ghMobileNumber, SoldBins, logoUrl) plus the new ones.
class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key, required this.type});
  final PartnerType type;

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _Step {
  const _Step(this.title, this.hint, this.build, {this.validate});
  final String title;
  final String hint;
  final Widget Function() build;
  final String? Function()? validate;
}

class _SetupWizardState extends State<SetupWizard> {
  final _pager = PageController();
  int _i = 0;
  bool _busy = false;

  // common
  File? _photo;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _ghanaCard = TextEditingController();
  final _company = TextEditingController();
  final _director = TextEditingController();
  final _landmark = TextEditingController();
  final _gps = TextEditingController();
  PickedLocation? _where;
  File? _regDoc;
  final _code = TextEditingController();

  // collector
  String _vehicle = 'tricycle';
  final _plate = TextEditingController();
  final Set<String> _carry = {'Borla Bag', 'Borla Standard - 100L', 'Borla Standard - 140L', 'Borla Large - 240L'};
  bool _scheduled = true;

  // recycler
  bool _isPicker = false;
  final Set<String> _materials = {'Plastic', 'Paper', 'Metal'};

  // bin seller
  final _outletName = TextEditingController();
  final _hours = TextEditingController(text: 'Mon–Sat, 8am–6pm');
  final Map<String, TextEditingController> _binPrices = {};
  final Set<String> _sells = {};

  // fleet
  final _area = TextEditingController();
  final _planned = TextEditingController(text: '2');
  final Set<String> _partnership = {'Supply vehicles'};

  PartnerType get t => widget.type;

  @override
  void initState() {
    super.initState();
    final acc = context.read<PartnerAccount>();
    _name.text = acc.name == 'Partner' ? '' : acc.name;
    _phone.text = acc.phone;
    for (final b in kBinPresets) {
      _binPrices[b.name] = TextEditingController(text: b.suggestedPrice.toStringAsFixed(0));
    }
    currentLocation().then((l) {
      if (mounted && l != null && _where == null) {
        setState(() {
          _where = l;
          if (_landmark.text.isEmpty) _landmark.text = l.address;
        });
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _ghanaCard, _company, _director, _landmark, _gps, _code, _plate, _outletName, _hours, _area, _planned]) {
      c.dispose();
    }
    for (final c in _binPrices.values) {
      c.dispose();
    }
    _pager.dispose();
    super.dispose();
  }

  // ───────────────────────── steps ─────────────────────────

  List<_Step> get _steps {
    final you = _Step(
      'About you',
      'This is what customers and Borla support see.',
      _youStep,
      validate: () {
        if (_name.text.trim().length < 2) return 'Enter your name';
        if (_phone.text.replaceAll(RegExp(r'\D'), '').length < 9) return 'Enter a valid phone number';
        return null;
      },
    );
    final docs = _Step('Documents', 'Optional now – verified partners get more jobs.', _docsStep);
    switch (t) {
      case PartnerType.collector:
        return [
          you,
          _Step('Your vehicle', 'We only send jobs your vehicle can handle.', _vehicleStep,
              validate: () => _carry.isEmpty ? 'Pick at least one bin size you can carry' : null),
          _Step('Where you work', 'Your base area – you\'ll still get jobs wherever you go online.', _areaStep,
              validate: () => _landmark.text.trim().isEmpty ? 'Tell us your area' : null),
          _Step('Joining a fleet?', 'If a fleet owner gave you a code, enter it. Otherwise skip.', _joinStep),
          docs,
        ];
      case PartnerType.recycler:
        return [
          you,
          _Step('Company or picker?', 'Pickers join a recycling company with a code from the owner.', _recyclerStep,
              validate: () {
            if (_isPicker) return _code.text.trim().length < 6 ? 'Enter the 6-character code' : null;
            if (_company.text.trim().isEmpty) return 'Enter the company name';
            if (_materials.isEmpty) return 'Pick at least one material';
            return null;
          }),
          if (!_isPicker)
            _Step('Where customers find you', 'Your yard or drop-off point.', _areaStep,
                validate: () => _landmark.text.trim().isEmpty ? 'Add a landmark or address' : null),
          if (!_isPicker) docs,
        ];
      case PartnerType.binSeller:
        return [
          you,
          _Step('Your business', 'Shown on every bin you list.', _businessStep,
              validate: () => _company.text.trim().isEmpty ? 'Enter the business name' : null),
          _Step('Your outlet', 'Where customers can come and buy. Add more outlets later.', _outletStep,
              validate: () => _where == null ? 'Pin the outlet on the map' : null),
          _Step('Bins you sell', 'Tick the sizes you stock and set your price. You can edit anytime.', _binsStep),
          docs,
        ];
      case PartnerType.fleet:
        return [
          you,
          _Step('Your fleet business', 'Fleet owners and partners – vehicles, drivers or investment.', _fleetStep,
              validate: () => _company.text.trim().isEmpty ? 'Enter a business or owner name' : null),
          docs,
        ];
    }
  }

  Future<void> _next() async {
    final steps = _steps;
    final err = steps[_i].validate?.call();
    if (err != null) {
      HapticFeedback.heavyImpact();
      borlaToast(context, err, error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    if (_i == steps.length - 1) {
      await _finish();
      return;
    }
    setState(() => _i++);
    _pager.animateToPage(_i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  void _back() {
    if (_i == 0) {
      Navigator.maybePop(context);
      return;
    }
    setState(() => _i--);
    _pager.animateToPage(_i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  // ───────────────────────── save ─────────────────────────

  Future<void> _finish() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _busy = true);
    try {
      String photoUrl = '';
      String regUrl = '';
      if (_photo != null) photoUrl = await Uploads.upload(_photo!, 'partner_photos');
      if (_regDoc != null) regUrl = await Uploads.upload(_regDoc!, 'registration_documents');

      final phone = _phone.text.trim();
      final info = <String, dynamic>{
        'WMSTYPE': t.wmsType,
        'ghMobileNumber': phone,
        'ghanaCardNumber': _ghanaCard.text.trim(),
        'logoUrl': photoUrl,
        'registrationDocUrl': regUrl,
        'landmark': _landmark.text.trim(),
        'location': _where?.address ?? _landmark.text.trim(),
        'GPSAddress': _gps.text.trim(),
        'gps': _gps.text.trim(),
        if (_where != null) 'lat': _where!.point.latitude,
        if (_where != null) 'lng': _where!.point.longitude,
        'createdAt': DateTime.now().toIso8601String(),
      };
      var role = 'owner';
      switch (t) {
        case PartnerType.collector:
          role = 'solo';
          info.addAll({
            'CompanyName': _company.text.trim().isEmpty ? _name.text.trim() : _company.text.trim(),
            'vehicleType': _vehicle,
            'plate': _plate.text.trim().toUpperCase(),
            'pickupBins': _carry.toList(),
            'acceptScheduledRequests': _scheduled,
          });
          break;
        case PartnerType.recycler:
          if (_isPicker) {
            role = 'picker';
            info.addAll({'isPicker': true, 'FullName': _name.text.trim()});
          } else {
            info.addAll({
              'FullName': _company.text.trim(),
              'CompanyName': _company.text.trim(),
              'DirectorName': _director.text.trim(),
              'materials': _materials.toList(),
            });
          }
          break;
        case PartnerType.binSeller:
          info.addAll({
            'CompanyName': _company.text.trim(),
            'DirectorName': _director.text.trim(),
            'sellsBins': true,
            'outlets': [
              {
                'name': _outletName.text.trim().isEmpty ? _company.text.trim() : _outletName.text.trim(),
                'address': _where?.address ?? '',
                'landmark': _landmark.text.trim(),
                'gps': _gps.text.trim(),
                'lat': _where?.point.latitude,
                'lng': _where?.point.longitude,
                'phone': phone,
                'hours': _hours.text.trim(),
              }
            ],
            'SoldBins': [
              for (final b in kBinPresets.where((b) => _sells.contains(b.name)))
                {
                  'bintypename': b.name,
                  'price': _binPrices[b.name]!.text.trim(),
                  'image': b.image,
                  'litres': b.litres,
                  'stock': 10,
                }
            ],
          });
          break;
        case PartnerType.fleet:
          info.addAll({
            'CompanyName': _company.text.trim(),
            'area': _area.text.trim(),
            'plannedVehicles': int.tryParse(_planned.text.trim()) ?? 0,
            'partnership': _partnership.toList(),
          });
          break;
      }
      final db = FirebaseDatabase.instance.ref('WMS/${user.uid}');
      await db.update({
        'Username': _name.text.trim(),
        'phone': phone,
        'email': user.email,
        'uid': user.uid,
        if (photoUrl.isNotEmpty) 'riderImageUrl': photoUrl,
        'WMSTYPE': t.wmsType,
        'role': role,
        'wasteManagementInfo': info,
        'detailsComp': true,
        'verification': regUrl.isNotEmpty || _ghanaCard.text.trim().isNotEmpty ? 'pending' : 'not_submitted',
      });
      // invite codes (collector joining a fleet, picker joining a company)
      final code = _code.text.trim();
      if (code.isNotEmpty && (t == PartnerType.collector || (t == PartnerType.recycler && _isPicker))) {
        try {
          final owner = await Team.join(code);
          if (mounted) borlaToast(context, 'Linked to ${owner?.isEmpty ?? true ? 'your team' : owner}.');
        } catch (e) {
          if (mounted) borlaToast(context, 'Account created, but the code didn\'t work: $e', error: true);
        }
      }
      if (!mounted) return;
      context.read<PartnerAccount>().start();
      HapticFeedback.mediumImpact();
      Navigator.of(context).pushNamedAndRemoveUntil(t.homeRoute, (_) => false);
    } catch (e) {
      if (mounted) borlaToast(context, 'Couldn\'t save: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───────────────────────── UI ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    if (_i >= steps.length) _i = steps.length - 1;
    return BorlaPage(
      title: steps[_i].title,
      subtitle: steps[_i].hint,
      showBack: false,
      actions: [
        Tag('${t.title} · ${_i + 1}/${steps.length}', color: t.color),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 4),
            child: Row(children: [
              for (var k = 0; k < steps.length; k++) ...[
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    height: 5,
                    decoration: BoxDecoration(
                      color: k <= _i ? BorlaColors.forest : BorlaColors.line,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                if (k < steps.length - 1) const SizedBox(width: 5),
              ],
            ]),
          ),
          Expanded(
            child: PageView(
              controller: _pager,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final s in steps)
                  ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 30), children: [s.build()]),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(children: [
                RoundGlassButton(icon: Icons.arrow_back_rounded, onTap: _back),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : _next,
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(_i == steps.length - 1 ? 'Finish & open dashboard' : 'Continue'),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, IconData icon,
      {TextInputType? kb, String? prefix, TextCapitalization cap = TextCapitalization.sentences, int lines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        keyboardType: kb,
        maxLines: lines,
        textCapitalization: cap,
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon, color: BorlaColors.moss), prefixText: prefix),
      ),
    );
  }

  Widget _youStep() {
    return Column(children: [
      Center(
        child: Pressable(
          onTap: () async {
            final f = await Uploads.pick(context);
            if (f != null) setState(() => _photo = f);
          },
          child: Stack(children: [
            Container(
              width: 108,
              height: 108,
              decoration: BoxDecoration(
                color: BorlaColors.khakiLight,
                borderRadius: BorderRadius.circular(34),
                image: _photo == null ? null : DecorationImage(image: FileImage(_photo!), fit: BoxFit.cover),
              ),
              child: _photo == null ? Icon(t.icon, size: 42, color: BorlaColors.khakiDeep) : null,
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(color: BorlaColors.forest, shape: BoxShape.circle),
                child: const Icon(Icons.photo_camera_rounded, size: 16, color: Colors.white),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      Text(t == PartnerType.collector ? 'Your photo' : 'Photo or logo', style: BorlaText.bodyS),
      const SizedBox(height: 16),
      _field(_name, 'Full name', Icons.person_outline_rounded, cap: TextCapitalization.words),
      _field(_phone, 'Phone (MoMo)', Icons.phone_iphone_rounded, kb: TextInputType.phone),
      _field(_ghanaCard, 'Ghana Card number (optional)', Icons.badge_outlined, cap: TextCapitalization.characters),
    ]);
  }

  Widget _vehicleStep() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('VEHICLE', style: BorlaText.label),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in kVehicleTypes)
          ChoiceChip(
            label: Text(v.$2),
            selected: _vehicle == v.$1,
            showCheckmark: false,
            selectedColor: BorlaColors.forest,
            labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _vehicle == v.$1 ? Colors.white : BorlaColors.ink),
            onSelected: (_) => setState(() => _vehicle = v.$1),
          ),
      ]),
      const SizedBox(height: 14),
      _field(_plate, 'Plate / registration number', Icons.pin_rounded, cap: TextCapitalization.characters),
      _field(_company, 'Business name (optional)', Icons.storefront_rounded, cap: TextCapitalization.words),
      const SizedBox(height: 4),
      const Text('BINS YOU CAN EMPTY', style: BorlaText.label),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final b in kBinPresets)
          FilterChip(
            label: Text(b.size),
            selected: _carry.contains(b.name),
            selectedColor: BorlaColors.khaki,
            onSelected: (v) => setState(() => v ? _carry.add(b.name) : _carry.remove(b.name)),
          ),
      ]),
      const SizedBox(height: 12),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: _scheduled,
        activeColor: BorlaColors.forest,
        onChanged: (v) => setState(() => _scheduled = v),
        title: const Text('Also take booked & plan pickups', style: TextStyle(fontWeight: FontWeight.w800)),
        subtitle: const Text('Customers who schedule ahead or subscribe weekly'),
      ),
    ]);
  }

  Widget _areaStep() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PaperCard(
        onTap: () async {
          final p = await pickLocation(context, start: _where?.point);
          if (p != null) {
            setState(() {
              _where = p;
              if (_landmark.text.isEmpty) _landmark.text = p.address;
            });
          }
        },
        child: Row(children: [
          const Icon(Icons.place_rounded, color: BorlaColors.forest),
          const SizedBox(width: 10),
          Expanded(
            child: Text(_where?.address ?? 'Tap to pin on the map',
                style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w700)),
          ),
          const Text('Pin', style: TextStyle(color: BorlaColors.moss, fontWeight: FontWeight.w800)),
        ]),
      ),
      const SizedBox(height: 12),
      _field(_landmark, 'Landmark / area (e.g. Madina Zongo Junction)', Icons.signpost_rounded),
      _field(_gps, 'Ghana Post GPS (optional)', Icons.pin_drop_rounded, cap: TextCapitalization.characters),
    ]);
  }

  Widget _joinStep() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const HowTo(title: 'Driving for a fleet owner?', steps: [
        'Ask the owner for your 6-character Borla code.',
        'Enter it below – your jobs and earnings are shared with the owner\'s dashboard.',
        'No code? Leave it empty and work independently.',
      ]),
      const SizedBox(height: 14),
      _field(_code, 'Invite code (optional)', Icons.key_rounded, cap: TextCapitalization.characters),
    ]);
  }

  Widget _recyclerStep() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final picker in [false, true]) ...[
          Expanded(
            child: Pressable(
              onTap: () => setState(() => _isPicker = picker),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _isPicker == picker ? BorlaColors.ink : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _isPicker == picker ? BorlaColors.ink : BorlaColors.line),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(picker ? Icons.directions_walk_rounded : Icons.factory_rounded,
                      color: _isPicker == picker ? BorlaColors.khaki : BorlaColors.forest),
                  const SizedBox(height: 8),
                  Text(picker ? 'I\'m a picker' : 'Recycling company',
                      style: TextStyle(
                          fontWeight: FontWeight.w800, color: _isPicker == picker ? Colors.white : BorlaColors.ink)),
                  Text(picker ? 'I have a code' : 'I own / manage it',
                      style: TextStyle(fontSize: 12, color: _isPicker == picker ? Colors.white60 : BorlaColors.slate)),
                ]),
              ),
            ),
          ),
          if (!picker) const SizedBox(width: 10),
        ],
      ]),
      const SizedBox(height: 16),
      if (_isPicker)
        _field(_code, 'Company invite code', Icons.key_rounded, cap: TextCapitalization.characters)
      else ...[
        _field(_company, 'Company name', Icons.factory_rounded, cap: TextCapitalization.words),
        _field(_director, 'Director / manager name', Icons.badge_outlined, cap: TextCapitalization.words),
        const Text('MATERIALS YOU TAKE', style: BorlaText.label),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in kMaterials)
            FilterChip(
              label: Text(m),
              selected: _materials.contains(m),
              selectedColor: BorlaColors.khaki,
              onSelected: (v) => setState(() => v ? _materials.add(m) : _materials.remove(m)),
            ),
        ]),
      ],
    ]);
  }

  Widget _businessStep() {
    return Column(children: [
      _field(_company, 'Business name', Icons.storefront_rounded, cap: TextCapitalization.words),
      _field(_director, 'Owner / manager', Icons.badge_outlined, cap: TextCapitalization.words),
    ]);
  }

  Widget _outletStep() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _field(_outletName, 'Outlet name (e.g. Kaneshie shop)', Icons.store_mall_directory_rounded, cap: TextCapitalization.words),
      _areaStep(),
      _field(_hours, 'Opening hours', Icons.schedule_rounded),
    ]);
  }

  Widget _binsStep() {
    return Column(children: [
      for (final b in kBinPresets)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PaperCard(
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            color: _sells.contains(b.name) ? Colors.white : BorlaColors.card,
            child: Row(children: [
              Checkbox(
                value: _sells.contains(b.name),
                activeColor: BorlaColors.forest,
                onChanged: (v) => setState(() => v == true ? _sells.add(b.name) : _sells.remove(b.name)),
              ),
              SizedBox(width: 38, height: 38, child: Image.asset(b.image)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(b.size, style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, fontSize: 16)),
                  Text(b.name, style: BorlaText.bodyS, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              SizedBox(
                width: 92,
                child: TextField(
                  controller: _binPrices[b.name],
                  enabled: _sells.contains(b.name),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      prefixText: '₵ ', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                ),
              ),
            ]),
          ),
        ),
    ]);
  }

  Widget _fleetStep() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _field(_company, 'Business / owner name', Icons.business_rounded, cap: TextCapitalization.words),
      _field(_area, 'Area of operation (e.g. Tema, Spintex)', Icons.map_rounded),
      _field(_planned, 'How many vehicles to start?', Icons.local_shipping_outlined, kb: TextInputType.number),
      const Text('HOW YOU\'D LIKE TO PARTNER', style: BorlaText.label),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in kPartnerships)
          FilterChip(
            label: Text(p),
            selected: _partnership.contains(p),
            selectedColor: BorlaColors.khaki,
            onSelected: (v) => setState(() => v ? _partnership.add(p) : _partnership.remove(p)),
          ),
      ]),
      const SizedBox(height: 14),
      const HowTo(title: 'After this step', steps: [
        'Add each tricycle or truck from your dashboard.',
        'Attach a driver – they get a code to link their own Borla account.',
        'No driver yet? Switch on "Borla, find a driver" on that vehicle.',
      ]),
    ]);
  }

  Widget _docsStep() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PaperCard(
        onTap: () async {
          final f = await Uploads.pick(context);
          if (f != null) setState(() => _regDoc = f);
        },
        child: Row(children: [
          Icon(_regDoc == null ? Icons.upload_file_rounded : Icons.check_circle_rounded,
              color: _regDoc == null ? BorlaColors.khakiDeep : BorlaColors.brand),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_regDoc == null ? 'Business registration / Ghana Card photo' : 'Document added',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const Text('Photo or scan. Reviewed by the Borla team.', style: BorlaText.bodyS),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      const HowTo(title: 'Why verify?', icon: Icons.verified_rounded, steps: [
        'Verified partners show a badge to customers.',
        'Verified collectors are matched first when it\'s busy.',
        'Payouts for wallet-paid jobs need a verified account.',
      ]),
    ]);
  }
}
