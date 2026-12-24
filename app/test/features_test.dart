import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veo_app/core/api.dart';
import 'package:veo_app/core/demo.dart';
import 'package:veo_app/core/theme.dart';
import 'package:veo_app/core/ui.dart';
import 'package:veo_app/features/discover/deck.dart';
import 'package:veo_app/features/discover/discover.dart';
import 'package:veo_app/features/onboarding/onboarding.dart';
import 'package:veo_app/features/profile/profile_detail.dart';
import 'package:veo_app/main.dart';

import 'helpers.dart';

Map<String, dynamic> realCard({bool verified = false}) => {
      'id': 7, 'display_name': 'Riya', 'age': 29, 'bio': 'Loves trails.', 'relationship_intention': 'serious_relationship',
      'interests': ['travel', 'hiking'], 'verified': verified, 'prompts': [], 'media': [], 'follow_status': null, 'is_match': false, 'is_private': false,
      'lifestyle': {'smoking': 'Never'}, 'values': ['honesty'],
      'compatibility': {'score': 52, 'reasons': ['Shared interests: hiking, travel'], 'signals': {'interests': 23, 'intention': 17, 'values': 7, 'lifestyle': 5}},
    };

Map<String, dynamic> demoCard() => buildDemoCards(loadDemoFixtures(), MyDeclared.fromMe(me(into: const ['everyone'])), filters: const DemoFilters()).first;

Future<ProviderContainer> pumpRouter(WidgetTester t, GoRouter router, Map<String, dynamic> responses, {Map<String, Object> prefs = const {'token': 'x'}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(p), apiProvider.overrideWith((ref) => FakeApi(ref, responses))],
    child: MaterialApp.router(theme: buildTheme(Brightness.dark), routerConfig: router),
  ));
  await t.pumpAndSettle();
  return ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
}

