import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/demo.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart' show pretty;
import '../discover/discover.dart' show ProfileActions;
import '../discover/visuals.dart';

const _weights = {'intention': 35, 'interests': 35, 'values': 15, 'lifestyle': 15};
const _signalLabels = {'intention': 'Relationship goals', 'interests': 'Shared interests', 'values': 'Shared values', 'lifestyle': 'Lifestyle'};

/// Full-screen profile page. Real people: live actions through the backend. Demo people: clearly marked, inert.
class ProfileDetailScreen extends ConsumerStatefulWidget {
  final Json card;
  const ProfileDetailScreen({super.key, required this.card});
  @override
  ConsumerState<ProfileDetailScreen> createState() => _ProfileDetailState();
}

class _ProfileDetailState extends ConsumerState<ProfileDetailScreen> {
  late Json _card = widget.card;
  final _page = PageController();
  int _photo = 0;
  String? _follow;

  bool get _demo => isDemo(_card);

  @override
  void initState() {
    super.initState();
    _follow = _card['follow_status'] as String?;
    if (!_demo) _refresh();
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final fresh = Map<String, dynamic>.from(await ref.read(apiProvider).get('/profiles/${_card['id']}'));
      if (mounted) {
        setState(() {
          _card = {..._card, ...fresh};
          _follow = fresh['follow_status'] as String?;
        });
      }
    } on ApiException {
      // keep showing the card we already have
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _card;
    final id = c['id'] as int;
    final actions = ProfileActions(ref, context);
    final size = MediaQuery.sizeOf(context);
    final photoH = (size.height * 0.55).clamp(300.0, size.width * 1.35);
    final count = photoSources(c).length;
    final comp = (c['compatibility'] as Map?) ?? const {};
    final reasons = ((comp['reasons'] ?? const []) as List).cast<String>();
    final signals = Map<String, dynamic>.from((comp['signals'] ?? const {}) as Map);
    final lifestyle = Map<String, dynamic>.from((c['lifestyle'] ?? const {}) as Map);
    final values = ((c['values'] ?? const []) as List).cast<String>();
    final personality = Map<String, dynamic>.from((c['personality'] ?? const {}) as Map);
    final prompts = ((c['prompts'] ?? const []) as List).cast<Map>();
    final bio = (c['bio'] as String?) ?? '';

    return Scaffold(
      backgroundColor: VeoColors.bg,
      body: Stack(children: [
        ListView(padding: EdgeInsets.only(bottom: 110 + MediaQuery.paddingOf(context).bottom), children: [
          SizedBox(
            height: photoH,
            child: Stack(fit: StackFit.expand, children: [
              PageView.builder(controller: _page, itemCount: count == 0 ? 1 : count, onPageChanged: (i) => setState(() => _photo = i), itemBuilder: (_, i) => ProfileImage(c, index: i)),
              const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Colors.transparent, Colors.transparent, VeoColors.bg], stops: [0, 0.25, 0.75, 1])))),
              if (count > 1)
                Positioned(top: MediaQuery.paddingOf(context).top + 8, left: 64, right: 64, child: Row(children: [for (var i = 0; i < count; i++) Expanded(child: Container(height: 3.5, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: i == _photo ? Colors.white : Colors.white30)))])),
              if (count > 1) Positioned(bottom: 16, right: 16, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)), child: Text('${_photo + 1}/$count', style: const TextStyle(fontSize: 12)))),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: Layout.maxContentWidth),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (_demo) const Padding(padding: EdgeInsets.only(bottom: 14), child: _DemoNotice()),
                  Row(children: [
                    Flexible(child: Text('${c['display_name']}, ${c['age']}', style: Theme.of(context).textTheme.headlineMedium, maxLines: 2, overflow: TextOverflow.ellipsis)),
                    if (c['verified'] == true) const Padding(padding: EdgeInsets.only(left: 8), child: Tooltip(message: 'Verified by VEO staff', child: Icon(Icons.verified, color: Color(0xFF4DA3FF), size: 26))),
                  ]),
                  if (locationLine(c).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [const Icon(Icons.place_outlined, size: 17, color: VeoColors.muted), const SizedBox(width: 4), Flexible(child: Text(locationLine(c), style: const TextStyle(color: VeoColors.muted)))])),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (c['relationship_intention'] != null) VeoChip(pretty(c['relationship_intention'] as String), selected: true, icon: Icons.favorite),
                    if (c['pronouns'] != null) VeoChip('${c['pronouns']}'),
                    for (final g in ((c['gender_identities'] ?? const []) as List)) VeoChip(pretty('$g')),
                    for (final o in ((c['orientations'] ?? const []) as List)) VeoChip(pretty('$o')),
                  ]),
                  if (bio.isNotEmpty) ...[const _H('About'), Text(bio, style: const TextStyle(fontSize: 16, height: 1.5))],
                  for (final p in prompts) ...[
                    const SizedBox(height: 16),
                    Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: VeoColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${p['question']}', style: const TextStyle(color: VeoColors.champagne, fontSize: 12.5, fontWeight: FontWeight.w700)), const SizedBox(height: 6), Text('${p['answer']}', style: const TextStyle(fontSize: 16))])),
                  ],
                  if (((c['interests'] ?? const []) as List).isNotEmpty) ...[const _H('Interests'), Wrap(spacing: 8, runSpacing: 8, children: [for (final i in c['interests'] as List) VeoChip(pretty('$i'))])],
                  if (lifestyle.isNotEmpty) ...[const _H('Lifestyle'), Wrap(spacing: 8, runSpacing: 8, children: [for (final e in lifestyle.entries) VeoChip('${pretty(e.key)}: ${e.value}')])],
                  if (values.isNotEmpty || personality.isNotEmpty) ...[
                    const _H('Chemistry Passport'),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: const LinearGradient(colors: [Color(0xFF2A1740), Color(0xFF191420)]), border: Border.all(color: VeoColors.champagne.withValues(alpha: 0.35))),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (values.isNotEmpty) ...[const Text('VALUES', style: TextStyle(color: VeoColors.champagne, fontSize: 11, letterSpacing: 1.3, fontWeight: FontWeight.w800)), const SizedBox(height: 8), Wrap(spacing: 8, runSpacing: 8, children: [for (final v in values) VeoChip(pretty(v))])],
                        for (final e in personality.entries.where((e) => e.value is String)) Padding(padding: const EdgeInsets.only(top: 12), child: Text('${pretty(e.key)}: ${e.value}')),
                      ]),
                    ),
                  ],
                  const _H('Why you might click'),
                  _CompatPanel(score: (comp['score'] as int?) ?? 0, reasons: reasons, signals: signals),
                  if (_demo) const Padding(padding: EdgeInsets.only(top: 18), child: _DemoNotice(compact: true)),
                ]),
              ),
            ),
          ),
        ]),
        // Scrim so scrolling content never collides with the status bar / back button.
        Positioned(top: 0, left: 0, right: 0, height: MediaQuery.paddingOf(context).top + 64, child: const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xE60B0911), Color(0x000B0911)]))))),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 6,
          left: 8,
          right: 8,
          child: Row(children: [
            _RoundButton(icon: Icons.arrow_back_rounded, tip: 'Back', onTap: () => Navigator.of(context).maybePop()),
            const Spacer(),
            if (_demo) const DemoBadge(),
            const SizedBox(width: 8),
            _RoundButton(icon: Icons.more_horiz, tip: 'Report or block', onTap: () => actions.reportOrBlock(id)),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VeoColors.bg.withValues(alpha: 0), VeoColors.bg, VeoColors.bg], stops: const [0, 0.4, 1])),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: Layout.maxContentWidth),
                    child: Row(children: [
                      _CircleAction(icon: Icons.close_rounded, color: const Color(0xFFFF6B6B), tip: 'Pass', onTap: () async {
                        await actions.pass(id);
                        if (context.mounted) Navigator.of(context).maybePop();
                      }),
                      const SizedBox(width: 10),
                      _CircleAction(icon: _follow == null ? Icons.person_add_alt_1_outlined : Icons.how_to_reg, color: VeoColors.violet, tip: _follow == 'pending' ? 'Request sent' : (_follow == null ? 'Follow' : 'Following'), onTap: () async {
                        final s = await actions.follow(id);
                        if (s != null && mounted) setState(() => _follow = s);
                      }),
                      const SizedBox(width: 10),
                      _CircleAction(icon: Icons.mail_outline, color: VeoColors.champagne, tip: 'Message request', onTap: () => actions.messageRequest(id)),
                      const SizedBox(width: 14),
                      Expanded(child: VeoButton(label: 'Like', icon: Icons.favorite, onPressed: () => actions.like(id))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _H extends StatelessWidget {
  final String t;
  const _H(this.t);
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 26, bottom: 10), child: Text(t.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.4, fontSize: 12, fontWeight: FontWeight.w800)));
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _RoundButton({required this.icon, required this.tip, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(message: tip, child: Material(color: Colors.black45, shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 44, height: 44, child: Icon(icon)))));
}

