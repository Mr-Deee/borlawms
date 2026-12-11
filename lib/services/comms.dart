import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

/// In-app messages and calls between a partner and a customer.
///
/// SHARED FILE: the same copy lives in borla_app (client) and borlawms
/// (partner) so both sides read and write the same paths.
///
///   Chats/{thread}/members/{uid}: true
///   Chats/{thread}/messages/{pushId}: {from, name, text, at}
///   Chats/{thread}/read/{uid}: timestamp of the last message seen
///   Calls/{thread}: {from, fromName, to, status, at, offer, answer,
///                    candidates/{caller|callee}/{pushId}}
///
/// A thread is a job id (ClientRequest key) or `sched_{id}` for a
/// scheduled booking, so nobody needs to share a phone number.
class ChatMessage {
  ChatMessage(this.id, Map m)
      : from = '${m['from'] ?? ''}',
        name = '${m['name'] ?? ''}',
        text = '${m['text'] ?? ''}',
        at = DateTime.fromMillisecondsSinceEpoch((num.tryParse('${m['at']}') ?? 0).toInt());
  final String id;
  final String from;
  final String name;
  final String text;
  final DateTime at;
}

class Comms {
  Comms._();
  static final _db = FirebaseDatabase.instance.ref();
  static String? get uid => FirebaseAuth.instance.currentUser?.uid;

  static bool validThread(String? t) =>
      t != null && t.isNotEmpty && t.length <= 700 && !RegExp(r'[.#$\[\]/]').hasMatch(t);

  // ───────────────────────── chat ─────────────────────────

  static Stream<List<ChatMessage>> messages(String thread) {
    if (!validThread(thread)) return Stream.value(const []);
    return _db.child('Chats/$thread/messages').orderByChild('at').limitToLast(200).onValue.map((e) {
      final v = e.snapshot.value;
      final out = <ChatMessage>[];
      if (v is Map) {
        v.forEach((k, m) {
          if (m is Map) out.add(ChatMessage('$k', m));
        });
      }
      out.sort((a, b) => a.at.compareTo(b.at));
      return out;
    });
  }

  static Future<void> send(String thread, String text, {required String myName, String? otherUid}) async {
    final me = uid;
    final t = text.trim();
    if (me == null || t.isEmpty || !validThread(thread)) return;
    final key = _db.child('Chats/$thread/messages').push().key!;
    await _db.update({
      'Chats/$thread/members/$me': true,
      if (otherUid != null && validThread(otherUid)) 'Chats/$thread/members/$otherUid': true,
      'Chats/$thread/messages/$key': {
        'from': me,
        'name': myName,
        'text': t.length > 1000 ? t.substring(0, 1000) : t,
        'at': ServerValue.timestamp,
      },
      'Chats/$thread/read/$me': ServerValue.timestamp,
    });
  }

  static Future<void> markRead(String thread) async {
    final me = uid;
    if (me == null || !validThread(thread)) return;
    await _db.child('Chats/$thread/read/$me').set(ServerValue.timestamp);
  }

  /// Number of messages from the other person newer than my last read.
  static Stream<int> unread(String thread) {
    final me = uid;
    if (me == null || !validThread(thread)) return Stream.value(0);
    final ctrl = StreamController<int>();
    int read = 0;
    List<ChatMessage> msgs = const [];
    void emit() {
      if (!ctrl.isClosed) {
        ctrl.add(msgs.where((m) => m.from != me && m.at.millisecondsSinceEpoch > read).length);
      }
    }

    final a = _db.child('Chats/$thread/read/$me').onValue.listen((e) {
      read = (num.tryParse('${e.snapshot.value}') ?? 0).toInt();
      emit();
    });
    final b = messages(thread).listen((m) {
      msgs = m;
      emit();
    });
    ctrl.onCancel = () {
      a.cancel();
      b.cancel();
    };
    return ctrl.stream;
  }

  // ───────────────────────── calls ─────────────────────────

  static DatabaseReference callRef(String thread) => _db.child('Calls/$thread');

  /// Fires with the call map whenever someone rings *me* on [thread].
  static Stream<Map> incomingCalls(String thread) {
    final me = uid;
    if (me == null || !validThread(thread)) return const Stream.empty();
    return callRef(thread).onValue.map((e) => e.snapshot.value).where((v) {
      return v is Map && v['to'] == me && v['status'] == 'ringing';
    }).cast<Map>();
  }
}
