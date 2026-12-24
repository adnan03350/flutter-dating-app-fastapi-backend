import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../discover/discover.dart' show Json, showProfileSheet;

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile'), actions: [
        IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: () => context.push('/settings')),
      ]),
      body: me.ui(retry: () => ref.invalidate(meProvider), (m) {
        final p = m['profile'] as Json;
        final tier = m['tier'] as String;
        return ListView(padding: const EdgeInsets.all(20), children: [
          Center(child: VeoAvatar(p['display_name'] as String, size: 104)),
          const SizedBox(height: 12),
          Center(child: Text('${p['display_name']}, ${m['age']}', style: Theme.of(context).textTheme.headlineMedium)),
          Center(child: Text(tier == 'free' ? 'Free plan' : 'VEO ${pretty(tier)}', style: const TextStyle(color: VeoColors.champagne))),
          const SizedBox(height: 20),
          if (tier == 'free')
            InkWell(
              onTap: () => context.push('/premium'),
              child: Ink(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(gradient: VeoColors.gold, borderRadius: BorderRadius.circular(22)),
                child: const Row(children: [
                  Icon(Icons.workspace_premium, color: VeoColors.bg, size: 32),
                  SizedBox(width: 12),
                  Expanded(child: Text('See plans', style: TextStyle(color: VeoColors.bg, fontWeight: FontWeight.w800, fontSize: 17))),
                  Icon(Icons.chevron_right, color: VeoColors.bg),
                ]),
              ),
            ),
          const SizedBox(height: 16),
          _PassportCard(),
          _Menu(Icons.edit_outlined, 'Edit profile', 'Photos, prompts, identity, preferences', () => context.push('/edit-profile')),
          _Menu(Icons.verified_outlined, (p['verified'] == true) ? 'Verified' : 'Get verified', 'Selfie check, reviewed privately', () => context.push('/verify')),
          _Menu(Icons.visibility_outlined, 'Preview my profile', null, () => showProfileSheet(context, ref, {'id': m['id'], 'display_name': p['display_name'], 'age': m['age'], 'bio': p['bio'], 'interests': p['interests'] ?? []})),
          _Menu(Icons.rocket_launch_outlined, 'Boost my profile', 'Be shown first for 30 minutes', () async {
            try {
              final r = await ref.read(apiProvider).post('/me/boost');
              if (context.mounted) toast(context, 'Boost active (${r['source'] == 'plan' ? 'from your plan' : 'from your wallet'})');
            } on ApiException catch (e) {
              if (!context.mounted) return;
              toast(context, e.message);
              if (e.status == 402) context.push('/premium');
            }
          }),
          _Menu(Icons.analytics_outlined, 'Chemistry insights & profile coach', null, () => context.push('/insights')),
          _Menu(Icons.visibility_off_outlined, 'Mystery Connections', 'Personality first, photos later', () => context.push('/mystery')),
          _Menu(Icons.flight_takeoff, 'Travel Mode', 'Meet people before you arrive', () => context.push('/travel')),
          _Menu(Icons.people_outline, 'Followers & following', null, () => context.push('/follows')),
          _Menu(Icons.favorite_border, 'Who liked you', null, () => context.push('/likes')),
          _Menu(Icons.auto_awesome, 'AI Concierge', 'Describe who you want to meet', () => context.push('/concierge')),
        ]);
      }),
    );
  }
}

class _Menu extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  const _Menu(this.icon, this.title, this.subtitle, this.onTap);
  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: VeoColors.surfaceHi, borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: VeoColors.pink, size: 22)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: VeoColors.muted, fontSize: 12)),
        trailing: const Icon(Icons.chevron_right, color: VeoColors.muted),
        onTap: onTap,
      );
}

