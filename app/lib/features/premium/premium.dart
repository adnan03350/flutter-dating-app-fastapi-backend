import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

typedef Json = Map<String, dynamic>;

final _plansProvider = FutureProvider.autoDispose<List<Json>>((ref) async => ((await ref.read(apiProvider).get('/billing/plans')) as List).cast<Json>());
final _walletProvider = FutureProvider.autoDispose<Json>((ref) async => Map<String, dynamic>.from(await ref.read(apiProvider).get('/wallet')));

const _featureLabels = {
  'see_likes': 'See who liked you',
  'advanced_nearby_filters': 'Advanced Nearby filters',
  'rewind': 'Rewind your last pass',
  'travel_mode': 'Travel Mode',
  'mystery_connections': 'Mystery Connections',
  'incognito': 'Incognito mode',
  'chemistry_insights': 'Enhanced Chemistry Insights',
  'priority_likes': 'Priority Likes',
  'ai_profile_optimization': 'AI profile coach',
  'premium_love_notes': 'Premium Love Notes',
  'priority_discovery': 'Priority Discovery',
  'profile_themes': 'Premium profile themes',
  'profile_insights': 'Advanced profile insights',
  'elite_discovery_controls': 'Elite discovery controls',
};

class PremiumScreen extends ConsumerStatefulWidget {
  const PremiumScreen({super.key});
  @override
  ConsumerState<PremiumScreen> createState() => _PremiumState();
}

class _PremiumState extends ConsumerState<PremiumScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat(reverse: true);
  String _selected = 'gold';

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  void _blocked(String what) => toast(context, '$what needs App Store / Google Play products and server-side receipt verification, which the app owner hasn\'t connected yet. Nothing was charged.');

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(_plansProvider);
    final wallet = ref.watch(_walletProvider).value;
    final me = ref.watch(meProvider).value;
    final current = me?['tier'] as String? ?? 'free';
    return Scaffold(
      body: plans.ui(retry: () => ref.invalidate(_plansProvider), (all) {
        final paid = all.where((p) => p['tier'] != 'free').toList();
        final sel = paid.firstWhere((p) => p['tier'] == _selected, orElse: () => paid.isEmpty ? <String, dynamic>{} : paid.first);
        return CustomScrollView(slivers: [
          SliverAppBar(pinned: true, backgroundColor: VeoColors.bg, title: const Text('VEO Premium')),
          SliverToBoxAdapter(
            child: Column(children: [
              AnimatedBuilder(
                animation: _glow,
                builder: (_, _) => Container(
                  margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    gradient: LinearGradient(colors: [const Color(0xFF3A1648), Color.lerp(const Color(0xFF191420), VeoColors.pink.withValues(alpha: 0.3), _glow.value)!]),
                    border: Border.all(color: VeoColors.champagne.withValues(alpha: 0.4 + 0.3 * _glow.value)),
                  ),
                  child: Column(children: [
                    ShaderMask(shaderCallback: (r) => VeoColors.gold.createShader(r), child: const Icon(Icons.workspace_premium, size: 72, color: Colors.white)),
                    const SizedBox(height: 8),
                    Text(current == 'free' ? 'Meet on your terms' : 'You\'re on VEO ${pretty(current)}', style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 6),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Text('More tools to find the right person. No guarantees, no tricks.', textAlign: TextAlign.center, style: TextStyle(color: VeoColors.muted))),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: SegmentedButton<String>(
                  segments: [for (final p in paid) ButtonSegment(value: p['tier'] as String, label: Text(pretty(p['tier'] as String)))],
                  selected: {sel['tier'] as String? ?? _selected},
                  onSelectionChanged: (s) => setState(() => _selected = s.first),
                ),
              ),
            ]),
          ),
          if (sel.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _PlanDetail(plan: sel, isCurrent: current == sel['tier'], recommended: sel['tier'] == 'gold', onSubscribe: () => _blocked('Subscribing')),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ADD-ONS', style: TextStyle(color: VeoColors.champagne, letterSpacing: 1.4, fontSize: 12, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                _Addon(icon: Icons.rocket_launch_outlined, title: 'Profile Boost', subtitle: 'Be shown first for 30 minutes', owned: wallet?['boost'] as int?, onBuy: () => _blocked('Buying Boosts')),
                _Addon(icon: Icons.bolt, title: 'Super Spark', subtitle: 'Stand out with a priority like', owned: wallet?['super_spark'] as int?, onBuy: () => _blocked('Buying Super Sparks')),
                _Addon(icon: Icons.mail_outline, title: 'Love Notes pack', subtitle: 'Premium-styled notes in chat', owned: wallet?['love_note'] as int?, onBuy: () => _blocked('Buying Love Notes')),
              ]),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(children: [
                const Text('Prices are set by the App Store / Google Play for your country and shown at checkout. Subscriptions renew automatically until you cancel in your store account settings. Premium never lifts safety limits such as message-request caps.', style: TextStyle(color: VeoColors.muted, fontSize: 12, height: 1.4)),
                TextButton(onPressed: () => _blocked('Restoring purchases'), child: const Text('Restore purchases')),
                TextButton(onPressed: () => _blocked('Managing subscriptions'), child: const Text('Manage subscription')),
              ]),
            ),
          ),
        ]);
      }),
    );
  }
}

class _PlanDetail extends StatelessWidget {
  final Json plan;
  final bool isCurrent, recommended;
  final VoidCallback onSubscribe;
  const _PlanDetail({required this.plan, required this.isCurrent, required this.recommended, required this.onSubscribe});

  @override
  Widget build(BuildContext context) {
    final limits = plan['limits'] as Json;
    final features = (plan['features'] as List).cast<String>();
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), color: VeoColors.surface, border: Border.all(color: recommended ? VeoColors.champagne : Colors.white12, width: recommended ? 1.6 : 1)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('VEO ${pretty(plan['tier'] as String)}', style: Theme.of(context).textTheme.titleLarge),
          const Spacer(),
          if (recommended) Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(gradient: VeoColors.gold, borderRadius: BorderRadius.circular(12)), child: const Text('Most popular', style: TextStyle(color: VeoColors.bg, fontWeight: FontWeight.w800, fontSize: 12))),
        ]),
        const SizedBox(height: 14),
        _Row(Icons.auto_awesome, '${limits['concierge_per_day']} AI Concierge requests a day'),
        _Row(Icons.rocket_launch_outlined, '${limits['boosts_per_month']} profile boost${limits['boosts_per_month'] == 1 ? '' : 's'} a month'),
        for (final f in features) _Row(Icons.check_circle, _featureLabels[f] ?? pretty(f)),
        const SizedBox(height: 18),
        isCurrent ? const Center(child: Text('Your current plan', style: TextStyle(color: VeoColors.champagne, fontWeight: FontWeight.w700))) : GradientButton(label: 'Choose ${pretty(plan['tier'] as String)}', gradient: recommended ? VeoColors.gold : VeoColors.brand, onPressed: onSubscribe),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Row(this.icon, this.text);
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [Icon(icon, size: 20, color: VeoColors.pink), const SizedBox(width: 12), Expanded(child: Text(text))]));
}

class _Addon extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final int? owned;
  final VoidCallback onBuy;
  const _Addon({required this.icon, required this.title, required this.subtitle, required this.owned, required this.onBuy});
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          leading: Icon(icon, color: VeoColors.violet),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('$subtitle${owned == null ? '' : ' · you have $owned'}'),
          trailing: OutlinedButton(onPressed: onBuy, child: const Text('Buy')),
        ),
      );
}
