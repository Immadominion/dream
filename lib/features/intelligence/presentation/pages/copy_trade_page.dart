import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/providers/phoenix/phoenix_auth_provider.dart';
import '../../../../core/providers/solana/wallet_name_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../models/intelligence_models.dart';
import '../../models/smart_copy_models.dart';
import '../../providers/copy_trading_provider.dart';
import '../../providers/smart_copy_providers.dart';
import '../../services/smart_copy_service.dart';
import '../../utils/smart_copy_format.dart';
import '../widgets/smart_copy_widgets.dart';
import 'smart_discover_page.dart';

/// The Copy tab body (Dec 2026 UI pass, docs/ui-pass-dec2026/DIRECTION.md):
/// the Find traders widget, a well to check any wallet, then the traders you
/// follow as compact widget cards.
class CopyTradePage extends ConsumerStatefulWidget {
  const CopyTradePage({super.key});

  @override
  ConsumerState<CopyTradePage> createState() => _CopyTradePageState();
}

class _CopyTradePageState extends ConsumerState<CopyTradePage> {
  final _addressController = TextEditingController();

  @override
  void dispose() {
    _addressController.dispose();
    super.dispose();
  }

  static final _base58Address = RegExp(r'^[1-9A-HJ-NP-Za-km-z]{32,44}$');

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: context.dreamColors.surface,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Paste flow: any wallet opens its report card first. Copying starts from
  /// there, after the record and the market check have been seen.
  void _handleCheckWallet() {
    final address = _addressController.text.trim();
    final message = address.isEmpty
        ? 'Paste a wallet address first.'
        : !_base58Address.hasMatch(address)
        ? 'That isn\'t a Solana wallet address.'
        : null;
    if (message != null) {
      _snack(message);
      return;
    }

    FocusScope.of(context).unfocus();
    context.push('${SmartDiscoverPage.route}/$address');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _snack('Nothing to paste.');
      return;
    }
    _addressController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(copyTradingProvider);
    final isExternalWallet = ref.watch(phoenixAuthProvider).isExternalWallet;
    final discover = ref.watch(discoverProvider);
    final live = state.following.where((f) => !f.isPaused).length;
    final paused = state.following.length - live;

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: context.dreamColors.surfaceVariant,
      onRefresh: () => Future.wait([
        ref.read(copyTradingProvider.notifier).refreshFollowed(),
        ref.read(discoverProvider.notifier).load(),
      ]),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16.w,
          12.h,
          16.w,
          MediaQuery.paddingOf(context).bottom + 104.h,
        ),
        children: [
          // Looking is open to every wallet type; only copying needs a Dream
          // embedded wallet, and the report card says so too.
          if (isExternalWallet) ...[
            const _WalletEligibilityBanner(),
            SizedBox(height: 12.h),
          ],
          _FindTradersCard(
            state: discover,
            isSample: ref.read(smartCopySourceProvider).isSample,
            onOpen: () => context.push(SmartDiscoverPage.route),
          ),
          SizedBox(height: 26.h),
          const _SectionLabel(title: 'Check any wallet'),
          SizedBox(height: 10.h),
          _AddressComposer(
            controller: _addressController,
            onCheck: _handleCheckWallet,
            onPaste: _paste,
          ),
          SizedBox(height: 28.h),
          _SectionLabel(
            title: 'Following',
            trailing: [
              if (live > 0)
                DreamChip(
                  text: '$live LIVE',
                  color: AppColors.success,
                  icon: PhosphorIconsFill.circle,
                ),
              if (paused > 0)
                DreamChip(
                  text: '$paused PAUSED',
                  color: AppColors.warning,
                  icon: PhosphorIconsFill.pause,
                ),
            ],
          ),
          SizedBox(height: 10.h),
          if (state.error != null) ...[
            _InlineError(message: state.error!),
            SizedBox(height: 12.h),
          ],
          if (state.following.isEmpty)
            const _EmptyFollowing()
          else
            for (final f in state.following) ...[
              FollowedLeaderCard(
                followed: f,
                onOpen: () => openFollowedReport(context, f),
              ),
              SizedBox(height: 12.h),
            ],
        ],
      ),
    );
  }
}

// ── Find traders ─────────────────────────────────────────────────────────────

/// Entry to Find traders. Open to every wallet type: looking is free, and the
/// report card explains when copying needs a Dream wallet. Shows how many
/// people are ranked right now, the best week among them and how many own a
/// Seeker.
class _FindTradersCard extends StatelessWidget {
  final DiscoverState state;
  final bool isSample;
  final VoidCallback onOpen;

