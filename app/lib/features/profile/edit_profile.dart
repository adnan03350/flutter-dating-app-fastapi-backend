import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../onboarding/onboarding.dart';

typedef Json = Map<String, dynamic>;

const lifestyleOptions = {
  'smoking': ['Never', 'Socially', 'Regularly'],
  'drinking': ['Never', 'Socially', 'Regularly'],
  'fitness': ['Rarely', 'Sometimes', 'Often', 'Daily'],
  'pets': ['None', 'Dog', 'Cat', 'Other'],
  'children': ['Don\'t want', 'Want someday', 'Have & want more', 'Have'],
};
const promptQuestions = [
  'A perfect first date is…',
  'I\'m weirdly good at…',
  'The way to my heart is…',
  'Two truths and a lie…',
  'My simple pleasures…',
];

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});
  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileState();
}

class _EditProfileState extends ConsumerState<EditProfileScreen> {
  Json? _me;
  bool _saving = false;
  bool _busyMedia = false;

  final _name = TextEditingController();
  final _bio = TextEditingController();
  final _job = TextEditingController();
  final _education = TextEditingController();
  final _height = TextEditingController();
  final _genderText = TextEditingController();
  final _pronouns = TextEditingController();
  final Set<String> _interests = {};
  final Set<String> _values = {};
  final Set<String> _gender = {};
  final Set<String> _orient = {};
  final Set<String> _into = {};
  final Map<String, String> _lifestyle = {};
  final List<Json> _prompts = [];
  String? _intention;
  RangeValues _age = const RangeValues(18, 60);
  double _km = 50;
  final Map<String, String> _vis = {'gender': 'hidden', 'orientation': 'hidden', 'pronouns': 'hidden'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = Map<String, dynamic>.from(await ref.read(apiProvider).get('/me'));
    final p = me['profile'] as Json, i = me['identity'] as Json;
    setState(() {
      _me = me;
      _name.text = p['display_name'] ?? '';
      _bio.text = p['bio'] ?? '';
      _job.text = p['occupation'] ?? '';
      _education.text = p['education'] ?? '';
      _height.text = '${p['height_cm'] ?? ''}';
      _intention = p['relationship_intention'] as String?;
      _interests..clear()..addAll(((p['interests'] ?? []) as List).cast<String>());
      _values..clear()..addAll((((p['personality'] ?? {})['values'] ?? []) as List).cast<String>());
      _lifestyle..clear()..addAll(Map<String, String>.from((p['lifestyle'] ?? {}) as Map));
      _prompts..clear()..addAll(((p['prompts'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
      _gender..clear()..addAll(((i['gender_identities'] ?? []) as List).cast<String>());
      _orient..clear()..addAll(((i['orientations'] ?? []) as List).cast<String>());
      _into..clear()..addAll(((i['interested_in'] ?? []) as List).cast<String>());
      _genderText.text = i['gender_self_described'] ?? '';
      _pronouns.text = i['pronouns'] ?? '';
      _age = RangeValues((i['age_min'] ?? 18).toDouble(), (i['age_max'] ?? 60).toDouble().clamp(19, 99));
      _km = (i['max_distance_km'] ?? 50).toDouble().clamp(1, 200);
      _vis.addAll(Map<String, String>.from((p['visibility'] ?? {}) as Map));
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final api = ref.read(apiProvider);
    try {
      await api.patch('/me/profile', {
        'display_name': _name.text.trim(),
        'bio': _bio.text.trim(),
        if (_job.text.trim().isNotEmpty) 'occupation': _job.text.trim(),
        if (_education.text.trim().isNotEmpty) 'education': _education.text.trim(),
        if (int.tryParse(_height.text) != null) 'height_cm': int.parse(_height.text),
        'relationship_intention': _intention,
        'interests': _interests.toList(),
        'lifestyle': _lifestyle,
        'prompts': [for (final p in _prompts) if ((p['answer'] as String).trim().isNotEmpty) {'question': p['question'], 'answer': p['answer']}],
        'personality': {...(((_me!['profile'] as Json)['personality'] ?? {}) as Map).cast<String, dynamic>(), 'values': _values.toList()},
      });
      await api.patch('/me/identity', {
        'gender_identities': _gender.toList(),
        'gender_self_described': _genderText.text.trim().isEmpty ? null : _genderText.text.trim(),
        'pronouns': _pronouns.text.trim().isEmpty ? null : _pronouns.text.trim(),
        'orientations': _orient.toList(),
        'interested_in': _into.toList(),
        'age_min': _age.start.round(),
        'age_max': _age.end.round(),
        'max_distance_km': _km.round(),
        'visibility': _vis,
      });
      ref.invalidate(meProvider);
      if (mounted) {
        toast(context, 'Profile saved');
        Navigator.of(context).maybePop();
      }
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addMedia() async {
    final picker = ImagePicker();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Photo from gallery'), onTap: () => Navigator.pop(ctx, 'photo')),
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(ctx, 'camera')),
          ListTile(leading: const Icon(Icons.videocam_outlined), title: const Text('Video from gallery'), onTap: () => Navigator.pop(ctx, 'video')),
        ]),
      ),
    );
    if (choice == null) return;
    final XFile? f = switch (choice) {
      'photo' => await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85),
      'camera' => await picker.pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 85),
      _ => await picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 30)),
    };
    if (f == null) return;
    setState(() => _busyMedia = true);
    try {
      await ref.read(apiProvider).upload('/media/upload', await f.readAsBytes(), f.name, fields: {'purpose': 'profile'});
      await _load();
      if (mounted) toast(context, 'Uploaded — new media appears to others after a quick review');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busyMedia = false);
    }
  }

  Future<void> _deleteMedia(int id) async {
    await ref.read(apiProvider).delete('/me/media/$id');
    await _load();
  }

  Future<void> _move(int index, int delta) async {
    final media = ((_me!['media'] as List).cast<Json>());
    final to = index + delta;
    if (to < 0 || to >= media.length) return;
    final ids = [for (final m in media) m['id'] as int];
    ids.insert(to, ids.removeAt(index));
    await ref.read(apiProvider).put('/me/media/order', {'ids': ids});
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_me == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final media = (_me!['media'] as List).cast<Json>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit profile'),
        actions: [TextButton(onPressed: _saving ? null : _save, child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
        _Section('Photos & videos', subtitle: 'Up to 12. The first one is your cover. New uploads are reviewed before others can see them.'),
        SizedBox(
          height: 128,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (var i = 0; i < media.length; i++) _MediaTile(media: media[i], index: i, onDelete: () => _deleteMedia(media[i]['id'] as int), onMove: (d) => _move(i, d)),
            _AddTile(busy: _busyMedia, onTap: media.length >= 12 ? null : _addMedia),
          ]),
        ),
        _Section('Basics'),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Display name'), maxLength: 60),
        const SizedBox(height: 4),
        TextField(controller: _bio, decoration: const InputDecoration(labelText: 'Bio'), maxLines: 4, maxLength: 600),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: _job, decoration: const InputDecoration(labelText: 'Occupation'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _education, decoration: const InputDecoration(labelText: 'Education'))),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _height, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Height (cm)')),
        _Section('Looking for'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in intentions.entries) ChoiceChip(label: Text(e.value), selected: _intention == e.key, onSelected: (_) => setState(() => _intention = e.key)),
        ]),
        _Section('Prompts', subtitle: 'Easy conversation starters.'),
        for (var i = 0; i < 3; i++) _PromptEditor(index: i, prompts: _prompts, onChanged: () => setState(() {})),
        _Section('Interests'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in interestOptions) FilterChip(label: Text(pretty(i)), selected: _interests.contains(i), onSelected: (v) => setState(() => v ? _interests.add(i) : _interests.remove(i))),
        ]),
        _Section('Values'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final v in valueOptions) FilterChip(label: Text(pretty(v)), selected: _values.contains(v), onSelected: (s) => setState(() => s ? _values.add(v) : _values.remove(v))),
        ]),
        _Section('Lifestyle'),
        for (final e in lifestyleOptions.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pretty(e.key), style: const TextStyle(color: VeoColors.muted)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [for (final o in e.value) ChoiceChip(label: Text(o), selected: _lifestyle[e.key] == o, onSelected: (s) => setState(() => s ? _lifestyle[e.key] = o : _lifestyle.remove(e.key)))]),
            ]),
          ),
        _Section('Identity', subtitle: 'Optional. You decide who sees each item.'),
        _VisibleSet(title: 'Gender', options: genders, selected: _gender, visibility: _vis['gender']!, onVis: (v) => setState(() => _vis['gender'] = v), onChanged: (s) => setState(() => _gender..clear()..addAll(s))),
        if (_gender.contains('self_described')) TextField(controller: _genderText, decoration: const InputDecoration(labelText: 'In your own words')),
        const SizedBox(height: 12),
        _VisibleSet(title: 'Sexual orientation', options: orientations, selected: _orient, visibility: _vis['orientation']!, onVis: (v) => setState(() => _vis['orientation'] = v), onChanged: (s) => setState(() => _orient..clear()..addAll(s))),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(controller: _pronouns, decoration: const InputDecoration(labelText: 'Pronouns'))),
          const SizedBox(width: 12),
          _VisPicker(value: _vis['pronouns']!, onChanged: (v) => setState(() => _vis['pronouns'] = v)),
        ]),
        _Section('Who you\'d like to meet'),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final e in interestedIn.entries) FilterChip(label: Text(e.value), selected: _into.contains(e.key), onSelected: (s) => setState(() => s ? _into.add(e.key) : _into.remove(e.key)))]),
        const SizedBox(height: 12),
        Text('Age ${_age.start.round()}–${_age.end.round()}', style: const TextStyle(fontWeight: FontWeight.w700)),
        RangeSlider(values: _age, min: 18, max: 99, divisions: 81, onChanged: (v) => setState(() => _age = v)),
        Text('Up to ${_km.round()} km away', style: const TextStyle(fontWeight: FontWeight.w700)),
        Slider(value: _km, min: 1, max: 200, divisions: 199, onChanged: (v) => setState(() => _km = v)),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? subtitle;
  const _Section(this.title, {this.subtitle});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.4, fontSize: 12, fontWeight: FontWeight.w800)),
          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle!, style: const TextStyle(color: VeoColors.muted, fontSize: 13))),
        ]),
      );
}

