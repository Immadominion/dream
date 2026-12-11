import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/agent_models.dart';
import 'agent_orb.dart';

/// An agent's face: its portrait clipped to a circle, with a thin ring and
/// the orb's soft shadow. Kinds without a portrait (unknown ones, and Snap,
/// which left the roster) show the glossy [AgentOrb] instead.
class AgentAvatar extends StatelessWidget {
  final AgentKind kind;
  final double size;

  /// Shows a small green dot: the agent is running.
  final bool live;

  /// Stopped and ended agents fade back.
  final bool dimmed;

  /// Read out instead of the picture. Null hides it from screen readers
  /// (use that when the label is said next to it).
  final String? semanticLabel;

  const AgentAvatar({
    super.key,
    required this.kind,
    required this.size,
    this.live = false,
    this.dimmed = false,
    this.semanticLabel,
  });

  static const _folder = 'assets/images/agents';

  /// The picture for [kind], or null when it has none.
  static String? assetFor(AgentKind kind) => switch (kind) {
    AgentKind.trend => '$_folder/rider.webp',
    AgentKind.scout => '$_folder/scout.webp',
    AgentKind.carry => '$_folder/carry.webp',
    AgentKind.copy => '$_folder/shadow.webp',
    AgentKind.reversion || AgentKind.unknown => null,
  };

  static final List<String> assets = [
    for (final kind in AgentKind.values) ?assetFor(kind),
  ];

  /// Decodes every portrait ahead of time, so they appear with their
  /// screen.
  static void precacheAll(BuildContext context) {
    for (final asset in assets) {
      precacheImage(AssetImage(asset), context, onError: (_, _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final asset = assetFor(kind);
    if (asset == null) {
      return AgentOrb(
        kind: kind,
        size: size,
        live: live,
        dimmed: dimmed,
        semanticLabel: semanticLabel,
      );
    }

    final palette = AgentOrbPalette.of(kind);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ring = dark ? Colors.white.withValues(alpha: 0.22) : Colors.white;

    Widget frame(Widget? image) {
      Widget face = SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: AgentOrbShadowPainter(palette: palette, dark: dark),
              ),
            ),
            // The kind's colour shows until the portrait is decoded.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.base,
                ),
              ),
            ),
            if (image != null) Positioned.fill(child: ClipOval(child: image)),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: ring, width: 1.5),
                  ),
                ),
              ),
            ),
            if (live)
              Positioned(
                top: size * 0.04,
                right: size * 0.04,
                child: AgentLiveDot(size: math.max(9.0, size * 0.2)),
              ),
          ],
        ),
      );
      if (dimmed) face = AgentOrb.dim(face);
      if (semanticLabel == null) return ExcludeSemantics(child: face);
      return Semantics(
        label: semanticLabel,
        image: true,
        excludeSemantics: true,
        child: face,
      );
    }

    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      // An unreadable portrait leaves the coloured circle.
      errorBuilder: (_, _, _) => frame(null),
      frameBuilder: (_, image, _, _) => frame(image),
    );
  }
}

/// Starts decoding the agent pictures once, when [child] first mounts.
class AgentAvatarPrecache extends StatefulWidget {
  final Widget child;

  const AgentAvatarPrecache({super.key, required this.child});

  @override
  State<AgentAvatarPrecache> createState() => _AgentAvatarPrecacheState();
}

class _AgentAvatarPrecacheState extends State<AgentAvatarPrecache> {
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_done) return;
    _done = true;
    AgentAvatar.precacheAll(context);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
