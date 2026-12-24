import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../discover/discover.dart' show Json;

final conversationsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  return ((await ref.read(apiProvider).get('/conversations')) as List).cast<Json>();
});

final requestsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  return ((await ref.read(apiProvider).get('/message-requests')) as List).cast<Json>();
});

class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final convs = ref.watch(conversationsProvider);
    final reqs = ref.watch(requestsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Chats')),
      body: convs.ui(retry: () => ref.invalidate(conversationsProvider), (items) {
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(conversationsProvider);
            ref.invalidate(requestsProvider);
          },
          child: ListView(children: [
            if (reqs.isNotEmpty)
              ListTile(
                leading: const CircleAvatar(backgroundColor: VeoColors.violet, child: Icon(Icons.mail, color: Colors.white)),
                title: Text('${reqs.length} message request${reqs.length == 1 ? '' : 's'}'),
                subtitle: const Text('People who want to chat'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/requests'),
              ),
            if (items.isEmpty && reqs.isEmpty)
              const SizedBox(height: 420, child: StateView(icon: Icons.chat_bubble_outline, title: 'No conversations yet', message: 'Match with someone or send a message request to start chatting.')),
            for (final c in items)
              ListTile(
                leading: Stack(children: [
                  VeoAvatar(c['display_name'] as String, size: 52),
                  if (c['online'] == true) Positioned(right: 0, bottom: 0, child: Container(width: 14, height: 14, decoration: BoxDecoration(color: Colors.greenAccent, shape: BoxShape.circle, border: Border.all(color: VeoColors.bg, width: 2)))),
                ]),
                title: Text(c['display_name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(c['last_message']?['body'] ?? 'Say hi 👋', maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: (c['unread'] as int) > 0 ? CircleAvatar(radius: 12, backgroundColor: VeoColors.pink, child: Text('${c['unread']}', style: const TextStyle(fontSize: 12, color: Colors.white))) : null,
                onTap: () => context.push('/chat/${c['id']}?name=${Uri.encodeComponent(c['display_name'] as String)}'),
              ),
          ]),
        );
      }),
    );
  }
}

class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reqs = ref.watch(requestsProvider);
    Future<void> decide(int id, String d) async {
      try {
        await ref.read(apiProvider).post('/message-requests/$id/$d');
        ref.invalidate(requestsProvider);
        ref.invalidate(conversationsProvider);
      } on ApiException catch (e) {
        if (context.mounted) toast(context, e.message);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Message requests')),
      body: reqs.ui(retry: () => ref.invalidate(requestsProvider), (items) => items.isEmpty
          ? const StateView(icon: Icons.mark_email_read_outlined, title: 'All caught up')
          : ListView(children: [
              for (final r in items)
                Card(
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [VeoAvatar(r['display_name'] as String, size: 44), const SizedBox(width: 12), Text(r['display_name'] as String, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))]),
                      const SizedBox(height: 10),
                      Text(r['message'] as String),
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, children: [
                        FilledButton(onPressed: () => decide(r['id'] as int, 'accept'), child: const Text('Accept')),
                        OutlinedButton(onPressed: () => decide(r['id'] as int, 'decline'), child: const Text('Decline')),
                        TextButton(onPressed: () => decide(r['id'] as int, 'ignore'), child: const Text('Ignore')),
                        TextButton(
                          onPressed: () async {
                            await ref.read(apiProvider).post('/block/${r['from_id']}');
                            ref.invalidate(requestsProvider);
                          },
                          child: const Text('Block'),
                        ),
                      ]),
                    ]),
                  ),
                ),
            ])),
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  final int conversationId;
  final String name;
  const ChatScreen({super.key, required this.conversationId, required this.name});
  @override
  ConsumerState<ChatScreen> createState() => _ChatState();
}

class _ChatState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<Json> _msgs = [];
  bool _loading = true;
  String? _error;
  bool _typing = false;
  WebSocketChannel? _ws;
  Timer? _retry, _typingTimer;
  int _backoff = 1;
  int? _me;

  @override
  void initState() {
    super.initState();
    _load();
    _connect();
  }

  @override
  void dispose() {
    _ws?.sink.close();
    _retry?.cancel();
    _typingTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(apiProvider);
      _me ??= (await api.get('/me'))['id'] as int;
      final m = ((await api.get('/conversations/${widget.conversationId}/messages')) as List).cast<Json>();
      await api.post('/conversations/${widget.conversationId}/read');
      if (mounted) {
        setState(() {
          _msgs = m;
          _loading = false;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  void _connect() {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    final url = '${apiBase.replaceFirst('http', 'ws')}/ws?token=$token';
    final ch = WebSocketChannel.connect(Uri.parse(url));
    _ws = ch;
    ch.stream.listen((raw) {
      _backoff = 1;
      final ev = jsonDecode(raw as String) as Json;
      if (ev['type'] == 'message' && ev['message']['conversation_id'] == widget.conversationId) {
        setState(() => _msgs = [..._msgs, ev['message'] as Json]);
        ref.read(apiProvider).post('/conversations/${widget.conversationId}/read');
        _toEnd();
      } else if (ev['type'] == 'typing' && ev['conversation_id'] == widget.conversationId) {
        setState(() => _typing = true);
        _typingTimer?.cancel();
        _typingTimer = Timer(const Duration(seconds: 3), () => mounted ? setState(() => _typing = false) : null);
      }
    }, onDone: _reconnect, onError: (_) => _reconnect());
  }

  void _reconnect() {
    if (!mounted) return;
    _retry = Timer(Duration(seconds: _backoff), () {
      _backoff = (_backoff * 2).clamp(1, 30);
      _load(); // catch up on anything missed while offline
      _connect();
    });
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    try {
      final m = await ref.read(apiProvider).post('/conversations/${widget.conversationId}/messages', {'body': text, 'kind': 'text'});
      setState(() => _msgs = [..._msgs, Map<String, dynamic>.from(m)]);
      _toEnd();
    } on ApiException catch (e) {
      _input.text = text;
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(widget.name), if (_typing) const Text('typing…', style: TextStyle(fontSize: 12, color: VeoColors.pink))]),
          actions: [IconButton(tooltip: 'Games & date plans', icon: const Icon(Icons.celebration_outlined), onPressed: () => context.push('/experiences/${widget.conversationId}?name=${Uri.encodeComponent(widget.name)}'))],
        ),
        body: Column(children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? StateView(icon: Icons.error_outline, title: _error!)
                    : _msgs.isEmpty
                        ? const StateView(icon: Icons.waving_hand_outlined, title: 'Say hello')
                        : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.all(16),
                            itemCount: _msgs.length,
                            itemBuilder: (_, i) {
                              final m = _msgs[i];
                              final mine = m['sender_id'] == _me;
                              return Align(
                                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.symmetric(vertical: 3),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                                  decoration: BoxDecoration(
                                    gradient: mine ? VeoColors.brand : null,
                                    color: mine ? null : VeoColors.surfaceHi,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                                    Text(m['body'] as String, style: const TextStyle(color: Colors.white, fontSize: 16)),
                                    if (mine && i == _msgs.length - 1 && m['read_at'] != null) const Text('Read', style: TextStyle(fontSize: 10, color: Colors.white70)),
                                  ]),
                                ),
                              );
                            },
                          ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => _ws?.sink.add(jsonEncode({'type': 'typing', 'conversation_id': widget.conversationId})),
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(hintText: 'Message'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(style: IconButton.styleFrom(backgroundColor: VeoColors.pink), onPressed: _send, icon: const Icon(Icons.send_rounded)),
              ]),
            ),
          ),
        ]),
      );
}
