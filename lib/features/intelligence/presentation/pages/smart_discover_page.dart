import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/models/app_notification.dart';
import '../../../../core/providers/solana/wallet_name_provider.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../models/copy_signal.dart';
import '../../models/smart_copy_models.dart';
import '../../providers/copy_trading_provider.dart';
import '../../providers/smart_copy_providers.dart';
import '../../services/smart_copy_service.dart';
import '../../utils/smart_copy_format.dart';
import '../widgets/smart_copy_widgets.dart';

/// Find traders: broadcasters and traders found on chain, in one list,
/// ranked by results. Bots are hidden unless asked for.
///
/// Layout (Dec 2026 UI pass, docs/ui-pass-dec2026/DIRECTION.md): a search
/// well with the Seeker toggle beside it, one row of sort tabs with the bots
/// toggle, then one widget card per trader.
class SmartDiscoverPage extends ConsumerStatefulWidget {
  const SmartDiscoverPage({super.key});

  static const route = '/traders';

  @override
  ConsumerState<SmartDiscoverPage> createState() => _SmartDiscoverPageState();
}

class _SmartDiscoverPageState extends ConsumerState<SmartDiscoverPage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    // Opening the list shows what is loaded at once and fetches again,
    // quietly, if it is more than a minute old.
    Future.microtask(
      () => ref.read(discoverProvider.notifier).refreshIfStale(),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<IntelTrader> _filter(List<IntelTrader> rows) {
    if (_query.isEmpty) return rows;
    final q = _query.toLowerCase();
    // Names shown on the cards (.skr and other domains) are searchable once
    // they have resolved.
    String? domain(IntelTrader t) =>
        ref.read(walletNameProvider(t.address)).asData?.value;
    return rows
        .where(
          (t) =>
              (t.label?.toLowerCase().contains(q) ?? false) ||
              (domain(t)?.toLowerCase().contains(q) ?? false) ||
              t.address.toLowerCase().contains(q),
        )
        .toList();
  }

  void _open(IntelTrader t) {
    HapticFeedback.selectionClick();
    context.push('${SmartDiscoverPage.route}/${t.address}', extra: t);
  }

  /// Review builds only: posts a local trade alert built from the first
  /// listed trader with an open position, so the alert-tap path (tray →
  /// filled-in copy sheet) can be tried on a phone without a server push.
  Future<void> _sendSampleAlert() async {
    if (kReleaseMode) return;
    IntelTrader? leader;
    for (final t in ref.read(discoverProvider).visible) {
      if (t.openPositions.isNotEmpty) {
        leader = t;
        break;
      }
    }
    if (leader == null) return;
    HapticFeedback.lightImpact();
    final p = leader.openPositions.first;
    final name =
        leader.label ??
        ref.read(walletNameProvider(leader.address)).asData?.value;
    final signal = CopySignal(
      leader: leader.address,
      symbol: normalizeSymbol(p.symbol),
      side: p.side,
      leverage: p.leverage,
      label: name,
    );
    final who = name ?? scShortAddress(leader.address);
    final lev = p.leverage == null ? '' : ' at ${scLeverage(p.leverage)}';
    await ref
        .read(notificationServiceProvider)
        .showGenericNotification(
          category: AppNotifCategory.intelligence,
          title:
              '$who opened a ${signal.symbol} '
              '${p.isLong ? 'Long' : 'Short'}$lev',
          body: 'Tap to review it before you copy.',
          payload: signal.toPayload(),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Test alert sent'),
        backgroundColor: context.dreamColors.surfaceVariant,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final state = ref.watch(discoverProvider);
    final notifier = ref.read(discoverProvider.notifier);
    final isSample = ref.read(smartCopySourceProvider).isSample;
    final rows = _filter(state.visible);
    final bots = state.botCount;
    final botsWord = bots == 1 ? 'bot' : 'bots';

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 0),
              child: _Header(
                onBack: () => Navigator.of(context).maybePop(),
                // Review builds only (debug, profile): a test trade alert, so
                // the alert tap path can be tried on a phone. Compiled out of
                // release.
                onTestAlert: kReleaseMode ? null : _sendSampleAlert,
              ),
            ),
            SizedBox(height: 14.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.w),
              child: Row(
                children: [
                  Expanded(
                    child: DreamSearchField(
                      controller: _searchController,
                      hint: 'Search name or address',
                      searchIcon: PhosphorIconsBold.magnifyingGlass,
                      clearIcon: PhosphorIconsFill.xCircle,
                      showClear: _searchController.text.isNotEmpty,
                      onClear: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                      onChanged: (v) => setState(() => _query = v.trim()),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  _TogglePill(
                    label: 'Seeker',
                    icon: PhosphorIconsFill.deviceMobile,
                    semantics: 'Only Seeker owners',
                    selected: state.seekerOnly,
                    tint: AppColors.accent,
                    height: 44.h,
                    onTap: () => notifier.setSeekerOnly(!state.seekerOnly),
                  ),
                ],
              ),
            ),
            SizedBox(height: 10.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.w),
              child: Row(
                children: [
                  Expanded(
                    child: _SortTabs(
                      active: state.sort,
                      onSelect: notifier.setSort,
                    ),
                  ),
                  if (bots > 0) ...[
                    SizedBox(width: 8.w),
                    _TogglePill(
                      label: state.showBots
                          ? 'Hide $bots $botsWord'
                          : 'Show $bots $botsWord',
                      icon: PhosphorIconsFill.robot,
                      semantics: state.showBots
                          ? 'Hide $bots $botsWord'
                          : '$bots $botsWord hidden. Show them',
                      selected: state.showBots,
                      tint: AppColors.warning,
                      height: 36.h,
                      onTap: () => notifier.setShowBots(!state.showBots),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(height: 2.h),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                backgroundColor: colors.surfaceVariant,
                onRefresh: notifier.load,
                child: _body(state, rows, isSample),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(DiscoverState state, List<IntelTrader> rows, bool isSample) {
    final bottom = MediaQuery.paddingOf(context).bottom + 24.h;
    final notifier = ref.read(discoverProvider.notifier);

    if (state.data == null && state.isLoading) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, bottom),
        itemCount: 3,
        separatorBuilder: (_, _) => SizedBox(height: 12.h),
        itemBuilder: (_, _) => const _SkeletonCard(),
      );
    }

    if (state.data == null && state.error != null) {
      return _Centered(
        child: _Message(
          icon: PhosphorIconsFill.cloudSlash,
          title: 'Couldn\'t load traders',
          body: state.error,
          actionLabel: 'Try again',
          actionIcon: PhosphorIconsFill.arrowClockwise,
          onAction: notifier.load,
          isError: true,
        ),
      );
    }

    if (rows.isEmpty) {
      final hiddenBots = !state.showBots && state.botCount > 0;
      if (_query.isEmpty && state.seekerOnly) {
        return _Centered(
          child: _Message(
            icon: PhosphorIconsFill.deviceMobile,
            title: 'No Seeker owners here yet',
            actionLabel: 'Show everyone',
            actionIcon: PhosphorIconsFill.usersThree,
            onAction: () => notifier.setSeekerOnly(false),
          ),
        );
      }
      if (_query.isNotEmpty) {
        return const _Centered(
          child: _Message(
            icon: PhosphorIconsFill.magnifyingGlass,
            title: 'No matches',
          ),
        );
      }
      if (hiddenBots) {
        return _Centered(
          child: _Message(
            icon: PhosphorIconsFill.robot,
            title: 'Only bots so far',
            actionLabel: 'Show bots',
            actionIcon: PhosphorIconsFill.robot,
            onAction: () => notifier.setShowBots(true),
          ),
        );
      }
      return const _Centered(
        child: _Message(
          icon: PhosphorIconsFill.usersThree,
          title: 'No traders yet',
          body: 'Pull down to refresh.',
        ),
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, bottom),
      itemCount: rows.length + 1,
      separatorBuilder: (_, _) => SizedBox(height: 12.h),
      itemBuilder: (_, i) {
        if (i == rows.length) {
          return Padding(
            padding: EdgeInsets.fromLTRB(4.w, 4.h, 4.w, 0),
            child: SmartDataFooter(
              attribution: state.data!.attribution,
              refreshFailed: state.error != null,
              isSample: isSample,
            ),
          );
        }
        final t = rows[i];
        return SmartTraderCard(
          trader: t,
          sort: state.sort,
          onTap: () => _open(t),
        );
      },
    );
  }
}

// ── Header ───────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback? onTestAlert;

  const _Header({required this.onBack, this.onTestAlert});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Row(
      children: [
        DreamIconButton(
          icon: PhosphorIconsFill.arrowLeft,
          tooltip: 'Back',
          onPressed: onBack,
        ),
        SizedBox(width: 12.w),
        Expanded(
          child: Text(
            'Find traders',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DreamType.title(
              21.sp,
              color: c.onSurface,
              weight: FontWeight.w800,
            ),
          ),
        ),
        if (onTestAlert != null)
          DreamIconButton(
            icon: PhosphorIconsFill.bellRinging,
            tooltip: 'Send a test trade alert',
            iconColor: c.muted,
            onPressed: onTestAlert,
          ),
      ],
    );
  }
}

