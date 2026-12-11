import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/dream_colors.dart';
import '../../models/agent_models.dart';

/// The colours of one orb: a lit face, the body, the shaded side.
class AgentOrbPalette {
  final Color light;
  final Color base;
  final Color deep;

  const AgentOrbPalette(this.light, this.base, this.deep);

  static AgentOrbPalette of(AgentKind kind) => switch (kind) {
    // Rider: indigo into violet.
    AgentKind.trend => const AgentOrbPalette(
      Color(0xFFD3CCFF),
      Color(0xFF7466F0),
      Color(0xFF2B1D86),
    ),
    // Snap: teal.
    AgentKind.reversion => const AgentOrbPalette(
      Color(0xFFB2F6EA),
      Color(0xFF19B3A3),
      Color(0xFF07494F),
    ),
    // Scout: amber gold.
    AgentKind.scout => const AgentOrbPalette(
      Color(0xFFFFEDB8),
      Color(0xFFEEA92E),
      Color(0xFF7E4204),
    ),
    // Carry: emerald.
    AgentKind.carry => const AgentOrbPalette(
      Color(0xFFBDF7DA),
      Color(0xFF17B377),
      Color(0xFF054431),
    ),
    // Shadow: graphite.
    AgentKind.copy => const AgentOrbPalette(
      Color(0xFFD5D9E1),
      Color(0xFF596070),
      Color(0xFF12151B),
    ),
    AgentKind.unknown => const AgentOrbPalette(
      Color(0xFFD3DBE7),
      Color(0xFF64748B),
      Color(0xFF1B2433),
    ),
  };
}

IconData agentGlyph(AgentKind kind) => switch (kind) {
  AgentKind.trend => PhosphorIconsBold.trendUp,
  AgentKind.reversion => PhosphorIconsBold.waveSine,
  AgentKind.scout => PhosphorIconsBold.binoculars,
  AgentKind.carry => PhosphorIconsBold.coins,
  AgentKind.copy => PhosphorIconsBold.copy,
  AgentKind.unknown => PhosphorIconsBold.robot,
};

/// A glossy sphere with the agent's glyph, drawn in code: a lit body, a soft
/// highlight at the top left, light bouncing up from below, a thin rim and a
/// soft shadow under it. One colour family per kind.
class AgentOrb extends StatelessWidget {
  final AgentKind kind;
  final double size;

  /// Shows a small green dot: the agent is running.
  final bool live;

  /// Stopped and ended agents fade back.
  final bool dimmed;

  /// Read out instead of the picture. Null hides the orb from screen readers
  /// (use that when the label is said next to it).
  final String? semanticLabel;

  const AgentOrb({
    super.key,
    required this.kind,
    required this.size,
    this.live = false,
    this.dimmed = false,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AgentOrbPalette.of(kind);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final dot = math.max(9.0, size * 0.2);
    final glyph = agentGlyph(kind);
    final glyphSize = size * 0.42;
    final shadowSigma = Shadow.convertRadiusToSigma(size * 0.08);

    Widget orb = SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _OrbPainter(palette: palette, dark: dark),
            ),
          ),
          // The glyph's soft shadow: a second, dark glyph blurred as a
          // layer. Not `Icon.shadows`: Impeller (Vulkan, on the Seeker) drew
          // that text shadow about 100 dp away from its orb.
          Center(
            child: Transform.translate(
              offset: Offset(0, size * 0.025),
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: shadowSigma,
                  sigmaY: shadowSigma,
                  tileMode: TileMode.decal,
                ),
                child: Icon(
                  glyph,
                  size: glyphSize,
                  color: palette.deep.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
          Center(
            child: Icon(
              glyph,
              size: glyphSize,
              color: Colors.white.withValues(alpha: 0.96),
            ),
          ),
          if (live)
            Positioned(
              top: size * 0.04,
              right: size * 0.04,
              child: AgentLiveDot(size: dot),
            ),
        ],
      ),
    );

    if (dimmed) orb = dim(orb);

    if (semanticLabel == null) return ExcludeSemantics(child: orb);
    return Semantics(
      label: semanticLabel,
      image: true,
      excludeSemantics: true,
      child: orb,
    );
  }

  /// How stopped and ended agents fade back.
  static Widget dim(Widget child) => Opacity(
    opacity: 0.55,
    child: ColorFiltered(
      colorFilter: const ColorFilter.matrix(_desaturate),
      child: child,
    ),
  );

  /// Keeps 30% of the colour.
  static const List<double> _desaturate = [
    0.5, 0.45, 0.05, 0, 0, //
    0.15, 0.8, 0.05, 0, 0, //
    0.15, 0.45, 0.4, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

/// The small green dot of a running agent.
class AgentLiveDot extends StatelessWidget {
  final double size;

  const AgentLiveDot({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF22C55E),
        border: Border.all(
          color: context.dreamColors.background,
          width: math.max(1.5, size * 0.18),
        ),
        boxShadow: const [BoxShadow(color: Color(0x5522C55E), blurRadius: 6)],
      ),
    );
  }
}

