import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:veo_app/core/demo.dart';

import 'helpers.dart';

MyDeclared user({List<String> genders = const ['woman'], List<String> into = const ['man'], int age = 30, int lo = 21, int hi = 60}) =>
    MyDeclared('serious_relationship', ['travel', 'hiking', 'music'], ['honesty'], {'smoking': 'Never'}, genders, into, age, lo, hi);

void main() {
  final all = loadDemoFixtures();

  group('demo fixtures are safe and well-formed', () {
    test('30-50 fictional adult profiles, all flagged demo with negative ids', () {
      expect(all.length, inInclusiveRange(30, 50));
      for (final p in all) {
        expect(p['demo'], true);
        expect(p['id'] as int, isNegative, reason: 'negative ids can never collide with real user ids');
        expect(p['age'] as int, greaterThanOrEqualTo(21));
        expect(p['verified'], false, reason: 'demo people must never carry a verified badge');
        expect((p['bio'] as String).isNotEmpty, true);
      }
      expect({for (final p in all) p['id']}.length, all.length);
    });

    test('diverse genders including non-binary and transgender, and several with photos', () {
      final g = all.expand((p) => (p['gender_identities'] as List).cast<String>()).toSet();
      expect(g, containsAll(['woman', 'man', 'non_binary', 'transgender']));
      expect(all.where((p) => (p['photos'] as List).isNotEmpty).length, greaterThanOrEqualTo(16));
      expect(all.where((p) => (p['photos'] as List).length > 1).length, greaterThanOrEqualTo(3), reason: 'carousel needs multi-photo profiles');
    });

    test('every referenced photo file exists', () {
      for (final p in all) {
        for (final f in (p['photos'] as List).cast<String>()) {
          expect(File(f).existsSync(), true, reason: f);
        }
      }
    });

    test('fixtures file declares itself development-only', () {
      expect(File('assets/demo/profiles.json').readAsStringSync(), contains('DEVELOPMENT ONLY'));
    });
  });

  group('demo discovery', () {
    test('applies mutual interest: a woman seeking men sees men/open profiles who accept women', () {
      final cards = buildDemoCards(all, user());
      expect(cards, isNotEmpty);
      for (final c in cards) {
        final src = all.firstWhere((p) => p['id'] == c['id']);
        final theirInto = (src['interested_in'] as List).cast<String>();
        expect(theirInto.contains('woman') || theirInto.contains('everyone'), true, reason: '${c['display_name']} must also want women');
        expect(c['demo'], true);
      }
    });

    test('is deterministic and sorted by score desc then id', () {
      final a = buildDemoCards(all, user());
      final b = buildDemoCards(all, user());
      expect([for (final c in a) c['id']], [for (final c in b) c['id']]);
      for (var i = 1; i < a.length; i++) {
        final s0 = a[i - 1]['compatibility']['score'] as int, s1 = a[i]['compatibility']['score'] as int;
        expect(s0 >= s1, true);
        if (s0 == s1) expect((a[i - 1]['id'] as int) < (a[i]['id'] as int), true);
      }
    });

    test('compatibility has a real explanation whenever it is non-zero', () {
      for (final c in buildDemoCards(all, user())) {
        final comp = c['compatibility'] as Map;
        if ((comp['score'] as int) > 0) expect((comp['reasons'] as List), isNotEmpty);
        expect((comp['signals'] as Map).values.fold<int>(0, (a, b) => a + (b as int)).clamp(0, 100), comp['score']);
      }
    });

    test('filters: age range, intention and interests', () {
      final narrow = buildDemoCards(all, user(into: const ['everyone']), filters: const DemoFilters(ageMin: 21, ageMax: 25));
      expect(narrow.every((c) => (c['age'] as int) <= 25), true);
      final intent = buildDemoCards(all, user(into: const ['everyone']), filters: const DemoFilters(intentions: {'casual_dating'}));
      expect(intent.every((c) => c['relationship_intention'] == 'casual_dating'), true);
      final hikers = buildDemoCards(all, user(into: const ['everyone']), filters: const DemoFilters(interests: {'hiking'}));
      expect(hikers.every((c) => (c['interests'] as List).contains('hiking')), true);
      expect(hikers.length, lessThan(buildDemoCards(all, user(into: const ['everyone'])).length));
    });

    test('nearby: distance is only ever a coarse band and max distance filters', () {
      final cards = buildDemoCards(all, user(into: const ['everyone']), withDistance: true);
      for (final c in cards) {
        expect(c['distance'], matches(RegExp(r'^(< \d+ km|> 100 km)$')));
        expect(c.containsKey('distance_km'), false, reason: 'raw distance must not leak into cards');
      }
      final near = buildDemoCards(all, user(into: const ['everyone']), filters: const DemoFilters(maxKm: 10), withDistance: true);
      expect(near.length, lessThan(cards.length));
    });

    test('hidden gender stays hidden on cards unless the demo person made it public', () {
      for (final c in buildDemoCards(all, user(into: const ['everyone']))) {
        final src = all.firstWhere((p) => p['id'] == c['id']);
        expect(c.containsKey('gender_identities'), (src['visibility'] as Map)['gender'] == 'public');
      }
    });
  });

  group('Dart compatibility matches the backend exactly', () {
    // Expected values computed by backend/app/services/matching.py (see test_matching in backend tests).
    test('goals compatible + shared interests/values/lifestyle', () {
      final c = computeCompat(
        myIntention: 'serious_relationship', myInterests: ['travel', 'hiking', 'jazz'], myValues: ['honesty', 'kindness'], myLifestyle: {'smoking': 'Never', 'drinking': 'Socially'},
        theirIntention: 'long_term_partner', theirInterests: ['travel', 'hiking', 'cooking'], theirValues: ['honesty', 'family'], theirLifestyle: {'smoking': 'Never', 'drinking': 'Never'},
      );
      expect(c.score, 52);
      expect(c.signals, {'intention': 17, 'interests': 23, 'values': 7, 'lifestyle': 5});
      expect(c.reasons, ['Your relationship goals are compatible', 'Shared interests: hiking, travel', 'Shared values: honesty', 'Similar lifestyle: smoking']);
    });

    test('identical goal, small overlap in a big union', () {
      final c = computeCompat(
        myIntention: 'casual_dating', myInterests: ['music'], myValues: [], myLifestyle: {},
        theirIntention: 'casual_dating', theirInterests: ['music', 'art', 'tech', 'yoga', 'coffee', 'pets', 'gaming'], theirValues: [], theirLifestyle: {},
      );
      expect(c.score, 45);
      expect(c.signals, {'intention': 35, 'interests': 10});
    });

    test('caps at each signal weight and ignores incompatible goals', () {
      final c = computeCompat(
        myIntention: 'friendship', myInterests: ['travel', 'hiking', 'cooking', 'art'], myValues: ['honesty', 'kindness', 'humor', 'growth'], myLifestyle: {'a': '1', 'b': '2', 'c': '3'},
        theirIntention: 'serious_relationship', theirInterests: ['travel', 'hiking', 'cooking', 'art'], theirValues: ['honesty', 'kindness', 'humor', 'growth'], theirLifestyle: {'a': '1', 'b': '2', 'c': '3'},
      );
      expect(c.score, 65);
      expect(c.signals.containsKey('intention'), false);
    });

    test('distance bands match the backend buckets', () {
      expect([distanceBand(1), distanceBand(2.6), distanceBand(9), distanceBand(30), distanceBand(60), distanceBand(150)], ['< 3 km', '< 5 km', '< 10 km', '< 50 km', '< 100 km', '> 100 km']);
    });
  });

  test('demo mode is OFF by default (production-safe)', () {
    // Unless the test run itself passes --dart-define=DEMO_MODE=true.
    const flag = bool.fromEnvironment('DEMO_MODE');
    expect(demoMode, flag);
  });
}