class _MediaTile extends StatelessWidget {
  final Json media;
  final int index;
  final VoidCallback onDelete;
  final ValueChanged<int> onMove;
  const _MediaTile({required this.media, required this.index, required this.onDelete, required this.onMove});

  @override
  Widget build(BuildContext context) {
    final pending = media['status'] != 'approved';
    return Container(
      width: 100,
      margin: const EdgeInsets.only(right: 10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: VeoColors.surfaceHi),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        if (media['kind'] == 'photo' && media['url'] != null)
          Image.network(mediaUrl(media['url'] as String), fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))
        else
          const Center(child: Icon(Icons.play_circle_outline, size: 36)),
        if (index == 0) const Positioned(left: 6, top: 6, child: Chip(label: Text('Cover', style: TextStyle(fontSize: 10)), visualDensity: VisualDensity.compact)),
        if (pending) Positioned(left: 0, right: 0, bottom: 0, child: Container(color: Colors.black54, padding: const EdgeInsets.all(2), child: Text(media['status'] == 'rejected' ? 'Rejected' : 'In review', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)))),
        Positioned(right: 0, top: 0, child: IconButton(visualDensity: VisualDensity.compact, tooltip: 'Delete', icon: const Icon(Icons.close, size: 18), onPressed: onDelete)),
        Positioned(left: 0, bottom: pending ? 20 : 0, child: Row(children: [
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'Move earlier', icon: const Icon(Icons.chevron_left, size: 20), onPressed: () => onMove(-1)),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'Move later', icon: const Icon(Icons.chevron_right, size: 20), onPressed: () => onMove(1)),
        ])),
      ]),
    );
  }
}

