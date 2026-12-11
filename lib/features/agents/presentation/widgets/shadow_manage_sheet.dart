import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../intelligence/models/intelligence_models.dart';
import '../../../intelligence/presentation/pages/copy_trade_page.dart';
import '../../../intelligence/providers/copy_trading_provider.dart';
import '../../models/agent_models.dart';
import '../pages/shadow_page.dart';
import 'agent_avatar.dart';
import 'agent_widgets.dart';

/// A Shadow orb on the Agents tab is one trader you copy. Tapping it opens
/// that copy's card: settings, pause, unfollow, and the trader's report.
Future<void> showShadowManageSheet(
  BuildContext context,
  FollowedLeader followed,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => ShadowManageSheet(address: followed.leader.address),
  );
}

class ShadowManageSheet extends ConsumerWidget {
  final String address;

  const ShadowManageSheet({super.key, required this.address});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dreamColors;
    final following = ref.watch(copyTradingProvider.select((s) => s.following));
    FollowedLeader? followed;
    for (final f in following) {
      if (f.leader.address == address) followed = f;
    }

    return AgentSheetSurface(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 16.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AgentAvatar(
                  kind: AgentKind.copy,
                  size: 40.r,
                  live: followed != null && !followed.isPaused,
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Shadow',
                        style: DreamType.title(
                          18.sp,
                          color: c.onSurface,
                          weight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        'Copies this trader\'s new trades',
                        style: DreamType.body(12.5.sp, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 16.h),
            if (followed != null)
              FollowedLeaderCard(
                followed: followed,
                // The report opens over the sheet; back returns here.
                onOpen: () => openFollowedReport(context, followed!),
                onUnfollowed: () {
                  if (context.mounted) Navigator.of(context).maybePop();
                },
              )
            else
              Padding(
                padding: EdgeInsets.symmetric(vertical: 12.h),
                child: Text(
                  'No longer copying this trader.',
                  textAlign: TextAlign.center,
                  style: DreamType.body(13.5.sp, color: c.muted),
                ),
              ),
            SizedBox(height: 12.h),
            DreamButton(
              label: 'Find more traders',
              icon: PhosphorIconsBold.arrowRight,
              size: DreamButtonSize.medium,
              onPressed: () {
                final router = GoRouter.of(context);
                Navigator.of(context).pop();
                router.push(ShadowPage.route);
              },
            ),
          ],
        ),
      ),
    );
  }
}
