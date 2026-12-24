import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

typedef Json = Map<String, dynamic>;

/// Optional shared activities for an existing conversation: games, date planner, love notes.
class ExperiencesScreen extends ConsumerStatefulWidget {
  final int conversationId;
  final String name;
  const ExperiencesScreen({super.key, required this.conversationId, required this.name});
  @override
  ConsumerState<ExperiencesScreen> createState() => _ExperiencesState();
}

class _ExperiencesState extends ConsumerState<ExperiencesScreen> {
  List<Json> _exps = [];
  List<Json> _plans = [];
  bool _loading = true;
  int? _me;

  Api get _api => ref.read(apiProvider);
  String get _base => '/conversations/${widget.conversationId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _me ??= (await _api.get('/me'))['id'] as int;
      final e = ((await _api.get('$_base/experiences')) as List).cast<Json>();
      final p = ((await _api.get('$_base/date-plans')) as List).cast<Json>();
      if (mounted) {
        setState(() {
          _exps = e;
          _plans = p;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        toast(context, e.message);
      }
    }
  }

  Future<void> _run(Future<dynamic> Function() f) async {
    try {
      await f();
      await _load();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _twoTruths() async {
    final cs = List.generate(3, (_) => TextEditingController());
    var lie = 2;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Two truths and a lie', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Write three statements and mark the lie.', style: TextStyle(color: VeoColors.muted)),
            for (var i = 0; i < 3; i++)
              Row(children: [
                IconButton(tooltip: 'Mark as the lie', icon: Icon(i == lie ? Icons.radio_button_checked : Icons.radio_button_off, color: i == lie ? VeoColors.pink : null), onPressed: () => set(() => lie = i)),
                Expanded(child: TextField(controller: cs[i], maxLength: 200, decoration: InputDecoration(hintText: i == lie ? 'The lie' : 'A truth', counterText: ''))),
              ]),
            const SizedBox(height: 12),
            GradientButton(label: 'Send challenge', onPressed: () => cs.every((c) => c.text.trim().isNotEmpty) ? Navigator.pop(ctx, true) : toast(ctx, 'Fill in all three')),
          ]),
        ),
      ),
    );
    if (ok == true) {
      await _run(() => _api.post('$_base/experiences', {'kind': 'two_truths', 'statements': [for (final c in cs) c.text.trim()], 'lie_index': lie}));
    }
  }

  Future<void> _plan() async {
    final title = TextEditingController();
    final place = TextEditingController();
    DateTime when = DateTime.now().add(const Duration(days: 2, hours: 3));
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Plan a date', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(controller: title, decoration: const InputDecoration(labelText: 'What? (e.g. Coffee)')),
            const SizedBox(height: 10),
            TextField(controller: place, decoration: const InputDecoration(labelText: 'Where? (a public place is best)')),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text('${when.day}/${when.month}/${when.year}  ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}'),
              onTap: () async {
                final d = await showDatePicker(context: ctx, initialDate: when, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
                if (d == null || !ctx.mounted) return;
                final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(when));
                if (t != null) set(() => when = DateTime(d.year, d.month, d.day, t.hour, t.minute));
              },
            ),
            const SizedBox(height: 8),
            GradientButton(label: 'Propose', onPressed: () => title.text.trim().isEmpty ? toast(ctx, 'Add a title') : Navigator.pop(ctx, true)),
          ]),
        ),
      ),
    );
    if (ok == true) {
      await _run(() => _api.post('$_base/date-plans', {'title': title.text.trim(), 'place': place.text.trim(), 'when_at': when.toUtc().toIso8601String()}));
    }
  }

  Future<void> _note() async {
    final c = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Send a love note 💌', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          TextField(controller: c, maxLength: 600, maxLines: 4, decoration: const InputDecoration(hintText: 'Something heartfelt…')),
          GradientButton(label: 'Send', onPressed: () => c.text.trim().isEmpty ? null : Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok == true) {
      await _run(() => _api.post('$_base/love-notes', {'body': c.text.trim()}));
      if (mounted) toast(context, 'Love note sent');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('With ${widget.name}')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                const Text('Totally optional — just for fun.', style: TextStyle(color: VeoColors.muted)),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.5,
                  children: [
                    _Tile(icon: Icons.compare_arrows, label: 'This or That', onTap: () => _run(() => _api.post('$_base/experiences', {'kind': 'this_or_that'}))),
                    _Tile(icon: Icons.psychology_alt_outlined, label: 'Two Truths & a Lie', onTap: _twoTruths),
                    _Tile(icon: Icons.checklist_rtl, label: 'Shared bucket list', onTap: () => _run(() => _api.post('$_base/experiences', {'kind': 'bucket_list'}))),
                    _Tile(icon: Icons.event_available_outlined, label: 'Plan a date', onTap: _plan),
                    _Tile(icon: Icons.mail_outline, label: 'Love note', onTap: _note),
                  ],
                ),
                if (_plans.isNotEmpty) ...[
                  const _H('Date plans'),
                  for (final p in _plans) _PlanCard(plan: p, mine: p['proposer_id'] == _me, onDecide: (d) => _run(() => _api.post('/date-plans/${p['id']}/$d'))),
                ],
                if (_exps.isNotEmpty) const _H('Activities'),
                for (final e in _exps) _ExperienceCard(e: e, me: _me!, onRespond: (body) => _run(() => _api.post('/experiences/${e['id']}/respond', body))),
              ]),
      );
}

