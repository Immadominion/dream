import 'package:flutter/material.dart';

/// Dream's type: a rounded, plump grotesk (Google Sans Flex at roundness 100,
/// bundled as DreamRounded / DreamRoundedDisplay, OFL).
///
/// Every style uses tabular figures so prices and PnL do not jump as they
/// tick. Use [number] for the big hero figures (display optical size).
class DreamType {
  DreamType._();

  static const String family = 'DreamRounded';
  static const String displayFamily = 'DreamRoundedDisplay';

  static const List<FontFeature> _features = [FontFeature.tabularFigures()];

  /// Base style for the whole app.
  static const TextStyle base = TextStyle(
    fontFamily: family,
    fontFeatures: _features,
  );

  /// Hero numbers (balances, PnL, scores). Display cut, tight tracking.
  static TextStyle number(double size, {Color? color, FontWeight? weight}) =>
      TextStyle(
        fontFamily: displayFamily,
        fontFeatures: _features,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w800,
        letterSpacing: -size * 0.035,
        height: 1.0,
        color: color,
      );

  /// Titles and names.
  static TextStyle title(double size, {Color? color, FontWeight? weight}) =>
      TextStyle(
        fontFamily: family,
        fontFeatures: _features,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w700,
        letterSpacing: -size * 0.015,
        height: 1.15,
        color: color,
      );

  /// Body and secondary lines.
  static TextStyle body(double size, {Color? color, FontWeight? weight}) =>
      TextStyle(
        fontFamily: family,
        fontFeatures: _features,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w500,
        height: 1.3,
        color: color,
      );

  /// Small uppercase labels above numbers ("30D PNL", "WIN RATE").
  static TextStyle label(double size, {Color? color}) => TextStyle(
    fontFamily: family,
    fontFeatures: _features,
    fontSize: size,
    fontWeight: FontWeight.w600,
    letterSpacing: size * 0.06,
    height: 1.2,
    color: color,
  );
}
