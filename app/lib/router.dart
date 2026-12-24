import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/api.dart';
import 'core/ui.dart';
import 'features/auth/auth_screens.dart';
import 'features/chats/chats.dart';
import 'features/discover/discover.dart';
import 'features/nearby/nearby.dart';
import 'features/onboarding/onboarding.dart';
import 'features/chats/experiences.dart';
import 'features/moments/moments.dart';
import 'features/mystery/mystery.dart';
import 'features/premium/premium.dart';
import 'features/profile/edit_profile.dart';
import 'features/profile/more.dart';
import 'features/profile/profile.dart';
import 'features/profile/profile_detail.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  const publicPaths = {'/welcome', '/signup', '/signin'};
  return GoRouter(
    initialLocation: '/home/discover',
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = ref.read(authProvider).signedIn;
      final loc = state.matchedLocation;
      if (!signedIn && !publicPaths.contains(loc)) return '/welcome';
      if (signedIn && publicPaths.contains(loc) && loc == '/welcome') return '/home/discover';
      return null;
    },
    routes: [
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/signup', builder: (_, _) => const SignUpScreen()),
      GoRoute(path: '/signin', builder: (_, _) => const SignInScreen()),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),
      GoRoute(path: '/requests', builder: (_, _) => const RequestsScreen()),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/premium', builder: (_, _) => const PremiumScreen()),
      GoRoute(path: '/likes', builder: (_, _) => const LikesScreen()),
      GoRoute(path: '/follows', builder: (_, _) => const FollowsScreen()),
      GoRoute(path: '/concierge', builder: (_, _) => const ConciergeScreen()),
      GoRoute(
        path: '/profile',
        pageBuilder: (_, s) => CustomTransitionPage<void>(
          key: s.pageKey,
          child: ProfileDetailScreen(card: s.extra! as Map<String, dynamic>),
          transitionDuration: const Duration(milliseconds: 320),
          transitionsBuilder: (context, anim, _, child) {
            final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
            if (reduceMotion(context)) return child;
            return FadeTransition(opacity: curved, child: SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(curved), child: child));
          },
        ),
      ),
      GoRoute(path: '/edit-profile', builder: (_, _) => const EditProfileScreen()),
      GoRoute(path: '/verify', builder: (_, _) => const VerificationScreen()),
      GoRoute(path: '/insights', builder: (_, _) => const InsightsScreen()),
      GoRoute(path: '/travel', builder: (_, _) => const TravelScreen()),
      GoRoute(path: '/blocked', builder: (_, _) => const BlockedScreen()),
      GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
      GoRoute(path: '/notification-prefs', builder: (_, _) => const NotificationPrefsScreen()),
      GoRoute(path: '/mystery', builder: (_, _) => const MysteryScreen()),
      GoRoute(
        path: '/mystery/:id',
        builder: (_, s) => MysteryDetailScreen(id: int.parse(s.pathParameters['id']!), initial: s.extra as Map<String, dynamic>?),
      ),
      GoRoute(
        path: '/experiences/:id',
        builder: (_, s) => ExperiencesScreen(conversationId: int.parse(s.pathParameters['id']!), name: s.uri.queryParameters['name'] ?? 'them'),
      ),
      GoRoute(
        path: '/chat/:id',
        builder: (_, s) => ChatScreen(conversationId: int.parse(s.pathParameters['id']!), name: s.uri.queryParameters['name'] ?? 'Chat'),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => _Shell(shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home/discover', builder: (_, _) => const _OnboardingGate(child: DiscoverScreen()))]),
          StatefulShellBranch(routes: [GoRoute(path: '/home/nearby', builder: (_, _) => const NearbyScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/home/chats', builder: (_, _) => const ChatsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/home/moments', builder: (_, _) => const MomentsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/home/profile', builder: (_, _) => const ProfileScreen())]),
        ],
      ),
    ],
  );
});

/// Sends signed-in users who haven't finished onboarding to the onboarding flow.
class _OnboardingGate extends ConsumerWidget {
  final Widget child;
  const _OnboardingGate({required this.child});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return me.when(
      skipLoadingOnRefresh: false, // never trust a stale profile: a refetch after onboarding must finish first
      data: (m) {
        if ((m['profile'] as Map)['onboarding_complete'] != true) {
          WidgetsBinding.instance.addPostFrameCallback((_) => context.go('/onboarding'));
          return const SizedBox.shrink();
        }
        return child;
      },
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('$e'))),
    );
  }
}

class _Shell extends StatelessWidget {
  final StatefulNavigationShell shell;
  const _Shell(this.shell);
  static const _items = [
    VeoNavItem(Icons.local_fire_department_outlined, Icons.local_fire_department, 'Discover'),
    VeoNavItem(Icons.near_me_outlined, Icons.near_me, 'Nearby'),
    VeoNavItem(Icons.chat_bubble_outline, Icons.chat_bubble, 'Chats'),
    VeoNavItem(Icons.auto_stories_outlined, Icons.auto_stories, 'Moments'),
    VeoNavItem(Icons.person_outline, Icons.person, 'Profile'),
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
        body: shell,
        bottomNavigationBar: VeoNavBar(index: shell.currentIndex, items: _items, onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex)),
      );
}
