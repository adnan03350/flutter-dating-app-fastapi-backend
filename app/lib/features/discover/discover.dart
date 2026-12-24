import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/demo.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart' show StateView, toast, pretty;
import '../onboarding/onboarding.dart' show interestOptions;
import 'deck.dart';
import 'visuals.dart';

export '../../core/demo.dart' show Json;

// ---------------------------------------------------------------- filters
class DiscoverFilters {
  final RangeValues age;
  final Set<String> intentions;
  final Set<String> interests;
  final double maxKm;
  const DiscoverFilters({this.age = const RangeValues(18, 60), this.intentions = const {}, this.interests = const {}, this.maxKm = 50});

  bool get active => intentions.isNotEmpty || interests.isNotEmpty || age.start > 18 || age.end < 60;

  DemoFilters toDemo({bool distance = false}) => DemoFilters(ageMin: age.start.round(), ageMax: age.end.round(), intentions: intentions, interests: interests, maxKm: distance ? maxKm : null);

  Map<String, dynamic> toQuery() => {
        'age_min': age.start.round(),
        'age_max': age.end.round(),
        if (intentions.isNotEmpty) 'intentions': intentions.toList(),
        if (interests.isNotEmpty) 'interests': interests.toList(),
      };
}

class DiscoverFiltersNotifier extends Notifier<DiscoverFilters> {
  @override
  DiscoverFilters build() => const DiscoverFilters();
  void set(DiscoverFilters f) => state = f;
}

final discoverFiltersProvider = NotifierProvider<DiscoverFiltersNotifier, DiscoverFilters>(DiscoverFiltersNotifier.new);

class DiscoverData {
  final List<Json> real;
  final List<Json> demo;
  const DiscoverData(this.real, this.demo);
  List<Json> get all => [...real, ...demo];
}

/// Real people come only from the backend. Demo people (only when DEMO_MODE) are appended and always flagged.
final discoverDataProvider = FutureProvider.autoDispose<DiscoverData>((ref) async {
  final f = ref.watch(discoverFiltersProvider);
  final api = ref.read(apiProvider);
  final r = await api.get('/discover/feed', q: f.toQuery());
  final real = (r['items'] as List).cast<Json>();
  var demo = const <Json>[];
  if (demoMode) {
    final all = await ref.watch(demoProfilesProvider.future);
    demo = buildDemoCards(all, MyDeclared.fromMe(await ref.watch(meProvider.future)), filters: f.toDemo());
  }
  return DiscoverData(real, demo);
});

Future<void> showFilterSheet(BuildContext context, {required DiscoverFilters initial, required ValueChanged<DiscoverFilters> onApply, bool distance = false}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: VeoColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _FilterSheet(initial: initial, onApply: onApply, distance: distance),
  );
}

class _FilterSheet extends StatefulWidget {
  final DiscoverFilters initial;
  final ValueChanged<DiscoverFilters> onApply;
  final bool distance;
  const _FilterSheet({required this.initial, required this.onApply, required this.distance});
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late RangeValues age = widget.initial.age;
  late double km = widget.initial.maxKm;
  late Set<String> intents = {...widget.initial.intentions};
  late Set<String> interests = {...widget.initial.interests};

