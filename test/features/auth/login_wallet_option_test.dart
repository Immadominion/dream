import 'package:dream/features/auth/presentation/widgets/login_social_options.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  Future<void> show(
    WidgetTester tester, {
    required bool busy,
    required VoidCallback connect,
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(393, 852),
        builder: (context, child) => MaterialApp(
          home: Scaffold(
            body: LoginSocialOptions(
              isLoading: busy,
              onEmailSelected: () {},
              onSocialSelected: (_) {},
              onWalletSelected: connect,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('Android login exposes a working Connect wallet action', (
    tester,
  ) async {
    var taps = 0;
    await show(tester, busy: false, connect: () => taps++);
    expect(find.text('Connect wallet'), findsOneWidget);
    await tester.tap(find.text('Connect wallet'));
    expect(taps, 1);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('wallet and social actions disable during authentication', (
    tester,
  ) async {
    var taps = 0;
    await show(tester, busy: true, connect: () => taps++);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Connect wallet'),
          )
          .onPressed,
      isNull,
    );
    for (final ink in tester.widgetList<InkWell>(find.byType(InkWell))) {
      expect(ink.onTap, isNull);
    }
    expect(taps, 0);
    debugDefaultTargetPlatformOverride = null;
  });
}
