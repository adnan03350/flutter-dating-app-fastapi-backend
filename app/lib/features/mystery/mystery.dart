import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

typedef Json = Map<String, dynamic>;

final mysteryProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  return ((await ref.read(apiProvider).get('/mystery')) as List).cast<Json>();
});

class MysteryScreen extends ConsumerStatefulWidget {
  const MysteryScreen({super.key});
  @override
  ConsumerState<MysteryScreen> createState() => _MysteryState();
}

class _MysteryState extends ConsumerState<MysteryScreen> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      final s = Map<String, dynamic>.from(await ref.read(apiProvider).post('/mystery/start'));
      ref.invalidate(mysteryProvider);
      if (mounted) context.push('/mystery/${s['id']}', extra: s);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 402) {
        context.push('/premium');
      } else {
        toast(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(mysteryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mystery Connections')),
      body: Column(children: [
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(colors: [Color(0xFF3A1648), Color(0xFF191420)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            border: Border.all(color: VeoColors.violet.withValues(alpha: 0.4)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.visibility_off_outlined, color: VeoColors.champagne, size: 32),
            const SizedBox(height: 10),
            Text('Personality first', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Meet someone through what you share — no photos or names until you both choose to reveal.', style: TextStyle(color: VeoColors.muted, height: 1.4)),
            const SizedBox(height: 16),
            GradientButton(label: 'Find a mystery connection', loading: _busy, onPressed: _start),
          ]),
        ),
        Expanded(
          child: sessions.ui(retry: () => ref.invalidate(mysteryProvider), (items) => items.isEmpty
              ? const StateView(icon: Icons.auto_awesome_outlined, title: 'No open mysteries', message: 'Start one above. When someone shows interest in you it will appear here.')
              : ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (final s in items)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ListTile(
                        leading: CircleAvatar(backgroundColor: VeoColors.violet.withValues(alpha: 0.25), child: const Icon(Icons.help_outline, color: VeoColors.violet)),
                        title: Text(s['status'] == 'revealed' ? '${s['revealed']['display_name']}' : 'Mystery #${s['id']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(_statusLine(s)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/mystery/${s['id']}', extra: s),
                      ),
                    ),
                ])),
        ),
      ]),
    );
  }

  String _statusLine(Json s) => switch (s['status']) {
        'matched' => 'You both said yes — say hello',
        'revealed' => 'Revealed',
        _ => s['i_am_interested'] == true ? 'Waiting for their answer' : 'Someone is curious about you',
      };
}

class MysteryDetailScreen extends ConsumerStatefulWidget {
  final int id;
  final Json? initial;
  const MysteryDetailScreen({super.key, required this.id, this.initial});
  @override
  ConsumerState<MysteryDetailScreen> createState() => _MysteryDetailState();
}