  static const intentLabels = {'serious_relationship': 'Serious', 'long_term_partner': 'Long-term', 'casual_dating': 'Casual', 'friendship': 'Friendship', 'open_to_marriage': 'Marriage', 'still_exploring': 'Exploring'};

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('Filters', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() {
                  age = const RangeValues(18, 60);
                  km = 50;
                  intents.clear();
                  interests.clear();
                }),
                child: const Text('Reset'),
              ),
            ]),
            const SizedBox(height: 8),
            Text('Age ${age.start.round()}–${age.end.round()}', style: const TextStyle(fontWeight: FontWeight.w700)),
            RangeSlider(values: age, min: 18, max: 80, divisions: 62, onChanged: (v) => setState(() => age = v)),
            if (widget.distance) ...[
              Text('Distance up to ${km.round()} km', style: const TextStyle(fontWeight: FontWeight.w700)),
              Slider(value: km, min: 3, max: 100, divisions: 97, onChanged: (v) => setState(() => km = v)),
            ],
            const SizedBox(height: 8),
            const Text('Looking for', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final e in intentLabels.entries) VeoChip(e.value, selected: intents.contains(e.key), onTap: () => setState(() => intents.contains(e.key) ? intents.remove(e.key) : intents.add(e.key)))]),
            const SizedBox(height: 16),
            const Text('Interests', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final i in interestOptions) VeoChip(pretty(i), selected: interests.contains(i), onTap: () => setState(() => interests.contains(i) ? interests.remove(i) : interests.add(i)))]),
            const SizedBox(height: 22),
            VeoButton(
              label: 'Show results',
              onPressed: () {
                widget.onApply(DiscoverFilters(age: age, intentions: intents, interests: interests, maxKm: km));
                Navigator.pop(context);
              },
            ),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- actions
/// Shared actions for every profile surface. Demo profiles (negative ids) never reach the backend.
class ProfileActions {
  final WidgetRef ref;
  final BuildContext context;
  ProfileActions(this.ref, this.context);

  bool _demoGuard(int id, [String what = 'This']) {
    if (id >= 0) return false;
    toast(context, '$what is a fictional demo profile — nothing was sent and no one was notified.');
    return true;
  }

  Future<bool?> like(int id) async {
    if (_demoGuard(id, 'Liking')) return null;
    try {
      final r = await ref.read(apiProvider).post('/swipe', {'target_id': id, 'action': 'like'});
      HapticFeedback.mediumImpact();
      if (r['matched'] == true && context.mounted) await showDialog(context: context, builder: (_) => const _MatchDialog());
      return r['matched'] as bool?;
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
      return null;
    }
  }

  Future<void> pass(int id) async {
    if (id < 0) return; // passing a demo card is purely local
    try {
      await ref.read(apiProvider).post('/swipe', {'target_id': id, 'action': 'pass'});
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  Future<String?> follow(int id) async {
    if (_demoGuard(id, 'Following')) return null;
    try {
      final r = await ref.read(apiProvider).post('/follow/$id');
      if (context.mounted) toast(context, r['status'] == 'pending' ? 'Follow request sent' : 'Following');
      return r['status'] as String?;
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
      return null;
    }
  }

  Future<void> messageRequest(int id) async {
    if (_demoGuard(id, 'Messaging')) return;
    final c = TextEditingController();
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: VeoColors.surface,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.viewInsetsOf(ctx).bottom + 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Send a message request', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('They\'ll choose whether to accept before chatting opens.', textAlign: TextAlign.center, style: TextStyle(color: VeoColors.muted)),
          const SizedBox(height: 16),
          VeoTextField(controller: c, label: 'Say something genuine…', maxLines: 3, maxLength: 500),
          const SizedBox(height: 12),
          VeoButton(label: 'Send request', onPressed: () => Navigator.pop(ctx, c.text.trim())),
        ]),
      ),
    );
    if (text == null || text.isEmpty) return;
    try {
      await ref.read(apiProvider).post('/message-requests/$id', {'message': text});
      if (context.mounted) toast(context, 'Request sent');
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  Future<void> reportOrBlock(int id) async {
    if (_demoGuard(id, 'Reporting')) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: VeoColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Report'), onTap: () => Navigator.pop(ctx, 'report')),
          ListTile(leading: const Icon(Icons.block), title: const Text('Block'), onTap: () => Navigator.pop(ctx, 'block')),
        ]),
      ),
    );
    try {
      if (choice == 'block') {
        await ref.read(apiProvider).post('/block/$id');
        if (context.mounted) toast(context, 'Blocked');
      } else if (choice == 'report') {
        await ref.read(apiProvider).post('/report/$id', {'reason': 'inappropriate'});
        if (context.mounted) toast(context, 'Thanks — our team will review this report');
      }
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }
}

