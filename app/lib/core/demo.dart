import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';


typedef Json = Map<String, dynamic>;

/// DEVELOPMENT-ONLY. Off unless the app is built with `--dart-define=DEMO_MODE=true`.
/// Demo people are fictional, live only in this app's assets, are never sent to the backend and never
/// mix with real results: every surface labels them and disables real interactions.
const bool demoMode = bool.fromEnvironment('DEMO_MODE');

bool isDemo(Json card) => card['demo'] == true;

/// Loads fictional fixtures. Returns [] when demo mode is off (production-safe default).
final demoProfilesProvider = FutureProvider<List<Json>>((ref) async {
  if (!demoMode) return const [];
  final raw = jsonDecode(await rootBundle.loadString('assets/demo/profiles.json', cache: false)) as Map;
  return [for (final p in raw['profiles'] as List) Map<String, dynamic>.from(p as Map)];
});

const _intentionGroups = <String, Set<String>>{
  'serious_relationship': {'serious_relationship', 'long_term_partner', 'open_to_marriage'},
  'long_term_partner': {'serious_relationship', 'long_term_partner', 'open_to_marriage'},
  'open_to_marriage': {'serious_relationship', 'long_term_partner', 'open_to_marriage'},
  'casual_dating': {'casual_dating', 'still_exploring'},
  'friendship': {'friendship', 'still_exploring'},
  'still_exploring': {'still_exploring', 'casual_dating', 'friendship', 'serious_relationship'},
};

class Compat {
  final int score;
  final List<String> reasons;
  final Map<String, int> signals;
  const Compat(this.score, this.reasons, this.signals);
  Json toJson() => {'score': score, 'reasons': reasons, 'signals': signals};
}

/// Exact port of backend `services/matching.compute` (same weights, same reasons) so demo results
/// are deterministic and explainable the same way real ones are. Parity is covered by a unit test.
Compat computeCompat({
  required String? myIntention,
  required List<String> myInterests,
  required List<String> myValues,
  required Map<String, String> myLifestyle,
  required String? theirIntention,
  required List<String> theirInterests,
  required List<String> theirValues,
  required Map<String, String> theirLifestyle,
}) {
  final sig = <String, int>{};
  final reasons = <String>[];
  if (myIntention != null && theirIntention != null) {
    if (myIntention == theirIntention) {
      sig['intention'] = 35;
      reasons.add('You both want: ${myIntention.replaceAll('_', ' ')}');
    } else if ((_intentionGroups[myIntention] ?? const {}).contains(theirIntention)) {
      sig['intention'] = 35 ~/ 2;
      reasons.add('Your relationship goals are compatible');
    }
  }
  final a = myInterests.toSet(), b = theirInterests.toSet();
  final shared = (a.intersection(b)).toList()..sort();
  if (shared.isNotEmpty) {
    final denom = (a.union(b).length / 2) > 3 ? a.union(b).length / 2 : 3.0;
    final v = (35 * shared.length / denom).floor();
    sig['interests'] = v < 35 ? v : 35;
    reasons.add('Shared interests: ${shared.take(4).join(', ')}');
  }
  final sv = (myValues.toSet().intersection(theirValues.toSet())).toList()..sort();
  if (sv.isNotEmpty) {
    final v = 15 * sv.length ~/ 2;
    sig['values'] = v < 15 ? v : 15;
    reasons.add('Shared values: ${sv.take(3).join(', ')}');
  }
  final same = [for (final k in myLifestyle.keys) if (theirLifestyle[k] == myLifestyle[k]) k];
  if (same.isNotEmpty) {
    final v = 15 * same.length ~/ 3;
    sig['lifestyle'] = v < 15 ? v : 15;
    reasons.add('Similar lifestyle: ${same.take(3).join(', ')}');
  }
  final total = sig.values.fold<int>(0, (x, y) => x + y);
  return Compat(total > 100 ? 100 : total, reasons, sig);
}

/// The signed-in user's declared data, extracted from `/me`.
class MyDeclared {
  final String? intention;
  final List<String> interests, values, genders, interestedIn;
  final Map<String, String> lifestyle;
  final int age, ageMin, ageMax;
  const MyDeclared(this.intention, this.interests, this.values, this.lifestyle, this.genders, this.interestedIn, this.age, this.ageMin, this.ageMax);

