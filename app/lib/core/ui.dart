import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Layout constants shared by every screen. Widths come from constraints, never from fixed pixel sizes.
class Layout {
  static const double maxContentWidth = 520; // phones fill the screen; tablets get a centred column
  static double gutter(double width) => width < 360 ? 16 : (width < 600 ? 22 : 32);
}

bool reduceMotion(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;

/// Soft glowing dark-purple backdrop used behind all primary screens.
class VeoBackground extends StatelessWidget {
  final Widget child;
  final double glow;
  const VeoBackground({super.key, required this.child, this.glow = 1});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1B0D26), VeoColors.bg, Color(0xFF0B0911)]),
        ),
        child: Stack(children: [
          Positioned(top: -120, right: -80, child: _Blob(color: VeoColors.pink.withValues(alpha: 0.22 * glow), size: 320)),
          Positioned(top: 220, left: -140, child: _Blob(color: VeoColors.violet.withValues(alpha: 0.18 * glow), size: 360)),
          Positioned.fill(child: child),
        ]),
      );
}

class _Blob extends StatelessWidget {
  final Color color;
  final double size;
  const _Blob({required this.color, required this.size});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [color, Colors.transparent]))),
      );
}

/// A scaffold whose body scrolls, never overflows when the keyboard opens, respects every system inset
/// (gesture bar, notch, keyboard) and centres a max-width column on tablets.
/// [bottom] is pinned below the scrolling content and rides above the keyboard.
class VeoPage extends StatelessWidget {
  final Widget child;
  final Widget? bottom;
  final PreferredSizeWidget? appBar;
  final bool background;
  final EdgeInsets? padding;
  final bool centerVertically;
  const VeoPage({super.key, required this.child, this.bottom, this.appBar, this.background = true, this.padding, this.centerVertically = false});

  @override
  Widget build(BuildContext context) {
    final body = LayoutBuilder(builder: (context, box) {
      final g = Layout.gutter(box.maxWidth);
      final pad = padding ?? EdgeInsets.fromLTRB(g, 8, g, 16);
      return Column(children: [
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: pad,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - (bottom == null ? 0 : 0) - pad.vertical)),
              child: Align(
                alignment: centerVertically ? Alignment.center : Alignment.topCenter,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: Layout.maxContentWidth), child: child),
              ),
            ),
          ),
        ),
        if (bottom != null)
          Padding(
            padding: EdgeInsets.fromLTRB(g, 8, g, 16),
            child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: Layout.maxContentWidth), child: bottom)),
          ),
      ]);
    });
    final scaffold = Scaffold(
      backgroundColor: background ? Colors.transparent : VeoColors.bg,
      appBar: appBar,
      resizeToAvoidBottomInset: true,
      body: SafeArea(top: appBar == null, child: body),
    );
    return background ? VeoBackground(child: scaffold) : scaffold;
  }
}

enum VeoButtonStyle { primary, outline, text, gold }

class VeoButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final VeoButtonStyle style;
  const VeoButton({super.key, required this.label, this.onPressed, this.loading = false, this.icon, this.style = VeoButtonStyle.primary});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final fg = style == VeoButtonStyle.gold ? VeoColors.bg : (style == VeoButtonStyle.text ? VeoColors.pink : Colors.white);
    final content = loading
        ? SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: fg))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg))),
          ]);
    final decoration = switch (style) {
      VeoButtonStyle.primary => BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFF2D78), Color(0xFFFF4778), Color(0xFFD34BC8)]), borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: VeoColors.pink.withValues(alpha: enabled ? 0.38 : 0), blurRadius: 22, offset: const Offset(0, 8))]),
      VeoButtonStyle.gold => BoxDecoration(gradient: VeoColors.gold, borderRadius: BorderRadius.circular(16)),
      VeoButtonStyle.outline => BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: VeoColors.pink.withValues(alpha: 0.7), width: 1.4)),
      VeoButtonStyle.text => BoxDecoration(borderRadius: BorderRadius.circular(16)),
    };
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: SizedBox(
        width: double.infinity,
        height: 54,
        child: _fade(
          enabled || loading,
          Material(
            color: Colors.transparent,
            child: Ink(
              decoration: decoration,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: enabled
                    ? () {
                        HapticFeedback.lightImpact();
                        onPressed!();
                      }
                    : null,
                child: Center(child: content),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Opacity creates a layer clipped to the button, which cuts off the glow and leaves a visible box.
  // Only dim when disabled (no glow is drawn then).
  static Widget _fade(bool active, Widget child) => active ? child : Opacity(opacity: 0.45, child: child);
}

class VeoTextField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final IconData? icon;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? action;
  final String? error;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofill;
  final int maxLines;
  final int? maxLength;
  const VeoTextField({super.key, required this.controller, required this.label, this.icon, this.obscure = false, this.keyboardType, this.action, this.error, this.onChanged, this.onSubmitted, this.autofill, this.maxLines = 1, this.maxLength});
  @override
  State<VeoTextField> createState() => _VeoTextFieldState();
}

class _VeoTextFieldState extends State<VeoTextField> {
  late bool _hidden = widget.obscure;
  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: _hidden,
        maxLines: widget.obscure ? 1 : widget.maxLines,
        maxLength: widget.maxLength,
        keyboardType: widget.keyboardType,
        textInputAction: widget.action,
        autofillHints: widget.autofill,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        scrollPadding: const EdgeInsets.only(bottom: 120), // keeps the focused field clear of the keyboard
        style: const TextStyle(fontSize: 16),
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: widget.error,
          counterText: '',
          prefixIcon: widget.icon == null ? null : Icon(widget.icon, size: 20, color: VeoColors.muted),
          suffixIcon: widget.obscure ? IconButton(tooltip: _hidden ? 'Show password' : 'Hide password', icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20), onPressed: () => setState(() => _hidden = !_hidden)) : null,
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: VeoColors.pink.withValues(alpha: 0.25))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: VeoColors.pink, width: 1.6)),
          errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFFF6B6B))),
          focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFFF6B6B), width: 1.6)),
        ),
      );
}