class _MysteryDetailState extends ConsumerState<MysteryDetailScreen> {
  Json? _s;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _s = widget.initial;
    if (_s == null) _reload();
  }

  Future<void> _reload() async {
    final all = ((await ref.read(apiProvider).get('/mystery')) as List).cast<Json>();
    final m = all.where((s) => s['id'] == widget.id);
    if (mounted && m.isNotEmpty) setState(() => _s = m.first);
  }

  Future<void> _act(String what) async {
    setState(() => _busy = true);
    try {
      final r = Map<String, dynamic>.from(await ref.read(apiProvider).post('/mystery/${widget.id}/$what'));
      ref.invalidate(mysteryProvider);
      ref.invalidate(meProvider);
      if (what == 'close') {
        if (mounted) context.pop();
        return;
      }
      setState(() => _s = r);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final c = s['clues'] as Json;
    final status = s['status'] as String;
    final answers = (c['answers'] as Map).cast<String, dynamic>();
    final prompt = c['prompt'] as Map?;
    return Scaffold(
      appBar: AppBar(title: Text(status == 'revealed' ? '${s['revealed']['display_name']}' : 'Mystery #${s['id']}'), actions: [
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'close') return _act('close');
            try {
              await ref.read(apiProvider).post('/mystery/${widget.id}/${v == 'block' ? 'block' : 'report'}', v == 'block' ? null : {'reason': 'inappropriate'});
              ref.invalidate(mysteryProvider);
              if (context.mounted) {
                toast(context, v == 'block' ? 'Blocked' : 'Reported — thank you');
                context.pop();
              }
            } on ApiException catch (e) {
              if (context.mounted) toast(context, e.message);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'close', child: Text('Close this mystery')),
            PopupMenuItem(value: 'report', child: Text('Report')),
            PopupMenuItem(value: 'block', child: Text('Block')),
          ],
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), color: VeoColors.surface),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const CircleAvatar(radius: 34, backgroundColor: VeoColors.surfaceHi, child: Icon(Icons.person_outline, size: 36, color: VeoColors.violet)),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('In their ${c['decade']}', style: Theme.of(context).textTheme.titleLarge),
                if (c['looking_for'] != null) Text('Looking for: ${pretty(c['looking_for'] as String)}', style: const TextStyle(color: VeoColors.champagne)),
              ])),
            ]),
            if ((c['interests'] as List).isNotEmpty) ...[
              const SizedBox(height: 18),
              const _Label('Into'),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final i in c['interests'] as List) Chip(label: Text(pretty('$i')))]),
            ],
            if ((c['values'] as List).isNotEmpty) ...[
              const SizedBox(height: 14),
              const _Label('Values'),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final v in c['values'] as List) Chip(label: Text(pretty('$v')))]),
            ],
            if (answers.isNotEmpty) ...[
              const SizedBox(height: 14),
              const _Label('They said'),
              for (final e in answers.entries) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('${pretty(e.key)}: ${e.value}')),
            ],
            if (prompt != null) ...[
              const SizedBox(height: 14),
              _Label('${prompt['question']}'),
              Text('${prompt['answer']}', style: const TextStyle(fontSize: 16, fontStyle: FontStyle.italic)),
            ],
          ]),
        ),
        if ((c['why'] as List).isNotEmpty) ...[
          const SizedBox(height: 16),
          const _Label('Why this one'),
          for (final r in c['why'] as List) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.auto_awesome, size: 18, color: VeoColors.champagne), title: Text('$r')),
        ],
        const SizedBox(height: 20),
        if (status == 'active')
          s['i_am_interested'] == true
              ? const Center(child: Text('Interest sent. We\'ll let you know if they feel the same.', style: TextStyle(color: VeoColors.muted)))
              : GradientButton(label: 'I\'m curious', loading: _busy, onPressed: () => _act('interest')),
        if (status == 'matched') ...[
          const Text('You\'re both curious. Chat while staying anonymous, and reveal photos only when you\'re both ready.', style: TextStyle(color: VeoColors.muted)),
          const SizedBox(height: 12),
          if (s['conversation_id'] != null) GradientButton(label: 'Open chat', onPressed: () => context.push('/chat/${s['conversation_id']}?name=${Uri.encodeComponent('Mystery #${s['id']}')}')),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: s['i_consented_reveal'] == true || _busy ? null : () => _act('reveal'),
            icon: const Icon(Icons.visibility_outlined),
            label: Text(s['i_consented_reveal'] == true ? 'Waiting for them to agree to reveal' : 'I agree to reveal my photos'),
          ),
        ],
        if (status == 'revealed') ...[
          const _Label('Revealed'),
          Text('${s['revealed']['bio'] ?? ''}'),
          const SizedBox(height: 12),
          if (s['conversation_id'] != null) GradientButton(label: 'Open chat', onPressed: () => context.push('/chat/${s['conversation_id']}?name=${Uri.encodeComponent('${s['revealed']['display_name']}')}')),
        ],
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.3, fontSize: 11, fontWeight: FontWeight.w800)),
      );
}
