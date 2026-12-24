import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veo_app/core/api.dart';
import 'package:veo_app/core/theme.dart';

/// Records calls and answers from a canned map. Any unexpected path throws, so a test fails if a screen
/// talks to the backend when it should not (e.g. a demo profile action).
class FakeApi extends Api {
  final Map<String, dynamic> responses;
  final List<(String, String, Object?)> calls = [];
  FakeApi(super.ref, this.responses);

  dynamic _r(String method, String path, [Object? body]) {
    calls.add((method, path, body));
    if (!responses.containsKey(path)) throw ApiException('unexpected $method $path', 404);
    final v = responses[path];
    return v is Function ? v() : v; // functions let a test change server state between calls
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? q}) async {
    final v = _r('GET', path);
    return v is Future ? await v : v;
  }
  @override
  Future<dynamic> post(String path, [Object? body]) async => _r('POST', path, body);
  @override
  Future<dynamic> patch(String path, Object body) async => _r('PATCH', path, body);
  @override
  Future<dynamic> put(String path, Object body) async => _r('PUT', path, body);
  @override
  Future<dynamic> delete(String path) async => _r('DELETE', path);
  @override
  Future<dynamic> upload(String path, List<int> bytes, String filename, {Map<String, String> fields = const {}}) async => _r('UPLOAD', path, fields);
}

Map<String, dynamic> me({bool verified = false, bool nearby = false, String gender = 'woman', List<String> into = const ['man']}) => {
      'id': 1,
      'age': 30,
      'tier': 'free',
      'media': [],
      'nearby_enabled': nearby,
      'profile': {
        'display_name': 'Sam',
        'bio': 'Hello there',
        'relationship_intention': 'serious_relationship',
        'interests': ['travel', 'hiking', 'music'],
        'lifestyle': {'smoking': 'Never'},
        'personality': {'values': ['honesty']},
        'prompts': [],
        'visibility': {},
        'verified': verified,
        'discoverable': true,
        'is_private': false,
        'incognito': false,
        'onboarding_complete': true,
      },
      'identity': {'gender_identities': [gender], 'orientations': [], 'interested_in': into, 'age_min': 21, 'age_max': 60, 'max_distance_km': 30},
    };

class Sized {
  final String name;
  final double w, h, dpr;
  const Sized(this.name, this.w, this.h, this.dpr);
}

/// The widths requested for validation: 360, 393, 412 and a tablet.
const phoneSizes = [Sized('360x640', 360, 640, 3), Sized('393x852', 393, 852, 2.75), Sized('412x915', 412, 915, 2.625), Sized('tablet 800x1280', 800, 1280, 2)];

void setSize(WidgetTester t, Sized s, {double keyboard = 0, double textScale = 1}) {
  t.view.devicePixelRatio = s.dpr;
  t.view.physicalSize = Size(s.w * s.dpr, s.h * s.dpr);
  t.view.viewInsets = FakeViewPadding(bottom: keyboard * s.dpr);
  t.view.padding = FakeViewPadding(top: 24 * s.dpr, bottom: 24 * s.dpr); // status bar + gesture bar
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    t.view.reset();
    t.platformDispatcher.clearAllTestValues();
  });
}

Future<ProviderContainer> pumpScreen(WidgetTester t, Widget screen, Map<String, dynamic> responses, {bool settle = true, Map<String, Object> prefsValues = const {'token': 'x'}, Widget Function(Widget)? wrap}) async {
  SharedPreferences.setMockInitialValues(prefsValues);
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(prefs), apiProvider.overrideWith((ref) => FakeApi(ref, responses))],
    child: MaterialApp(theme: buildTheme(Brightness.dark), home: wrap == null ? screen : wrap(screen)),
  ));
  settle ? await settleSafe(t) : await t.pump(const Duration(milliseconds: 400));
  return ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
}

FakeApi fakeOf(ProviderContainer c) => c.read(apiProvider) as FakeApi;

List<Map<String, dynamic>> loadDemoFixtures() {
  final raw = jsonDecode(File('assets/demo/profiles.json').readAsStringSync()) as Map;
  return [for (final p in raw['profiles'] as List) Map<String, dynamic>.from(p as Map)];
}

/// Like pumpAndSettle, but also lets real I/O (asset loading) complete between frames.
/// Gives up quietly after ~8s of simulated time so screens with endless animations don't hang.
Future<void> settleSafe(WidgetTester t, {int minFrames = 12}) async {
  for (var i = 0; i < 80; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 100));
    if (i >= minFrames && !t.binding.hasScheduledFrame) return;
  }
}