class _Centered extends StatelessWidget {
  final Widget child;

  const _Centered({required this.child});

  @override
  Widget build(BuildContext context) {
    // Scrollable so pull-to-refresh still works on empty and error states.
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 72.h),
      children: [child],
    );
  }
}

/// Empty and error states: one icon, one title, at most one short line and
/// one raised button.
class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final bool isError;

  const _Message({
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.isError = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 40.sp,
          color: isError
              ? AppColors.error.withValues(alpha: 0.8)
              : c.muted.withValues(alpha: 0.55),
        ),
        SizedBox(height: 14.h),
        Text(
          title,
          textAlign: TextAlign.center,
          style: DreamType.title(17.sp, color: c.onSurface),
        ),
        if (body != null) ...[
          SizedBox(height: 6.h),
          Text(
            body!,
            textAlign: TextAlign.center,
            style: DreamType.body(13.sp, color: c.muted),
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          SizedBox(height: 18.h),
          DreamButton(
            label: actionLabel!,
            icon: actionIcon,
            size: DreamButtonSize.medium,
            tone: DreamButtonTone.raisedHigh,
            expand: false,
            onPressed: onAction,
          ),
        ],
      ],
    );
  }
}

// ── Controls ─────────────────────────────────────────────────────────────────

/// Small soft-raised toggle with an icon and a label. When on, the face takes
/// the [tint] and the label turns to it, so the state reads at a glance.
class _TogglePill extends StatelessWidget {
  final String label;
  final IconData icon;
  final String semantics;
  final bool selected;
  final Color tint;
  final double height;
  final VoidCallback onTap;