class _PassportCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder(
      future: ref.read(apiProvider).get('/me/chemistry-passport'),
      builder: (_, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final d = snap.data as Json;
        final s = d['sections'] as Json;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: VeoColors.champagne.withValues(alpha: 0.4))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.badge_outlined, color: VeoColors.champagne),
              const SizedBox(width: 8),
              const Text('Chemistry Passport', style: TextStyle(fontWeight: FontWeight.w800)),
              const Spacer(),
              Text('${d['completeness_pct']}% complete', style: const TextStyle(color: VeoColors.muted, fontSize: 12)),
            ]),
            const SizedBox(height: 10),
            if (s.isEmpty) const Text('Add interests and answers to build yours.', style: TextStyle(color: VeoColors.muted)),
            if (s['interests'] != null) Wrap(spacing: 6, runSpacing: 6, children: [for (final i in s['interests'] as List) Chip(label: Text(pretty('$i')), visualDensity: VisualDensity.compact)]),
          ]),
        );
      },
    );
  }
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiProvider);
    final me = ref.watch(meProvider).value;
    final prof = me?['profile'] as Json?;
    Future<void> patch(Map<String, dynamic> body) async {
      try {
        await api.patch('/me/profile', body);
        ref.invalidate(meProvider);
      } on ApiException catch (e) {
        if (context.mounted) toast(context, e.message);
      }
    }

    return VeoPage(
      appBar: AppBar(title: const Text('Privacy & settings'), backgroundColor: Colors.transparent),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (prof != null)
          SettingsGroup(title: 'Privacy', children: [
            SettingsSwitch(icon: Icons.explore_outlined, title: 'Show me in Discover', value: prof['discoverable'] == true, onChanged: (v) => patch({'discoverable': v})),
            SettingsSwitch(icon: Icons.lock_outline, title: 'Private profile', subtitle: 'Follow requests need your approval', value: prof['is_private'] == true, onChanged: (v) => patch({'is_private': v})),
            SettingsSwitch(icon: Icons.visibility_off_outlined, title: 'Incognito', subtitle: 'VEO Plus', value: prof['incognito'] == true, onChanged: (v) => patch({'incognito': v})),
          ]),
        SettingsGroup(title: 'Account', children: [
          SettingsTile(icon: Icons.verified_outlined, title: 'Verify my profile', onTap: () => context.push('/verify')),
          SettingsTile(icon: Icons.notifications_outlined, title: 'Notification settings', onTap: () => context.push('/notification-prefs')),
          SettingsTile(icon: Icons.block, title: 'Blocked people', onTap: () => context.push('/blocked')),
          SettingsTile(icon: Icons.shield_outlined, title: 'Safety tips', onTap: () => _showSafety(context)),
        ]),
        SettingsGroup(title: 'Your data', children: [
          SettingsTile(
            icon: Icons.download_outlined,
            title: 'Export my data',
            onTap: () async {
              try {
                final d = await api.get('/auth/export') as Map;
                if (context.mounted) toast(context, 'Export ready: ${d['sent_messages'].length} messages, ${d['likes_sent'].length} likes');
              } on ApiException catch (e) {
                if (context.mounted) toast(context, e.message);
              }
            },
          ),
          SettingsTile(
            icon: Icons.logout,
            title: 'Sign out',
            onTap: () async {
              await ref.read(authProvider.notifier).setToken(null);
              if (context.mounted) context.go('/welcome');
            },
          ),
          SettingsTile(
            icon: Icons.delete_forever_outlined,
            title: 'Delete account',
            danger: true,
            onTap: () async {
              final ok = await showVeoDialog(context, title: 'Delete your account?', message: 'This permanently removes your profile, matches, messages and likes. It cannot be undone.', confirm: 'Delete', cancel: 'Cancel', danger: true);
              if (ok == true) {
                await api.delete('/auth/me');
                await ref.read(authProvider.notifier).setToken(null);
                if (context.mounted) context.go('/welcome');
              }
            },
          ),
        ]),
        const SizedBox(height: 24),
      ]),
    );
  }
}

final _likesProvider = FutureProvider.autoDispose<Json>((ref) async => Map<String, dynamic>.from(await ref.read(apiProvider).get('/likes/received')));

class LikesScreen extends ConsumerWidget {
  const LikesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Who liked you')),
        body: ref.watch(_likesProvider).ui(retry: () => ref.invalidate(_likesProvider), (d) {
          if (d['locked'] == true) {
            return StateView(
              icon: Icons.lock_outline,
              title: '${d['count']} ${d['count'] == 1 ? 'person likes' : 'people like'} you',
              message: 'See who with VEO Plus or higher.',
              action: FilledButton(onPressed: () => context.push('/premium'), child: const Text('See plans')),
            );
          }
          final items = (d['items'] as List).cast<Json>();
          return items.isEmpty ? const StateView(icon: Icons.favorite_border, title: 'No likes yet') : ListView(children: [for (final p in items) ListTile(leading: VeoAvatar(p['display_name'] as String), title: Text('${p['display_name']}, ${p['age']}'), onTap: () => showProfileSheet(context, ref, p))]);
        }),
      );
}

