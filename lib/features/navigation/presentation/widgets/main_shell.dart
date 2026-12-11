import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/providers/auth/client_auth_provider.dart';
import '../../../../core/models/app_notification.dart';
import '../../../../core/providers/solana/wallet_name_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/services/notifications/remote_notification_service.dart';
import '../../../../core/providers/notifications/notifications_provider.dart';
import '../../../../features/notifications/presentation/pages/notifications_page.dart';
import '../../../../shared/widgets/dream_display.dart';
import '../../../agents/models/agent_push_link.dart';
import '../../../agents/presentation/pages/agent_page.dart';
import '../../../agents/presentation/pages/agents_tab_page.dart';
import '../../../agents/providers/agents_providers.dart';
import '../../../intelligence/models/copy_signal.dart';
import '../../../intelligence/presentation/copy_flow.dart';
import '../../../markets/presentation/pages/markets_page.dart';
import '../../../markets/providers/market_search_provider.dart';
import '../../../markets/providers/market_watchlist_filter_provider.dart';
import '../../../trade/presentation/pages/trade_page.dart';
import '../../../trade/providers/trade_provider.dart';
import '../../../positions/presentation/pages/positions_page.dart';
import '../../../account/presentation/pages/account_page.dart';
import '../../../account/presentation/pages/history_page.dart';
import '../../providers/bottom_nav_providers.dart';
import 'bottom_nav.dart';
import 'notification_runtime_listener.dart';
import 'shell_banners.dart';
import 'wallet_deposit_listener.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../../shared/widgets/header_over_body.dart';

