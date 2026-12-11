import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../providers/automatic_trading_provider.dart';

/// "Automatic trading": whether Dream's server may place and close Phoenix
/// trades from the Dream wallet (copies and live agents). Off removes the
/// server's signer from the wallet.
class AutomaticTradingTile extends ConsumerWidget {
  const AutomaticTradingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(automaticTradingProvider);
    if (!s.available) return const SizedBox.shrink();
    final c = context.dreamColors;
    final enabled = s.enabled;

    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: c.surfaceVariant,
        border: Border.all(color: c.stroke, width: 0.5),
        borderRadius: BorderRadius.circular(8.r),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.robot(), color: c.muted, size: 16.sp),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Automatic trading',
                  style: TextStyle(
                    color: c.onSurface,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  'Copies and live agents trade from your Dream wallet',
                  style: TextStyle(color: c.mutedSecondary, fontSize: 10.sp),
                ),
              ],
            ),
          ),
          SizedBox(width: 10.w),
          if (s.busy || enabled == null)
            SizedBox(
              width: 16.w,
              height: 16.w,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: c.primary,
              ),
            )
          else
            Switch(
              value: enabled,
              onChanged: (on) => _toggle(context, ref, on),
              activeThumbColor: Colors.white,
              activeTrackColor: c.primary,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: c.muted.withValues(alpha: 0.35),
              trackOutlineColor: const WidgetStatePropertyAll(
                Colors.transparent,
              ),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
        ],
      ),
    );
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool on) async {
    final notifier = ref.read(automaticTradingProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    String? message;
    if (on) {
      message = await notifier.turnOn();
    } else {
      if (!await _confirmTurnOff(context)) return;
      message = await notifier.turnOff();
    }
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

Future<bool> _confirmTurnOff(BuildContext context) async {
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
              'Turn off automatic trading?',
              style: DreamType.title(20.sp, color: c.onSurface),
            ),
            SizedBox(height: 6.h),
            Text(
              'All copies and live agents pause. Open trades stay open.',
              style: DreamType.body(14.sp, color: c.muted),
            ),
            SizedBox(height: 22.h),
            Row(
              children: [
                Expanded(
                  child: DreamButton(
                    label: 'Keep on',
                    size: DreamButtonSize.medium,
                    onPressed: () => Navigator.of(sheetContext).pop(false),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: DreamButton(
                    label: 'Turn off',
                    icon: PhosphorIconsFill.pause,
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
