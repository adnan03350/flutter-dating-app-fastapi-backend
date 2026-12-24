import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/demo.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'visuals.dart';

enum SwipeDir { like, pass }

class SwipeDeckController {
  _SwipeDeckState? _s;
  void swipe(SwipeDir d) => _s?._fling(d);
  int get index => _s?._index ?? 0;
}

/// Tinder-style card stack with drag, rotation, LIKE/PASS stamps and spring-back.
/// Pure presentation: the parent decides what a like or pass does (real API vs. demo no-op).
class SwipeDeck extends StatefulWidget {
  final List<Json> cards;
  final void Function(Json card, SwipeDir dir) onSwipe;
  final void Function(Json card) onOpen;
  final WidgetBuilder emptyBuilder;
  final SwipeDeckController? controller;
  const SwipeDeck({super.key, required this.cards, required this.onSwipe, required this.onOpen, required this.emptyBuilder, this.controller});
  @override
  State<SwipeDeck> createState() => _SwipeDeckState();
}

class _SwipeDeckState extends State<SwipeDeck> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
  Offset _offset = Offset.zero;
  Animation<Offset>? _tween;
  int _index = 0;
  double _width = 360;
  VoidCallback? _onDone;

  @override
  void initState() {
    super.initState();
    widget.controller?._s = this;
    _anim.addListener(() {
      if (_tween != null) setState(() => _offset = _tween!.value);
    });
    _anim.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        final done = _onDone;
        _onDone = null;
        done?.call();
      }
    });
  }

  @override
  void didUpdateWidget(SwipeDeck old) {
    super.didUpdateWidget(old);
    widget.controller?._s = this;
    if (old.cards != widget.cards && !identical(old.cards, widget.cards) && (old.cards.length != widget.cards.length)) {
      _index = 0; // a new result set (filters changed) restarts the deck
      _offset = Offset.zero;
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _animateTo(Offset target, {VoidCallback? then, Curve curve = Curves.easeOutCubic}) {
    _tween = Tween(begin: _offset, end: target).animate(CurvedAnimation(parent: _anim, curve: curve));
    _onDone = then;
    _anim.duration = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 280);
    _anim.forward(from: 0);
  }

  void _fling(SwipeDir dir) {
    if (_index >= widget.cards.length || _anim.isAnimating) return;
    HapticFeedback.mediumImpact();
    final card = widget.cards[_index];
    final sign = dir == SwipeDir.like ? 1.0 : -1.0;
    _animateTo(Offset(sign * _width * 1.6, _offset.dy + 40), then: () {
      setState(() {
        _index++;
        _offset = Offset.zero;
      });
      widget.onSwipe(card, dir);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_index >= widget.cards.length) return widget.emptyBuilder(context);
    return LayoutBuilder(builder: (context, box) {
      _width = box.maxWidth;
      final progress = (_offset.dx.abs() / (_width * 0.4)).clamp(0.0, 1.0);
      final top = widget.cards[_index];
      final next = _index + 1 < widget.cards.length ? widget.cards[_index + 1] : null;
      return Stack(clipBehavior: Clip.none, children: [
        if (next != null)
          Positioned.fill(
            child: Transform.scale(scale: 0.93 + 0.07 * progress, child: Opacity(opacity: 0.7 + 0.3 * progress, child: DeckCard(card: next, top: false))),
          ),
        Positioned.fill(
          child: GestureDetector(
            onTap: () => widget.onOpen(top),
            onPanStart: (_) => _anim.stop(),
            onPanUpdate: (d) => setState(() => _offset += d.delta),
            onPanEnd: (d) {
              final vx = d.velocity.pixelsPerSecond.dx;
              if (_offset.dx > _width * 0.28 || vx > 900) {
                _fling(SwipeDir.like);
              } else if (_offset.dx < -_width * 0.28 || vx < -900) {
                _fling(SwipeDir.pass);
              } else {
                _animateTo(Offset.zero, curve: Curves.elasticOut);
              }
            },
            child: Transform.translate(
              offset: _offset,
              child: Transform.rotate(
                angle: (_offset.dx / _width) * 0.35,
                child: Stack(fit: StackFit.expand, children: [
                  DeckCard(card: top),
                  Positioned(left: 22, top: 70, child: _Stamp('LIKE', Colors.greenAccent, -0.25, (_offset.dx / (_width * 0.3)).clamp(0.0, 1.0))),
                  Positioned(right: 22, top: 70, child: _Stamp('PASS', const Color(0xFFFF6B6B), 0.25, (-_offset.dx / (_width * 0.3)).clamp(0.0, 1.0))),
                ]),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}

class _Stamp extends StatelessWidget {
  final String text;
  final Color color;
  final double angle, opacity;
  const _Stamp(this.text, this.color, this.angle, this.opacity);
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: opacity,
        child: Transform.rotate(angle: angle, child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), decoration: BoxDecoration(border: Border.all(color: color, width: 3), borderRadius: BorderRadius.circular(10)), child: Text(text, style: TextStyle(color: color, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 2)))),
      );
}

/// Round action buttons under the deck.
class DeckActions extends StatelessWidget {
  final VoidCallback onPass, onLike, onInfo;
  const DeckActions({super.key, required this.onPass, required this.onLike, required this.onInfo});
  @override
  Widget build(BuildContext context) {
    Widget btn(IconData i, Color c, double size, VoidCallback f, String tip, {bool filled = false}) => Tooltip(
          message: tip,
          child: Material(
            color: filled ? c : VeoColors.surface,
            shape: CircleBorder(side: BorderSide(color: c.withValues(alpha: 0.7), width: 1.5)),
            elevation: filled ? 8 : 0,
            shadowColor: c,
            child: InkWell(customBorder: const CircleBorder(), onTap: f, child: SizedBox(width: size, height: size, child: Icon(i, color: filled ? Colors.white : c, size: size * 0.46))),
          ),
        );
    return Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
      btn(Icons.close_rounded, const Color(0xFFFF6B6B), 58, onPass, 'Pass'),
      const SizedBox(width: 22),
      btn(Icons.favorite_rounded, VeoColors.pink, 72, onLike, 'Like', filled: true),
      const SizedBox(width: 22),
      btn(Icons.info_outline_rounded, VeoColors.violet, 58, onInfo, 'Open profile'),
    ]);
  }
}