void main() {
  group('onboarding', () {
    final api = {
      '/me': me(),
      '/me/identity': {'ok': true},
      '/me/profile': {'ok': true},
      '/me/personality': {'ok': true},
      '/me/complete-onboarding': {'ok': true},
    };
    GoRouter router() => GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const OnboardingScreen()), GoRoute(path: '/home/discover', builder: (_, _) => const Scaffold(body: Text('HOME')))]);

    testWidgets('required steps block Continue until answered, and say why', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpRouter(t, router(), api);
      expect(find.text('Hi Sam, how do you identify?'), findsOneWidget);
      await t.tap(find.text('Skip')); // gender -> orientation
      await t.pumpAndSettle();
      await t.tap(find.text('Skip')); // orientation -> who to meet
      await t.pumpAndSettle();
      expect(find.text('Who would you like to meet?'), findsOneWidget);
      expect(find.text('Choose at least one option to continue'), findsOneWidget);
      VeoButton cont() => t.widget<VeoButton>(find.widgetWithText(VeoButton, 'Continue'));
      expect(cont().onPressed, isNull);
      await t.tap(find.text('Women'));
      await t.pumpAndSettle();
      expect(find.text('Choose at least one option to continue'), findsNothing);
      expect(cont().onPressed, isNotNull);
    });

    testWidgets('progress is saved and resumes after the app restarts', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpRouter(t, router(), api);
      await t.tap(find.text('Skip')); // -> step 2 (index 1)
      await t.pumpAndSettle();
      await t.tap(find.text('Skip')); // -> who to meet
      await t.pumpAndSettle();
      await t.tap(find.text('Men'));
      await t.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      final key = prefs.getKeys().firstWhere((k) => k.startsWith('onboarding_draft_'));
      final saved = jsonDecode(prefs.getString(key)!) as Map;
      expect(saved['step'], 2);
      expect(saved['into'], ['man']);
      // "Restart": a brand-new widget tree with the same stored preferences.
      await t.pumpWidget(const SizedBox());
      await pumpRouter(t, router(), api, prefs: {'token': 'x', key: prefs.getString(key)!});
      expect(find.text('Who would you like to meet?'), findsOneWidget);
      expect(find.text('Choose at least one option to continue'), findsNothing); // 'Men' restored
    });

    testWidgets('walks all 8 steps, keeps identity private by default, saves, clears the draft and leaves', (t) async {
      setSize(t, phoneSizes[2]);
      final c = await pumpRouter(t, router(), api);
      await t.tap(find.text('Woman')); // gender (optional)
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue')); // orientation skipped
      await t.pumpAndSettle();
      await t.tap(find.text('Men'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Serious relationship'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Adventure'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Travel'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('Add photos & a bio'), findsOneWidget);
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('Your Chemistry Passport'), findsOneWidget);
      expect(find.text('Start discovering'), findsOneWidget);
      await t.tap(find.text('Start discovering'));
      await t.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
      final calls = fakeOf(c).calls;
      final identity = calls.firstWhere((x) => x.$2 == '/me/identity').$3 as Map;
      expect(identity['gender_identities'], ['woman']);
      expect(identity['interested_in'], ['man']);
      expect(identity['visibility'], {'gender': 'hidden', 'orientation': 'hidden', 'pronouns': 'hidden'});
      final profile = calls.firstWhere((x) => x.$2 == '/me/profile').$3 as Map;
      expect(profile['relationship_intention'], 'serious_relationship');
      expect(profile['interests'], ['travel']);
      expect(calls.any((x) => x.$2 == '/me/complete-onboarding'), true);
      expect((await SharedPreferences.getInstance()).getKeys().any((k) => k.startsWith('onboarding_draft_')), false);
    });

    for (final s in phoneSizes) {
      testWidgets('every step lays out without overflow @ ${s.name}', (t) async {
        setSize(t, s, textScale: 1.2);
        await pumpRouter(t, router(), api);
        for (var i = 0; i < onboardingSteps - 1; i++) {
          if (find.text('Choose at least one option to continue').evaluate().isNotEmpty) {
            await t.tap(find.text('Women').evaluate().isNotEmpty ? find.text('Women') : find.text('Serious relationship'));
            await t.pumpAndSettle();
          }
          if (find.text('Pick what you\'re looking for to continue').evaluate().isNotEmpty) {
            await t.tap(find.text('Serious relationship'));
            await t.pumpAndSettle();
          }
          await t.tap(find.text('Continue'));
          await t.pumpAndSettle();
        }
        expect(find.text('Your Chemistry Passport'), findsOneWidget);
      });
    }
  });

  testWidgets('REGRESSION: finishing onboarding lands on Discover and does not loop back to step 1 (stale profile)', (t) async {
    setSize(t, phoneSizes[2]);
    SharedPreferences.setMockInitialValues({'token': 'x'});
    final p = await SharedPreferences.getInstance();
    final server = <String, dynamic>{};
    final incomplete = me()..['profile'] = {...(me()['profile'] as Map), 'onboarding_complete': false};
    server['/me'] = () => incomplete;
    server['/me/identity'] = {'ok': true};
    server['/me/profile'] = {'ok': true};
    server['/me/complete-onboarding'] = () {
      // From now on the server says onboarding is complete, but (like a real network) answers slowly.
      server['/me'] = () => Future<Map<String, dynamic>>.delayed(const Duration(milliseconds: 400), () => me());
      return {'ok': true};
    };
    server['/discover/feed'] = {'items': [], 'total': 0};
    await t.pumpWidget(ProviderScope(overrides: [prefsProvider.overrideWithValue(p), apiProvider.overrideWith((ref) => FakeApi(ref, server))], child: const VeoApp()));
    await settleSafe(t);
    expect(find.text('Hi Sam, how do you identify?'), findsOneWidget); // gate sent us to onboarding
    await t.tap(find.text('Skip'));
    await settleSafe(t);
    await t.tap(find.text('Skip'));
    await settleSafe(t);
    await t.tap(find.text('Men'));
    await settleSafe(t);
    await t.tap(find.text('Continue'));
    await settleSafe(t);
    await t.tap(find.text('Serious relationship'));
    await settleSafe(t);
    for (var i = 0; i < 4; i++) {
      await t.tap(find.text('Continue'));
      await settleSafe(t);
    }
    await t.tap(find.text('Start discovering'));
    await settleSafe(t);
    expect(find.text('Hi Sam, how do you identify?'), findsNothing);
    expect(find.text('Discover'), findsWidgets);
    expect(find.text('Swipe'), findsOneWidget);
  }, skip: demoMode);

  group('swipe deck', () {
    testWidgets('dragging right likes, left passes, tapping opens', (t) async {
      setSize(t, phoneSizes[1]);
      final cards = [realCard(), {...realCard(), 'id': 8, 'display_name': 'Mina'}, {...realCard(), 'id': 9, 'display_name': 'Zoe'}];
      final seen = <String>[];
      Json? opened;
      await pumpScreen(t, Padding(padding: const EdgeInsets.all(16), child: SwipeDeck(cards: cards, onSwipe: (c, d) => seen.add('${c['display_name']}:${d.name}'), onOpen: (c) => opened = c, emptyBuilder: (_) => const Text('EMPTY'))), {});
      expect(find.text('Riya, 29'), findsOneWidget);
      await t.drag(find.text('Riya, 29'), const Offset(400, 0));
      await t.pumpAndSettle();
      await t.drag(find.text('Mina, 29'), const Offset(-400, 0));
      await t.pumpAndSettle();
      expect(seen, ['Riya:like', 'Mina:pass']);
      await t.tap(find.text('Zoe, 29'));
      await t.pump();
      expect(opened?['display_name'], 'Zoe');
      await t.drag(find.text('Zoe, 29'), const Offset(400, 0));
      await t.pumpAndSettle();
      expect(find.text('EMPTY'), findsOneWidget);
    });

    testWidgets('a small drag springs back without swiping', (t) async {
      setSize(t, phoneSizes[1]);
      final seen = <String>[];
      await pumpScreen(t, Padding(padding: const EdgeInsets.all(16), child: SwipeDeck(cards: [realCard()], onSwipe: (c, d) => seen.add(d.name), onOpen: (_) {}, emptyBuilder: (_) => const Text('EMPTY'))), {});
      await t.drag(find.text('Riya, 29'), const Offset(40, 0));
      await t.pumpAndSettle();
      expect(seen, isEmpty);
      expect(find.text('Riya, 29'), findsOneWidget);
    });
  });

  group('profile details', () {
    testWidgets('real profile: verified badge only when genuinely verified; Like calls the backend', (t) async {
      setSize(t, phoneSizes[1]);
      final c = await pumpScreen(t, ProfileDetailScreen(card: realCard(verified: true)), {'/profiles/7': realCard(verified: true), '/swipe': {'matched': false}});
      expect(find.byIcon(Icons.verified), findsOneWidget);
      expect(find.text('Riya, 29'), findsOneWidget);
      expect(find.textContaining('fictional'), findsNothing);
      await t.tap(find.text('Like'));
      await t.pumpAndSettle();
      expect(fakeOf(c).calls.where((x) => x.$2 == '/swipe').length, 1);
    });

    testWidgets('unverified real profile shows no badge', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpScreen(t, ProfileDetailScreen(card: realCard()), {'/profiles/7': realCard()});
      expect(find.byIcon(Icons.verified), findsNothing);
    });

    testWidgets('shows compatibility breakdown with the same four weighted signals', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpScreen(t, ProfileDetailScreen(card: realCard()), {'/profiles/7': realCard()});
      await t.scrollUntilVisible(find.text('Relationship goals'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('17/35'), findsOneWidget);
      expect(find.text('23/35'), findsOneWidget);
      expect(find.textContaining('not a prediction'), findsOneWidget);
    });

    testWidgets('demo profile: labelled fictional, and Like/Follow/Message never reach the backend', (t) async {
      setSize(t, phoneSizes[1]);
      final c = await pumpScreen(t, ProfileDetailScreen(card: demoCard()), {});
      expect(find.text('DEMO · FICTIONAL'), findsOneWidget);
      expect(find.textContaining('not a real person'), findsOneWidget);
      expect(find.byIcon(Icons.verified), findsNothing);
      await t.tap(find.text('Like'));
      await t.pump();
      expect(find.textContaining('fictional demo profile'), findsWidgets);
      await t.tap(find.byTooltip('Follow'));
      await t.pump();
      await t.tap(find.byTooltip('Message request'));
      await t.pump();
      expect(fakeOf(c).calls, isEmpty, reason: 'no backend call may be made for a fictional profile');
    });

    for (final s in phoneSizes) {
      testWidgets('detail page lays out @ ${s.name} with a tall bio and 1.3x text', (t) async {
        setSize(t, s, textScale: 1.3);
        final card = {...realCard(), 'bio': List.filled(40, 'A long biography sentence.').join(' '), 'prompts': [{'question': 'A perfect first date is…', 'answer': 'a long walk'}], 'media': []};
        await pumpScreen(t, ProfileDetailScreen(card: card), {'/profiles/7': card});
        await t.scrollUntilVisible(find.text('WHY YOU MIGHT CLICK'), 400, scrollable: find.byType(Scrollable).first);
        expect(find.text('Like'), findsOneWidget);
      });
    }
  });

  group('discover (real data, demo mode off)', () {
    testWidgets('empty feed shows an honest empty state, never fabricated people', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpScreen(t, const DiscoverScreen(), {'/me': me(), '/discover/feed': {'items': [], 'total': 0}});
      expect(find.text('No one new right now'), findsOneWidget);
      expect(find.byType(DemoBanner), findsNothing);
      expect(find.text('DEMO'), findsNothing);
    }, skip: demoMode);

    testWidgets('real feed renders cards and the Browse grid', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpScreen(t, const DiscoverScreen(), {'/me': me(), '/discover/feed': {'items': [realCard()], 'total': 1}});
      expect(find.text('Riya, 29'), findsOneWidget);
      await t.tap(find.text('Browse'));
      await t.pumpAndSettle();
      expect(find.text('PEOPLE FOR YOU'), findsOneWidget);
      expect(find.text('Riya, 29'), findsOneWidget);
    }, skip: demoMode);

    testWidgets('filter sheet applies and the badge shows', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpScreen(t, const DiscoverScreen(), {'/me': me(), '/discover/feed': {'items': [], 'total': 0}});
      await t.tap(find.byTooltip('Filters'));
      await t.pumpAndSettle();
      await t.tap(find.text('Casual'));
      await t.pumpAndSettle();
      await t.tap(find.text('Show results'));
      await t.pumpAndSettle();
      expect(find.byType(Badge), findsOneWidget);
    }, skip: demoMode);
  });
}
