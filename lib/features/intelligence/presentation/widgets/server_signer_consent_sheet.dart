import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/navigation/root_navigator.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';

/// Asks once before Dream's server is allowed to trade from the Dream
/// wallet (the first server signer on this wallet). Resolves to true to
/// allow. Tests override it.
final serverSignerConsentProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    final context = rootNavigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) return false;
    return showServerSignerConsentSheet(context);
  },
);

Future<bool> showServerSignerConsentSheet(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => const ServerSignerConsentSheet(),
  );
  return result ?? false;
}

/// What automatic trading lets the server do, and how to stop it.
class ServerSignerConsentSheet extends StatelessWidget {
  const ServerSignerConsentSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final c = context.dreamColors;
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
        MediaQuery.paddingOf(context).bottom + 20.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Allow automatic trading',
            style: DreamType.title(20.sp, color: c.onSurface),
          ),
          SizedBox(height: 16.h),
          _Line(
            icon: PhosphorIconsFill.arrowsLeftRight,
            text:
                'Dream\'s server can place and close Phoenix trades from your '
                'Dream wallet.',
          ),
          SizedBox(height: 12.h),
          _Line(
            icon: PhosphorIconsFill.lockSimple,
            text: 'Nothing else. It cannot withdraw or send your money.',
          ),
          SizedBox(height: 12.h),
          _Line(
            icon: PhosphorIconsFill.gear,
            text: 'Turn it off anytime in Settings.',
          ),
          SizedBox(height: 24.h),
          Row(
            children: [
              Expanded(
                child: DreamButton(
                  label: 'Not now',
                  size: DreamButtonSize.medium,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: DreamButton(
                  label: 'Allow',
                  icon: PhosphorIconsFill.checkCircle,
                  size: DreamButtonSize.medium,
                  tone: DreamButtonTone.accent,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Line({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20.sp, color: c.muted),
        SizedBox(width: 12.w),
        Expanded(
          child: Text(text, style: DreamType.body(14.sp, color: c.onSurface)),
        ),
      ],
    );
  }
}
