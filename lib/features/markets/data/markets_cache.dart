import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/services/storage_service.dart';

/// The last market list Phoenix sent, kept on the device so the Markets tab
/// shows it at once on the next start while a fresh copy loads. Live prices
/// come over the WebSocket, so only the list itself is kept.
abstract class MarketsCache {
  /// The saved raw /exchange/markets list, or null when there is none or it
  /// can't be read.
  List<dynamic>? read();

  Future<void> write(List<dynamic> json);
}

class StorageMarketsCache implements MarketsCache {
  static const _key = 'phoenix_markets_v1';

  @override
  List<dynamic>? read() {
    try {
      final saved = StorageService.getSettings(_key);
      if (saved is! String || saved.isEmpty) return null;
      final decoded = jsonDecode(saved);
      return decoded is List ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(List<dynamic> json) async {
    try {
      await StorageService.saveSettings(_key, jsonEncode(json));
    } catch (_) {
      // A cache that can't be written only costs the next cold start.
    }
  }
}

final marketsCacheProvider = Provider<MarketsCache>(
  (ref) => StorageMarketsCache(),
);
