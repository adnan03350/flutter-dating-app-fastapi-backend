import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart' show pretty, toast;

const genders = {
  'woman': 'Woman',
  'man': 'Man',
  'non_binary': 'Non-binary',
  'transgender': 'Transgender',
  'self_described': 'Self-described',
  'prefer_not_to_say': 'Prefer not to say',
};
const orientations = {
  'straight': 'Straight',
  'gay': 'Gay',
  'lesbian': 'Lesbian',
  'bisexual': 'Bisexual',
  'pansexual': 'Pansexual',
  'asexual': 'Asexual',
  'queer': 'Queer',
  'self_described': 'Self-described',
  'prefer_not_to_say': 'Prefer not to say',
};
const interestedIn = {'woman': 'Women', 'man': 'Men', 'non_binary': 'Non-binary people', 'everyone': 'Everyone'};
const intentions = {
  'serious_relationship': 'Serious relationship',
  'long_term_partner': 'Long-term partner',
  'casual_dating': 'Casual dating',
  'friendship': 'Friendship',
  'open_to_marriage': 'Open to marriage',
  'still_exploring': 'Still exploring',
};
const _intentionMeta = {
  'serious_relationship': ('Looking for something real', Icons.favorite),
  'long_term_partner': ('A life partner', Icons.all_inclusive),
  'casual_dating': ('Keep it light and fun', Icons.local_bar_outlined),
  'friendship': ('New friends first', Icons.people_outline),
  'open_to_marriage': ('Ready for forever', Icons.diamond_outlined),
  'still_exploring': ('Open to explore', Icons.explore_outlined),
};
const interestOptions = [
  'travel', 'hiking', 'cooking', 'music', 'fitness', 'reading', 'art', 'gaming', 'photography', 'movies',
  'dancing', 'yoga', 'coffee', 'pets', 'tech', 'fashion',
];
const valueOptions = ['honesty', 'kindness', 'ambition', 'family', 'adventure', 'humor', 'faith', 'growth'];
const _lifestyle = {
  'smoking': ['Never', 'Socially', 'Regularly'],
  'drinking': ['Never', 'Socially', 'Regularly'],
  'fitness': ['Rarely', 'Sometimes', 'Often', 'Daily'],
  'pets': ['None', 'Dog', 'Cat', 'Other'],
};
const _questions = [
  ('weekend', 'Your ideal weekend?', ['Adventure', 'Cozy at home', 'Out with friends', 'Something creative']),
  ('communication', 'How do you like to communicate?', ['Texting all day', 'Calls & voice notes', 'In person', 'A mix']),
  ('love_language', 'Love language?', ['Words', 'Quality time', 'Gifts', 'Acts of service', 'Touch']),
  ('energy', 'Your social energy?', ['Introvert', 'Ambivert', 'Extrovert']),
];

/// Everything the user has chosen so far. Serialised so the flow can resume after the app is closed.
class OnboardingDraft {
  int step = 0;
  Set<String> gender = {}, orient = {}, into = {}, interests = {}, values = {};
  String genderText = '', pronouns = '', bio = '';
  bool shareGender = false, shareOrient = false;
  String? intention;
  Map<String, String> answers = {}, lifestyle = {};

  Map<String, dynamic> toJson() => {
        'step': step, 'gender': gender.toList(), 'orient': orient.toList(), 'into': into.toList(),
        'interests': interests.toList(), 'values': values.toList(), 'genderText': genderText, 'pronouns': pronouns,
        'bio': bio, 'shareGender': shareGender, 'shareOrient': shareOrient, 'intention': intention,
        'answers': answers, 'lifestyle': lifestyle,
      };

