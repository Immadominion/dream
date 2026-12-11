import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dream/core/providers/auth/client_auth_provider.dart';
import 'package:dream/core/providers/solana/wallet_name_provider.dart';
import 'package:dream/core/theme/app_theme.dart';
import 'package:dream/features/intelligence/data/smart_copy_fixtures.dart';
import 'package:dream/features/intelligence/models/intelligence_models.dart';
import 'package:dream/features/intelligence/providers/copy_trading_provider.dart';
import 'package:dream/features/intelligence/services/smart_copy_service.dart';
import 'package:dream/shared/models/user.dart';

/// Copy trading with nothing followed and no network.
class NoCopying extends CopyTradingNotifier {
  @override
  CopyTradingState build() => const CopyTradingState();
}

class SignedOut extends ClientAuthNotifier {
  @override
  AuthStateData build() => const AuthStateData(
    state: AuthState.unauthenticated,
    isInitialized: true,
  );
}

/// Phone-sized surface, the app's dark theme and sample data with no delay.
Future<void> pumpSmartCopy(
  WidgetTester tester,
  Widget child, {
  SmartCopySource? source,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        smartCopySourceProvider.overrideWithValue(
          source ?? FixtureSmartCopySource(latency: Duration.zero),
        ),
        copyTradingProvider.overrideWith(NoCopying.new),
        clientAuthProvider.overrideWith(SignedOut.new),
        walletNameProvider.overrideWith((ref, address) async => null),
      ],
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (context, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          home: child,
        ),
      ),
    ),
  );
  await settle(tester);
}

/// Lets the zero-latency sample source answer, then settles animations.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}
