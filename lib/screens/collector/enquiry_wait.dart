import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../services/enquiry.dart';
import '../../services/ledger.dart';
import '../../services/presence.dart';
import '../../services/sound_fx.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import 'job_screen.dart';

/// Asks a booked / plan customer "are you available now?" and waits.
/// On "yes" it opens the normal live [JobScreen].
class EnquiryWait {
  EnquiryWait._();

  static Future<void> start(BuildContext context, {required String source, required String sourceId, required Map m}) async {
    final acc = context.read<PartnerAccount>();
    final p = Presence.I.last;
    final String id;
    try {
      id = await Enquiry.send(
        source: source,
        sourceId: sourceId,
        m: m,
        acc: acc,
        me: p == null ? null : LatLng(p.latitude, p.longitude),
      ).timeout(const Duration(seconds: 15));
    } on StateError catch (e) {
      if (context.mounted) borlaToast(context, e.message, error: true);
      return;
    } catch (_) {
      if (context.mounted) borlaToast(context, 'Couldn\'t reach the customer. Check your connection.', error: true);
      return;
    }
    if (!context.mounted) return;
    final nav = Navigator.of(context);
    final answer = await showBorlaSheet<String>(
      context,
      _Waiting(requestId: id, clientUid: Enquiry.clientUidOf(m), name: firstName('${m['client_name'] ?? m['name'] ?? ''}')),
      dismissible: false,
    );
    if (answer == 'accepted') {
      SoundFx.play(BorlaSound.accepted);
      await Enquiry.takeOn(id);
      nav.push(MaterialPageRoute(builder: (_) => JobScreen(requestId: id)));
    }
  }
}

class _Waiting extends StatefulWidget {
  const _Waiting({required this.requestId, required this.clientUid, required this.name});
  final String requestId;
  final String clientUid;
  final String name;

  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  StreamSubscription<DatabaseEvent>? _sub;
  Timer? _clock;
  int _secs = 0;
  String _status = 'enquiry';

  @override
  void initState() {
    super.initState();
    _sub = FirebaseDatabase.instance.ref('ClientRequest/${widget.requestId}/status').onValue.listen((e) {
      final st = '${e.snapshot.value ?? ''}';
      if (!mounted || st == _status) return;
      setState(() => _status = st);
      if (st == 'accepted') Navigator.pop(context, 'accepted');
      if (st == 'declined') SoundFx.play(BorlaSound.tick);
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _secs++);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _giveUp() async {
    final nav = Navigator.of(context);
    if (_status == 'enquiry') {
      unawaited(Enquiry.withdraw(widget.requestId, widget.clientUid).catchError((_) {}));
    }
    nav.pop('cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final declined = _status == 'declined';
    final who = widget.name.isEmpty ? 'the customer' : widget.name;
    final mm = (_secs ~/ 60).toString(), ss = (_secs % 60).toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 30),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Grabber(),
        Icon(declined ? Icons.event_busy_rounded : Icons.notifications_active_rounded,
            size: 46, color: declined ? BorlaColors.clay : BorlaColors.forest),
        const SizedBox(height: 10),
        Text(declined ? '${widget.name.isEmpty ? 'The customer' : widget.name} isn\'t available now' : 'Asking $who…',
            textAlign: TextAlign.center, style: BorlaText.h2),
        const SizedBox(height: 6),
        Text(
          declined
              ? 'The booking stays on your list. Try again later, or message them to agree a time.'
              : 'We sent a notification asking if they\'re ready for pickup now. '
                  'When they say yes, live tracking starts like a normal request.',
          textAlign: TextAlign.center,
          style: BorlaText.bodyS,
        ),
        if (!declined) ...[
          const SizedBox(height: 18),
          const Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3))),
          const SizedBox(height: 10),
          Text('Waiting $mm:$ss', textAlign: TextAlign.center, style: BorlaText.bodyS),
        ],
        const SizedBox(height: 18),
        declined
            ? FilledButton(onPressed: () => Navigator.pop(context, 'declined'), child: const Text('OK'))
            : OutlinedButton(onPressed: _giveUp, child: const Text('Stop asking')),
      ]),
    );
  }
}