  static OnboardingDraft fromJson(Map<String, dynamic> j) {
    Set<String> s(String k) => ((j[k] ?? const []) as List).cast<String>().toSet();
    return OnboardingDraft()
      ..step = (j['step'] ?? 0) as int
      ..gender = s('gender')
      ..orient = s('orient')
      ..into = s('into')
      ..interests = s('interests')
      ..values = s('values')
      ..genderText = (j['genderText'] ?? '') as String
      ..pronouns = (j['pronouns'] ?? '') as String
      ..bio = (j['bio'] ?? '') as String
      ..shareGender = j['shareGender'] == true
      ..shareOrient = j['shareOrient'] == true
      ..intention = j['intention'] as String?
      ..answers = Map<String, String>.from((j['answers'] ?? {}) as Map)
      ..lifestyle = Map<String, String>.from((j['lifestyle'] ?? {}) as Map);
  }
}

const onboardingSteps = 8;

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingState();
}

class _OnboardingState extends ConsumerState<OnboardingScreen> {
  OnboardingDraft _d = OnboardingDraft();
  final _genderText = TextEditingController();
  final _pronouns = TextEditingController();
  final _bio = TextEditingController();
  bool _busy = false;
  bool _forward = true;
  bool _uploading = false;
  List<Map> _media = [];

  String get _key => 'onboarding_draft_${(ref.read(authProvider).token ?? '').hashCode}';

