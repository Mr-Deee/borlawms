import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/ledger.dart';
import '../../services/sound_fx.dart';
import '../../services/uploads.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import '../../ui/slide_to_confirm.dart';
import 'recycle_home.dart';

/// On-site collection for recycling: photo → weight → agreed amount →
/// how it was paid. Writes recycle_items/{id}/collection and logs it.
class RecycleCollectScreen extends StatefulWidget {
  const RecycleCollectScreen({super.key, required this.listing});
  final Listing listing;

  @override
  State<RecycleCollectScreen> createState() => _RecycleCollectScreenState();
}

class _RecycleCollectScreenState extends State<RecycleCollectScreen> {
  File? _photo;
  double _kg = 5;
  final _kgCtl = TextEditingController(text: '5');
  final _amount = TextEditingController();
  final _rate = TextEditingController(text: '1.5');
  final _notes = TextEditingController();
  String _paid = 'cash';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _recalc();
  }

  @override
  void dispose() {
    for (final c in [_kgCtl, _amount, _rate, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _recalc() {
    final r = double.tryParse(_rate.text) ?? 0;
    _amount.text = (r * _kg).toStringAsFixed(2);
  }

  void _setKg(double v) {
    setState(() {
      _kg = v.clamp(0.0, 5000.0);
      _kgCtl.text = _kg.toStringAsFixed(_kg % 1 == 0 ? 0 : 1);
      _recalc();
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _submit() async {
    if (_photo == null) {
      borlaToast(context, 'Take a photo of what you collected.', error: true);
      return;
    }
    if (_kg <= 0) {
      borlaToast(context, 'Enter the weight.', error: true);
      return;
    }
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    setState(() => _busy = true);
    final acc = context.read<PartnerAccount>();
    final l = widget.listing;
    try {
      final url = await Uploads.upload(_photo!, 'recycle_collections');
      final accepted = num.tryParse('${l.m['accepted_at']}');
      final dur = accepted == null ? null : DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(accepted.toInt()));
      await FirebaseDatabase.instance.ref('recycle_items/${l.id}').update({
        'status': 'collected',
        'collected_at': ServerValue.timestamp,
        'collection': {
          'photoUrl': url,
          'weightKg': _kg,
          'ratePerKg': double.tryParse(_rate.text) ?? 0,
          'amount': amount,
          'paidVia': _paid,
          'paidTo': 'customer',
          'notes': _notes.text.trim(),
          'collector_uid': FirebaseAuth.instance.currentUser?.uid,
          'collector_name': acc.name,
          if (dur != null) 'duration_s': dur.inSeconds,
        },
      });
      await Ledger.record(
        jobId: 'rec_${l.id}',
        kind: 'recycle',
        amount: amount,
        customerFullName: l.customer,
        method: _paid,
        label: l.type,
        duration: dur,
        kg: _kg,
        fleetOwner: acc.fleetOwner,
        driverName: acc.name,
      );
      SoundFx.play(BorlaSound.completed);
      if (!mounted) return;
      await showBorlaSheet(
        context,
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 6, 22, 30),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Grabber(),
            const Tag('Collected', icon: Icons.check_circle_rounded, color: BorlaColors.brand),
            const SizedBox(height: 10),
            Text('${_kg.toStringAsFixed(1)} kg of ${l.type.toLowerCase()}', style: BorlaText.h1),
            Text('${cedi(amount)} paid to ${firstName(l.customer)} by $_paid', style: BorlaText.bodyS),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          ]),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) borlaToast(context, 'Couldn\'t save: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.listing;
    final c = materialColor(l.type);
    return BorlaPage(
      title: 'Collect',
      subtitle: '${firstName(l.customer)} · ${l.type} · listed as "${l.size}"',
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 40), children: [
        const Text('1 · PHOTO OF THE ITEMS', style: BorlaText.label),
        const SizedBox(height: 8),
        Pressable(
          onTap: () async {
            final f = await Uploads.pick(context, cameraFirst: true);
            if (f != null) setState(() => _photo = f);
          },
          child: Container(
            height: 190,
            decoration: BoxDecoration(
              color: c.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: c.withValues(alpha: 0.4), width: 1.5),
              image: _photo == null ? null : DecorationImage(image: FileImage(_photo!), fit: BoxFit.cover),
            ),
            child: _photo != null
                ? null
                : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.photo_camera_rounded, size: 40, color: c),
                    const SizedBox(height: 6),
                    Text('Tap to photograph what you\'re taking', style: TextStyle(color: c, fontWeight: FontWeight.w800)),
                  ]),
          ),
        ),
        const SizedBox(height: 20),
        const Text('2 · WEIGHT', style: BorlaText.label),
        const SizedBox(height: 8),
        PaperCard(
          child: Row(children: [
            _step(Icons.remove_rounded, () => _setKg(_kg - (_kg > 10 ? 1 : 0.5))),
            Expanded(
              child: TextField(
                controller: _kgCtl,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: BorlaText.money.copyWith(fontSize: 34),
                decoration: const InputDecoration(
                    filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, suffixText: 'kg'),
                onChanged: (v) {
                  _kg = double.tryParse(v) ?? 0;
                  setState(_recalc);
                },
              ),
            ),
            _step(Icons.add_rounded, () => _setKg(_kg + (_kg >= 10 ? 1 : 0.5))),
          ]),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final q in const [1.0, 5.0, 10.0, 25.0, 50.0]) ActionChip(label: Text('${q.toStringAsFixed(0)} kg'), onPressed: () => _setKg(q)),
        ]),
        const SizedBox(height: 20),
        const Text('3 · AGREED AMOUNT', style: BorlaText.label),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _rate,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Rate per kg', prefixText: '₵ '),
              onChanged: (_) => setState(_recalc),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Total agreed', prefixText: 'GH₵ '),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        const Text('Agree the amount with the customer before you pay.', style: BorlaText.bodyS),
        const SizedBox(height: 20),
        const Text('4 · HOW YOU PAID', style: BorlaText.label),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final p in const ['cash', 'momo', 'free'])
            ChoiceChip(
              label: Text(p == 'free' ? 'Given free' : p.toUpperCase()),
              selected: _paid == p,
              showCheckmark: false,
              selectedColor: BorlaColors.forest,
              labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _paid == p ? Colors.white : BorlaColors.ink),
              onSelected: (_) => setState(() {
                _paid = p;
                if (p == 'free') _amount.text = '0';
              }),
            ),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _notes, decoration: const InputDecoration(hintText: 'Notes (optional)')),
        const SizedBox(height: 20),
        if (_busy)
          const Center(child: CircularProgressIndicator())
        else
          SlideToConfirm(label: 'Slide to complete collection', icon: Icons.recycling_rounded, accent: BorlaColors.khaki, onSubmit: _submit),
      ]),
    );
  }

  Widget _step(IconData i, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: BorlaColors.khakiLight, borderRadius: BorderRadius.circular(16)),
          child: Icon(i, color: BorlaColors.khakiDeep),
        ),
      );
}