class FollowsScreen extends ConsumerWidget {
  const FollowsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(title: const Text('Connections'), bottom: const TabBar(tabs: [Tab(text: 'Followers'), Tab(text: 'Following'), Tab(text: 'Requests')])),
          body: TabBarView(children: [_FollowList('/followers'), _FollowList('/following'), _FollowList('/follow/requests', requests: true)]),
        ),
      );
}

class _FollowList extends ConsumerWidget {
  final String path;
  final bool requests;
  const _FollowList(this.path, {this.requests = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) => FutureBuilder(
        key: UniqueKey(),
        future: ref.read(apiProvider).get(path),
        builder: (_, s) {
          if (s.hasError) return StateView(icon: Icons.error_outline, title: '${s.error}');
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final items = (s.data as List).cast<Json>();
          if (items.isEmpty) return const StateView(icon: Icons.people_outline, title: 'Nobody here yet');
          return ListView(children: [
            for (final u in items)
              ListTile(
                leading: VeoAvatar(u['display_name'] as String),
                title: Text(u['display_name'] as String),
                trailing: requests
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(icon: const Icon(Icons.check, color: Colors.greenAccent), onPressed: () async { await ref.read(apiProvider).post('/follow/requests/${u['user_id']}/approve'); if (context.mounted) context.pushReplacement('/follows'); }),
                        IconButton(icon: const Icon(Icons.close), onPressed: () async { await ref.read(apiProvider).post('/follow/requests/${u['user_id']}/decline'); if (context.mounted) context.pushReplacement('/follows'); }),
                      ])
                    : null,
              ),
          ]);
        },
      );
}

class ConciergeScreen extends ConsumerStatefulWidget {
  const ConciergeScreen({super.key});
  @override
  ConsumerState<ConciergeScreen> createState() => _ConciergeState();
}

class _ConciergeState extends ConsumerState<ConciergeScreen> {
  final _q = TextEditingController();
  Json? _result;
  String? _error;
  bool _busy = false;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiProvider).post('/concierge/search', {'query': _q.text.trim()});
      setState(() => _result = Map<String, dynamic>.from(r));
    } on ApiException catch (e) {
      setState(() => _error = e.status == 402 ? 'AI Concierge is part of VEO Plus and above.' : e.message);
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = (_result?['results'] as List?)?.cast<Json>();
    return Scaffold(
      appBar: AppBar(title: const Text('AI Match Concierge')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Describe who you\'d like to meet. I\'ll search real profiles only.', style: TextStyle(color: VeoColors.muted)),
        const SizedBox(height: 12),
        TextField(controller: _q, maxLines: 3, decoration: const InputDecoration(hintText: 'Someone 25–30 who loves traveling and wants a serious relationship')),
        const SizedBox(height: 12),
        GradientButton(label: 'Find matches', loading: _busy, onPressed: _go),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: VeoColors.pink))),
        if (_result != null) ...[
          const SizedBox(height: 16),
          Text('I understood: ${_summary(_result!['understood'] as Json)}', style: const TextStyle(color: VeoColors.champagne)),
          if (_result!['note'] != null) Text('${_result!['note']}'),
          Text('${_result!['requests_remaining']} requests left today', style: const TextStyle(color: VeoColors.muted, fontSize: 12)),
          if (res != null && res.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No real profiles match that right now.')),
          for (final p in res ?? <Json>[]) ListTile(leading: VeoAvatar(p['display_name'] as String), title: Text('${p['display_name']}, ${p['age']}'), subtitle: Text(((p['compatibility']['reasons']) as List).take(2).join(' · ')), onTap: () => showProfileSheet(context, ref, p)),
        ],
      ]),
    );
  }

  String _summary(Json u) {
    final parts = <String>[
      if (u['age_min'] != null) 'age ${u['age_min']}–${u['age_max']}',
      if ((u['intentions'] as List).isNotEmpty) (u['intentions'] as List).map((e) => pretty('$e')).join('/'),
      if ((u['interests'] as List).isNotEmpty) (u['interests'] as List).join(', '),
      if (u['nearby'] == true) 'nearby',
    ];
    return parts.isEmpty ? 'no specific filters' : parts.join(' · ');
  }
}

void _showSafety(BuildContext context) {
  const tips = [
    'Meet in a public place first',
    'Tell a friend where you are going',
    'Keep chatting in VEO until you feel comfortable',
    'Never send money to someone you have not met',
    'Report or block anyone who makes you uneasy',
  ];
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Dating safely'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [for (final t in tips) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('•  $t'))]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it'))],
    ),
  );
}
