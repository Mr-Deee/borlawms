import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../services/comms.dart';
import '../../theme/borla_theme.dart';

/// In-app voice call (WebRTC audio, signalled through Calls/{thread}).
/// SHARED FILE (same copy in borla_app).
///
/// Works while both people have the app open on the job / trip screen,
/// which is where [IncomingCallListener] is mounted.
///
/// NAT note: STUN alone connects most calls. Some mobile networks put phones
/// behind carrier-grade NAT; for those, add a TURN server to [iceServers]
/// (e.g. a small coturn VM or a hosted TURN service).
class CallScreen extends StatefulWidget {
  const CallScreen._({
    required this.thread,
    required this.outgoing,
    required this.otherName,
    required this.myName,
    this.toUid,
  });

  final String thread;
  final bool outgoing;
  final String otherName;
  final String myName;
  final String? toUid;

  static List<Map<String, dynamic>> iceServers = [
    {'urls': ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302']},
    // {'urls': 'turn:turn.borlagh.com:3478', 'username': '…', 'credential': '…'},
  ];

  static bool _open = false;

  static Future<void> start(BuildContext context,
      {required String thread, required String toUid, required String otherName, required String myName}) async {
    if (_open || !Comms.validThread(thread)) return;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CallScreen._(thread: thread, outgoing: true, otherName: otherName, myName: myName, toUid: toUid),
    ));
  }

  static Future<void> answer(BuildContext context, {required String thread, required Map call, required String myName}) async {
    if (_open) return;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CallScreen._(
          thread: thread, outgoing: false, otherName: '${call['fromName'] ?? 'Caller'}', myName: myName),
    ));
  }

  @override
  State<CallScreen> createState() => _CallScreenState();
}

enum _Phase { connecting, ringing, incoming, live, ended }

