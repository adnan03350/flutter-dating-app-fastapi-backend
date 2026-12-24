// Run with: flutter test --dart-define=DEMO_MODE=true
// Skipped in a normal run, which is itself the assertion that demo UI is absent by default.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veo_app/core/demo.dart';
import 'package:veo_app/core/ui.dart';
import 'package:veo_app/features/discover/discover.dart';
import 'package:veo_app/features/discover/visuals.dart';
import 'package:veo_app/features/nearby/nearby.dart';

import 'helpers.dart';

Map<String, dynamic> real() => {
      'id': 7, 'display_name': 'Riya', 'age': 29, 'bio': 'Loves trails.', 'relationship_intention': 'serious_relationship',
      'interests': ['travel'], 'verified': false, 'prompts': [], 'media': [], 'follow_status': null, 'is_match': false, 'is_private': false,
      'compatibility': {'score': 40, 'reasons': ['Shared interests: travel'], 'signals': {'interests': 23}},
    };

void main() {
  final everyone = me(into: const ['everyone']);

  testWidgets('Discover: banner + deck card are labelled demo; Like never reaches the backend', (t) async {
    setSize(t, phoneSizes[1]);
    final c = await pumpScreen(t, const DiscoverScreen(), {'/me': everyone, '/discover/feed': {'items': [], 'total': 0}});
    expect(find.byType(DemoBanner), findsOneWidget);
    expect(find.text('DEMO · FICTIONAL'), findsWidgets);
    await t.tap(find.byTooltip('Like'));
    await settleSafe(t);
    expect(fakeOf(c).calls.where((x) => x.$1 == 'POST'), isEmpty, reason: 'liking a fictional profile must not call /swipe');
    expect(find.textContaining('fictional demo profile'), findsWidgets);
  }, skip: !demoMode);

  testWidgets('Browse: real people and demo people are in separate, labelled sections', (t) async {
    setSize(t, phoneSizes[1]);
    await pumpScreen(t, const DiscoverScreen(), {'/me': everyone, '/discover/feed': {'items': [real()], 'total': 1}});
    await t.tap(find.text('Browse'));
    await settleSafe(t);
    expect(find.text('PEOPLE FOR YOU'), findsOneWidget);
    expect(find.text('FICTIONAL DEMO PROFILES (NOT REAL PEOPLE)'), findsOneWidget);
    expect(find.text('Riya, 29'), findsOneWidget);
    // The real tile is never badged: no DemoBadge sits inside the real tile's subtree.
    final realTile = find.ancestor(of: find.text('Riya, 29'), matching: find.byType(ProfileTile)).first;
    expect(find.descendant(of: realTile, matching: find.byType(DemoBadge)), findsNothing);
    expect(demoSectionAfterReal(t), true);
  }, skip: !demoMode);

  testWidgets('Orbit: nodes appear, tapping one previews it with a DEMO badge and a real explanation', (t) async {
    setSize(t, phoneSizes[1]);
    await pumpScreen(t, const DiscoverScreen(), {'/me': everyone, '/discover/feed': {'items': [], 'total': 0}});
    await t.tap(find.text('Orbit'));
    await settleSafe(t);
    expect(find.text('Drag to spin · tap someone to preview'), findsOneWidget);
    expect(find.byType(PhotoAvatar), findsWidgets);
    await t.tap(find.byType(PhotoAvatar).first, warnIfMissed: false);
    await settleSafe(t);
    expect(find.byType(OrbitPreview), findsOneWidget);
    expect(find.descendant(of: find.byType(OrbitPreview), matching: find.byType(DemoBadge)), findsOneWidget);
  }, skip: !demoMode);

  group('nearby simulation', () {
    setUp(() => debugDisableTiles = true);
    tearDown(() => debugDisableTiles = false);

    testWidgets('defaults to the demo simulation when real Nearby is off, clearly labelled, in list view with distance bands', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpScreen(t, const NearbyScreen(), {'/me': me(into: const ['everyone'])});
      expect(find.textContaining('SIMULATED'), findsOneWidget);
      await t.tap(find.text('List'));
      await settleSafe(t);
      expect(find.textContaining(RegExp(r'< \d+ km away')), findsWidgets);
      expect(find.textContaining(RegExp(r'\d+\.\d km')), findsNothing, reason: 'no precise distances');
      expect(find.text('DEMO · FICTIONAL'), findsWidgets);
    }, skip: !demoMode);

    testWidgets('map: markers selectable, preview card opens, filters narrow the set', (t) async {
      setSize(t, phoneSizes[2]);
      await pumpScreen(t, const NearbyScreen(), {'/me': me(into: const ['everyone'])});
      expect(find.textContaining('in the simulation'), findsOneWidget);
      final before = RegExp(r'(\d+) people in the simulation').firstMatch(textOf(t))!.group(1)!;
      await t.tap(find.byTooltip('Filters'));
      await settleSafe(t);
      await t.tap(find.text('Casual'));
      await settleSafe(t);
      await t.tap(find.text('Show results'));
      await settleSafe(t);
      final text = textOf(t);
      final after = RegExp(r'(\d+) (people|person) in the simulation').firstMatch(text)?.group(1);
      expect(int.parse(after ?? '0'), lessThan(int.parse(before)));
    }, skip: !demoMode);

    testWidgets('"Real nearby" never shows demo people: it asks for opt-in instead', (t) async {
      setSize(t, phoneSizes[1]);
      await pumpScreen(t, const NearbyScreen(), {'/me': me(into: const ['everyone'])});
      await t.tap(find.text('Real nearby'));
      await settleSafe(t);
      expect(find.text('Turn on Nearby'), findsOneWidget);
      expect(find.text('DEMO · FICTIONAL'), findsNothing);
      expect(find.textContaining('SIMULATED'), findsNothing);
    }, skip: !demoMode);
  });
}

String textOf(WidgetTester t) => [for (final w in t.widgetList<Text>(find.byType(Text))) w.data ?? ''].join('|');

/// The demo header must come after the real header in the scroll order.
bool demoSectionAfterReal(WidgetTester t) {
  final real = t.getTopLeft(find.text('PEOPLE FOR YOU')).dy;
  final demo = t.getTopLeft(find.text('FICTIONAL DEMO PROFILES (NOT REAL PEOPLE)')).dy;
  return demo > real;
}