  const _TogglePill({
    required this.label,
    required this.icon,
    required this.semantics,
    required this.selected,
    required this.tint,
    required this.height,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final c = context.dreamColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final r = height * 0.36;

    final top = selected
        ? Color.lerp(s.raisedTop, tint, dark ? 0.24 : 0.14)!
        : s.raisedTop;
    final bottom = selected
        ? Color.lerp(s.raisedBottom, tint, dark ? 0.16 : 0.10)!
        : s.raisedBottom;
    final fg = selected
        ? (dark ? Color.lerp(tint, Colors.white, 0.2)! : tint)
        : c.onSurface;
    final rimTop = selected ? tint.withValues(alpha: 0.5) : s.rimLight;

    return Semantics(
      button: true,
      toggled: selected,
      label: semantics,
      excludeSemantics: true,
      child: DreamPress(
        onTap: onTap,
        scale: 0.95,
        child: Container(
          height: height,
          padding: const EdgeInsets.all(1),
          decoration: ShapeDecoration(
            shape: dreamShape(r + 1),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, 0.45, 1],
              colors: [
                rimTop,
                rimTop.withValues(alpha: 0),
                Colors.black.withValues(alpha: dark ? 0.25 : 0.04),
              ],
            ),
            shadows: [
              BoxShadow(
                color: s.shadow.withValues(alpha: dark ? 0.5 : 0.15),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: EdgeInsets.symmetric(horizontal: 12.w),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              shape: dreamShape(r),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [top, bottom],
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16.sp, color: selected ? fg : c.muted),
                SizedBox(width: 6.w),
                Text(
                  label,
                  maxLines: 1,
                  style: DreamType.title(
                    13.sp,
                    color: fg,
                    weight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sort as pill tabs in a pressed-in well; the chosen one rides on a raised
/// thumb that slides between them.
class _SortTabs extends StatelessWidget {
  final TraderSort active;
  final ValueChanged<TraderSort> onSelect;

  const _SortTabs({required this.active, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final c = context.dreamColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const values = TraderSort.values;
    final n = values.length;
    final index = values.indexOf(active);
    final h = 36.h;
    final r = 13.r;
    final inset = 3.r;

    return Container(
      height: h,
      padding: EdgeInsets.all(inset),
      decoration: ShapeDecoration(
        shape: dreamShape(r),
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
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              alignment: Alignment(n == 1 ? 0 : -1 + 2 * index / (n - 1), 0),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                heightFactor: 1,
                child: Container(
                  padding: const EdgeInsets.all(1),
                  decoration: ShapeDecoration(
                    shape: dreamShape(r - inset + 1),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [s.rimLight, s.rimLight.withValues(alpha: 0)],
                    ),
                    shadows: [
                      BoxShadow(
                        color: s.shadow.withValues(alpha: dark ? 0.5 : 0.15),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: dreamShape(r - inset),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [s.raisedHiTop, s.raisedHiBottom],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final sort in values)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: sort == active,
                    label: 'Sort by ${sort.label}',
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (sort == active) return;
                        HapticFeedback.selectionClick();
                        onSelect(sort);
                      },
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: DreamType.title(
                            13.sp,
                            color: sort == active ? Colors.white : c.muted,
                            weight: sort == active
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(sort.label, maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Trader card ──────────────────────────────────────────────────────────────

/// One trader as a widget card: identity strip (win-rate ring, name,
/// badges), one hero PnL figure with the open positions beside it, and three
/// stat tiles. The hero follows the sort, so the big numbers fall as you
/// scroll down a PnL-ranked list.
class SmartTraderCard extends ConsumerWidget {
  final IntelTrader trader;
  final TraderSort sort;
  final VoidCallback onTap;

  const SmartTraderCard({
    super.key,
    required this.trader,
    required this.sort,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dreamColors;
    final t = trader;
    // Broadcaster name first, then the wallet's domain (.skr preferred).
    final domain = t.label == null
        ? ref.watch(walletNameProvider(t.address)).asData?.value
        : null;
    final hasName = t.label != null || domain != null;
    final name = t.label ?? domain ?? scShortAddress(t.address);
    final copying = ref.watch(
      copyTradingProvider.select(
        (s) => s.following.any((f) => f.leader.address == t.address),
      ),
    );

    final headline = t.metric(sort);
    final headlineText = sort == TraderSort.winRate
        ? scPct(headline)
        : scPnl(headline);

    // Hero period: 7D when ranked by 7D, otherwise 30D. The other period
    // rides under it as a change chip.
    final weekFirst = sort == TraderSort.pnl7d;
    final heroValue = weekFirst ? t.pnl7dUsd : t.pnl30dUsd;
    final otherValue = weekFirst ? t.pnl30dUsd : t.pnl7dUsd;

    final drop = t.maxDrawdownPct;

    // Short address (when a name stands in for it) and the badges, in words.
    final tags = <Widget>[
      if (hasName)
        Padding(
          padding: EdgeInsets.only(right: 2.w),
          child: Text(
            scShortAddress(t.address),
            style: DreamType.body(
              12.sp,
              color: c.muted,
              weight: FontWeight.w600,
            ),
          ),
        ),
      if (t.isBroadcaster)
        const DreamChip(
          text: 'Broadcaster',
          color: AppColors.primaryLight,
          icon: PhosphorIconsFill.broadcast,
        ),
      if (t.seeker)
        const DreamChip(
          text: 'Seeker',
          color: AppColors.accent,
          icon: PhosphorIconsFill.deviceMobile,
        ),
      if (t.kind == TraderKind.bot)
        const DreamChip(
          text: 'Bot',
          color: AppColors.warning,
          icon: PhosphorIconsFill.robot,
        ),
      if (t.kind == TraderKind.unknown)
        DreamChip(
          text: 'Unclear',
          color: c.muted,
          icon: PhosphorIconsFill.question,
        ),
      if (copying)
        const DreamChip(
          text: 'Copying',
          color: AppColors.success,
          icon: PhosphorIconsFill.checkCircle,
        ),
    ];

    return Semantics(
      button: true,
      label: '$name, ${sort.label} $headlineText. Opens report card.',
      child: DreamCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Identity strip.
            DreamTile(
              padding: EdgeInsets.fromLTRB(12.r, 10.r, 10.r, 10.r),
              child: Row(
                children: [
                  DreamRing(
                    value: (t.winRatePct ?? 0) / 100,
                    color: AppColors.success,
                    size: 48.r,
                    stroke: 3.5.r,
                    child: _Initial(label: name, size: 37.r),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DreamType.title(16.sp, color: c.onSurface),
                        ),
                        if (tags.isNotEmpty) ...[
                          SizedBox(height: 6.h),
                          Wrap(
                            spacing: 6.w,
                            runSpacing: 5.h,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: tags,
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: 8.w),
                  DreamIconButton(
                    icon: PhosphorIconsFill.arrowUpRight,
                    size: 38.r,
                    iconSize: 18.sp,
                    tooltip: 'Open report card',
                    onPressed: onTap,
                  ),
                ],
              ),
            ),
            // Hero figure, with open positions on the right.
            Padding(
              padding: EdgeInsets.fromLTRB(10.w, 10.h, 6.w, 10.h),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          weekFirst ? '7D PNL' : '30D PNL',
                          style: DreamType.label(10.5.sp, color: c.muted),
                        ),
                        SizedBox(height: 6.h),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            scPnl(heroValue),
                            maxLines: 1,
                            style: DreamType.number(
                              30.sp,
                              color: pnlColor(context, heroValue),
                            ),
                          ),
                        ),
                        SizedBox(height: 7.h),
                        DreamChip(
                          text:
                              '${weekFirst ? '30D' : '7D'} '
                              '${scPnl(otherValue)}',
                          color: pnlColor(context, otherValue),
                        ),
                      ],
                    ),
                  ),
                  if (t.openPositions.isNotEmpty) ...[
                    SizedBox(width: 10.w),
                    _Positions(positions: t.openPositions),
                  ],
                ],
              ),
            ),
            // Stat tiles.
            Row(
              children: [
                Expanded(
                  child: _StatTile(
                    label: 'Win rate',
                    value: scPct(t.winRatePct),
                  ),
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: _StatTile(
                    label: 'Trades 30d',
                    value: scCount(t.trades30d),
                  ),
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: _StatTile(
                    label: 'Max drop',
                    value: drop == null
                        ? kMissing
                        : '-${drop.abs().toStringAsFixed(1)}%',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Initial on a soft brand disc; the avatar inside the win-rate ring.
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

class _StatTile extends StatelessWidget {
  final String label;
  final String value;

  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return DreamTile(
      padding: EdgeInsets.fromLTRB(12.w, 10.h, 8.w, 11.h),
      child: DreamStat(label: label, value: value, valueSize: 16.sp),
    );
  }
}

/// Open positions as side-coloured chips, at most two plus a "+N" chip.
class _Positions extends StatelessWidget {
  final List<IntelPosition> positions;

  const _Positions({required this.positions});

  @override
  Widget build(BuildContext context) {
    final shown = positions.take(2).toList();
    final more = positions.length - shown.length;
    Widget fit(Widget chip) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: chip,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 150.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) SizedBox(height: 6.h),
            fit(_PositionChip(position: shown[i])),
          ],
          if (more > 0) ...[
            SizedBox(height: 6.h),
            fit(
              DreamChip(text: '+$more more', color: context.dreamColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _PositionChip extends StatelessWidget {
  final IntelPosition position;

  const _PositionChip({required this.position});

  @override
  Widget build(BuildContext context) {
    final p = position;
    final lev = p.leverage == null ? '' : ' ${scLeverage(p.leverage)}';
    return DreamChip(
      text: '${p.symbol} ${p.isLong ? 'Long' : 'Short'}$lev',
      color: p.isLong ? AppColors.bullish : AppColors.bearish,
      icon: p.isLong
          ? PhosphorIconsFill.arrowUpRight
          : PhosphorIconsFill.arrowDownRight,
    );
  }
}

/// Placeholder in the shape of a trader card while the list loads.
class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final fill = context.dreamColors.onSurface.withValues(alpha: 0.07);
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: ShapeDecoration(shape: dreamShape(h / 2), color: fill),
    );
    return DreamCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DreamTile(
            padding: EdgeInsets.all(12.r),
            child: Row(
              children: [
                Container(
                  width: 48.r,
                  height: 48.r,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: fill,
                  ),
                ),
                SizedBox(width: 12.w),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(120.w, 14.h),
                    SizedBox(height: 8.h),
                    bar(72.w, 10.h),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(10.w, 14.h, 10.w, 14.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(52.w, 10.h),
                SizedBox(height: 10.h),
                bar(140.w, 26.h),
              ],
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) SizedBox(width: 8.w),
                Expanded(
                  child: DreamTile(
                    padding: EdgeInsets.all(12.r),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(48.w, 9.h),
                        SizedBox(height: 9.h),
                        bar(40.w, 16.h),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
