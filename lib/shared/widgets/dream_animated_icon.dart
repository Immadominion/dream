import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

/// The animated icons, all from one Icons8 set (Plumpy, animated), so they
/// read as a family. Provenance and licence: third_party/icons8/README.md.
/// Icons8 is credited in Account → About.
abstract final class DreamAnimations {
  static const _dir = 'assets/lottie/icons8';

  /// No agents yet: sparkles, the same mark as the Agents tab.
  static const sparkles = '$_dir/sparkling.json';

  /// A running agent with nothing open: it is looking.
  static const search = '$_dir/search.json';

  /// No notifications yet.
  static const bell = '$_dir/bell.json';

  /// An agent has started.
  static const check = '$_dir/check.json';

  /// Where [check] is whole. The file loops: the tick draws in by frame 11
  /// of 28, holds to 17 and is gone by 25, so a one-shot stops at frame 12.
  static const checkWhole = 12 / 28;
}

/// An Icons8 Plumpy animation, recoloured to the theme.
///
/// The shipped files are two-tone: black line, white fill (Plumpy's 35%
/// parts, made solid by third_party/icons8/two_tone.py). A colour matrix maps
/// black to [line] and white to [fill] and keeps the alpha, so one file
/// serves both themes. If the file can't be read the space is kept empty
/// rather than showing a broken image.
///
/// With animations off (the system setting) it shows one still frame: the
/// last of a loop, or [end] of a one-shot.
class DreamAnimatedIcon extends StatefulWidget {
  final String asset;
  final double size;
  final Color line;
  final Color fill;

  /// Loop, or play once and hold.
  final bool repeat;

  /// Where a one-shot stops and holds, 0 to 1 of its length. Some files end
  /// empty so they can loop; stop those where the drawing is whole.
  final double end;

  const DreamAnimatedIcon({
    super.key,
    required this.asset,
    required this.size,
    required this.line,
    required this.fill,
    this.repeat = true,
    this.end = 1.0,
  }) : assert(end > 0 && end <= 1);

  @override
  State<DreamAnimatedIcon> createState() => _DreamAnimatedIconState();
}

class _DreamAnimatedIconState extends State<DreamAnimatedIcon>
    with SingleTickerProviderStateMixin {
  /// Drives a one-shot; a loop uses Lottie's own controller.
  AnimationController? _once;

  @override
  void initState() {
    super.initState();
    if (!widget.repeat) _once = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _once?.dispose();
    super.dispose();
  }

  void _loaded(LottieComposition composition) {
    final once = _once;
    if (!mounted || once == null) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    // At the file's own speed, up to [end].
    once
      ..duration = composition.duration
      ..animateTo(widget.end);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final Animation<double>? controller = still
        ? AlwaysStoppedAnimation(widget.repeat ? 1.0 : widget.end)
        : _once;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: ColorFiltered(
          colorFilter: ColorFilter.matrix(_matrix(widget.line, widget.fill)),
          child: Lottie.asset(
            widget.asset,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.contain,
            repeat: widget.repeat,
            controller: controller,
            onLoaded: _loaded,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  /// Maps a grey level g (black 0, white 1) onto the line→fill gradient:
  /// out = line + (fill - line) · g, per channel, alpha untouched, so the
  /// antialiased edge between line and fill blends the two theme colours.
  /// Flutter's matrix takes its offsets in 0–255.
  static List<double> _matrix(Color line, Color fill) {
    // Luminance weights; the source is pure greys, so any weights summing
    // to 1 give the same result.
    const wr = 0.2126, wg = 0.7152, wb = 0.0722;
    List<double> row(double a, double b) {
      final k = b - a;
      return [k * wr, k * wg, k * wb, 0, a * 255];
    }

    return [
      ...row(line.r, fill.r),
      ...row(line.g, fill.g),
      ...row(line.b, fill.b),
      0,
      0,
      0,
      1,
      0,
    ];
  }
}
