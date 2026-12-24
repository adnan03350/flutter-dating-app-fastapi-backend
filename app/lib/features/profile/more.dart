import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

typedef Json = Map<String, dynamic>;

// ---------------------------------------------------------------- Notifications
final notificationsProvider = FutureProvider.autoDispose<List<Json>>((ref) async => ((await ref.read(apiProvider).get('/notifications')) as List).cast<Json>());

String _describe(Json n) {
  final d = (n['data'] as Map?) ?? {};
  return switch (n['kind']) {
    'match' => 'It\'s a match! Say hello.',
    'like' => 'Someone liked you',
    'follow' => 'Someone started following you',
    'follow_request' => 'You have a new follow request',
    'follow_approved' => 'Your follow request was approved',
    'message' => 'New message',
    'message_request' => 'New message request',
    'request_accepted' => 'Your message request was accepted',
    'mystery_invite' => 'A mystery connection is curious about you',
    'mystery_match' => 'You and a mystery connection are both curious',
    'mystery_revealed' => 'A mystery connection was revealed',
    'story_reaction' => 'Someone reacted to your story',
    'moment_like' => 'Someone liked your moment',
    'moment_comment' => 'New comment on your moment',
    'experience' => 'They started ${pretty('${d['experience'] ?? 'an activity'}')}',
    'date_plan' => 'New date plan proposed',
    'date_plan_accepted' => 'Your date plan was accepted',
    'date_plan_declined' => 'Your date plan was declined',
    'verification' => d['approved'] == true ? 'You\'re verified!' : 'Verification wasn\'t approved — you can try again',
    _ => pretty('${n['kind']}'),
  };
}

IconData _icon(String k) => switch (k) {
      'match' || 'mystery_match' => Icons.favorite,
      'like' => Icons.favorite_border,
      'message' || 'message_request' || 'request_accepted' => Icons.chat_bubble_outline,
      'follow' || 'follow_request' || 'follow_approved' => Icons.person_add_alt_1_outlined,
      'verification' => Icons.verified_outlined,
      _ => Icons.notifications_none,
    };

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications'), actions: [
        TextButton(
          onPressed: () async {
            await ref.read(apiProvider).post('/notifications/read-all');
            ref.invalidate(notificationsProvider);
          },
          child: const Text('Mark all read'),
        ),
        IconButton(tooltip: 'Settings', icon: const Icon(Icons.tune), onPressed: () => context.push('/notification-prefs')),
      ]),
      body: items.ui(retry: () => ref.invalidate(notificationsProvider), (list) => list.isEmpty
          ? const StateView(icon: Icons.notifications_off_outlined, title: 'Nothing new', message: 'Matches, messages and requests will show up here.')
          : ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final n = list[i];
                final unread = n['read'] != true;
                return Dismissible(
                  key: ValueKey(n['id']),
                  background: Container(color: VeoColors.pink.withValues(alpha: 0.4)),
                  onDismissed: (_) => ref.read(apiProvider).delete('/notifications/${n['id']}'),
                  child: ListTile(
                    leading: CircleAvatar(backgroundColor: unread ? VeoColors.pink.withValues(alpha: 0.2) : VeoColors.surfaceHi, child: Icon(_icon(n['kind'] as String), color: unread ? VeoColors.pink : VeoColors.muted)),
                    title: Text(_describe(n), style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w400)),
                    subtitle: Text(_ago(DateTime.parse(n['created_at'] as String)), style: const TextStyle(color: VeoColors.muted, fontSize: 12)),
                    onTap: () async {
                      await ref.read(apiProvider).post('/notifications/${n['id']}/read');
                      ref.invalidate(notificationsProvider);
                    },
                  ),
                );
              },
            )),
    );
  }
}

String _ago(DateTime t) {
  final d = DateTime.now().toUtc().difference(t.toUtc());
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes}m ago';
  if (d.inDays < 1) return '${d.inHours}h ago';
  return '${d.inDays}d ago';
}

class NotificationPrefsScreen extends ConsumerStatefulWidget {
  const NotificationPrefsScreen({super.key});
  @override
  ConsumerState<NotificationPrefsScreen> createState() => _PrefsState();
}

class _PrefsState extends ConsumerState<NotificationPrefsScreen> {
  Map<String, dynamic>? _prefs;
  static const labels = {
    'messages': 'Messages',
    'matches': 'New matches',
    'likes': 'Likes',
    'follows': 'Follows & requests',
    'message_requests': 'Message requests',
    'mystery': 'Mystery Connections',
    'marketing': 'Tips & offers',
  };

  @override
  void initState() {
    super.initState();
    ref.read(apiProvider).get('/me/notification-prefs').then((v) => mounted ? setState(() => _prefs = Map<String, dynamic>.from(v)) : null);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Notification settings')),
        body: _prefs == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                for (final e in labels.entries)
                  SwitchListTile(
                    title: Text(e.value),
                    value: _prefs![e.key] == true,
                    onChanged: (v) async {
                      setState(() => _prefs![e.key] = v);
                      try {
                        await ref.read(apiProvider).put('/me/notification-prefs', {e.key: v});
                      } on ApiException catch (err) {
                        setState(() => _prefs![e.key] = !v);
                        if (context.mounted) toast(context, err.message);
                      }
                    },
                  ),
                const Padding(padding: EdgeInsets.all(16), child: Text('Push delivery on your device needs notification permission and is enabled once push credentials are configured by the app owner.', style: TextStyle(color: VeoColors.muted, fontSize: 12))),
              ]),
      );
}