class _AddTile extends StatelessWidget {
  final bool busy;
  final VoidCallback? onTap;
  const _AddTile({required this.busy, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 100,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: VeoColors.pink.withValues(alpha: 0.6), width: 1.5)),
          child: Center(child: busy ? const CircularProgressIndicator(strokeWidth: 2) : const Icon(Icons.add_a_photo_outlined, color: VeoColors.pink, size: 30)),
        ),
      );
}

class _PromptEditor extends StatefulWidget {
  final int index;
  final List<Json> prompts;
  final VoidCallback onChanged;
  const _PromptEditor({required this.index, required this.prompts, required this.onChanged});
  @override
  State<_PromptEditor> createState() => _PromptEditorState();
}

class _PromptEditorState extends State<_PromptEditor> {
  late final TextEditingController _c;
  late String _q;

  @override
  void initState() {
    super.initState();
    final existing = widget.index < widget.prompts.length ? widget.prompts[widget.index] : null;
    _q = existing?['question'] as String? ?? promptQuestions[widget.index];
    _c = TextEditingController(text: existing?['answer'] as String? ?? '');
  }

  void _sync() {
    while (widget.prompts.length <= widget.index) {
      widget.prompts.add({'question': promptQuestions[widget.prompts.length], 'answer': ''});
    }
    widget.prompts[widget.index] = {'question': _q, 'answer': _c.text};
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButtonFormField<String>(
            initialValue: _q,
            isExpanded: true,
            items: [for (final q in promptQuestions) DropdownMenuItem(value: q, child: Text(q, overflow: TextOverflow.ellipsis))],
            onChanged: (v) {
              _q = v!;
              _sync();
            },
          ),
          const SizedBox(height: 6),
          TextField(controller: _c, maxLength: 200, onChanged: (_) => _sync(), decoration: const InputDecoration(hintText: 'Your answer')),
        ]),
      );
}