class _H extends StatelessWidget {
  final String t;
  const _H(this.t);
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 24, bottom: 8), child: Text(t.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.4, fontSize: 12, fontWeight: FontWeight.w800)));
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Tile({required this.icon, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), color: VeoColors.surface, border: Border.all(color: VeoColors.violet.withValues(alpha: 0.3))),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: VeoColors.pink, size: 28), const SizedBox(height: 8), Text(label, style: const TextStyle(fontWeight: FontWeight.w700))]),
        ),
      );
}

class _PlanCard extends StatelessWidget {
  final Json plan;
  final bool mine;
  final ValueChanged<String> onDecide;
  const _PlanCard({required this.plan, required this.mine, required this.onDecide});
  @override
  Widget build(BuildContext context) {
    final when = DateTime.parse(plan['when_at'] as String).toLocal();
    final status = plan['status'] as String;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.event, color: VeoColors.champagne),
        title: Text('${plan['title']}${(plan['place'] as String).isEmpty ? '' : ' · ${plan['place']}'}', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${when.day}/${when.month} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')} · ${mine && status == 'proposed' ? 'waiting for reply' : status}'),
        trailing: !mine && status == 'proposed'
            ? Row(mainAxisSize: MainAxisSize.min, children: [IconButton(icon: const Icon(Icons.check, color: Colors.greenAccent), onPressed: () => onDecide('accept')), IconButton(icon: const Icon(Icons.close), onPressed: () => onDecide('decline'))])
            : null,
      ),
    );
  }
}

class _ExperienceCard extends StatefulWidget {
  final Json e;
  final int me;
  final Future<void> Function(Json body) onRespond;
  const _ExperienceCard({required this.e, required this.me, required this.onRespond});
  @override
  State<_ExperienceCard> createState() => _ExperienceCardState();
}

class _ExperienceCardState extends State<_ExperienceCard> {
  final Map<int, int> _picks = {};
  final _item = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final st = e['state'] as Json;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: switch (e['kind']) {
          'this_or_that' => _thisOrThat(st, e['status'] == 'done'),
          'two_truths' => _twoTruths(st, e),
          _ => _bucket(st),
        },
      ),
    );
  }

  Widget _thisOrThat(Json st, bool done) {
    final qs = (st['questions'] as List).cast<List>();
    final mine = (st['my_answers'] as Map).isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const Text('This or That', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)), const Spacer(), if (done) Text('${st['same_count']}/${st['total']} the same', style: const TextStyle(color: VeoColors.pink, fontWeight: FontWeight.w700))]),
      const SizedBox(height: 10),
      for (var i = 0; i < qs.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            for (var o = 0; o < 2; o++)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: o == 0 ? 8 : 0),
                  child: ChoiceChip(
                    showCheckmark: false,
                    label: SizedBox(width: double.infinity, child: Text('${qs[i][o]}', textAlign: TextAlign.center)),
                    selected: (mine ? (st['my_answers'] as Map)['$i'] : _picks[i]) == o,
                    onSelected: mine ? null : (_) => setState(() => _picks[i] = o),
                  ),
                ),
              ),
          ]),
        ),
      if (done) ...[
        const Divider(),
        for (var i = 0; i < qs.length; i++) Text('${qs[i][0]} / ${qs[i][1]} — they chose ${qs[i][(st['their_answers'] as Map)['$i'] as int]}', style: const TextStyle(color: VeoColors.muted, fontSize: 13)),
      ] else if (!mine)
        GradientButton(label: 'Submit answers', onPressed: _picks.length == qs.length ? () => widget.onRespond({'answers': {for (final k in _picks.keys) '$k': _picks[k]}}) : null)
      else
        const Text('Waiting for their answers…', style: TextStyle(color: VeoColors.muted)),
    ]);
  }

  Widget _twoTruths(Json st, Json e) {
    final statements = (st['statements'] as List).cast<String>();
    final done = e['status'] == 'done';
    final author = st['is_author'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Two Truths & a Lie', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 8),
      for (var i = 0; i < statements.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(done && st['lie_index'] == i ? Icons.close : Icons.radio_button_unchecked, color: done && st['lie_index'] == i ? VeoColors.pink : null),
          title: Text(statements[i]),
          trailing: !author && !done ? TextButton(onPressed: () => widget.onRespond({'guess': i}), child: const Text('That\'s the lie')) : null,
        ),
      if (done) Text(st['correct'] == true ? 'Correct guess!' : 'Fooled them!', style: const TextStyle(color: VeoColors.champagne, fontWeight: FontWeight.w700)),
      if (author && !done) const Text('Waiting for their guess…', style: TextStyle(color: VeoColors.muted)),
    ]);
  }

  Widget _bucket(Json st) {
    final items = (st['items'] as List).cast<Map>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Shared bucket list', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      for (var i = 0; i < items.length; i++)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: items[i]['done'] == true,
          onChanged: (_) => widget.onRespond({'done_index': i}),
          title: Text('${items[i]['text']}'),
        ),
      Row(children: [
        Expanded(child: TextField(controller: _item, maxLength: 120, decoration: const InputDecoration(hintText: 'Add something to do together', counterText: ''))),
        IconButton.filled(
          onPressed: () {
            final t = _item.text.trim();
            if (t.isEmpty) return;
            _item.clear();
            widget.onRespond({'item': t});
          },
          icon: const Icon(Icons.add),
        ),
      ]),
    ]);
  }
}
