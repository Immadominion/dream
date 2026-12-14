import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/user.dart';
import '../../../shared/services/storage_service.dart';
import '../logger_service.dart';

/// Manages auth session persistence to local storage
/// NO network calls - pure storage operations
/// Keeps session data synchronized between Hive and SharedPreferences
class AuthSessionManager {
  final LoggerService _logger;
  Future<void> _storageWork = Future.value();

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
      synchronizable: false,
    ),
  );

  static const String _sessionKey = 'privy_session_json';
  static const String _userTokenKey = StorageService.userTokenKey;
  static const String _walletAddressKey = 'wallet_address';

  AuthSessionManager(this._logger);

  /// Save complete session to storage
  Future<void> saveSession(AuthSession session) => _queueStorage(() async {
    try {
      // Save full session as JSON in hardware-backed secure storage only.
      // The session JSON and access token are sensitive and must never be
      // written to plaintext SharedPreferences.
      final sessionJson = jsonEncode(session.toJson());
      await _secureStorage.write(key: _sessionKey, value: sessionJson);

      // Save access token separately for quick access (secure storage only).
      if (session.isExternalWallet) {
        // An MWA authorization is not a Privy/backend bearer token.
        await _secureStorage.delete(key: _userTokenKey);
      } else {
        await _secureStorage.write(
          key: _userTokenKey,
          value: session.accessToken,
        );
      }
      await StorageService.setString(_userTokenKey, '');

      if (session.user.walletAddress != null) {
        // Wallet address is a public key (not secret); mirror to
        // SharedPreferences so synchronous getters keep working.
        await _secureStorage.write(
          key: _walletAddressKey,
          value: session.user.walletAddress!,
        );
        await StorageService.saveWalletAddress(session.user.walletAddress!);
      }

      _logger.info('Session saved successfully', tag: 'SessionManager');
    } catch (error) {
      _logger.error('Failed to save session', error: error);
      rethrow;
    }
  });

  /// Load session from storage
  /// Initial auth restoration also needs the source of an expired session so
  /// an outside wallet cannot silently fall back to a leftover Privy account.
  Future<AuthSession?> loadSession({bool includeExpired = false}) async {
    try {
      await _storageWork;
      final sessionJson = await _readSessionJson();

      if (sessionJson.isEmpty) {
        _logger.info('No session found in storage', tag: 'SessionManager');
        return null;
      }

      final sessionMap = jsonDecode(sessionJson) as Map<String, dynamic>;
      final session = AuthSession.fromJson(sessionMap);

      // Check if session is expired
      if (!session.isValid && !includeExpired) {
        _logger.warning('Session expired, clearing', tag: 'SessionManager');
        await clearSession();
        return null;
      }

      _logger.info(
        'Session loaded: ${session.user.email}',
        tag: 'SessionManager',
      );
      return session;
    } catch (error) {
      _logger.error('Failed to load session', error: error);
      // Clear corrupted session
      await clearSession();
      return null;
    }
  }

  /// Check if a valid session exists without loading full session
  /// Faster than loadSession() for quick authentication checks
  Future<bool> hasValidSession() async {
    try {
      final sessionJson = await _readSessionJson();
      if (sessionJson.isEmpty) return false;

      return AuthSession.fromJson(
        jsonDecode(sessionJson) as Map<String, dynamic>,
      ).isValid;
    } catch (error) {
      _logger.error('Failed to check session validity', error: error);
      return false;
    }
  }

  /// Clear session from storage
  Future<void> clearSession() => _queueStorage(() async {
    try {
      await _secureStorage.delete(key: _sessionKey);
      await _secureStorage.delete(key: _userTokenKey);
      await _secureStorage.delete(key: _walletAddressKey);

      await StorageService.setString(_sessionKey, '');
      await StorageService.setString(_userTokenKey, '');
      await StorageService.setString(_walletAddressKey, '');

      _logger.info('Session cleared', tag: 'SessionManager');
    } catch (error) {
      _logger.error('Failed to clear session', error: error);
    }
  });

  // A logout queued during a slow save must run after that save, so the old
  // account cannot be written back after its credentials have been deleted.
  Future<void> _queueStorage(Future<void> Function() action) {
    final next = _storageWork.then((_) => action());
    _storageWork = next.catchError((Object _) {});
    return next;
  }

  /// Get stored wallet address quickly
  Future<String?> getWalletAddress() async {
    final address =
        await _secureStorage.read(key: _walletAddressKey) ??
        StorageService.getString(_walletAddressKey);
    return address.isEmpty ? null : address;
  }

  /// Get stored access token quickly
  Future<String?> getAccessToken() async {
    final token =
        await _secureStorage.read(key: _userTokenKey) ??
        StorageService.userToken;
    return token.isEmpty ? null : token;
  }

  /// Update session expiration time (for session refresh)
  Future<void> updateExpiration(DateTime newExpiration) async {
    try {
      final session = await loadSession();
      if (session == null) return;

      final updatedSession = session.copyWith(expiresAt: newExpiration);

      await saveSession(updatedSession);
      _logger.info('Session expiration updated', tag: 'SessionManager');
    } catch (error) {
      _logger.error('Failed to update session expiration', error: error);
    }
  }

  /// Get session time remaining in minutes
  /// Returns null if no session or session invalid
  Future<int?> getSessionTimeRemaining() async {
    final session = await loadSession();
    if (session == null || !session.isValid) return null;

    final remaining = session.expiresAt.difference(DateTime.now());
    return remaining.inMinutes;
  }

  /// Check if session needs refresh (less than 5 minutes remaining)
  Future<bool> needsRefresh() async {
    final remaining = await getSessionTimeRemaining();
    if (remaining == null) return false;

    return remaining < 5;
  }

  Future<String> _readSessionJson() async {
    final secureValue = await _secureStorage.read(key: _sessionKey);
    if (secureValue != null && secureValue.isNotEmpty) {
      return secureValue;
    }

    // Migrate any session left in legacy plaintext storage, then wipe it.
    final legacyValue = StorageService.getString(_sessionKey);
    if (legacyValue.isNotEmpty) {
      await _secureStorage.write(key: _sessionKey, value: legacyValue);
      await StorageService.setString(_sessionKey, '');
      await StorageService.setString(_userTokenKey, '');
    }
    return legacyValue;
  }
}

final authSessionManagerProvider = Provider<AuthSessionManager>((ref) {
  return AuthSessionManager(ref.watch(loggerServiceProvider));
});