/// Main application shell — 4-tab trading terminal.
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  final Set<int> _loadedTabs = {0};

  StreamSubscription<String>? _notifTapSub;
  StreamSubscription<AppNotification>? _notifFeedSub;
  StreamSubscription<NotificationTapPayload>? _remoteNotifTapSub;

  void _openTradeFromSymbol(String? symbol) {
    if (symbol == null || symbol.isEmpty) return;
    ref.read(tradeProvider.notifier).selectSymbol(symbol);
    ref.read(bottomNavIndexProvider.notifier).setIndex(1);
  }

  /// Local notification taps carry a symbol, a copy alert or an agent.
  void _handleLocalTap(String payload) {
    final signal = CopySignal.fromPayload(payload);
    final agent = AgentPushLink.fromPayload(payload);
    if (signal != null) {
      _openCopySignal(signal);
    } else if (agent != null) {
      _openAgent(agent);
    } else {
      _openTradeFromSymbol(payload);
    }
  }

  void _handleRemoteTap(NotificationTapPayload payload) {
    final signal = payload.copySignal;
    final agent = payload.agentLink;
    if (signal != null) {
      _openCopySignal(signal);
    } else if (agent != null) {
      _openAgent(agent);
    } else {
      _openTradeFromSymbol(payload.symbol);
    }
  }

  /// A push about one of your agents: the Agents tab, then its page.
  void _openAgent(AgentPushLink link) {
    if (!mounted) return;
    ref.read(bottomNavIndexProvider.notifier).setIndex(kAgentsTabIndex);
    context.push(AgentPage.pathFor(link.agentId));
  }

  /// A leader's new trade: open the copy sheet already filled in.
  void _openCopySignal(CopySignal signal) {
    if (!mounted) return;
    openCopySheetFromSignal(context, ref, signal);
  }

  bool _handleShellScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;

    final navVisibility = ref.read(bottomNavVisibilityProvider.notifier);

    if (notification is UserScrollNotification) {
      switch (notification.direction) {
        case ScrollDirection.forward:
          navVisibility.show();
        case ScrollDirection.reverse:
          navVisibility.hide();
        case ScrollDirection.idle:
          break;
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      if (notification.overscroll < -6) {
        navVisibility.show();
      } else if (notification.overscroll > 6) {
        navVisibility.hide();
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      final metrics = notification.metrics;
      if (metrics.pixels <= metrics.minScrollExtent + 4) {
        navVisibility.show();
      }
    }

    return false;
  }

  @override
  void initState() {
    super.initState();
    // Listen for notification taps and deep-link to the Trade tab.
    final notifService = ref.read(notificationServiceProvider);
    _notifTapSub = notifService.alertTapSymbol.listen(_handleLocalTap);
    final remoteNotifService = ref.read(remoteNotificationServiceProvider);
    _remoteNotifTapSub = remoteNotifService.tapPayloads.listen(
      _handleRemoteTap,
    );
    // Forward all shown notifications into the in-app feed store.
    _notifFeedSub = notifService.notificationFeed.listen((appNotif) {
      ref.read(notificationsProvider.notifier).add(appNotif);
    });
    // Handle the case where the user is already authenticated on load.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pendingTap = remoteNotifService.consumePendingTap();
      if (pendingTap != null) {
        _handleRemoteTap(pendingTap);
      }

      final auth = ref.read(clientAuthProvider);
      if (auth.isAuthenticated) {
        ref.read(notificationsProvider.notifier).onFirstSignIn();
      }
    });
  }

  @override
  void dispose() {
    _notifTapSub?.cancel();
    _notifFeedSub?.cancel();
    _remoteNotifTapSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(bottomNavIndexProvider);
    _loadedTabs.add(currentIndex);

    // Listen for first-sign-in transitions to send welcome notifications.
    ref.listen<AuthStateData>(clientAuthProvider, (prev, next) {
      if (next.isAuthenticated && (prev == null || !prev.isAuthenticated)) {
        ref.read(notificationsProvider.notifier).onFirstSignIn();
      }
    });

    return Scaffold(
      backgroundColor: context.dreamColors.background,
      extendBody: true,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          const NotificationRuntimeListener(),
          const WalletDepositListener(),
          Column(
            children: [
              const WsStatusBanner(),
              Expanded(
                // The top bar sits above the page and is painted after it,
                // so the shadows of its raised buttons fall over the page
                // instead of being cut off where the page begins.
                child: HeaderOverBody(
                  header: _ShellTopBar(currentIndex: currentIndex),
                  body:
                      // Lazy IndexedStack: only mount tabs after the user
                      // visits them. This avoids hammering Phoenix and Solana RPC on
                      // app start.
                      NotificationListener<ScrollNotification>(
                        onNotification: _handleShellScrollNotification,
                        child: IndexedStack(
                          index: currentIndex,
                          children: [
                            _loadedTabs.contains(0)
                                ? const MarketsPage()
                                : const SizedBox.shrink(),
                            _loadedTabs.contains(1)
                                ? const TradePage()
                                : const SizedBox.shrink(),
                            _loadedTabs.contains(2)
                                ? const PositionsPage()
                                : const SizedBox.shrink(),
                            _loadedTabs.contains(3)
                                ? const AccountPage()
                                : const SizedBox.shrink(),
                            _loadedTabs.contains(4)
                                ? const AgentsTabPage()
                                : const SizedBox.shrink(),
                          ],
                        ),
                      ),
                ),
              ),
            ],
          ),
          if (currentIndex != 3)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ShellBottomNav(currentIndex: currentIndex),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shell-level top bar — greeting + search + profile avatar
// ---------------------------------------------------------------------------

class _ShellTopBar extends ConsumerStatefulWidget {
  final int currentIndex;
  const _ShellTopBar({required this.currentIndex});

  @override
  ConsumerState<_ShellTopBar> createState() => _ShellTopBarState();
}

class _ShellTopBarState extends ConsumerState<_ShellTopBar> {
  final _textCtrl = TextEditingController();
  final _focusNode = FocusNode();
  @override
  void dispose() {
    _textCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _greetingName(AuthStateData auth, {String? resolvedDomain}) {
    // 1. Display name (Google/Apple OAuth typically provides full name)
    final dn = auth.session?.user.displayName;
    if (dn != null && dn.trim().isNotEmpty) {
      return dn.trim().split(' ').first;
    }
    // 2. SNS domain name (.skr, .sol, etc.)
    if (resolvedDomain != null) return resolvedDomain;
    // 3. Email → part before @, capitalised
    final email = auth.userEmail ?? '';
    if (email.contains('@')) {
      final local = email.split('@').first;
      final part = local
          .replaceAll(RegExp(r'[._+\-]'), ' ')
          .trim()
          .split(' ')
          .first;
      if (part.isNotEmpty) {
        return part[0].toUpperCase() + part.substring(1).toLowerCase();
      }
    }
    // 4. Wallet address → truncated
    final wallet = auth.walletAddress;
    if (wallet != null && wallet.length >= 8) {
      return '${wallet.substring(0, 4)}…${wallet.substring(wallet.length - 4)}';
    }
    return 'there';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.currentIndex == 3) {
      return const SizedBox.shrink();
    }
    final auth = ref.watch(clientAuthProvider);
    final user = auth.session?.user;
    final isAccount = widget.currentIndex == 3;
    final isMarkets = widget.currentIndex == 0;
    final watchlistOnly = ref.watch(marketWatchlistOnlyProvider);
    final avatarSeed = user?.walletAddress ?? user?.id ?? user?.email;

    // Resolve SNS domain name for wallet users
    final walletAddress = auth.walletAddress;
    final resolvedDomain = walletAddress != null
        ? ref.watch(walletNameProvider(walletAddress)).asData?.value
        : null;

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 32.h, 16.w, 2.h),
        child: Column(
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () =>
                      ref.read(bottomNavIndexProvider.notifier).setIndex(3),
                  behavior: HitTestBehavior.opaque,
                  child: avatarSeed != null
                      ? DreamAvatar(
                          imageUrl: user?.photoUrl,
                          seed: avatarSeed,
                          size: 45.r,
                          borderColor: isAccount
                              ? AppColors.primary.withValues(alpha: 0.65)
                              : context.dreamColors.stroke,
                        )
                      : Icon(
                          PhosphorIcons.userCircle(
                            isAccount
                                ? PhosphorIconsStyle.duotone
                                : PhosphorIconsStyle.regular,
                          ),
                          color: isAccount
                              ? AppColors.primaryLight
                              : context.dreamColors.muted,
                          size: 26.sp,
                        ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Hi, ',
                          style: DreamType.title(
                            19.sp,
                            color: context.dreamColors.muted,
                            weight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(
                          text: _greetingName(
                            auth,
                            resolvedDomain: resolvedDomain,
                          ),
                          style: DreamType.title(
                            19.sp,
                            color: context.dreamColors.onSurface,
                            weight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _HistoryIcon(walletAddress: walletAddress),
                _BellIcon(),
              ],
            ),
            if (isMarkets) ...[
              SizedBox(height: 14.h),
              Row(
                children: [
                  Expanded(
                    child: DreamSearchField(
                      controller: _textCtrl,
                      focusNode: _focusNode,
                      hint: 'Search markets',
                      searchIcon: PhosphorIcons.magnifyingGlass(
                        PhosphorIconsStyle.bold,
                      ),
                      clearIcon: PhosphorIcons.xCircle(PhosphorIconsStyle.fill),
                      showClear: _textCtrl.text.isNotEmpty,
                      onClear: () {
                        _textCtrl.clear();
                        ref.read(marketSearchQueryProvider.notifier).state = '';
                        setState(() {});
                      },
                      onChanged: (v) {
                        ref.read(marketSearchQueryProvider.notifier).state = v
                            .trim();
                        setState(() {});
                      },
                    ),
                  ),
                  SizedBox(width: 10.w),
                  DreamIconButton(
                    size: 44.r,
                    tooltip: watchlistOnly
                        ? 'Show all markets'
                        : 'Watchlist only',
                    icon: watchlistOnly
                        ? PhosphorIcons.star(PhosphorIconsStyle.fill)
                        : PhosphorIcons.star(PhosphorIconsStyle.bold),
                    iconColor: watchlistOnly
                        ? AppColors.warningLight
                        : context.dreamColors.onSurface,
                    onPressed: () {
                      ref.read(marketWatchlistOnlyProvider.notifier).toggle();
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bell icon with unread badge — opens NotificationsPage
// ---------------------------------------------------------------------------

class _BellIcon extends ConsumerWidget {
  const _BellIcon();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider);
    final badgeLabel = unread > 99 ? '99+' : '$unread';
    final isSingleDigitBadge = badgeLabel.length == 1;

    return Padding(
      padding: EdgeInsets.only(left: 10.w),
      child: DreamIconButton(
        tooltip: 'Notifications',
        icon: PhosphorIcons.bell(PhosphorIconsStyle.fill),
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const NotificationsPage()),
          );
        },
        badge: unread > 0
            ? Container(
                constraints: BoxConstraints(
                  minWidth: isSingleDigitBadge ? 17.r : 19.w,
                  minHeight: 17.r,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: isSingleDigitBadge ? 0 : 4.w,
                ),
                decoration: ShapeDecoration(
                  color: AppColors.error,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: context.dreamColors.background,
                      width: 1.5,
                    ),
                  ),
                ),
                child: Center(
                  child: Text(
                    badgeLabel,
                    style: DreamType.title(
                      9.5.sp,
                      color: Colors.white,
                      weight: FontWeight.w800,
                    ).copyWith(height: 1),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

class _HistoryIcon extends StatelessWidget {
  final String? walletAddress;

  const _HistoryIcon({required this.walletAddress});

  @override
  Widget build(BuildContext context) {
    if (walletAddress == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: EdgeInsets.only(left: 8.w),
      child: DreamIconButton(
        tooltip: 'History',
        icon: PhosphorIcons.clockCounterClockwise(PhosphorIconsStyle.fill),
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => HistoryPage(walletAddress: walletAddress!),
            ),
          );
        },
      ),
    );
  }
}