class _MatchDialog extends StatelessWidget {
  const _MatchDialog();
  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.transparent,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 500),
          curve: Curves.elasticOut,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(gradient: VeoColors.brand, borderRadius: BorderRadius.circular(32)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.favorite, size: 64, color: Colors.white),
              const SizedBox(height: 12),
              const Text('It\'s a match!', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Colors.white)),
              const SizedBox(height: 8),
              const Text('You can now chat from the Chats tab.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 20),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: VeoColors.pink), onPressed: () => Navigator.pop(context), child: const Text('Keep exploring')),
            ]),
          ),
        ),
      );
}

/// Opens the full-screen profile details page.
void showProfileSheet(BuildContext context, WidgetRef ref, Json card) => context.push('/profile', extra: card);

// ---------------------------------------------------------------- screen
class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});
  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverState();
}

class _DiscoverState extends ConsumerState<DiscoverScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filters = ref.watch(discoverFiltersProvider);
    return VeoBackground(
      glow: 0.7,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Discover', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 24)),
          actions: [
            IconButton(tooltip: 'Mystery Connections', icon: const Icon(Icons.visibility_off_outlined), onPressed: () => context.push('/mystery')),
            IconButton(tooltip: 'Notifications', icon: const Icon(Icons.notifications_none), onPressed: () => context.push('/notifications')),
            IconButton(
              tooltip: 'Filters',
              icon: Badge(isLabelVisible: filters.active, smallSize: 8, child: const Icon(Icons.tune)),
              onPressed: () => showFilterSheet(context, initial: filters, onApply: (f) => ref.read(discoverFiltersProvider.notifier).set(f)),
            ),
          ],
          bottom: TabBar(controller: _tabs, indicatorColor: VeoColors.pink, labelColor: VeoColors.pink, tabs: const [Tab(text: 'Swipe'), Tab(text: 'Browse'), Tab(text: 'Orbit')]),
        ),
        body: Column(children: [
          if (demoMode) const DemoBanner('DEMO MODE — fictional profiles are mixed in below real people and clearly labelled. Likes and messages to them are disabled.'),
          Expanded(child: TabBarView(controller: _tabs, children: const [_SwipeTab(), _BrowseTab(), _OrbitTab()])),
        ]),
      ),
    );
  }
}

class DemoBanner extends StatelessWidget {
  final String text;
  const DemoBanner(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: const Color(0xFFFFC107).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFFFC107).withValues(alpha: 0.6))),
        child: Row(children: [const DemoBadge(small: true), const SizedBox(width: 10), Expanded(child: Text(text, style: const TextStyle(fontSize: 11.5, height: 1.3)))]),
      );
}

Widget _empty(WidgetRef ref, {bool filtered = false}) => StateView(
      icon: Icons.explore_outlined,
      title: filtered ? 'No one matches these filters' : 'No one new right now',
      message: 'We only show real people who fit both your preferences. Check back soon or widen your filters.',
      action: OutlinedButton(onPressed: () => ref.invalidate(discoverDataProvider), child: const Text('Refresh')),
    );

class _SwipeTab extends ConsumerStatefulWidget {
  const _SwipeTab();
  @override
  ConsumerState<_SwipeTab> createState() => _SwipeTabState();
}