/// Animated selection card used throughout onboarding.
class SelectCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  final bool compact; // grid tile layout
  const SelectCard({super.key, required this.title, required this.selected, required this.onTap, this.subtitle, this.icon, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final dur = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 220);
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: AnimatedContainer(
        duration: dur,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: selected ? VeoColors.pink.withValues(alpha: 0.14) : VeoColors.surface.withValues(alpha: 0.85),
          border: Border.all(color: selected ? VeoColors.pink : Colors.white12, width: selected ? 1.6 : 1),
          boxShadow: selected ? [BoxShadow(color: VeoColors.pink.withValues(alpha: 0.3), blurRadius: 18)] : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 18 : 14),
              child: compact
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (icon != null) Icon(icon, size: 30, color: selected ? VeoColors.pink : VeoColors.violet),
                      const SizedBox(height: 10),
                      Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    ])
                  : Row(children: [
                      if (icon != null) ...[Icon(icon, size: 24, color: selected ? VeoColors.pink : VeoColors.violet), const SizedBox(width: 14)],
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: const TextStyle(color: VeoColors.muted, fontSize: 13))),
                        ]),
                      ),
                      AnimatedScale(duration: dur, scale: selected ? 1 : 0, child: const Icon(Icons.check_circle, color: VeoColors.pink)),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pill chip with consistent styling (filters, interests).
class VeoChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  const VeoChip(this.label, {super.key, this.selected = false, this.onTap, this.icon});
  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        selected: selected,
        child: AnimatedContainer(
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: selected ? VeoColors.pink : VeoColors.surfaceHi.withValues(alpha: 0.8),
            border: Border.all(color: selected ? VeoColors.pink : Colors.white12),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 16, color: selected ? Colors.white : VeoColors.muted), const SizedBox(width: 6)],
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: selected ? Colors.white : Colors.white70))),
              ]),
            ),
          ),
        ),
      );
}

/// Segmented, animated progress bar for multi-step flows.
class StepProgress extends StatelessWidget {
  final int step; // 0-based
  final int total;
  const StepProgress({super.key, required this.step, required this.total});
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Step ${step + 1} of $total',
        child: Row(children: [
          for (var i = 0; i < total; i++)
            Expanded(
              child: Container(
                height: 5,
                margin: EdgeInsets.only(right: i == total - 1 ? 0 : 5),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: Colors.white12),
                child: AnimatedFractionallySizedBox(
                  duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.centerLeft,
                  widthFactor: i <= step ? 1 : 0,
                  child: Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: VeoColors.brand)),
                ),
              ),
            ),
        ]),
      );
}

/// Pulsing placeholder for loading states.
class Skeleton extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 12});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(widget.radius), color: Color.lerp(VeoColors.surface, VeoColors.surfaceHi, reduceMotion(context) ? 0.5 : _c.value)),
        ),
      );
}

class CardSkeletonList extends StatelessWidget {
  const CardSkeletonList({super.key});
  @override
  Widget build(BuildContext context) => ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
        for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsets.only(bottom: 16), child: Skeleton(height: 220, radius: 28)),
      ]);
}

