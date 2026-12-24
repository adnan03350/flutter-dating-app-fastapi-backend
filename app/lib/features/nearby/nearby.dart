import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
import '../../core/demo.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart' show StateView, toast;
import '../discover/discover.dart';
import '../discover/visuals.dart';

/// Production tile provider. OpenStreetMap's public tile servers forbid heavy/commercial use, so release
/// builds must supply a licensed provider, e.g.
///   --dart-define=TILE_URL=https://api.maptiler.com/maps/streets-v2-dark/{z}/{x}/{y}.png?key=YOUR_KEY
///   --dart-define=TILE_ATTRIBUTION="© MapTiler © OpenStreetMap contributors"
const tileUrl = String.fromEnvironment('TILE_URL');
const tileAttribution = String.fromEnvironment('TILE_ATTRIBUTION', defaultValue: '© OpenStreetMap contributors');
/// Tests set this to avoid network tile requests.
@visibleForTesting
bool debugDisableTiles = false;
bool get tilesConfigured => !debugDisableTiles && (tileUrl.isNotEmpty || !kReleaseMode); // debug falls back to OSM for development only
final String effectiveTileUrl = tileUrl.isNotEmpty ? tileUrl : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// A fixed, fictional centre for the demo simulation. It is NOT the user's location and is never mixed with it.
const demoCenter = LatLng(51.5074, -0.1278);

class NearbyFiltersNotifier extends Notifier<DiscoverFilters> {
  @override
  DiscoverFilters build() => const DiscoverFilters();
  void set(DiscoverFilters f) => state = f;
}

final nearbyFiltersProvider = NotifierProvider<NearbyFiltersNotifier, DiscoverFilters>(NearbyFiltersNotifier.new);

class NearbyData {
  final List<Json> items;
  final bool withheld;
  final LatLng? center;
  const NearbyData(this.items, {this.withheld = false, this.center});
}

/// Real nearby results from the privacy-preserving backend (opt-in, k-anonymity, coarse distance bands).
final realNearbyProvider = FutureProvider.autoDispose.family<NearbyData, String>((ref, view) async {
  final f = ref.watch(nearbyFiltersProvider);
  final r = Map<String, dynamic>.from(await ref.read(apiProvider).get('/nearby/$view', q: {
    'age_min': f.age.start.round(),
    'age_max': f.age.end.round(),
    'max_km': f.maxKm.round(),
    if (f.intentions.isNotEmpty) 'intentions': f.intentions.toList(),
  }));
  var items = (r['items'] as List).cast<Json>();
  if (f.interests.isNotEmpty) {
    items = items.where((p) => f.interests.intersection(((p['interests'] ?? const []) as List).cast<String>().toSet()).isNotEmpty).toList();
  }
  final c = r['center'] as Map?;
  return NearbyData(items, withheld: r['withheld_for_privacy'] == true, center: c == null ? null : LatLng((c['lat'] as num).toDouble(), (c['lng'] as num).toDouble()));
});

/// Simulated nearby people (DEMO_MODE only): fictional profiles at fictional distances around [demoCenter].
final demoNearbyProvider = FutureProvider.autoDispose<NearbyData>((ref) async {
  if (!demoMode) return const NearbyData([]);
  final f = ref.watch(nearbyFiltersProvider);
  final all = await ref.watch(demoProfilesProvider.future);
  final me = MyDeclared.fromMe(await ref.watch(meProvider.future));
  final cards = buildDemoCards(all, me, filters: f.toDemo(distance: true), withDistance: true);
  return NearbyData(cards, center: demoCenter);
});

class NearbyScreen extends ConsumerStatefulWidget {
  const NearbyScreen({super.key});
  @override
  ConsumerState<NearbyScreen> createState() => _NearbyState();
}

class _NearbyState extends ConsumerState<NearbyScreen> {
  bool _map = true;
  bool? _demoView; // null => choose automatically
  bool _busy = false;
  Json? _selected;

