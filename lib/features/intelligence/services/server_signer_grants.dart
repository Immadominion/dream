import 'package:shared_preferences/shared_preferences.dart';

/// What this device remembers about the server signer, per wallet:
///  - consent: the user agreed to automatic trading (the one-time sheet);
///  - grant: the signer is on the wallet with the given policies;
///  - signer id: which signer to remove when automatic trading is turned off.
///
/// Grants from before 2.0.0 (`copy_signer_attached*`) may have been made
/// without a policy, so they are not trusted as grants: they only mark a
/// wallet whose owner already allowed server trading, and the signer is
/// replaced with the policy on the next setup.
class ServerSignerGrants {
  ServerSignerGrants(this._prefs);

  final SharedPreferences _prefs;

  static const _grantPrefix = 'server_signer_grant_v3';
  static const _consentPrefix = 'server_signer_consent_v1';
  static const _signerIdPrefix = 'server_signer_id_v3';
  static const _legacyKey = 'copy_signer_attached';
  static const _legacyV2Prefix = 'copy_signer_attached_v2';

  static Future<ServerSignerGrants> load() async =>
      ServerSignerGrants(await SharedPreferences.getInstance());

  static String grantKey({
    required String wallet,
    required String signerId,
    required List<String> policyIds,
  }) {
    final policies = [...policyIds]..sort();
    return '$_grantPrefix:$wallet:$signerId:${policies.join(',')}';
  }

  bool hasGrant({
    required String wallet,
    required String signerId,
    required List<String> policyIds,
  }) =>
      _prefs.getBool(
        grantKey(wallet: wallet, signerId: signerId, policyIds: policyIds),
      ) ??
      false;

  /// Any grant for [wallet], current or from before 2.0.0.
  bool hasAnyGrant(String wallet) =>
      _keysFor(wallet, _grantPrefix).isNotEmpty || hasLegacyGrant(wallet);

  /// A per-wallet grant from 1.0.x. (The older global flag names no
  /// wallet, so it is only cleared, never trusted.)
  bool hasLegacyGrant(String wallet) =>
      _keysFor(wallet, _legacyV2Prefix).isNotEmpty;

  bool hasConsent(String wallet) =>
      _prefs.getBool('$_consentPrefix:$wallet') ?? false;

  String? signerId(String wallet) =>
      _prefs.getString('$_signerIdPrefix:$wallet');

  Future<void> saveConsent(String wallet) =>
      _prefs.setBool('$_consentPrefix:$wallet', true);

  Future<void> saveGrant({
    required String wallet,
    required String signerId,
    required List<String> policyIds,
  }) async {
    for (final key in _keysFor(wallet, _grantPrefix)) {
      await _prefs.remove(key);
    }
    await _prefs.setBool(
      grantKey(wallet: wallet, signerId: signerId, policyIds: policyIds),
      true,
    );
    await _prefs.setString('$_signerIdPrefix:$wallet', signerId);
    await _prefs.setBool('$_consentPrefix:$wallet', true);
    await _clearLegacy(wallet);
  }

  /// Forgets the grant and the consent, so turning automatic trading on
  /// again asks first.
  Future<void> clear(String wallet) async {
    for (final key in [
      ..._keysFor(wallet, _grantPrefix),
      '$_consentPrefix:$wallet',
      '$_signerIdPrefix:$wallet',
    ]) {
      await _prefs.remove(key);
    }
    await _clearLegacy(wallet);
  }

  Future<void> _clearLegacy(String wallet) async {
    for (final key in _keysFor(wallet, _legacyV2Prefix)) {
      await _prefs.remove(key);
    }
    await _prefs.remove(_legacyKey);
  }

  List<String> _keysFor(String wallet, String prefix) => _prefs
      .getKeys()
      .where((k) => k.startsWith('$prefix:$wallet:'))
      .toList(growable: false);
}
