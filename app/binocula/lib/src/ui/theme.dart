/// Look and shared widgets (design 5.10 rules: touch targets of at least
/// 64 logical pixels, animations under 300 ms, calm visuals; design 8: one
/// thing on screen, no reading required for the child).
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Smallest touch target on any screen, logical pixels.
const double kTouchTarget = 64;

/// Longest animation.
const Duration kAnimation = Duration(milliseconds: 250);

/// Calm sky blue.
const Color kPrimary = Color(0xFF3A7BD5);

/// Warm accent for Play and celebration.
const Color kAccent = Color(0xFFFFB84D);

/// Soft green for done.
const Color kDone = Color(0xFF4CB782);

/// Page background.
const Color kBackground = Color(0xFFF6F8FB);

/// Text.
const Color kInk = Color(0xFF1F2A37);

/// The app theme.
ThemeData binoculaTheme() {
  final base = ThemeData(
    colorSchemeSeed: kPrimary,
    scaffoldBackgroundColor: kBackground,
    brightness: Brightness.light,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: kInk, displayColor: kInk),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(kTouchTarget, kTouchTarget),
        textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(kTouchTarget, kTouchTarget),
        textStyle: const TextStyle(fontSize: 18),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(kTouchTarget, kTouchTarget),
        iconSize: 32,
      ),
    ),
  );
}

/// A large round button with an icon and a label under it: the child's
/// controls (Play, pause, pick) and the parent's primary actions.
class BigRoundButton extends StatelessWidget {
  /// Creates the button.
  const BigRoundButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color = kPrimary,
    this.size = 112,
    this.showLabel = true,
    super.key,
  });

  /// The icon.
  final IconData icon;

  /// Accessibility label and, when [showLabel], caption.
  final String label;

  /// Tap handler; null disables.
  final VoidCallback? onPressed;

  /// Fill colour.
  final Color color;

  /// Diameter, at least [kTouchTarget].
  final double size;

  /// Whether to draw the caption under the button.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final d = math.max(size, kTouchTarget);
    return Semantics(
      button: true,
      label: label,
      enabled: onPressed != null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: onPressed == null ? color.withValues(alpha: 0.35) : color,
            shape: const CircleBorder(),
            elevation: onPressed == null ? 0 : 3,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox(
                width: d,
                height: d,
                child: Icon(icon, size: d * 0.5, color: Colors.white),
              ),
            ),
          ),
          if (showLabel) ...[
            const SizedBox(height: 8),
            Text(label, style: Theme.of(context).textTheme.titleMedium),
          ],
        ],
      ),
    );
  }
}

/// A thin ring showing a fraction of the day's dose, with a child widget
/// in the middle (design 5.10: "thin progress ring").
class ProgressRing extends StatelessWidget {
  /// Creates a ring.
  const ProgressRing({
    required this.fraction,
    this.size = 160,
    this.strokeWidth = 10,
    this.color = kPrimary,
    this.child,
    super.key,
  });

  /// Filled share, 0 to 1.
  final double fraction;

  /// Diameter.
  final double size;

  /// Ring thickness.
  final double strokeWidth;

  /// Ring colour.
  final Color color;

  /// Drawn in the middle.
  final Widget? child;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Progress ${(fraction * 100).round()} percent',
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(
                fraction: fraction.clamp(0.0, 1.0),
                strokeWidth: strokeWidth,
                color: color),
            child: Center(child: child),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(
      {required this.fraction, required this.strokeWidth, required this.color});

  final double fraction;
  final double strokeWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inner = rect.deflate(strokeWidth / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = color.withValues(alpha: 0.15);
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(inner, 0, 2 * math.pi, false, track);
    if (fraction > 0) {
      canvas.drawArc(inner, -math.pi / 2, 2 * math.pi * fraction, false, fill);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.strokeWidth != strokeWidth ||
      old.color != color;
}

/// Avatar illustrations by id. Placeholders until the bundled artwork
/// exists (plan, workstream F); the Core stores only the id.
const Map<String, (IconData, Color)> avatarLook = <String, (IconData, Color)>{
  'fox': (Icons.pets, Color(0xFFE07A3F)),
  'owl': (Icons.visibility, Color(0xFF8E6CB8)),
  'panda': (Icons.face, Color(0xFF4A4A4A)),
  'rabbit': (Icons.cruelty_free, Color(0xFFE79ABF)),
  'turtle': (Icons.eco, Color(0xFF4CB782)),
  'whale': (Icons.water, Color(0xFF3A7BD5)),
  'tiger': (Icons.bolt, Color(0xFFF2A33C)),
  'penguin': (Icons.ac_unit, Color(0xFF2F3E55)),
};

/// The child's avatar as a coloured disc with its icon.
class AvatarBadge extends StatelessWidget {
  /// Creates a badge for [avatarId].
  const AvatarBadge({required this.avatarId, this.size = 96, super.key});

  /// The stored avatar id.
  final String avatarId;

  /// Diameter.
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = avatarLook[avatarId] ?? (Icons.face, kPrimary);
    return Semantics(
      label: 'Avatar $avatarId',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: look.$2, shape: BoxShape.circle),
        child: Icon(look.$1, size: size * 0.55, color: Colors.white),
      ),
    );
  }
}

/// A number with large minus and plus buttons: how parents set minutes
/// and percentages without typing.
class NumberStepper extends StatelessWidget {
  /// Creates a stepper.
  const NumberStepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.unit = '',
    super.key,
  });

  /// Caption.
  final String label;

  /// Current value.
  final int value;

  /// Lowest value the buttons reach.
  final int min;

  /// Highest value the buttons reach.
  final int max;

  /// Called with the new value.
  final ValueChanged<int> onChanged;

  /// Button increment.
  final int step;

  /// Shown after the value.
  final String unit;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
                child: Text(label,
                    style: Theme.of(context).textTheme.titleMedium)),
            IconButton(
              key: Key('$label-minus'),
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: 'Less $label',
              onPressed:
                  value - step >= min ? () => onChanged(value - step) : null,
            ),
            SizedBox(
              width: 72,
              child: Text('$value$unit',
                  key: Key('$label-value'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            IconButton(
              key: Key('$label-plus'),
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'More $label',
              onPressed:
                  value + step <= max ? () => onChanged(value + step) : null,
            ),
          ],
        ),
      );
}