class _SwipeTabState extends ConsumerState<_SwipeTab> {
  final _deck = SwipeDeckController();

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(discoverDataProvider);
    final actions = ProfileActions(ref, context);
    return data.when(
      loading: () => const Padding(padding: EdgeInsets.all(20), child: Skeleton(height: double.infinity, radius: 30)),
      error: (e, _) => StateView(icon: Icons.cloud_off_rounded, title: 'Couldn\'t load profiles', message: '$e', action: OutlinedButton(onPressed: () => ref.invalidate(discoverDataProvider), child: const Text('Try again'))),
      data: (d) {
        final cards = d.all;
        return Column(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: SwipeDeck(
                    cards: cards,
                    controller: _deck,
                    emptyBuilder: (_) => _empty(ref, filtered: ref.read(discoverFiltersProvider).active),
                    onOpen: (c) => showProfileSheet(context, ref, c),
                    onSwipe: (c, dir) async {
                      final id = c['id'] as int;
                      if (dir == SwipeDir.like) {
                        await actions.like(id);
                      } else {
                        await actions.pass(id);
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
          if (cards.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: DeckActions(
                onPass: () => _deck.swipe(SwipeDir.pass),
                onLike: () => _deck.swipe(SwipeDir.like),
                onInfo: () {
                  final i = _deck.index;
                  if (i < cards.length) showProfileSheet(context, ref, cards[i]);
                },
              ),
            ),
        ]);
      },
    );
  }
}

class _BrowseTab extends ConsumerWidget {
  const _BrowseTab();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(discoverDataProvider);
    final actions = ProfileActions(ref, context);
    return data.when(
      loading: () => GridView.count(crossAxisCount: 2, padding: const EdgeInsets.all(12), mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.74, physics: const NeverScrollableScrollPhysics(), children: [for (var i = 0; i < 6; i++) const Skeleton(radius: 22, height: 200)]),
      error: (e, _) => StateView(icon: Icons.cloud_off_rounded, title: 'Couldn\'t load profiles', message: '$e', action: OutlinedButton(onPressed: () => ref.invalidate(discoverDataProvider), child: const Text('Try again'))),
      data: (d) {
        if (d.all.isEmpty) return _empty(ref, filtered: ref.read(discoverFiltersProvider).active);
        Widget grid(List<Json> items) => SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 240, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.74),
                delegate: SliverChildBuilderDelegate(
                  (_, i) => ProfileTile(
                    card: items[i],
                    onTap: () => showProfileSheet(context, ref, items[i]),
                    onLike: () async {
                      await actions.like(items[i]['id'] as int);
                      ref.invalidate(discoverDataProvider);
                    },
                  ),
                  childCount: items.length,
                ),
              ),
            );
        Widget header(String t, {bool demo = false}) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                child: Row(children: [if (demo) const Padding(padding: EdgeInsets.only(right: 8), child: DemoBadge(small: true)), Expanded(child: Text(t, style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.2, fontSize: 12, fontWeight: FontWeight.w800)))]),
              ),
            );
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(discoverDataProvider),
          child: CustomScrollView(slivers: [
            if (d.real.isNotEmpty) ...[header('PEOPLE FOR YOU'), grid(d.real)],
            if (d.real.isEmpty && d.demo.isNotEmpty) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: Text('No real members match yet — showing fictional demo profiles so you can preview the experience.', style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13)))),
            if (d.demo.isNotEmpty) ...[header('FICTIONAL DEMO PROFILES (NOT REAL PEOPLE)', demo: true), grid(d.demo)],
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        );
      },
    );
  }
}