class DemoBadge extends StatelessWidget {
  final bool small;
  const DemoBadge({super.key, this.small = false});
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Demo profile, fictional',
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: small ? 7 : 10, vertical: small ? 3 : 5),
          decoration: BoxDecoration(color: const Color(0xFFFFC107), borderRadius: BorderRadius.circular(10)),
          child: Text(small ? 'DEMO' : 'DEMO · FICTIONAL', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: small ? 10 : 11, letterSpacing: 0.6)),
        ),
      );
}

/// Animated circular compatibility indicator. [score] comes from declared-data matching only.
class CompatRing extends StatelessWidget {
  final int score;
  final double size;
  const CompatRing({super.key, required this.score, this.size = 52});
  @override
  Widget build(BuildContext context) => Semantics(
        label: '$score percent shared on declared preferences',
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: score / 100),
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => SizedBox(
            width: size,
            height: size,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox(width: size, height: size, child: CircularProgressIndicator(value: v, strokeWidth: size / 12, color: VeoColors.pink, backgroundColor: Colors.white24)),
              Text('${(v * 100).round()}%', style: TextStyle(fontSize: size / 3.6, fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      );
}

class VeoNavItem {
  final IconData icon, activeIcon;
  final String label;
  const VeoNavItem(this.icon, this.activeIcon, this.label);
}

/// Bottom navigation: labels never wrap, items share width equally, bottom inset handled by the parent SafeArea.
class VeoNavBar extends StatelessWidget {
  final int index;
  final List<VeoNavItem> items;
  final ValueChanged<int> onTap;
  const VeoNavBar({super.key, required this.index, required this.items, required this.onTap});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: VeoColors.surface.withValues(alpha: 0.96), border: Border(top: BorderSide(color: VeoColors.pink.withValues(alpha: 0.18)))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 62,
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    label: items[i].label,
                    child: InkWell(
                      onTap: () => onTap(i),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        AnimatedScale(duration: const Duration(milliseconds: 180), scale: i == index ? 1.12 : 1, child: Icon(i == index ? items[i].activeIcon : items[i].icon, size: 24, color: i == index ? VeoColors.pink : VeoColors.muted)),
                        const SizedBox(height: 3),
                        FittedBox(fit: BoxFit.scaleDown, child: Text(items[i].label, maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500, color: i == index ? VeoColors.pink : VeoColors.muted))),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}

Future<bool?> showVeoDialog(BuildContext context, {required String title, required String message, String confirm = 'OK', String? cancel, bool danger = false}) => showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VeoColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: VeoColors.pink.withValues(alpha: 0.2))),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(message, style: const TextStyle(color: VeoColors.muted, height: 1.4)),
        actions: [
          if (cancel != null) TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(confirm, style: TextStyle(color: danger ? const Color(0xFFFF6B6B) : VeoColors.pink, fontWeight: FontWeight.w700))),
        ],
      ),
    );

/// Grouped settings rows with consistent padding and tap targets.
class SettingsGroup extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const SettingsGroup({super.key, this.title, required this.children});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null) Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 8), child: Text(title!.toUpperCase(), style: const TextStyle(color: VeoColors.champagne, letterSpacing: 1.3, fontSize: 12, fontWeight: FontWeight.w800))),
        Material(
          color: VeoColors.surface.withValues(alpha: 0.9), // Material (not a coloured box) so ListTile ink splashes stay visible
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Colors.white10)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              children[i],
              if (i != children.length - 1) const Divider(height: 1, indent: 56, color: Colors.white10),
            ],
          ]),
        ),
      ]);
}

class SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;
  const SettingsTile({super.key, required this.icon, required this.title, this.subtitle, this.onTap, this.trailing, this.danger = false});
  @override
  Widget build(BuildContext context) => ListTile(
        minVerticalPadding: 12,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        leading: Icon(icon, color: danger ? const Color(0xFFFF6B6B) : VeoColors.pink),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: danger ? const Color(0xFFFF6B6B) : null)),
        subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: VeoColors.muted, fontSize: 12.5)),
        trailing: trailing ?? (onTap == null ? null : const Icon(Icons.chevron_right, color: VeoColors.muted)),
        onTap: onTap,
      );
}

class SettingsSwitch extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const SettingsSwitch({super.key, required this.icon, required this.title, this.subtitle, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        secondary: Icon(icon, color: VeoColors.pink),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: VeoColors.muted, fontSize: 12.5)),
        value: value,
        activeThumbColor: Colors.white,
        activeTrackColor: VeoColors.pink,
        onChanged: onChanged,
      );
}
