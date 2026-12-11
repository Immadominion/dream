import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../shared/widgets/dream_kit.dart';

/// A record's shape at a glance: a smooth line over a soft fill, no axes or
/// labels, green when it ends up and red when it ends down, with a dot on
/// the last point. Draws nothing for fewer than two points.
class AgentSparkline extends StatelessWidget {
  /// Cumulative return in percent, from the first point to the last.
  final List<double>? curve;
  final double height;

  /// The colour behind it, ringed round the last-point dot. Defaults to a
  /// tile's face.
  final Color? background;

  const AgentSparkline({
    super.key,
    required this.curve,
    required this.height,
    this.background,
  });

  /// The line's colour for [curve]: by where it ends.
  static Color colorFor(BuildContext context, List<double>? curve) {
    final last = (curve == null || curve.isEmpty) ? null : curve.last;
    if (last == null || last.abs() < 0.005) return context.dreamColors.muted;
    return last > 0 ? AppColors.bullish : AppColors.bearish;
  }

  @override
  Widget build(BuildContext context) {
    final points = curve;
    if (points == null || points.length < 2) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: AgentSparklinePainter(
            points: points,
            color: colorFor(context, points),
            ring: background ?? DreamSurfaces.of(context).tile,
          ),
        ),
      ),
    );
  }
}

class AgentSparklinePainter extends CustomPainter {
  final List<double> points;
  final Color color;

  /// Around the last-point dot, so it reads on the fill.
  final Color ring;

  const AgentSparklinePainter({
    required this.points,
    required this.color,
    required this.ring,
  });

  static const double _stroke = 2;
  static const double _dot = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.isEmpty) return;
    // Room for the dot and the stroke at the edges.
    const pad = _dot + 1.5;
    final w = size.width - pad;
    final top = pad;
    final h = size.height - pad * 2;
    var lo = points.reduce(math.min);
    var hi = points.reduce(math.max);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    final n = points.length;
    final xs = [for (var i = 0; i < n; i++) w * i / (n - 1)];
    final ys = [for (final p in points) top + h * (1 - (p - lo) / (hi - lo))];

    final line = _smooth(xs, ys);
    final area = Path.from(line)
      ..lineTo(xs.last, size.height)
      ..lineTo(xs.first, size.height)
      ..close();

    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.26), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    final end = Offset(xs.last, ys.last);
    canvas.drawCircle(end, _dot + 1.5, Paint()..color = ring);
    canvas.drawCircle(end, _dot, Paint()..color = color);
  }

  /// A monotone cubic through the points (Fritsch–Carlson): smooth, and it
  /// never bulges past a real high or low.
  static Path _smooth(List<double> xs, List<double> ys) {
    final n = xs.length;
    final d = [
      for (var i = 0; i < n - 1; i++) (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]),
    ];
    final m = List<double>.filled(n, 0);
    m[0] = d.first;
    m[n - 1] = d.last;
    for (var i = 1; i < n - 1; i++) {
      m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2;
    }
    for (var i = 0; i < n - 1; i++) {
      if (d[i] == 0) {
        m[i] = 0;
        m[i + 1] = 0;
        continue;
      }
      final a = m[i] / d[i];
      final b = m[i + 1] / d[i];
      final s = a * a + b * b;
      if (s > 9) {
        final t = 3 / math.sqrt(s);
        m[i] = t * a * d[i];
        m[i + 1] = t * b * d[i];
      }
    }
    final path = Path()..moveTo(xs[0], ys[0]);
    for (var i = 0; i < n - 1; i++) {
      final dx = (xs[i + 1] - xs[i]) / 3;
      path.cubicTo(
        xs[i] + dx,
        ys[i] + m[i] * dx,
        xs[i + 1] - dx,
        ys[i + 1] - m[i + 1] * dx,
        xs[i + 1],
        ys[i + 1],
      );
    }
    return path;
  }

  @override
  bool shouldRepaint(AgentSparklinePainter old) =>
      old.color != color || old.ring != ring || !_same(old.points, points);

  static bool _same(List<double> a, List<double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
