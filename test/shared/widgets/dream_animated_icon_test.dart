import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';

import 'package:dream/shared/widgets/dream_animated_icon.dart';

// These need the Icons8 files in assets/lottie/icons8/, which are kept out
// of git (third_party/icons8/README.md says how to get them).

Future<void> _pump(WidgetTester tester, Widget icon) async {
  await tester.pumpWidget(MaterialApp(home: Center(child: icon)));
  // The file loads off the test's asset bundle.
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

double _progress(WidgetTester tester) =>
    tester.widget<Lottie>(find.byType(Lottie)).controller!.value;

const _check = DreamAnimatedIcon(
  asset: DreamAnimations.check,
  size: 48,
  line: Colors.white,
  fill: Colors.green,
  repeat: false,
  end: DreamAnimations.checkWhole,
);

void main() {
  testWidgets('a one-shot plays to its end and holds there', (tester) async {
    await _pump(tester, _check);
    await tester.pumpAndSettle();
    expect(_progress(tester), closeTo(DreamAnimations.checkWhole, 1e-9));

    // And stays: nothing is left running.
    await tester.pump(const Duration(seconds: 3));
    expect(_progress(tester), closeTo(DreamAnimations.checkWhole, 1e-9));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('with animations off it shows the end frame', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await _pump(tester, _check);
    expect(_progress(tester), DreamAnimations.checkWhole);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('every file loads', (tester) async {
    for (final asset in [
      DreamAnimations.sparkles,
      DreamAnimations.search,
      DreamAnimations.bell,
      DreamAnimations.check,
    ]) {
      LottieComposition? loaded;
      await tester.runAsync(() async {
        loaded = await AssetLottie(asset).load();
      });
      expect(loaded, isNotNull, reason: asset);
      expect(loaded!.duration, greaterThan(Duration.zero), reason: asset);
    }
  });
}