  Future<void> _enable() async {
    setState(() => _busy = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) toast(context, 'Location permission is needed to use Nearby.');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low));
      final api = ref.read(apiProvider);
      // The server snaps this to a ~2 km grid cell and never stores the exact point.
      await api.put('/me/location', {'lat': pos.latitude, 'lng': pos.longitude});
      await api.put('/me/nearby', {'enabled': true});
      ref.invalidate(meProvider);
      ref.invalidate(realNearbyProvider);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'Could not get your location.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disable() async {
    await ref.read(apiProvider).put('/me/nearby', {'enabled': false});
    ref.invalidate(meProvider);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final filters = ref.watch(nearbyFiltersProvider);
    final realOn = me.value?['nearby_enabled'] == true;
    final demoView = demoMode && (_demoView ?? !realOn);
    return VeoBackground(
      glow: 0.6,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Nearby', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 24)),
          actions: [
            IconButton(tooltip: 'Filters', icon: Badge(isLabelVisible: filters.active, smallSize: 8, child: const Icon(Icons.tune)), onPressed: () => showFilterSheet(context, initial: filters, distance: true, onApply: (f) => ref.read(nearbyFiltersProvider.notifier).set(f))),
            if (realOn && !demoView) PopupMenuButton<String>(onSelected: (_) => _disable(), itemBuilder: (_) => const [PopupMenuItem(value: 'off', child: Text('Turn off Nearby visibility'))]),
          ],
        ),
        body: Column(children: [
          if (demoMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: false, label: Text('Real nearby'), icon: Icon(Icons.my_location, size: 18)), ButtonSegment(value: true, label: Text('Demo simulation'), icon: Icon(Icons.science_outlined, size: 18))],
                selected: {demoView},
                onSelectionChanged: (s) => setState(() {
                  _demoView = s.first;
                  _selected = null;
                }),
              ),
            ),
          if (demoView) const DemoBanner('SIMULATED — fictional people at fictional distances around a fixed demo area. This is not your location and none of it is real.'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: true, icon: Icon(Icons.map_outlined), label: Text('Map')), ButtonSegment(value: false, icon: Icon(Icons.view_agenda_outlined), label: Text('List'))],
              selected: {_map},
              onSelectionChanged: (s) => setState(() => _map = s.first),
            ),
          ),
          Expanded(
            child: demoView
                ? _results(ref.watch(demoNearbyProvider), demo: true)
                : me.when(
                    loading: () => const Center(child: CircularProgressIndicator()),
                    error: (e, _) => StateView(icon: Icons.cloud_off_rounded, title: 'Something went wrong', message: '$e', action: OutlinedButton(onPressed: () => ref.invalidate(meProvider), child: const Text('Try again'))),
                    data: (m) => m['nearby_enabled'] != true
                        ? StateView(
                            icon: Icons.location_searching,
                            title: 'Discover people nearby',
                            message: 'Nearby is opt-in. We only use an approximate area (about 2 km) — never your exact location — and you appear to others only while it\'s on.',
                            action: SizedBox(width: 240, child: VeoButton(label: 'Turn on Nearby', loading: _busy, onPressed: _enable)),
                          )
                        : _results(ref.watch(realNearbyProvider(_map ? 'map' : 'list')), demo: false),
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _results(AsyncValue<NearbyData> data, {required bool demo}) => data.when(
        loading: () => _map ? const Center(child: CircularProgressIndicator()) : const CardSkeletonList(),
        error: (e, _) => StateView(icon: Icons.cloud_off_rounded, title: 'Couldn\'t load Nearby', message: '$e', action: OutlinedButton(onPressed: () => demo ? ref.invalidate(demoNearbyProvider) : ref.invalidate(realNearbyProvider), child: const Text('Try again'))),
        data: (d) {
          if (!demo && d.withheld) {
            return const StateView(icon: Icons.shield_outlined, title: 'Not enough people nearby yet', message: 'To protect everyone\'s privacy, VEO only shows Nearby results when several opted-in people share your area.');
          }
          if (d.items.isEmpty) return const StateView(icon: Icons.people_outline, title: 'No one matches these filters', message: 'Try widening distance or age range.');
          return _map
              ? _MapView(data: d, demo: demo, selected: _selected, onSelect: (c) => setState(() => _selected = c))
              : RefreshIndicator(
                  onRefresh: () async => demo ? ref.invalidate(demoNearbyProvider) : ref.invalidate(realNearbyProvider),
                  child: ListView.builder(padding: const EdgeInsets.symmetric(horizontal: 16), itemCount: d.items.length, itemBuilder: (_, i) => ProfileCard(profile: d.items[i], onChanged: () => demo ? null : ref.invalidate(realNearbyProvider))),
                );
        },
      );
}

class _MapView extends ConsumerStatefulWidget {
  final NearbyData data;
  final bool demo;
  final Json? selected;
  final ValueChanged<Json?> onSelect;
  const _MapView({required this.data, required this.demo, required this.selected, required this.onSelect});
  @override
  ConsumerState<_MapView> createState() => _MapViewState();
}

class _MapViewState extends ConsumerState<_MapView> {
  final _controller = MapController();

  LatLng _pos(Json p, LatLng center) {
    if (widget.demo) {
      final o = (p['offset'] as List).cast<num>();
      return LatLng(center.latitude + o[0] * 0.28, center.longitude + o[1] * 0.45);
    }
    final m = p['marker'] as Map;
    return LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final center = d.center ?? demoCenter;
    final sel = widget.selected != null && d.items.any((i) => i['id'] == widget.selected!['id']) ? widget.selected : null;
    return Stack(children: [
      FlutterMap(
        mapController: _controller,
        // Zoom is capped so a map can never reveal street-level precision.
        options: MapOptions(initialCenter: center, initialZoom: widget.demo ? 9.4 : 12, minZoom: 6, maxZoom: 14, backgroundColor: const Color(0xFF14101C), onTap: (_, _) => widget.onSelect(null)),
        children: [
          if (tilesConfigured) TileLayer(urlTemplate: effectiveTileUrl, userAgentPackageName: 'com.veo.veo_app'),
          MarkerLayer(markers: [
            Marker(point: center, width: 44, height: 44, child: Icon(widget.demo ? Icons.science_outlined : Icons.my_location, color: VeoColors.violet, size: 30)),
            for (final p in d.items)
              Marker(
                point: _pos(p, center),
                width: 52,
                height: 52,
                child: GestureDetector(
                  onTap: () {
                    widget.onSelect(p);
                    _controller.move(_pos(p, center), _controller.camera.zoom);
                  },
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 180),
                    scale: sel != null && sel['id'] == p['id'] ? 1.25 : 1,
                    child: Container(decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: VeoColors.pink.withValues(alpha: sel != null && sel['id'] == p['id'] ? 0.7 : 0.25), blurRadius: 14)]), child: PhotoAvatar(p, size: 46)),
                  ),
                ),
              ),
          ]),
          if (tilesConfigured) const RichAttributionWidget(attributions: [TextSourceAttribution(tileAttribution)]),
        ],
      ),
      if (!tilesConfigured) const Align(alignment: Alignment.topCenter, child: Padding(padding: EdgeInsets.all(8), child: Chip(label: Text('Map tiles not configured (TILE_URL) — showing positions only')))),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (c, a) => SlideTransition(position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a), child: FadeTransition(opacity: a, child: c)),
          child: sel == null
              ? Container(
                  key: const ValueKey('count'),
                  margin: const EdgeInsets.all(14),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: VeoColors.surface.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(18)),
                  child: Text('${d.items.length} ${d.items.length == 1 ? 'person' : 'people'} ${widget.demo ? 'in the simulation' : 'nearby'} · distances shown as approximate bands', style: const TextStyle(fontSize: 12.5, color: VeoColors.muted)),
                )
              : SafeArea(top: false, child: OrbitPreview(key: ValueKey(sel['id']), card: sel, onOpen: () => showProfileSheet(context, ref, sel))),
        ),
      ),
    ]);
  }
}
