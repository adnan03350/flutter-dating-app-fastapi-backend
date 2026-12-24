import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';

class _Slide {
  final String title, body;
  final int scene;
  const _Slide(this.title, this.body, this.scene);
}

const _slides = [
  _Slide('More than dating', 'Meaningful romantic connections with real people who want what you want.', 0),
  _Slide('Discover your chemistry', 'See why you click: shared goals, interests and values you both declared. No mystery scores.', 1),
  _Slide('Find people near you', 'Nearby is opt-in and private. We only ever show an approximate area, never your exact location.', 2),
  _Slide('Your story starts here', 'Create your profile in a couple of minutes. Share only what you\'re comfortable with.', 3),
];

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeState();
}

class _WelcomeState extends State<WelcomeScreen> with SingleTickerProviderStateMixin {
  final _page = PageController();
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  int _i = 0;

  @override
  void dispose() {
    _page.dispose();
    _float.dispose();
    super.dispose();
  }

  void _next() {
    if (_i < _slides.length - 1) {
      _page.nextPage(duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    } else {
      context.go('/signup');
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _i == _slides.length - 1;
    return Scaffold(
      backgroundColor: VeoColors.bg,
      body: VeoBackground(
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
              child: Row(children: [
                ShaderMask(shaderCallback: (r) => VeoColors.brand.createShader(r), child: const Text('VEO', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: -1, color: Colors.white))),
                const Spacer(),
                AnimatedOpacity(opacity: last ? 0 : 1, duration: const Duration(milliseconds: 200), child: TextButton(onPressed: last ? null : () => _page.animateToPage(_slides.length - 1, duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic), child: const Text('Skip'))),
              ]),
            ),
            Expanded(
              child: PageView.builder(
                controller: _page,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (_, i) => _SlideView(slide: _slides[i], float: _float),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(Layout.gutter(MediaQuery.sizeOf(context).width), 4, Layout.gutter(MediaQuery.sizeOf(context).width), 14),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: Layout.maxContentWidth),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (var k = 0; k < _slides.length; k++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          height: 8,
                          width: k == _i ? 26 : 8,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: k == _i ? VeoColors.pink : Colors.white24),
                        ),
                    ]),
                    const SizedBox(height: 18),
                    VeoButton(label: last ? 'Create account' : 'Continue', onPressed: _next),
                    const SizedBox(height: 4),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      child: last ? VeoButton(label: 'I already have an account', style: VeoButtonStyle.text, onPressed: () => context.go('/signin')) : const SizedBox(height: 54, width: double.infinity, child: Center(child: Text('VEO is for adults 18+', style: TextStyle(color: VeoColors.muted, fontSize: 12)))),
                    ),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  final _Slide slide;
  final Animation<double> float;
  const _SlideView({required this.slide, required this.float});
  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    return LayoutBuilder(builder: (context, box) {
      final g = Layout.gutter(box.maxWidth);
      return Column(children: [
        Expanded(
          child: AnimatedBuilder(
            animation: float,
            builder: (_, _) => CustomPaint(size: Size.infinite, painter: _ScenePainter(slide.scene, still ? 0.25 : float.value)),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: g),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: Layout.maxContentWidth, maxHeight: box.maxHeight * 0.42),
            child: SingleChildScrollView(
              child: Column(children: [
                Text(slide.title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontSize: box.maxWidth < 360 ? 24 : 30, height: 1.1, color: Colors.white)),
                const SizedBox(height: 12),
                Text(slide.body, textAlign: TextAlign.center, style: const TextStyle(color: VeoColors.muted, fontSize: 15.5, height: 1.45)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ]);
    });
  }
}

/// Original illustrations (no photography): dusk gradient + silhouettes, orbit, map, heart.
class _ScenePainter extends CustomPainter {
  final int scene;
  final double t; // 0..1 looping
  _ScenePainter(this.scene, this.t);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final c = Offset(w / 2, h * 0.52);
    final r = math.min(w, h) * 0.34;
    final bob = math.sin(t * 2 * math.pi) * 4;

    // glow
    canvas.drawCircle(c, r * 1.7, Paint()..shader = RadialGradient(colors: [VeoColors.pink.withValues(alpha: 0.35), Colors.transparent]).createShader(Rect.fromCircle(center: c, radius: r * 1.7)));

    // stars
    final star = Paint()..color = Colors.white.withValues(alpha: 0.55);
    for (var i = 0; i < 26; i++) {
      final x = (math.sin(i * 12.9898) * 43758.5453).abs() % 1 * w;
      final y = (math.sin(i * 78.233) * 12345.678).abs() % 1 * h * 0.7;
      canvas.drawCircle(Offset(x, y), 0.8 + (i % 3) * 0.5, star..color = Colors.white.withValues(alpha: 0.25 + 0.3 * ((math.sin(t * 6.28 + i) + 1) / 2)));
    }

    switch (scene) {
      case 1: // orbit
        final ring = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = VeoColors.violet.withValues(alpha: 0.5);
        for (var k = 1; k <= 3; k++) {
          canvas.drawCircle(c, r * (0.45 + 0.4 * k), ring);
        }
        for (var i = 0; i < 9; i++) {
          final ringIdx = 1 + i % 3;
          final a = (i / 9) * 2 * math.pi + t * 2 * math.pi * (ringIdx.isEven ? -1 : 1) / (ringIdx + 1);
          final p = c + Offset(math.cos(a), math.sin(a)) * (r * (0.45 + 0.4 * ringIdx));
          canvas.drawCircle(p, 11, Paint()..shader = const LinearGradient(colors: [VeoColors.pink, VeoColors.violet]).createShader(Rect.fromCircle(center: p, radius: 11)));
        }
        _heart(canvas, c, r * 0.32, VeoColors.pink);
      case 2: // map
        final grid = Paint()..color = Colors.white.withValues(alpha: 0.07)..strokeWidth = 1;
        for (var x = 0.0; x < w; x += 34) {
          canvas.drawLine(Offset(x, h * 0.1), Offset(x, h), grid);
        }
        for (var y = h * 0.1; y < h; y += 34) {
          canvas.drawLine(Offset(0, y), Offset(w, y), grid);
        }
        final pulse = (t * 2) % 1;
        canvas.drawCircle(c, r * (0.3 + pulse * 0.9), Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = VeoColors.pink.withValues(alpha: 1 - pulse));
        canvas.drawCircle(c, 9, Paint()..color = VeoColors.pink);
        for (final o in const [Offset(-0.7, -0.5), Offset(0.8, -0.2), Offset(-0.5, 0.7), Offset(0.6, 0.6)]) {
          final p = c + o * r;
          canvas.drawCircle(p, 15, Paint()..color = VeoColors.surfaceHi);
          canvas.drawCircle(p, 15, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white70);
        }
      default: // couple
        _person(canvas, Offset(c.dx - r * 0.42, c.dy + bob), r, const Color(0xFF2A1740), 0.18);
        _person(canvas, Offset(c.dx + r * 0.42, c.dy - bob), r, const Color(0xFF3A1648), -0.18);
        _heart(canvas, Offset(c.dx, c.dy - r * 1.05 + bob), r * (scene == 3 ? 0.3 : 0.22), VeoColors.pink);
    }
  }

  void _person(Canvas canvas, Offset base, double r, Color color, double lean) {
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(lean);
    final paint = Paint()..color = color;
    final edge = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = VeoColors.pink.withValues(alpha: 0.55);
    final body = RRect.fromRectAndCorners(Rect.fromCenter(center: Offset(0, r * 0.75), width: r * 0.95, height: r * 1.3), topLeft: Radius.circular(r * 0.5), topRight: Radius.circular(r * 0.5));
    canvas.drawRRect(body, paint);
    canvas.drawRRect(body, edge);
    canvas.drawCircle(Offset(0, -r * 0.1), r * 0.24, paint);
    canvas.drawCircle(Offset(0, -r * 0.1), r * 0.24, edge);
    canvas.restore();
  }

  void _heart(Canvas canvas, Offset c, double size, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy + size * 0.9)
      ..cubicTo(c.dx - size * 1.6, c.dy - size * 0.2, c.dx - size * 0.6, c.dy - size * 1.3, c.dx, c.dy - size * 0.4)
      ..cubicTo(c.dx + size * 0.6, c.dy - size * 1.3, c.dx + size * 1.6, c.dy - size * 0.2, c.dx, c.dy + size * 0.9);
    canvas.drawShadow(p, color, 14, true);
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.t != t || old.scene != scene;
}