  factory MyDeclared.fromMe(Json me) {
    final p = (me['profile'] ?? {}) as Map, i = (me['identity'] ?? {}) as Map;
    List<String> l(dynamic v) => ((v ?? const []) as List).cast<String>();
    return MyDeclared(
      p['relationship_intention'] as String?,
      l(p['interests']),
      l((p['personality'] ?? {})['values']),
      Map<String, String>.from((p['lifestyle'] ?? {}) as Map),
      l(i['gender_identities']),
      l(i['interested_in']),
      (me['age'] ?? 18) as int,
      (i['age_min'] ?? 18) as int,
      (i['age_max'] ?? 99) as int,
    );
  }
}

class DemoFilters {
  final int? ageMin, ageMax;
  final Set<String> intentions;
  final Set<String> interests;
  final double? maxKm;
  const DemoFilters({this.ageMin, this.ageMax, this.intentions = const {}, this.interests = const {}, this.maxKm});
}

const _bands = [(2.5, '< 3 km'), (5.0, '< 5 km'), (10.0, '< 10 km'), (25.0, '< 25 km'), (50.0, '< 50 km'), (100.0, '< 100 km')];

/// Same bucketing as the backend: only coarse bands are ever shown.
String distanceBand(double km) {
  for (final (edge, label) in _bands) {
    if (km < edge) return label;
  }
  return '> 100 km';
}

bool _wants(List<String> interestedIn, List<String> targetGenders) {
  if (interestedIn.isEmpty || interestedIn.contains('everyone')) return true;
  final tags = targetGenders.where((g) => const {'woman', 'man', 'non_binary'}.contains(g)).toSet();
  return tags.isEmpty || tags.intersection(interestedIn.toSet()).isNotEmpty;
}

/// Mutual-interest + age-preference + filters; ranks by deterministic compatibility. Pure function.
List<Json> buildDemoCards(List<Json> all, MyDeclared me, {DemoFilters filters = const DemoFilters(), bool withDistance = false}) {
  final out = <Json>[];
  for (final p in all) {
    final age = p['age'] as int;
    final genders = (p['gender_identities'] as List).cast<String>();
    if (!_wants(me.interestedIn, genders)) continue;
    if (!_wants((p['interested_in'] as List).cast<String>(), me.genders)) continue;
    if (me.age < (p['age_min'] as int) || me.age > (p['age_max'] as int)) continue;
    final lo = filters.ageMin ?? me.ageMin, hi = filters.ageMax ?? me.ageMax;
    if (age < lo || age > hi) continue;
    if (filters.intentions.isNotEmpty && !filters.intentions.contains(p['relationship_intention'])) continue;
    final interests = (p['interests'] as List).cast<String>();
    if (filters.interests.isNotEmpty && filters.interests.intersection(interests.toSet()).isEmpty) continue;
    if (withDistance && filters.maxKm != null && (p['distance_km'] as num) > filters.maxKm!) continue;
    final c = computeCompat(
      myIntention: me.intention, myInterests: me.interests, myValues: me.values, myLifestyle: me.lifestyle,
      theirIntention: p['relationship_intention'] as String?, theirInterests: interests,
      theirValues: (p['values'] as List).cast<String>(), theirLifestyle: Map<String, String>.from(p['lifestyle'] as Map),
    );
    final vis = (p['visibility'] ?? {}) as Map;
    out.add({
      'id': p['id'], 'demo': true, 'display_name': p['display_name'], 'age': age, 'bio': p['bio'],
      'relationship_intention': p['relationship_intention'], 'interests': interests, 'verified': false,
      'occupation': null, 'prompts': p['prompts'], 'photos': p['photos'], 'city': p['city'],
      'lifestyle': p['lifestyle'], 'values': p['values'], 'personality': p['personality'],
      'follow_status': null, 'is_match': false, 'is_private': false,
      if (vis['gender'] == 'public') 'gender_identities': genders,
      'compatibility': c.toJson(),
      if (withDistance) 'distance': distanceBand((p['distance_km'] as num).toDouble()),
      'offset': p['offset'], 'active_hours_ago': p['active_hours_ago'],
    });
  }
  out.sort((a, b) {
    final s = (b['compatibility']['score'] as int).compareTo(a['compatibility']['score'] as int);
    return s != 0 ? s : (a['id'] as int).compareTo(b['id'] as int); // stable, deterministic
  });
  return out;
}
