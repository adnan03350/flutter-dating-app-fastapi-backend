import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/demo.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart' show VeoAvatar, pretty;

/// A profile photo source: bundled asset (demo) or network URL (real, already moderated).
class PhotoSource {
  final String path;
  final bool asset;
  const PhotoSource(this.path, this.asset);
}

List<PhotoSource> photoSources(Json card) {
  if (isDemo(card)) return [for (final p in (card['photos'] as List? ?? const [])) PhotoSource(p as String, true)];
  return [
    for (final m in (card['media'] as List? ?? const []))
      if ((m as Map)['kind'] == 'photo' && m['url'] != null) PhotoSource(mediaUrl(m['url'] as String), false),
  ];
}

/// Fills its box with the photo, or a deterministic gradient + initial when no photo exists.
class ProfileImage extends StatelessWidget {
  final Json card;
  final int index;
  final BoxFit fit;
  const ProfileImage(this.card, {super.key, this.index = 0, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final photos = photoSources(card);
    final name = card['display_name'] as String? ?? '?';
    Widget fallback() => _GradientPlaceholder(name: name);
    if (photos.isEmpty || index >= photos.length) return fallback();
    final p = photos[index];
    return p.asset
        ? Image.asset(p.path, fit: fit, alignment: Alignment.topCenter, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => fallback())
        : Image.network(p.path, fit: fit, alignment: Alignment.topCenter, errorBuilder: (_, _, _) => fallback(), loadingBuilder: (_, child, prog) => prog == null ? child : const Skeleton(radius: 0, height: double.infinity));
  }
}

class _GradientPlaceholder extends StatelessWidget {
  final String name;
  const _GradientPlaceholder({required this.name});
  @override
  Widget build(BuildContext context) {
    final seed = name.codeUnits.fold<int>(0, (a, b) => a + b);
    final hue = (seed * 37) % 360;
    return LayoutBuilder(builder: (_, box) {
      final size = box.biggest.shortestSide.isFinite ? box.biggest.shortestSide : 120.0;
      return Container(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [HSLColor.fromAHSL(1, hue.toDouble(), 0.55, 0.32).toColor(), HSLColor.fromAHSL(1, ((hue + 60) % 360).toDouble(), 0.6, 0.18).toColor()])),
        alignment: Alignment.center,
        child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: TextStyle(fontSize: size * 0.4, fontWeight: FontWeight.w800, color: Colors.white.withValues(alpha: 0.85))),
      );
    });
  }
}

/// Round avatar that uses the photo when available.
class PhotoAvatar extends StatelessWidget {
  final Json card;
  final double size;
  const PhotoAvatar(this.card, {super.key, this.size = 56});
  @override
  Widget build(BuildContext context) {
    if (photoSources(card).isEmpty) return VeoAvatar(card['display_name'] as String? ?? '?', size: size);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
      clipBehavior: Clip.antiAlias,
      child: ProfileImage(card),
    );
  }
}

String locationLine(Json c) {
  if (c['distance'] != null) return '${c['distance']} away';
  if (c['city'] != null) return '${c['city']}';
  return '';
}

const _bottomShade = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xE6000000)], stops: [0.45, 1]);

/// Grid tile used in Browse and Nearby lists: photo, name, age, distance, compatibility.
class ProfileTile extends StatelessWidget {
  final Json card;
  final VoidCallback onTap;
  final VoidCallback? onLike;
  const ProfileTile({super.key, required this.card, required this.onTap, this.onLike});

  @override
  Widget build(BuildContext context) {
    final comp = card['compatibility'] as Map?;
    final score = (comp?['score'] as int?) ?? 0;
    return Semantics(
      button: true,
      label: '${card['display_name']}, ${card['age']}${isDemo(card) ? ', demo profile' : ''}',
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(fit: StackFit.expand, children: [
            ProfileImage(card),
            const DecoratedBox(decoration: BoxDecoration(gradient: _bottomShade)),
            if (isDemo(card)) const Positioned(left: 8, top: 8, child: DemoBadge(small: true)),
            if (score > 0) Positioned(right: 8, top: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)), child: Text('$score%', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)))),
            Positioned(
              left: 12,
              right: 44,
              bottom: 12,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${card['display_name']}, ${card['age']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if (locationLine(card).isNotEmpty) Text(locationLine(card), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
            if (onLike != null)
              Positioned(
                right: 4,
                bottom: 4,
                child: IconButton(tooltip: 'Like', onPressed: onLike, icon: const Icon(Icons.favorite_border, color: VeoColors.pink)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Full-bleed card for the swipe deck.
class DeckCard extends StatelessWidget {
  final Json card;
  final bool top;
  const DeckCard({super.key, required this.card, this.top = true});

  @override
  Widget build(BuildContext context) {
    final comp = card['compatibility'] as Map?;
    final reasons = ((comp?['reasons'] ?? const []) as List).cast<String>();
    final interests = (card['interests'] as List).cast<String>();
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: Stack(fit: StackFit.expand, children: [
        ProfileImage(card),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xF2000000)], stops: [0.35, 1]))),
        if (isDemo(card)) const Positioned(left: 14, top: 14, child: DemoBadge()),
        if (((comp?['score'] as int?) ?? 0) > 0) Positioned(right: 14, top: 14, child: Container(padding: const EdgeInsets.all(6), decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle), child: CompatRing(score: comp!['score'] as int, size: 50))),
        Positioned(
          left: 18,
          right: 18,
          bottom: 18,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Flexible(child: Text('${card['display_name']}, ${card['age']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
              if (card['verified'] == true) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.verified, color: Color(0xFF4DA3FF))),
            ]),
            if (locationLine(card).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Row(children: [const Icon(Icons.place_outlined, size: 15, color: Colors.white70), const SizedBox(width: 4), Flexible(child: Text(locationLine(card), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)))])),
            if (card['relationship_intention'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(pretty(card['relationship_intention'] as String), style: const TextStyle(color: VeoColors.champagne, fontWeight: FontWeight.w700))),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final i in interests.take(4)) _Tag(pretty(i))]),
            if (reasons.isNotEmpty && top) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [const Icon(Icons.auto_awesome, size: 15, color: VeoColors.champagne), const SizedBox(width: 6), Expanded(child: Text(reasons.first, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Colors.white70)))])),
          ]),
        ),
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)), child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)));
}
