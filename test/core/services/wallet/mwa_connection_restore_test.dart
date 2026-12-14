import 'package:dream/core/services/logger_service.dart';
import 'package:dream/core/services/secure_storage_service.dart';
import 'package:dream/core/services/wallet/mwa_wallet_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const address = '7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'restores authorization only for the persisted session wallet',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'mwa_wallet_address': address,
        'mwa_auth_token': 'authorization',
      });
      final mwa = MwaWalletService(LoggerService());
      expect(await mwa.restoreConnection(expectedAddress: address), isTrue);
      expect(mwa.connectedPublicKey, address);
      await mwa.disconnect();
      expect(mwa.connectedPublicKey, isNull);
      expect(await SecureStorageService.read('mwa_auth_token'), isNull);
    },
  );
  test('a different session wallet cannot inherit authorization', () async {
    FlutterSecureStorage.setMockInitialValues({
      'mwa_wallet_address': address,
      'mwa_auth_token': 'authorization',
    });
    final mwa = MwaWalletService(LoggerService());
    expect(
      await mwa.restoreConnection(
        expectedAddress: '11111111111111111111111111111111',
      ),
      isFalse,
    );
    expect(mwa.connectedPublicKey, isNull);
    expect(await SecureStorageService.read('mwa_auth_token'), isNull);
  });
}