/// Large photo card for lists (Nearby list, Concierge). Real users get working actions; demo users are inert.
class ProfileCard extends ConsumerWidget {
  final Json profile;
  final VoidCallback? onChanged;
  final bool showActions;
  const ProfileCard({super.key, required this.profile, this.onChanged, this.showActions = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = profile;
    final actions = ProfileActions(ref, context);
    final id = p['id'] as int;
    final comp = p['compatibility'] as Map?;
    final reasons = ((comp?['reasons'] ?? const []) as List).cast<String>();
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showProfileSheet(context, ref, p),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 1.25,
            child: Stack(fit: StackFit.expand, children: [
              ProfileImage(p),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xCC000000)], stops: [0.5, 1]))),
              if (isDemo(p)) const Positioned(left: 12, top: 12, child: DemoBadge()),
              if (((comp?['score'] as int?) ?? 0) > 0) Positioned(right: 12, top: 12, child: Container(padding: const EdgeInsets.all(5), decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle), child: CompatRing(score: comp!['score'] as int, size: 46))),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [Flexible(child: Text('${p['display_name']}, ${p['age']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))), if (p['verified'] == true) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.verified, size: 20, color: Color(0xFF4DA3FF)))]),
                  if (locationLine(p).isNotEmpty) Text(locationLine(p), style: const TextStyle(color: Colors.white70)),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (p['relationship_intention'] != null) Text(pretty(p['relationship_intention'] as String), style: const TextStyle(color: VeoColors.champagne, fontWeight: FontWeight.w700)),
              if ((p['interests'] as List).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: [for (final i in (p['interests'] as List).take(5)) VeoChip(pretty('$i'))])),
              if (reasons.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [const Icon(Icons.check, size: 16, color: VeoColors.pink), const SizedBox(width: 6), Expanded(child: Text(reasons.first, style: const TextStyle(fontSize: 13, color: VeoColors.muted)))])),
              if (showActions) ...[
                const SizedBox(height: 12),
                Row(children: [
                  IconButton.filledTonal(tooltip: 'Pass', onPressed: () async { await actions.pass(id); onChanged?.call(); }, icon: const Icon(Icons.close)),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(tooltip: 'Follow', onPressed: () async { await actions.follow(id); onChanged?.call(); }, icon: const Icon(Icons.person_add_alt_1_outlined)),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(tooltip: 'Message request', onPressed: () => actions.messageRequest(id), icon: const Icon(Icons.mail_outline)),
                  const Spacer(),
                  FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VeoColors.pink), onPressed: () async { await actions.like(id); onChanged?.call(); }, icon: const Icon(Icons.favorite), label: const Text('Like')),
                ]),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- orbit
/// Chemistry Orbit: you at the centre, people on rings in the server's explained ranking order.
/// Drag to spin, tap a person to preview. No scores are invented client-side.
class _OrbitTab extends ConsumerStatefulWidget {
  const _OrbitTab();
  @override
  ConsumerState<_OrbitTab> createState() => _OrbitState();
}

class _OrbitState extends ConsumerState<_OrbitTab> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 120))..repeat();
  double _manual = 0;
  Json? _selected;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context) && _spin.isAnimating) _spin.stop();
    final data = ref.watch(discoverDataProvider);
    final me = ref.watch(meProvider).value;
    return data.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => StateView(icon: Icons.cloud_off_rounded, title: 'Couldn\'t load your orbit', message: '$e', action: OutlinedButton(onPressed: () => ref.invalidate(discoverDataProvider), child: const Text('Try again'))),
      data: (d) {
        final nodes = d.all.take(18).toList();
        if (nodes.isEmpty) return const StateView(icon: Icons.blur_circular, title: 'Your orbit is empty', message: 'When people who fit your preferences join, they\'ll appear around you.');
        final selected = _selected != null && nodes.any((n) => n['id'] == _selected!['id']) ? _selected : null;
        return Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (_, box) {
              final size = math.min(box.maxWidth, box.maxHeight);
              final c = Offset(box.maxWidth / 2, box.maxHeight / 2);
              return GestureDetector(
                onPanUpdate: (u) => setState(() => _manual += u.delta.dx / size * 3),
                child: AnimatedBuilder(
                  animation: _spin,
                  builder: (_, _) {
                    final t = _spin.value * 2 * math.pi + _manual;
                    return Stack(children: [
                      CustomPaint(size: Size(box.maxWidth, box.maxHeight), painter: _RingPainter(size)),
                      Positioned(left: c.dx - 38, top: c.dy - 38, child: _Core(name: me?['profile']?['display_name'] ?? 'You')),
                      for (var i = 0; i < nodes.length; i++)
                        () {
                          // Rings hold 4 / 6 / 8 people, evenly spaced; radii derive from the available size so
                          // nothing ever leaves the screen.
                          final slot = _ringSlot(i);
                          final ring = slot.$1, idx = slot.$2, cap = _ringCaps[ring];
                          final maxR = size / 2 - 38;
                          final r = maxR * _ringFractions[ring];
                          final angle = (idx / cap) * 2 * math.pi + ring * 0.6 + t * (ring.isOdd ? -1 : 1) / (ring + 1.5);
                          final p = c + Offset(math.cos(angle), math.sin(angle)) * r;
                          final isSel = selected != null && selected['id'] == nodes[i]['id'];
                          final s = isSel ? 66.0 : 50.0;
                          return Positioned(
                            left: p.dx - s / 2,
                            top: p.dy - s / 2,
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _selected = nodes[i]);
                              },
                              child: AnimatedContainer(duration: const Duration(milliseconds: 200), width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: isSel ? [BoxShadow(color: VeoColors.pink.withValues(alpha: 0.6), blurRadius: 18)] : null), child: PhotoAvatar(nodes[i], size: s)),
                            ),
                          );
                        }(),
                    ]);
                  },
                ),
              );
            }),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: selected == null
                ? const Padding(key: ValueKey('hint'), padding: EdgeInsets.all(18), child: Text('Drag to spin · tap someone to preview', style: TextStyle(color: VeoColors.muted)))
                : OrbitPreview(key: ValueKey(selected['id']), card: selected, onOpen: () => showProfileSheet(context, ref, selected)),
          ),
        ]);
      },
    );
  }
}