// ---------------------------------------------------------------- Verification
class VerificationScreen extends ConsumerStatefulWidget {
  const VerificationScreen({super.key});
  @override
  ConsumerState<VerificationScreen> createState() => _VerificationState();
}

class _VerificationState extends ConsumerState<VerificationScreen> {
  Json? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = Map<String, dynamic>.from(await ref.read(apiProvider).get('/me/verification'));
    if (mounted) setState(() => _status = s);
  }

  Future<void> _selfie() async {
    final f = await ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 1280, imageQuality: 85);
    if (f == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).upload('/me/verification', await f.readAsBytes(), f.name);
      await _load();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('Verify your profile')),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(24), children: [
              Icon(s['verified'] == true ? Icons.verified : Icons.verified_outlined, size: 84, color: VeoColors.violet),
              const SizedBox(height: 16),
              Text(s['verified'] == true ? 'You\'re verified' : 'Earn your verified badge', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 12),
              const Text('Take a quick selfie. A member of our team compares it with your profile photos. Your selfie is stored privately, is never shown to other members, and is deleted if you delete your account.', textAlign: TextAlign.center, style: TextStyle(color: VeoColors.muted, height: 1.4)),
              const SizedBox(height: 28),
              if (s['verified'] != true && s['status'] == 'pending') const Center(child: Chip(avatar: Icon(Icons.hourglass_top, size: 16), label: Text('Under review'))),
              if (s['verified'] != true && s['status'] == 'rejected') Padding(padding: const EdgeInsets.only(bottom: 16), child: Text('Not approved${(s['note'] as String).isEmpty ? '' : ': ${s['note']}'}. You can try again.', textAlign: TextAlign.center, style: const TextStyle(color: VeoColors.pink))),
              if (s['verified'] != true && s['status'] != 'pending') GradientButton(label: 'Take a selfie', loading: _busy, onPressed: _selfie),
            ]),
    );
  }
}

// ---------------------------------------------------------------- Blocked users
class BlockedScreen extends ConsumerStatefulWidget {
  const BlockedScreen({super.key});
  @override
  ConsumerState<BlockedScreen> createState() => _BlockedState();
}

class _BlockedState extends ConsumerState<BlockedScreen> {
  List<Json>? _items;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = ((await ref.read(apiProvider).get('/blocks')) as List).cast<Json>();
    if (mounted) setState(() => _items = r);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Blocked people')),
        body: _items == null
            ? const Center(child: CircularProgressIndicator())
            : _items!.isEmpty
                ? const StateView(icon: Icons.block, title: 'No one blocked', message: 'People you block can\'t see or contact you.')
                : ListView(children: [
                    for (final b in _items!)
                      ListTile(
                        leading: VeoAvatar(b['display_name'] as String),
                        title: Text(b['display_name'] as String),
                        trailing: TextButton(
                          onPressed: () async {
                            await ref.read(apiProvider).delete('/block/${b['user_id']}');
                            await _load();
                          },
                          child: const Text('Unblock'),
                        ),
                      ),
                  ]),
      );
}

// ---------------------------------------------------------------- Travel mode
class TravelScreen extends ConsumerStatefulWidget {
  const TravelScreen({super.key});
  @override
  ConsumerState<TravelScreen> createState() => _TravelState();
}

class _TravelState extends ConsumerState<TravelScreen> {
  static const cities = {
    'London': (51.5074, -0.1278),
    'New York': (40.7128, -74.0060),
    'Paris': (48.8566, 2.3522),
    'Dubai': (25.2048, 55.2708),
    'Istanbul': (41.0082, 28.9784),
    'Karachi': (24.8607, 67.0011),
    'Lahore': (31.5204, 74.3587),
    'Toronto': (43.6532, -79.3832),
    'Sydney': (-33.8688, 151.2093),
  };
  String? _busy;

  Future<void> _go(String city) async {
    final c = cities[city]!;
    setState(() => _busy = city);
    try {
      await ref.read(apiProvider).put('/me/travel', {'lat': c.$1, 'lng': c.$2});
      if (mounted) toast(context, 'Travel Mode on — you\'re discoverable around $city');
    } on ApiException catch (e) {
      if (!mounted) return;
      toast(context, e.message);
      if (e.status == 402) context.push('/premium');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Travel Mode')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Heading somewhere? Pick a city to meet people there before you arrive. You still appear only as an approximate area, never your exact location. Requires Nearby to be on.', style: TextStyle(color: VeoColors.muted, height: 1.4)),
          const SizedBox(height: 16),
          for (final city in cities.keys)
            Card(child: ListTile(leading: const Icon(Icons.flight_takeoff, color: VeoColors.violet), title: Text(city), trailing: _busy == city ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right), onTap: () => _go(city))),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.my_location),
            label: const Text('Back to my location'),
            onPressed: () async {
              await ref.read(apiProvider).delete('/me/travel');
              try {
                final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low));
                await ref.read(apiProvider).put('/me/location', {'lat': p.latitude, 'lng': p.longitude});
              } catch (_) {}
              if (context.mounted) toast(context, 'Travel Mode off');
            },
          ),
        ]),
      );
}

