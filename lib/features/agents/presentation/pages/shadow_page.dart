import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../../shared/widgets/header_over_body.dart';
import '../../../intelligence/presentation/pages/copy_trade_page.dart';
import '../../models/agent_models.dart';
import '../widgets/agent_avatar.dart';

/// Shadow, the copy agent: find traders, check any wallet, and the traders
/// you copy. The body is the copy page as it was.
class ShadowPage extends StatelessWidget {
  const ShadowPage({super.key});

  static const route = '/agents/shadow';

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: HeaderOverBody(
          header: Padding(
            padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 4.h),
            child: Row(
              children: [
                DreamIconButton(
                  icon: PhosphorIconsFill.arrowLeft,
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                SizedBox(width: 12.w),
                AgentAvatar(
                  kind: AgentKind.copy,
                  size: 40.r,
                  semanticLabel: 'Shadow',
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Shadow',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DreamType.title(
                            21.sp,
                            color: c.onSurface,
                            weight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        'Copies a trader you pick',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DreamType.body(12.5.sp, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: const CopyTradePage(),
        ),
      ),
    );
  }
}