class _VisPicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _VisPicker({required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => DropdownButton<String>(
        value: value,
        underline: const SizedBox.shrink(),
        items: const [
          DropdownMenuItem(value: 'hidden', child: Row(children: [Icon(Icons.lock_outline, size: 16), SizedBox(width: 6), Text('Only me')])),
          DropdownMenuItem(value: 'matches', child: Row(children: [Icon(Icons.favorite_border, size: 16), SizedBox(width: 6), Text('Matches')])),
          DropdownMenuItem(value: 'public', child: Row(children: [Icon(Icons.public, size: 16), SizedBox(width: 6), Text('Everyone')])),
        ],
        onChanged: (v) => onChanged(v!),
      );
}

class _VisibleSet extends StatelessWidget {
  final String title;
  final Map<String, String> options;
  final Set<String> selected;
  final String visibility;
  final ValueChanged<String> onVis;
  final ValueChanged<Set<String>> onChanged;
  const _VisibleSet({required this.title, required this.options, required this.selected, required this.visibility, required this.onVis, required this.onChanged});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const Spacer(),
          const Text('Visible to ', style: TextStyle(color: VeoColors.muted, fontSize: 12)),
          _VisPicker(value: visibility, onChanged: onVis),
        ]),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in options.entries)
            FilterChip(label: Text(e.value), selected: selected.contains(e.key), onSelected: (s) {
              final n = {...selected};
              s ? n.add(e.key) : n.remove(e.key);
              onChanged(n);
            }),
        ]),
      ]);
}