  @override
  void initState() {
    super.initState();
    final raw = ref.read(prefsProvider).getString(_key);
    if (raw != null) {
      try {
        _d = OnboardingDraft.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {/* corrupt draft: start over */}
    }
    _genderText.text = _d.genderText;
    _pronouns.text = _d.pronouns;
    _bio.text = _d.bio;
    _loadMedia();
  }

  Future<void> _loadMedia() async {
    try {
      final me = Map<String, dynamic>.from(await ref.read(apiProvider).get('/me'));
      if (mounted) setState(() => _media = (me['media'] as List).cast<Map>());
    } on ApiException {/* offline: ignore */}
  }

  void _save() {
    _d.genderText = _genderText.text;
    _d.pronouns = _pronouns.text;
    _d.bio = _bio.text;
    ref.read(prefsProvider).setString(_key, jsonEncode(_d.toJson()));
  }

  void _update(VoidCallback f) {
    setState(f);
    _save();
  }

  bool get _canContinue => switch (_d.step) {
        2 => _d.into.isNotEmpty,
        3 => _d.intention != null,
        _ => true,
      };

  String? get _hint => switch (_d.step) {
        2 when _d.into.isEmpty => 'Choose at least one option to continue',
        3 when _d.intention == null => 'Pick what you\'re looking for to continue',
        _ => null,
      };

  void _go(int delta) {
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = delta > 0;
      _d.step = (_d.step + delta).clamp(0, onboardingSteps - 1);
    });
    _save();
  }

  Future<void> _next() async {
    if (_d.step < onboardingSteps - 1) return _go(1);
    await _finish();
  }

  Future<void> _addPhoto() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
    if (f == null) return;
    setState(() => _uploading = true);
    try {
      await ref.read(apiProvider).upload('/media/upload', await f.readAsBytes(), f.name, fields: {'purpose': 'profile'});
      await _loadMedia();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _finish() async {
    _save();
    setState(() => _busy = true);
    final api = ref.read(apiProvider);
    try {
      await api.patch('/me/identity', {
        'gender_identities': _d.gender.toList(),
        if (_d.genderText.trim().isNotEmpty) 'gender_self_described': _d.genderText.trim(),
        if (_d.pronouns.trim().isNotEmpty) 'pronouns': _d.pronouns.trim(),
        'orientations': _d.orient.toList(),
        'interested_in': _d.into.toList(),
        // Sensitive identity is private unless the user explicitly opts in.
        'visibility': {'gender': _d.shareGender ? 'public' : 'hidden', 'orientation': _d.shareOrient ? 'matches' : 'hidden', 'pronouns': _d.shareGender ? 'public' : 'hidden'},
      });
      await api.patch('/me/profile', {
        'relationship_intention': _d.intention,
        'interests': _d.interests.toList(),
        'lifestyle': _d.lifestyle,
        'bio': _d.bio.trim(),
        'personality': {'values': _d.values.toList()},
      });
      if (_d.answers.isNotEmpty) await api.put('/me/personality', {'answers': _d.answers});
      await api.post('/me/complete-onboarding');
      await ref.read(prefsProvider).remove(_key);
      ref.invalidate(meProvider);
      await ref.read(meProvider.future); // make sure the router sees onboarding_complete before navigating
      if (mounted) context.go('/home/discover');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _toggleChips(Map<String, String> options, Set<String> selected) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final e in options.entries) VeoChip(e.value, selected: selected.contains(e.key), onTap: () => _update(() => selected.contains(e.key) ? selected.remove(e.key) : selected.add(e.key)))],
      );

  Widget _stepBody(BuildContext context) {
    final name = ref.watch(meProvider).value?['profile']?['display_name'] as String?;
    switch (_d.step) {
      case 0:
        return _Step(
          key: const ValueKey(0),
          title: name == null ? 'How do you identify?' : 'Hi $name, how do you identify?',
          subtitle: 'Select all that apply. This is optional, and you decide who can see it.',
          child: Column(children: [
            for (final e in genders.entries) Padding(padding: const EdgeInsets.only(bottom: 10), child: SelectCard(title: e.value, selected: _d.gender.contains(e.key), icon: _genderIcon(e.key), onTap: () => _update(() => _d.gender.contains(e.key) ? _d.gender.remove(e.key) : _d.gender.add(e.key)))),
            AnimatedSize(duration: const Duration(milliseconds: 220), child: _d.gender.contains('self_described') ? Padding(padding: const EdgeInsets.only(bottom: 10), child: VeoTextField(controller: _genderText, label: 'In your own words', onChanged: (_) => _save())) : const SizedBox(width: double.infinity)),
            VeoTextField(controller: _pronouns, label: 'Pronouns (optional)', icon: Icons.badge_outlined, onChanged: (_) => _save()),
            const SizedBox(height: 6),
            SettingsSwitch(icon: Icons.visibility_outlined, title: 'Show gender & pronouns on my profile', subtitle: 'Off by default — only you can see them', value: _d.shareGender, onChanged: (v) => _update(() => _d.shareGender = v)),
          ]),
        );
      case 1:
        return _Step(
          key: const ValueKey(1),
          title: 'Your sexual orientation',
          subtitle: 'Optional. You can skip this — it is never shown without your consent.',
          child: Column(children: [
            _toggleChips(orientations, _d.orient),
            const SizedBox(height: 14),
            SettingsSwitch(icon: Icons.favorite_border, title: 'Show to my matches', subtitle: 'Off by default', value: _d.shareOrient, onChanged: (v) => _update(() => _d.shareOrient = v)),
          ]),
        );
      case 2:
        return _Step(
          key: const ValueKey(2),
          title: 'Who would you like to meet?',
          subtitle: 'You can choose more than one.',
          child: Column(children: [for (final e in interestedIn.entries) Padding(padding: const EdgeInsets.only(bottom: 10), child: SelectCard(title: e.value, selected: _d.into.contains(e.key), icon: Icons.people_outline, onTap: () => _update(() => _d.into.contains(e.key) ? _d.into.remove(e.key) : _d.into.add(e.key))))]),
        );
      case 3:
        return _Step(
          key: const ValueKey(3),
          title: 'What are you looking for?',
          subtitle: 'It helps us show people who want the same thing.',
          child: LayoutBuilder(builder: (_, box) {
            final cols = box.maxWidth > 340 ? 2 : 1;
            return GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: cols,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: cols == 2 ? 1.3 : 3.2,
              children: [for (final e in intentions.entries) SelectCard(compact: cols == 2, title: e.value, subtitle: cols == 1 ? _intentionMeta[e.key]!.$1 : null, icon: _intentionMeta[e.key]!.$2, selected: _d.intention == e.key, onTap: () => _update(() => _d.intention = e.key))],
            );
          }),
        );
      case 4:
        return _Step(
          key: const ValueKey(4),
          title: 'A little about your personality',
          subtitle: 'Tap to answer — skip any you like.',
          child: Column(children: [
            for (final q in _questions)
              Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(q.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [for (final o in q.$3) VeoChip(o, selected: _d.answers[q.$1] == o, onTap: () => _update(() => _d.answers[q.$1] == o ? _d.answers.remove(q.$1) : _d.answers[q.$1] = o))]),
                ]),
              ),
          ]),
        );
      case 5:
        return _Step(
          key: const ValueKey(5),
          title: 'Interests, values & lifestyle',
          subtitle: 'Pick up to 8 interests. Everything here is optional.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _Label('Interests'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final i in interestOptions)
                VeoChip(pretty(i), selected: _d.interests.contains(i), onTap: () => _update(() {
                      if (_d.interests.contains(i)) {
                        _d.interests.remove(i);
                      } else if (_d.interests.length < 8) {
                        _d.interests.add(i);
                      }
                    })),
            ]),
            const _Label('Values'),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final v in valueOptions) VeoChip(pretty(v), selected: _d.values.contains(v), onTap: () => _update(() => _d.values.contains(v) ? _d.values.remove(v) : _d.values.add(v)))]),
            for (final e in _lifestyle.entries) ...[
              _Label(pretty(e.key)),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final o in e.value) VeoChip(o, selected: _d.lifestyle[e.key] == o, onTap: () => _update(() => _d.lifestyle[e.key] == o ? _d.lifestyle.remove(e.key) : _d.lifestyle[e.key] = o))]),
            ],
          ]),
        );
      case 6:
        return _Step(
          key: const ValueKey(6),
          title: 'Add photos & a bio',
          subtitle: 'New photos are reviewed before others can see them. You can add more later.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LayoutBuilder(builder: (_, box) {
              final cols = box.maxWidth > 380 ? 3 : 2;
              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: cols,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.8,
                children: [
                  for (final m in _media)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Stack(fit: StackFit.expand, children: [
                        if (m['url'] != null && m['kind'] == 'photo') Image.network(mediaUrl(m['url'] as String), fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: VeoColors.surfaceHi)) else const ColoredBox(color: VeoColors.surfaceHi),
                        if (m['status'] != 'approved') const Positioned(left: 0, right: 0, bottom: 0, child: ColoredBox(color: Colors.black54, child: Padding(padding: EdgeInsets.all(3), child: Text('In review', textAlign: TextAlign.center, style: TextStyle(fontSize: 11))))),
                      ]),
                    ),
                  InkWell(
                    onTap: _uploading ? null : _addPhoto,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: VeoColors.pink.withValues(alpha: 0.6), width: 1.5)),
                      child: Center(child: _uploading ? const CircularProgressIndicator(strokeWidth: 2) : const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_a_photo_outlined, color: VeoColors.pink, size: 30), SizedBox(height: 6), Text('Add photo', style: TextStyle(fontSize: 12))])),
                    ),
                  ),
                ],
              );
            }),
            const SizedBox(height: 20),
            VeoTextField(controller: _bio, label: 'A short bio (optional)', maxLines: 4, maxLength: 600, onChanged: (_) => _save()),
          ]),
        );
      default:
        return _Step(
          key: const ValueKey(7),
          title: 'Your Chemistry Passport',
          subtitle: 'Built only from what you told us. Edit it any time from your profile.',
          child: _Passport(draft: _d),
        );
    }
  }

  IconData _genderIcon(String k) => switch (k) {
        'woman' => Icons.female,
        'man' => Icons.male,
        'non_binary' || 'transgender' => Icons.transgender,
        'self_described' => Icons.edit_outlined,
        _ => Icons.lock_outline,
      };

  @override
  Widget build(BuildContext context) {
    final skippable = const {0, 1, 4, 5, 6}.contains(_d.step);
    final dur = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 320);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _d.step > 0) _go(-1);
      },
      child: VeoPage(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          automaticallyImplyLeading: false,
          leading: _d.step == 0 ? null : IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back_rounded), onPressed: () => _go(-1)),
          titleSpacing: _d.step == 0 ? 20 : 0,
          title: StepProgress(step: _d.step, total: onboardingSteps),
          actions: [
            SizedBox(width: 64, child: skippable ? TextButton(onPressed: () => _go(1), child: const Text('Skip')) : Center(child: Text('${_d.step + 1}/$onboardingSteps', style: const TextStyle(color: VeoColors.muted, fontSize: 12)))),
          ],
        ),
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_hint != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_hint!, style: const TextStyle(color: VeoColors.muted, fontSize: 12.5))),
          Row(children: [
            if (_d.step > 0) ...[SizedBox(width: 104, child: VeoButton(label: 'Back', style: VeoButtonStyle.outline, onPressed: () => _go(-1))), const SizedBox(width: 12)],
            Expanded(child: VeoButton(label: _d.step == onboardingSteps - 1 ? 'Start discovering' : 'Continue', loading: _busy, onPressed: _canContinue ? _next : null)),
          ]),
        ]),
        child: AnimatedSwitcher(
          duration: dur,
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, anim) {
            final incoming = child.key == ValueKey(_d.step);
            final begin = Offset(incoming == _forward ? 0.12 : -0.12, 0);
            return FadeTransition(opacity: anim, child: SlideTransition(position: Tween(begin: begin, end: Offset.zero).animate(anim), child: child));
          },
          child: _stepBody(context),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final String title, subtitle;
  final Widget child;
  const _Step({super.key, required this.title, required this.subtitle, required this.child});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 4),
        Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.15)),
        const SizedBox(height: 8),
        Text(subtitle, style: const TextStyle(color: VeoColors.muted, height: 1.4)),
        const SizedBox(height: 22),
        child,
        const SizedBox(height: 8),
      ]);
}

