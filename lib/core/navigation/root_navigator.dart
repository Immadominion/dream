import 'package:flutter/widgets.dart';

/// The app's root navigator. Lets a provider show a sheet the user must
/// answer (such as consent before automatic trading) without a widget's
/// context.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);