class _CallScreenState extends State<CallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  RTCPeerConnection? _pc;
  MediaStream? _mic;
  StreamSubscription<DatabaseEvent>? _callSub, _candSub;
  Timer? _ringTimeout, _clock, _buzz;
  _Phase _phase = _Phase.connecting;
  String _endText = 'Call ended';
  bool _muted = false;
  bool _speaker = false;
  bool _remoteSet = false;
  final List<RTCIceCandidate> _pendingCands = [];
  Duration _talk = Duration.zero;

  DatabaseReference get _ref => Comms.callRef(widget.thread);

  @override
  void initState() {
    super.initState();
    CallScreen._open = true;
    if (widget.outgoing) {
      _dial();
    } else {
      setState(() => _phase = _Phase.incoming);
      _buzz = Timer.periodic(const Duration(milliseconds: 1400), (_) => HapticFeedback.heavyImpact());
      _callSub = _ref.child('status').onValue.listen((e) {
        final s = '${e.snapshot.value ?? ''}';
        if (_phase == _Phase.incoming && s != 'ringing') _finish('Call ended', write: false);
      });
    }
  }

  Future<bool> _micOk() async {
    final s = await Permission.microphone.request();
    if (!s.isGranted) {
      _finish('Allow the microphone to make calls', write: false);
      return false;
    }
    return true;
  }

  Future<RTCPeerConnection> _makePc(String mySide) async {
    final pc = await createPeerConnection({'iceServers': CallScreen.iceServers, 'sdpSemantics': 'unified-plan'});
    _mic = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
    for (final t in _mic!.getAudioTracks()) {
      await pc.addTrack(t, _mic!);
    }
    pc.onIceCandidate = (c) {
      if (c.candidate == null) return;
      _ref.child('candidates/$mySide').push().set(c.toMap());
    };
    pc.onConnectionState = (s) {
      if (!mounted) return;
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) _goLive();
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _finish('Couldn\'t connect the call. Try again or send a message.');
      }
    };
    return pc;
  }

  void _listenCandidates(String otherSide) {
    _candSub = _ref.child('candidates/$otherSide').onChildAdded.listen((e) async {
      final v = e.snapshot.value;
      if (v is! Map) return;
      final c = RTCIceCandidate('${v['candidate']}', '${v['sdpMid']}', (num.tryParse('${v['sdpMLineIndex']}') ?? 0).toInt());
      if (_remoteSet) {
        await _pc?.addCandidate(c);
      } else {
        _pendingCands.add(c);
      }
    });
  }

  Future<void> _flushCandidates() async {
    _remoteSet = true;
    for (final c in _pendingCands) {
      await _pc?.addCandidate(c);
    }
    _pendingCands.clear();
  }

  Future<void> _dial() async {
    if (!await _micOk()) return;
    try {
      await _ref.set({
        'from': Comms.uid,
        'fromName': widget.myName,
        'to': widget.toUid,
        'status': 'ringing',
        'at': ServerValue.timestamp,
      });
      _pc = await _makePc('caller');
      final offer = await _pc!.createOffer({'offerToReceiveAudio': true});
      await _pc!.setLocalDescription(offer);
      await _ref.child('offer').set(offer.toMap());
      if (!mounted) return;
      setState(() => _phase = _Phase.ringing);
      _listenCandidates('callee');
      _ringTimeout = Timer(const Duration(seconds: 45), () {
        if (_phase == _Phase.ringing) _finish('No answer', status: 'missed');
      });
      _callSub = _ref.onValue.listen((e) async {
        final v = e.snapshot.value;
        if (v is! Map) return;
        final st = '${v['status']}';
        if (st == 'declined') return _finish('${widget.otherName} is busy', write: false);
        if (st == 'ended' || st == 'missed') return _finish('Call ended', write: false);
        final a = v['answer'];
        if (!_remoteSet && a is Map) {
          await _pc?.setRemoteDescription(RTCSessionDescription('${a['sdp']}', '${a['type']}'));
          await _flushCandidates();
        }
      });
    } catch (_) {
      _finish('Couldn\'t start the call');
    }
  }

  Future<void> _accept() async {
    _buzz?.cancel();
    HapticFeedback.mediumImpact();
    if (!await _micOk()) return;
    setState(() => _phase = _Phase.connecting);
    try {
      final snap = await _ref.get();
      final v = snap.value;
      if (v is! Map || v['offer'] is! Map) {
        await _finish('The call has ended', write: false);
        return;
      }
      _pc = await _makePc('callee');
      final o = v['offer'] as Map;
      await _pc!.setRemoteDescription(RTCSessionDescription('${o['sdp']}', '${o['type']}'));
      await _flushCandidates();
      final ans = await _pc!.createAnswer({'offerToReceiveAudio': true});
      await _pc!.setLocalDescription(ans);
      await _ref.update({'answer': ans.toMap(), 'status': 'accepted'});
      _listenCandidates('caller');
      await _callSub?.cancel();
      _callSub = _ref.child('status').onValue.listen((e) {
        final s = '${e.snapshot.value ?? ''}';
        if (s == 'ended' || s == 'missed') _finish('Call ended', write: false);
      });
    } catch (_) {
      _finish('Couldn\'t connect the call');
    }
  }

  void _goLive() {
    if (_phase == _Phase.live) return;
    _ringTimeout?.cancel();
    HapticFeedback.mediumImpact();
    setState(() => _phase = _Phase.live);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _talk += const Duration(seconds: 1));
    });
  }

  Future<void> _decline() async {
    _buzz?.cancel();
    await _ref.child('status').set('declined');
    _finish('Declined', write: false);
  }

  Future<void> _finish(String text, {bool write = true, String status = 'ended'}) async {
    if (_phase == _Phase.ended) return;
    _ringTimeout?.cancel();
    _clock?.cancel();
    _buzz?.cancel();
    if (mounted) {
      setState(() {
        _phase = _Phase.ended;
        _endText = text;
      });
    }
    if (write) {
      try {
        await _ref.update({'status': status, 'ended_at': ServerValue.timestamp});
      } catch (_) {}
    }
    await _teardown();
    await Future.delayed(const Duration(milliseconds: 1200));
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _teardown() async {
    await _callSub?.cancel();
    await _candSub?.cancel();
    _callSub = null;
    _candSub = null;
    try {
      for (final t in _mic?.getTracks() ?? const <MediaStreamTrack>[]) {
        await t.stop();
      }
      await _mic?.dispose();
      await _pc?.close();
    } catch (_) {}
    _mic = null;
    _pc = null;
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    for (final t in _mic?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = !_muted;
    }
  }

  void _toggleSpeaker() {
    setState(() => _speaker = !_speaker);
    Helper.setSpeakerphoneOn(_speaker);
  }

  @override
  void dispose() {
    CallScreen._open = false;
    _pulse.dispose();
    _ringTimeout?.cancel();
    _clock?.cancel();
    _buzz?.cancel();
    if (_phase != _Phase.ended) {
      _ref.update({'status': 'ended'}).catchError((_) {});
      _teardown();
    }
    super.dispose();
  }

  String get _statusText => switch (_phase) {
        _Phase.connecting => 'Connecting…',
        _Phase.ringing => 'Ringing…',
        _Phase.incoming => 'Borla call',
        _Phase.live =>
          '${_talk.inMinutes.toString().padLeft(2, '0')}:${(_talk.inSeconds % 60).toString().padLeft(2, '0')}',
        _Phase.ended => _endText,
      };

  @override
  Widget build(BuildContext context) {
    final name = widget.otherName.isEmpty ? 'Borla' : widget.otherName;
    return PopScope(
      canPop: _phase == _Phase.ended,
      child: Scaffold(
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Container(
            decoration: const BoxDecoration(gradient: BorlaColors.night),
            child: SafeArea(
              child: Column(children: [
                const SizedBox(height: 14),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.lock_rounded, size: 13, color: Colors.white54),
                  const SizedBox(width: 6),
                  Text('In-app call · number stays private', style: BorlaText.bodyS.copyWith(color: Colors.white54)),
                ]),
                const Spacer(flex: 2),
                SizedBox(
                  width: 220,
                  height: 220,
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (_, __) => CustomPaint(
                      painter: _phase == _Phase.live || _phase == _Phase.ended ? null : _Pulse(_pulse.value),
                      child: Center(
                        child: CircleAvatar(
                          radius: 58,
                          backgroundColor: BorlaColors.khaki,
                          child: Text(name[0].toUpperCase(),
                              style: const TextStyle(
                                  fontFamily: BorlaText.display, fontSize: 46, fontWeight: FontWeight.w800, color: BorlaColors.ink)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(name, style: BorlaText.h1.copyWith(color: Colors.white)),
                const SizedBox(height: 6),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(_statusText,
                      key: ValueKey(_phase),
                      style: BorlaText.bodyM.copyWith(
                          color: _phase == _Phase.live ? BorlaColors.lime : Colors.white70,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ),
                const Spacer(flex: 3),
                if (_phase == _Phase.incoming)
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    _Btn(icon: Icons.call_end_rounded, color: BorlaColors.clay, label: 'Decline', onTap: _decline),
                    _Btn(icon: Icons.call_rounded, color: BorlaColors.brand, label: 'Answer', onTap: _accept, big: true),
                  ])
                else if (_phase != _Phase.ended)
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    _Btn(
                        icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        color: _muted ? BorlaColors.khaki : Colors.white24,
                        label: _muted ? 'Unmute' : 'Mute',
                        onTap: _toggleMute),
                    _Btn(icon: Icons.call_end_rounded, color: BorlaColors.clay, label: 'End', onTap: () => _finish('Call ended'), big: true),
                    _Btn(
                        icon: _speaker ? Icons.volume_up_rounded : Icons.hearing_rounded,
                        color: _speaker ? BorlaColors.khaki : Colors.white24,
                        label: 'Speaker',
                        onTap: _toggleSpeaker),
                  ])
                else
                  const SizedBox(height: 96),
                const SizedBox(height: 40),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Btn extends StatelessWidget {
  const _Btn({required this.icon, required this.color, required this.label, required this.onTap, this.big = false});
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = big ? 76.0 : 62.0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: s,
          height: s,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: big ? 34 : 26),
        ),
      ),
      const SizedBox(height: 8),
      Text(label, style: BorlaText.bodyS.copyWith(color: Colors.white70)),
    ]);
  }
}

class _Pulse extends CustomPainter {
  _Pulse(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      canvas.drawCircle(
          c,
          60 + p * 50,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = BorlaColors.lime.withValues(alpha: (1 - p) * 0.5));
    }
  }

  @override
  bool shouldRepaint(_Pulse o) => o.t != t;
}

/// Wrap a screen with this to ring when the other person calls on [thread].
class IncomingCallListener extends StatefulWidget {
  const IncomingCallListener({super.key, required this.thread, required this.myName, required this.child});
  final String? thread;
  final String myName;
  final Widget child;

  @override
  State<IncomingCallListener> createState() => _IncomingCallListenerState();
}

class _IncomingCallListenerState extends State<IncomingCallListener> {
  StreamSubscription<Map>? _sub;
  dynamic _lastAt;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(IncomingCallListener old) {
    super.didUpdateWidget(old);
    if (old.thread != widget.thread) _listen();
  }

  void _listen() {
    _sub?.cancel();
    final t = widget.thread;
    if (t == null || !Comms.validThread(t)) return;
    _sub = Comms.incomingCalls(t).listen((call) {
      // ignore stale rings older than a minute
      final at = num.tryParse('${call['at']}')?.toInt() ?? 0;
      if (at != 0 && DateTime.now().millisecondsSinceEpoch - at > 60000) return;
      if (call['at'] == _lastAt || !mounted) return;
      _lastAt = call['at'];
      CallScreen.answer(context, thread: t, call: call, myName: widget.myName);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