/// The orb's soft shadow on its own, for anything round of the same size
/// (the agent's picture).
class AgentOrbShadowPainter extends CustomPainter {
  final AgentOrbPalette palette;
  final bool dark;

  const AgentOrbShadowPainter({required this.palette, required this.dark});

  @override
  void paint(Canvas canvas, Size size) =>
      paintOrbShadow(canvas, size, palette, dark);

  @override
  bool shouldRepaint(AgentOrbShadowPainter old) =>
      old.palette != palette || old.dark != dark;
}

/// A wide, low ellipse under the sphere and a tighter one where it would
/// touch the surface.
void paintOrbShadow(
  Canvas canvas,
  Size size,
  AgentOrbPalette palette,
  bool dark,
) {
  final r = size.shortestSide / 2;
  final c = Offset(size.width / 2, size.height / 2);
  canvas.drawOval(
    Rect.fromCenter(
      center: c + Offset(0, r * 0.34),
      width: r * 1.7,
      height: r * 1.25,
    ),
    Paint()
      ..color = palette.deep.withValues(alpha: dark ? 0.55 : 0.28)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.24),
  );
  canvas.drawOval(
    Rect.fromCenter(
      center: c + Offset(0, r * 0.82),
      width: r * 1.1,
      height: r * 0.34,
    ),
    Paint()
      ..color = Colors.black.withValues(alpha: dark ? 0.35 : 0.12)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.1),
  );
}

class _OrbPainter extends CustomPainter {
  final AgentOrbPalette palette;
  final bool dark;

  _OrbPainter({required this.palette, required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: c, radius: r);

    paintOrbShadow(canvas, size, palette, dark);

    // Body: lit from the top left.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.38, -0.46),
          radius: 1.08,
          colors: [palette.light, palette.base, palette.deep],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect),
    );

    // Light bouncing up into the lower right, as through glass.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.28, 0.86),
          radius: 0.62,
          colors: [
            palette.light.withValues(alpha: 0.5),
            palette.light.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );

    // The edge turns away from the light: a gentle darkening at the rim
    // makes it read as round.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            Colors.transparent,
            palette.deep.withValues(alpha: 0.38),
          ],
          stops: const [0.0, 0.74, 1.0],
        ).createShader(rect),
    );

    // Specular highlight: a soft tilted ellipse at the top left...
    canvas.save();
    canvas.translate(c.dx - r * 0.3, c.dy - r * 0.44);
    canvas.rotate(-0.52);
    final hl = Rect.fromCenter(
      center: Offset.zero,
      width: r * 1.0,
      height: r * 0.56,
    );
    canvas.drawOval(
      hl,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.82),
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(hl),
    );
    canvas.restore();

    // ...and a small sharp glint inside it.
    final glint = Rect.fromCenter(
      center: c + Offset(-r * 0.42, -r * 0.5),
      width: r * 0.26,
      height: r * 0.17,
    );
    canvas.drawOval(
      glint,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.9),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(glint),
    );

    // Rim: bright at the top, gone at the sides, a coloured catch at the
    // bottom. Keeps the edge crisp on dark and on light grounds.
    final stroke = math.max(1.0, r * 0.035);
    canvas.drawCircle(
      c,
      r - stroke / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.6),
            Colors.white.withValues(alpha: 0),
            palette.light.withValues(alpha: 0.35),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.palette != palette || old.dark != dark;
}