  const _FindTradersCard({
    required this.state,
    required this.isSample,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final data = state.data;
    final people = state.all.where((t) => !t.isBot).toList();
    final bots = state.botCount;

    double? best;
    for (final t in people) {
      final v = t.pnl7dUsd;
      if (v != null && (best == null || v > best)) best = v;
    }
    final seekers = people.where((t) => t.seeker).length;

    return DreamCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DreamArt(
            colors: const [
              AppColors.primaryDark,
              AppColors.primaryVariant,
              Color(0xFF155E75),
            ],
            seed: 4,
            radius: 19.r,
            padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 16.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  state.seekerOnly ? 'SEEKER TRADERS' : 'TRADERS RANKED',
                  style: DreamType.label(
                    10.5.sp,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                ),
                SizedBox(height: 8.h),
                data == null
                    ? Text(
                        kMissing,
                        style: DreamType.number(48.sp, color: Colors.white),
                      )
                    : TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: people.length.toDouble()),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) => Text(
                          scCount(v.round()),
                          style: DreamType.number(48.sp, color: Colors.white),
                        ),
                      ),
                if (bots > 0) ...[
                  SizedBox(height: 10.h),
                  DreamChip(
                    text: '$bots ${bots == 1 ? 'BOT' : 'BOTS'} HIDDEN',
                    color: Colors.white,
                    icon: PhosphorIconsFill.robot,
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: 8.h),
          Row(
            children: [
              Expanded(
                child: DreamTile(
                  padding: EdgeInsets.fromLTRB(12.w, 11.h, 8.w, 12.h),
                  child: DreamStat(
                    label: 'Best 7d',
                    value: data == null ? kMissing : scPnl(best),
                    valueColor: pnlColor(context, best),
                    valueSize: 18.sp,
                  ),
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: DreamTile(
                  padding: EdgeInsets.fromLTRB(12.w, 11.h, 8.w, 12.h),
                  child: DreamStat(
                    label: 'Seeker owners',
                    value: data == null ? kMissing : scCount(seekers),
                    valueSize: 18.sp,
                    trailing: Icon(
                      PhosphorIconsFill.deviceMobile,
                      size: 15.sp,
                      color: AppColors.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 8.h),
          DreamButton(
            label: 'Find traders',
            icon: PhosphorIconsFill.usersThree,
            tone: DreamButtonTone.accent,
            onPressed: onOpen,
          ),
          if (data != null)
            Padding(
              padding: EdgeInsets.fromLTRB(8.w, 10.h, 8.w, 2.h),
              child: SmartDataFooter(
                attribution: data.attribution,
                refreshFailed: state.error != null,
                isSample: isSample,
              ),
            ),
        ],
      ),
    );
  }
}

// ── Check any wallet ─────────────────────────────────────────────────────────

/// A pressed-in well for the address and one raised button beside it: Paste
/// while the well is empty, Check once there is an address.
class _AddressComposer extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onCheck;
  final VoidCallback onPaste;

  const _AddressComposer({
    required this.controller,
    required this.onCheck,
    required this.onPaste,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final empty = value.text.trim().isEmpty;
        return Row(
          children: [
            Expanded(
              child: _AddressWell(
                controller: controller,
                showClear: !empty,
                onSubmit: onCheck,
              ),
            ),
            SizedBox(width: 8.w),
            DreamButton(
              label: empty ? 'Paste' : 'Check',
              icon: empty
                  ? PhosphorIconsFill.clipboardText
                  : PhosphorIconsFill.arrowRight,
              size: DreamButtonSize.medium,
              tone: DreamButtonTone.raisedHigh,
              expand: false,
              onPressed: empty ? onPaste : onCheck,
            ),
          ],
        );
      },
    );
  }
}

class _AddressWell extends StatelessWidget {
  final TextEditingController controller;
  final bool showClear;
  final VoidCallback onSubmit;

