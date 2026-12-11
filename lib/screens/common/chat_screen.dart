import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../services/comms.dart';
import '../../theme/borla_theme.dart';
import 'call_screen.dart';

/// In-app chat for one job. SHARED FILE (same copy in borla_app).
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.thread,
    required this.otherName,
    required this.myName,
    this.otherUid,
    this.quickReplies = const [],
    this.subtitle,
  });

  final String thread;
  final String otherName;
  final String myName;
  final String? otherUid;
  final List<String> quickReplies;
  final String? subtitle;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  int _lastCount = 0;

  @override
  void initState() {
    super.initState();
    Comms.markRead(widget.thread);
  }

  @override
  void dispose() {
    Comms.markRead(widget.thread);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final t = (preset ?? _text.text).trim();
    if (t.isEmpty || _sending) return;
    HapticFeedback.selectionClick();
    setState(() => _sending = true);
    if (preset == null) _text.clear();
    try {
      await Comms.send(widget.thread, t, myName: widget.myName, otherUid: widget.otherUid);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Message not sent. Check your connection.')));
        if (preset == null) _text.text = t;
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent + 80,
            duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final me = Comms.uid;
    return Scaffold(
      backgroundColor: BorlaColors.paper,
      appBar: AppBar(
        backgroundColor: BorlaColors.paper,
        titleSpacing: 0,
        title: Row(children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: BorlaColors.khakiLight,
            child: Text(widget.otherName.isEmpty ? '?' : widget.otherName[0].toUpperCase(),
                style: const TextStyle(fontFamily: BorlaText.display, fontWeight: FontWeight.w800, color: BorlaColors.khakiDeep)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.otherName, maxLines: 1, overflow: TextOverflow.ellipsis, style: BorlaText.h2.copyWith(fontSize: 17)),
              Text(widget.subtitle ?? 'Chat stays inside Borla', style: BorlaText.bodyS.copyWith(fontSize: 11.5)),
            ]),
          ),
        ]),
        actions: [
          if (widget.otherUid != null && widget.otherUid!.isNotEmpty)
            IconButton(
              tooltip: 'Call in app',
              icon: const Icon(Icons.call_rounded, color: BorlaColors.forest),
              onPressed: () => CallScreen.start(context,
                  thread: widget.thread, toUid: widget.otherUid!, otherName: widget.otherName, myName: widget.myName),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: StreamBuilder<List<ChatMessage>>(
            stream: Comms.messages(widget.thread),
            builder: (_, s) {
              final list = s.data ?? const <ChatMessage>[];
              if (list.length != _lastCount) {
                _lastCount = list.length;
                _toBottom();
                Comms.markRead(widget.thread);
              }
              if (!s.hasData) {
                return const Center(child: _TypingDots());
              }
              if (list.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.forum_rounded, size: 44, color: BorlaColors.khaki),
                      const SizedBox(height: 10),
                      Text('Say hello to ${widget.otherName}', style: BorlaText.h2),
                      const SizedBox(height: 4),
                      const Text('Messages stay in the app. No phone numbers are shared.',
                          textAlign: TextAlign.center, style: BorlaText.bodyS),
                    ]),
                  ),
                );
              }
              return ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final m = list[i];
                  final mine = m.from == me;
                  final prev = i > 0 ? list[i - 1] : null;
                  final newDay = prev == null || !DateUtils.isSameDay(prev.at, m.at);
                  return Column(children: [
                    if (newDay)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(DateFormat('EEE d MMM').format(m.at).toUpperCase(), style: BorlaText.label.copyWith(fontSize: 10)),
                      ),
                    _Bubble(m: m, mine: mine, tail: i == list.length - 1 || list[i + 1].from != m.from),
                  ]);
                },
              );
            },
          ),
        ),
        if (widget.quickReplies.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: widget.quickReplies.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) => ActionChip(
                label: Text(widget.quickReplies[i], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                backgroundColor: Colors.white,
                side: const BorderSide(color: BorlaColors.line),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                onPressed: () => _send(widget.quickReplies[i]),
              ),
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: 'Message ${widget.otherName}…',
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: BorlaColors.line)),
                    enabledBorder:
                        OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: BorlaColors.line)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _send,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(gradient: BorlaColors.night, shape: BoxShape.circle),
                  child: _sending
                      ? const Padding(
                          padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2, color: BorlaColors.khaki))
                      : const Icon(Icons.send_rounded, color: BorlaColors.lime, size: 22),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.mine, required this.tail});
  final ChatMessage m;
  final bool mine;
  final bool tail;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.85, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        builder: (_, s, child) => Transform.scale(scale: s, alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft, child: child),
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.76),
          margin: EdgeInsets.only(bottom: tail ? 10 : 3),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(
            color: mine ? BorlaColors.forest : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(mine || !tail ? 20 : 6),
              bottomRight: Radius.circular(!mine || !tail ? 20 : 6),
            ),
            border: mine ? null : Border.all(color: BorlaColors.line),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Text(m.text, style: BorlaText.bodyM.copyWith(color: mine ? Colors.white : BorlaColors.ink)),
            const SizedBox(height: 2),
            Text(DateFormat('h:mm a').format(m.at),
                style: TextStyle(fontSize: 10, color: mine ? Colors.white60 : BorlaColors.slate)),
          ]),
        ),
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 3; i++)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: BorlaColors.khaki.withValues(alpha: 0.35 + 0.65 * (((_c.value * 3 - i) % 3) < 1 ? 1 : 0)),
                shape: BoxShape.circle,
              ),
            ),
        ]),
      );
}
