import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/phoenix/phoenix_auth_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/dream_colors.dart';
import '../../navigation/providers/bottom_nav_providers.dart';
import '../models/copy_signal.dart';
import '../models/intelligence_models.dart';
import '../models/smart_copy_models.dart';
import '../providers/copy_trading_provider.dart';
import 'widgets/copy_settings_sheet.dart';

/// Opens the copy settings sheet for [leader] in the right mode:
/// start copying, update settings, or resume a paused copy. Used by the
/// report card and by alert taps, so both behave the same.
Future<void> openCopySheet(
  BuildContext context,
  WidgetRef ref, {
  required LeaderProfile leader,
  List<CopyCheckTarget> targets = const [],
  String? focusTargetKey,
  CopySignal? signal,
}) {
  final copyState = ref.read(copyTradingProvider);
  final notifier = ref.read(copyTradingProvider.notifier);
  final isExternal = ref.read(phoenixAuthProvider).isExternalWallet;

  FollowedLeader? followed;
  for (final f in copyState.following) {
    if (f.leader.address == leader.address) followed = f;
  }

  final mode = followed == null
      ? CopySheetMode.start
      : followed.isPaused
      ? CopySheetMode.resume
      : CopySheetMode.update;

  void snack(String text, {bool success = false}) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: success
            ? AppColors.success
            : context.dreamColors.surfaceVariant,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  return CopySettingsSheet.show(
    context,
    leader: followed?.leader ?? leader,
    initial: followed?.settings ?? const CopySettings(),
    mode: mode,
    checkTargets: targets,
    focusTargetKey: focusTargetKey ?? signal?.target.key,
    signal: signal,
    blockedReason: isExternal ? 'Copying needs a Dream wallet' : null,
    onConfirm: (settings) async {
      switch (mode) {
        case CopySheetMode.start:
          // A leader known only from an alert is checked with Phoenix first.
          var target = leader;
          if (!target.isRegistered) {
            final verified = await notifier.findLeader(leader.address);
            if (verified == null) {
              final error = ref.read(copyTradingProvider).error;
              if (error != null) snack(error);
              return;
            }
            target = verified;
          }
          final ok = await notifier.followLeader(target, settings);
          if (ok) {
            snack('Now copying ${leader.displayLabel}', success: true);
          } else {
            final error = ref.read(copyTradingProvider).error;
            if (error != null) snack(error);
          }
        case CopySheetMode.update:
          await notifier.updateSettings(leader.address, settings);
          snack('Settings saved');
        case CopySheetMode.resume:
          await notifier.updateSettings(leader.address, settings);
          final ok = await notifier.pauseLeader(leader.address, paused: false);
          if (ok) {
            snack('Copying ${leader.displayLabel} again', success: true);
          } else {
            final error = ref.read(copyTradingProvider).error;
            if (error != null) snack(error);
          }
      }
    },
  );
}

/// Turns intel positions into the shape the existing copy engine stores.
List<LeaderPosition> leaderPositionsFromIntel(List<IntelPosition> positions) =>
    positions
        .map(
          (p) => LeaderPosition(
            market: p.symbol,
            side: p.side,
            size: (p.sizeUsd != null && (p.entryPrice ?? 0) > 0)
                ? p.sizeUsd! / p.entryPrice!
                : 0,
            entryPrice: p.entryPrice ?? 0,
            unrealizedPnl: p.uPnlUsd ?? 0,
          ),
        )
        .toList(growable: false);

/// Alert tap: switch to the Copy tab and open the copy sheet filled in for
/// the leader's new trade, with the market check for that trade on top.
Future<void> openCopySheetFromSignal(
  BuildContext context,
  WidgetRef ref,
  CopySignal signal,
) {
  ref.read(bottomNavIndexProvider.notifier).setIndex(4);

  LeaderProfile? known;
  final state = ref.read(copyTradingProvider);
  for (final l in [
    ...state.following.map((f) => f.leader),
    ...state.discover,
  ]) {
    if (l.address == signal.leader) {
      known = l;
      break;
    }
  }

  // Push data is not proof of a Phoenix account: an unknown leader is
  // checked with Phoenix before copying starts (see openCopySheet).
  final leader =
      known ?? LeaderProfile(address: signal.leader, label: signal.label);

  return openCopySheet(context, ref, leader: leader, signal: signal);
}