class _CircleAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tip;
  final VoidCallback onTap;
  const _CircleAction({required this.icon, required this.color, required this.tip, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(message: tip, child: Material(color: VeoColors.surface, shape: CircleBorder(side: BorderSide(color: color.withValues(alpha: 0.7), width: 1.4)), child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 54, height: 54, child: Icon(icon, color: color)))));
}

class _DemoNotice extends StatelessWidget {
  final bool compact;
  const _DemoNotice({this.compact = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFFFC107).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFFFC107).withValues(alpha: 0.5))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.science_outlined, color: Color(0xFFFFC107), size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(compact ? 'Fictional demo profile for development. Likes, follows and messages are disabled.' : 'This is a fictional, AI-generated demo profile — not a real person. Interactions are disabled.', style: const TextStyle(fontSize: 12.5, height: 1.4))),
        ]),
      );
}

/// Transparent explanation: the same four declared-data signals the backend uses, with their weights.
class _CompatPanel extends StatelessWidget {
  final int score;
  final List<String> reasons;
  final Map<String, dynamic> signals;
  const _CompatPanel({required this.score, required this.reasons, required this.signals});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: VeoColors.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CompatRing(score: score, size: 64),
            const SizedBox(width: 16),
            Expanded(child: Text(score == 0 ? 'No shared signals yet. Add more to your profile to see why you might click.' : 'Based only on what you both declared — not a prediction.', style: const TextStyle(color: VeoColors.muted, height: 1.4))),
          ]),
          if (reasons.isNotEmpty) ...[const SizedBox(height: 14), for (final r in reasons) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.auto_awesome, size: 16, color: VeoColors.champagne), const SizedBox(width: 10), Expanded(child: Text(r))]))],
          const SizedBox(height: 10),
          for (final e in _weights.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(width: 130, child: Text(_signalLabels[e.key]!, style: const TextStyle(fontSize: 12.5, color: VeoColors.muted))),
                Expanded(child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: ((signals[e.key] as num?) ?? 0) / e.value), duration: const Duration(milliseconds: 700), curve: Curves.easeOutCubic, builder: (_, v, _) => ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: v, minHeight: 7, color: VeoColors.pink, backgroundColor: Colors.white12)))),
                SizedBox(width: 56, child: Text('${(signals[e.key] as num?) ?? 0}/${e.value}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
              ]),
            ),
        ]),
      );
}