const _ringCaps = [4, 6, 8];
const _ringFractions = [0.36, 0.67, 0.97];

/// Maps the i-th ranked person to (ring, position in ring).
(int, int) _ringSlot(int i) {
  var remaining = i;
  for (var ring = 0; ring < _ringCaps.length; ring++) {
    if (remaining < _ringCaps[ring]) return (ring, remaining);
    remaining -= _ringCaps[ring];
  }
  return (_ringCaps.length - 1, remaining);
}

class OrbitPreview extends StatelessWidget {
  final Json card;
  final VoidCallback onOpen;
  const OrbitPreview({super.key, required this.card, required this.onOpen});
  @override
  Widget build(BuildContext context) {
    final comp = card['compatibility'] as Map?;
    final reasons = ((comp?['reasons'] ?? const []) as List).cast<String>();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: VeoColors.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: VeoColors.pink.withValues(alpha: 0.3))),
      child: Row(children: [
        PhotoAvatar(card, size: 56),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [Flexible(child: Text('${card['display_name']}, ${card['age']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))), if (isDemo(card)) const Padding(padding: EdgeInsets.only(left: 6), child: DemoBadge(small: true))]),
            Text(reasons.isEmpty ? 'No shared signals yet' : reasons.first, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: VeoColors.muted, fontSize: 12.5)),
          ]),
        ),
        if (((comp?['score'] as int?) ?? 0) > 0) Padding(padding: const EdgeInsets.only(right: 8), child: CompatRing(score: comp!['score'] as int, size: 44)),
        IconButton.filled(style: IconButton.styleFrom(backgroundColor: VeoColors.pink), tooltip: 'Open profile', onPressed: onOpen, icon: const Icon(Icons.arrow_forward_rounded)),
      ]),
    );
  }
}

class _Core extends StatelessWidget {
  final String name;
  const _Core({required this.name});
  @override
  Widget build(BuildContext context) => Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: VeoColors.brand, boxShadow: [BoxShadow(color: VeoColors.pink.withValues(alpha: 0.5), blurRadius: 28, spreadRadius: 2)]),
        alignment: Alignment.center,
        child: Text(name.isEmpty ? 'Y' : name[0].toUpperCase(), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
      );
}

class _RingPainter extends CustomPainter {
  final double size;
  _RingPainter(this.size);
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var ring = 1; ring <= 3; ring++) {
      p.color = VeoColors.violet.withValues(alpha: 0.32 - ring * 0.06);
      canvas.drawCircle(Offset(s.width / 2, s.height / 2), (size / 2 - 38) * _ringFractions[ring - 1], p);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.size != size;
}
