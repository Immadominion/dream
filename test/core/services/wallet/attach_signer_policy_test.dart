import 'package:dream/core/services/wallet/privy_wallet_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// A wallet's signers, as Privy would keep them.
class _Wallet {
  _Wallet({this.attached, this.failAdd, this.failRemove = false});

  /// Policies of the signer on the wallet; null when none.
  List<String>? attached;
  String? failAdd;
  bool failRemove;
  final calls = <String>[];

  Future<String?> add(String signerId, List<String> policyIds) async {
    calls.add('add:${policyIds.join(',')}');
    if (failAdd != null) return failAdd;
    if (attached != null) return 'Duplicate signer(s)';
    attached = policyIds;
    return null;
  }

  Future<bool> remove(String signerId) async {
    calls.add('remove');
    if (failRemove) return false;
    attached = null;
    return true;
  }
}

void main() {
  Future<bool> attach(_Wallet w, List<String> policies) =>
      attachSignerWithPolicy(
        signerId: 'signer_1',
        policyIds: policies,
        add: w.add,
        remove: w.remove,
      );

  test('no policy: nothing is attached', () async {
    final w = _Wallet();
    expect(await attach(w, const []), isFalse);
    expect(w.calls, isEmpty);
    expect(w.attached, isNull);
  });

  test('no signer id: nothing is attached', () async {
    final w = _Wallet();
    final ok = await attachSignerWithPolicy(
      signerId: '',
      policyIds: const ['pol_phoenix'],
      add: w.add,
      remove: w.remove,
    );
    expect(ok, isFalse);
    expect(w.calls, isEmpty);
  });

  test('attached with the policy', () async {
    final w = _Wallet();
    expect(await attach(w, const ['pol_phoenix']), isTrue);
    expect(w.attached, ['pol_phoenix']);
  });

  test('a duplicate is replaced with the policy, never trusted', () async {
    // An older build may have attached it with no policy at all.
    final w = _Wallet(attached: const []);
    expect(await attach(w, const ['pol_phoenix']), isTrue);
    expect(w.calls, ['add:pol_phoenix', 'remove', 'add:pol_phoenix']);
    expect(w.attached, ['pol_phoenix']);
  });

  test('a duplicate that cannot be removed fails', () async {
    final w = _Wallet(attached: const [], failRemove: true);
    expect(await attach(w, const ['pol_phoenix']), isFalse);
    expect(w.calls, ['add:pol_phoenix', 'remove']);
  });

  test('a failed re-add fails (and leaves no signer)', () async {
    final w = _Wallet(attached: const []);
    var adds = 0;
    final ok = await attachSignerWithPolicy(
      signerId: 'signer_1',
      policyIds: const ['pol_phoenix'],
      add: (id, p) async => ++adds == 1 ? 'already been added' : 'boom',
      remove: w.remove,
    );
    expect(ok, isFalse);
    expect(w.attached, isNull);
  });

  test('any other error fails', () async {
    final w = _Wallet(failAdd: 'policy not found');
    expect(await attach(w, const ['pol_phoenix']), isFalse);
    expect(w.calls, ['add:pol_phoenix']);
  });

  test('duplicate wording Privy uses', () {
    expect(isDuplicateSignerError('Duplicate signer(s): abc'), isTrue);
    expect(isDuplicateSignerError('Signer has already been added'), isTrue);
    expect(isDuplicateSignerError('policy not found'), isFalse);
  });
}