class _Label extends StatelessWidget {
  final String t;
  const _Label(this.t);
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 22, bottom: 10), child: Text(t.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.3, fontSize: 12, fontWeight: FontWeight.w800)));
}

class _Passport extends StatelessWidget {
  final OnboardingDraft draft;
  const _Passport({required this.draft});
  @override
  Widget build(BuildContext context) {
    Widget section(String label, Iterable<String> items) => items.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.4, fontSize: 11.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final i in items) VeoChip(pretty(i), selected: true)]),
            ]),
          );
    final empty = draft.intention == null && draft.interests.isEmpty && draft.values.isEmpty && draft.answers.isEmpty && draft.lifestyle.isEmpty;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), gradient: const LinearGradient(colors: [Color(0xFF2A1740), Color(0xFF191420)], begin: Alignment.topLeft, end: Alignment.bottomRight), border: Border.all(color: VeoColors.champagne.withValues(alpha: 0.35)), boxShadow: [BoxShadow(color: VeoColors.pink.withValues(alpha: 0.15), blurRadius: 30)]),
      child: empty
          ? const Text('Your passport fills in as you add details. You can continue now and complete it later.', style: TextStyle(color: VeoColors.muted, height: 1.4))
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [Icon(Icons.badge_outlined, color: VeoColors.champagne), SizedBox(width: 8), Text('Chemistry Passport', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17))]),
              const SizedBox(height: 18),
              section('Looking for', [?draft.intention]),
              section('Interests', draft.interests),
              section('Values', draft.values),
              section('Lifestyle', draft.lifestyle.entries.map((e) => '${e.key}: ${e.value}')),
              section('You said', draft.answers.values),
            ]),
    );
  }
}