// ---------------------------------------------------------------- Insights & AI optimizer
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});
  @override
  ConsumerState<InsightsScreen> createState() => _InsightsState();
}

class _InsightsState extends ConsumerState<InsightsScreen> {
  Json? _ins;
  Json? _opt;
  String? _optLocked;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = ref.read(apiProvider);
    final ins = Map<String, dynamic>.from(await api.get('/me/chemistry-insights'));
    Json? opt;
    String? locked;
    try {
      opt = Map<String, dynamic>.from(await api.get('/me/profile-optimizer'));
    } on ApiException catch (e) {
      if (e.status == 402) locked = e.message;
    }
    if (mounted) {
      setState(() {
        _ins = ins;
        _opt = opt;
        _optLocked = locked;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ins = _ins;
    if (ins == null) return Scaffold(appBar: AppBar(title: const Text('Insights')), body: const Center(child: CircularProgressIndicator()));
    final reach = (ins['interest_reach'] as Map?)?.cast<String, dynamic>();
    return Scaffold(
      appBar: AppBar(title: const Text('Chemistry insights')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (ins['level'] == 'basic') _Locked('Enhanced insights show how many people share each of your interests.', 'VEO Plus', () => context.push('/premium')),
        if (reach != null) ...[
          _Head('Your interests, in numbers'),
          Text('Among ${ins['pool_size']} people who fit your preferences:', style: const TextStyle(color: VeoColors.muted)),
          const SizedBox(height: 8),
          for (final e in reach.entries) _Bar(label: pretty(e.key), value: e.value as int, max: (ins['pool_size'] as int).clamp(1, 1 << 30)),
          if (reach.isEmpty) const Text('Add interests to your profile to see this.'),
          _Head('What people are looking for'),
          for (final e in (ins['intention_breakdown'] as Map).entries) _Bar(label: pretty('${e.key}'), value: e.value as int, max: (ins['pool_size'] as int).clamp(1, 1 << 30)),
        ],
        if (ins['level'] == 'advanced') ...[
          _Head('Last 7 days'),
          Row(children: [Expanded(child: _Num('Likes received', '${ins['likes_received_7d']}')), const SizedBox(width: 12), Expanded(child: _Num('New matches', '${ins['matches_7d']}'))]),
        ] else if (ins['level'] == 'enhanced')
          Padding(padding: const EdgeInsets.only(top: 16), child: _Locked('Advanced insights add your weekly likes and matches.', 'VEO Gold', () => context.push('/premium'))),
        _Head('Profile coach'),
        if (_optLocked != null) _Locked('Personalised tips to strengthen your profile.', 'VEO Gold', () => context.push('/premium')),
        if (_opt != null) ...[
          Text('Based on: ${_opt!['method']}', style: const TextStyle(color: VeoColors.muted, fontSize: 12)),
          const SizedBox(height: 8),
          for (final t in (_opt!['tips'] as List).cast<Json>())
            Card(child: ListTile(leading: Icon(Icons.lightbulb_outline, color: t['impact'] == 'high' ? VeoColors.pink : VeoColors.champagne), title: Text(pretty(t['area'] as String)), subtitle: Text(t['suggestion'] as String))),
          if ((_opt!['tips'] as List).isEmpty) const Text('Your profile looks complete. Nice work!'),
        ],
      ]),
    );
  }
}

class _Head extends StatelessWidget {
  final String t;
  const _Head(this.t);
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 24, bottom: 8), child: Text(t.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.4, fontSize: 12, fontWeight: FontWeight.w800)));
}

class _Bar extends StatelessWidget {
  final String label;
  final int value, max;
  const _Bar({required this.label, required this.value, required this.max});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Text(label), const Spacer(), Text('$value', style: const TextStyle(fontWeight: FontWeight.w700))]),
          const SizedBox(height: 4),
          ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: value / max, minHeight: 8, color: VeoColors.pink, backgroundColor: VeoColors.surfaceHi)),
        ]),
      );
}

class _Num extends StatelessWidget {
  final String label, value;
  const _Num(this.label, this.value);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), color: VeoColors.surface),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)), Text(label, style: const TextStyle(color: VeoColors.muted))]),
      );
}

class _Locked extends StatelessWidget {
  final String text, plan;
  final VoidCallback onTap;
  const _Locked(this.text, this.plan, this.onTap);
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: VeoColors.champagne.withValues(alpha: 0.5))),
          child: Row(children: [const Icon(Icons.lock_outline, color: VeoColors.champagne), const SizedBox(width: 12), Expanded(child: Text('$text\nIncluded with $plan.'))]),
        ),
      );
}