  const _AddressWell({
    required this.controller,
    required this.showClear,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final c = context.dreamColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 44.h,
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      decoration: ShapeDecoration(
        shape: dreamShape(15.r),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? [const Color(0xFF09090B), s.inset]
              : [const Color(0xFFE3E4E8), s.inset],
        ),
        shadows: [
          BoxShadow(
            color: dark ? const Color(0x14FFFFFF) : Colors.white,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsFill.wallet, size: 19.sp, color: c.muted),
          SizedBox(width: 8.w),
          Expanded(
            child: TextField(
              controller: controller,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => onSubmit(),
              cursorColor: c.primary,
              style: DreamType.body(
                14.sp,
                color: c.onSurface,
                weight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: 'Wallet address',
                hintStyle: DreamType.body(
                  14.sp,
                  color: c.muted,
                  weight: FontWeight.w500,
                ),
              ),
            ),
          ),
          if (showClear)
            Semantics(
              button: true,
              label: 'Clear address',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: controller.clear,
                child: Padding(
                  padding: EdgeInsets.only(left: 8.w),
                  child: Icon(
                    PhosphorIconsFill.xCircle,
                    size: 18.sp,
                    color: c.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Following ────────────────────────────────────────────────────────────────

/// Small caps label with optional chips on the right.
class _SectionLabel extends StatelessWidget {
  final String title;
  final List<Widget> trailing;

  const _SectionLabel({required this.title, this.trailing = const []});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Row(
        children: [
          Text(
            title.toUpperCase(),
            style: DreamType.label(11.sp, color: context.dreamColors.muted),
          ),
          const Spacer(),
          for (var i = 0; i < trailing.length; i++) ...[
            if (i > 0) SizedBox(width: 6.w),
            trailing[i],
          ],
        ],
      ),
    );
  }
}

/// One followed trader: identity and status, the copy settings as numbers,
/// and Pause and Unfollow as raised buttons. Tapping the card opens the
/// trader's report card.
/// Opens the report card of a trader you copy.
void openFollowedReport(BuildContext context, FollowedLeader f) {
  context.push(
    '${SmartDiscoverPage.route}/${f.leader.address}',
    extra: IntelTrader(
      address: f.leader.address,
      label: f.leader.label,
      source: f.leader.isBroadcaster
          ? TraderSource.broadcaster
          : TraderSource.chain,
    ),
  );
}

/// One trader you copy: who, the copy settings, pause and unfollow.
class FollowedLeaderCard extends ConsumerWidget {
  final FollowedLeader followed;
  final VoidCallback onOpen;

  /// Called after the unfollow went through.
  final VoidCallback? onUnfollowed;

  const FollowedLeaderCard({
    super.key,
    required this.followed,
    required this.onOpen,
    this.onUnfollowed,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dreamColors;
    final leader = followed.leader;
    final isPaused = followed.isPaused;
    final notifier = ref.read(copyTradingProvider.notifier);
    final resolvedDomain = ref
        .watch(walletNameProvider(leader.address))
        .asData
        ?.value;
    final title = leader.label ?? resolvedDomain ?? leader.displayLabel;
    final secondaryIdentity = switch ((leader.label, resolvedDomain)) {
      (String _, String domain) => domain,
      (null, String _) => scShortAddress(leader.address),
      (String _, null) => scShortAddress(leader.address),
      (null, null) => null,
    };
    final gain = followed.gainSinceFollow;

    return DreamCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(8.w, 6.h, 6.w, 10.h),
            child: Row(
              children: [
                _Initial(label: title, size: 38.r),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DreamType.title(15.5.sp, color: c.onSurface),
                      ),
                      if (secondaryIdentity != null) ...[
                        SizedBox(height: 3.h),
                        Text(
                          secondaryIdentity,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DreamType.body(
                            12.sp,
                            color: c.muted,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                DreamChip(
                  text: isPaused ? 'PAUSED' : 'LIVE',
                  color: isPaused ? AppColors.warning : AppColors.success,
                  icon: isPaused
                      ? PhosphorIconsFill.pause
                      : PhosphorIconsFill.circle,
                ),
              ],
            ),
          ),
          DreamTile(
            padding: EdgeInsets.fromLTRB(12.w, 11.h, 10.w, 12.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DreamStat(
                    label: 'Size',
                    value: formatUsdc(followed.settings.copyUSDC),
                    valueSize: 16.sp,
                  ),
                ),
                Expanded(
                  child: DreamStat(
                    label: 'Slippage',
                    value:
                        '${(followed.settings.maxSlippage * 100).toStringAsFixed(1)}%',
                    valueSize: 16.sp,
                  ),
                ),
                Expanded(
                  child: DreamStat(
                    label: 'Open',
                    value: '${followed.lastKnownPositions.length}',
                    valueSize: 16.sp,
                  ),
                ),
                if (gain != 0)
                  Expanded(
                    child: DreamStat(
                      label: 'Since',
                      value: formatPnl(gain),
                      valueColor: gain >= 0
                          ? AppColors.bullish
                          : AppColors.bearish,
                      valueSize: 16.sp,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: 8.h),
          Row(
            children: [
              Expanded(
                child: DreamButton(
                  label: isPaused ? 'Resume' : 'Pause',
                  icon: isPaused
                      ? PhosphorIconsFill.play
                      : PhosphorIconsFill.pause,
                  size: DreamButtonSize.small,
                  tone: DreamButtonTone.raisedHigh,
                  onPressed: () =>
                      notifier.pauseLeader(leader.address, paused: !isPaused),
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: DreamButton(
                  label: 'Unfollow',
                  icon: PhosphorIconsFill.userMinus,
                  size: DreamButtonSize.small,
                  onPressed: () async {
                    final ok = await _confirmUnfollow(context, title);
                    if (!ok) return;
                    await notifier.unfollowLeader(leader.address);
                    onUnfollowed?.call();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Unfollow sits one tap away on the card, so it asks once before it stops
/// the copying.
Future<bool> _confirmUnfollow(BuildContext context, String name) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final s = DreamSurfaces.of(sheetContext);
      final c = sheetContext.dreamColors;
      return Container(
        decoration: ShapeDecoration(
          color: s.card,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20.w,
          24.h,
          20.w,
          MediaQuery.paddingOf(sheetContext).bottom + 20.h,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Unfollow $name?',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DreamType.title(20.sp, color: c.onSurface),
            ),
            SizedBox(height: 6.h),
            Text(
              'Their new trades stop being copied.',
              style: DreamType.body(14.sp, color: c.muted),
            ),
            SizedBox(height: 22.h),
            Row(
              children: [
                Expanded(
                  child: DreamButton(
                    label: 'Keep',
                    size: DreamButtonSize.medium,
                    onPressed: () => Navigator.of(sheetContext).pop(false),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: DreamButton(
                    label: 'Unfollow',
                    icon: PhosphorIconsFill.userMinus,
                    size: DreamButtonSize.medium,
                    tone: DreamButtonTone.danger,
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}

/// Initial on a soft brand disc.
class _Initial extends StatelessWidget {
  final String label;
  final double size;

  const _Initial({required this.label, required this.size});

  @override
  Widget build(BuildContext context) {
    final initial = label.isEmpty ? '?' : label.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.primary.withValues(alpha: 0.18),
      ),
      child: Text(
        initial,
        style: DreamType.title(size * 0.42, color: AppColors.primaryLight),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  final String message;
  const _InlineError({required this.message});

  @override
  Widget build(BuildContext context) {
    return DreamTile(
      color: AppColors.error.withValues(alpha: 0.10),
      padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            PhosphorIconsFill.warningCircle,
            color: AppColors.error,
            size: 18.sp,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              message,
              style: DreamType.body(13.sp, color: AppColors.errorLight),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyFollowing extends StatelessWidget {
  const _EmptyFollowing();

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 22.h),
      child: Column(
        children: [
          Icon(
            PhosphorIconsFill.usersThree,
            size: 34.sp,
            color: c.muted.withValues(alpha: 0.5),
          ),
          SizedBox(height: 10.h),
          Text(
            'No one followed yet',
            style: DreamType.title(15.sp, color: c.onSurface),
          ),
          SizedBox(height: 4.h),
          Text(
            'Traders you copy show up here.',
            textAlign: TextAlign.center,
            style: DreamType.body(12.5.sp, color: c.muted),
          ),
        ],
      ),
    );
  }
}

/// Shown to wallets signed in from outside Dream: they can look at every
/// trader, but copying needs a Dream embedded wallet.
class _WalletEligibilityBanner extends StatelessWidget {
  const _WalletEligibilityBanner();

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return DreamCard(
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 14.h),
      child: Row(
        children: [
          Icon(
            PhosphorIconsFill.lock,
            size: 22.sp,
            color: AppColors.primaryLight,
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Copying needs a Dream wallet',
                  style: DreamType.title(14.5.sp, color: c.onSurface),
                ),
                SizedBox(height: 3.h),
                Text(
                  'Sign in with email or social to turn it on.',
                  style: DreamType.body(12.5.sp, color: c.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
