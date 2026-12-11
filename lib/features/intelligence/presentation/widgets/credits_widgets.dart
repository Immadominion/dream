import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../markets/providers/markets_provider.dart';
import '../../models/intelligence_models.dart';
import '../../providers/copy_trading_provider.dart';
import '../../services/intelligence_payment_service.dart';

/// Credits: one balance for every live trade an agent opens (a copy included).
/// The pill shows it and opens the top-up sheet.
class CreditsPill extends ConsumerWidget {
  const CreditsPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(copyTradingProvider);
    return Semantics(
      button: true,
      label: '${state.points} credits. Get more',
      excludeSemantics: true,
      child: DreamPress(
        onTap: () => showCreditsSheet(context, ref),
        child: _BatteryCredits(
          credits: state.points,
          isLoading: state.isLoadingCredits,
        ),
      ),
    );
  }
}

/// The top-up sheet: three packs, paid in SOL, each confirmed before paying.
Future<void> showCreditsSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _PurchaseSheet(),
  );
}

// ── Purchase sheet ───────────────────────────────────────────────────────────

class _PurchaseSheet extends ConsumerStatefulWidget {
  const _PurchaseSheet();

  @override
  ConsumerState<_PurchaseSheet> createState() => _PurchaseSheetState();
}

class _PurchaseSheetState extends ConsumerState<_PurchaseSheet> {
  /// The pack being confirmed; null on the list.
  CreditTier? _selected;

  /// Set once Pay (or Add credits) was pressed: the sheet then shows how it
  /// went.
  bool _sent = false;
  bool? _ok;

  Future<void> _pay(CreditTier tier) async {
    setState(() {
      _sent = true;
      _ok = null;
    });
    final ok = await ref
        .read(copyTradingProvider.notifier)
        .purchaseCredits(tier);
    if (mounted) setState(() => _ok = ok);
  }

  Future<void> _retry() async {
    setState(() {
      _sent = true;
      _ok = null;
    });
    final ok = await ref
        .read(copyTradingProvider.notifier)
        .retryPendingCredit();
    if (mounted) setState(() => _ok = ok);
  }

  void _back() => setState(() {
    _selected = null;
    _sent = false;
    _ok = null;
  });

  @override
  Widget build(BuildContext context) {
    final dc = context.dreamColors;
    final state = ref.watch(copyTradingProvider);
    final selected = _selected;

    final Widget body;
    if (_sent && (_ok == null || state.isBuying)) {
      body = const _Paying();
    } else if (_sent && _ok == true) {
      body = _Result(
        title: 'Credits added',
        text: 'You have ${state.points} credits.',
        action: DreamButton(
          label: 'Done',
          tone: DreamButtonTone.accent,
          onPressed: () => Navigator.of(context).pop(),
        ),
      );
    } else if (_sent) {
      final pending = state.pendingCreditTx != null;
      body = _Result(
        title: pending ? 'Paid. Credits not added yet' : 'Not paid',
        text: pending
            ? 'Your payment went through. Add the credits now; you will not '
                  'pay again.'
            : (state.error ?? 'Payment not sent. No SOL was taken.'),
        action: pending
            ? DreamButton(
                label: 'Add credits',
                tone: DreamButtonTone.accent,
                onPressed: _retry,
              )
            : DreamButton(label: 'Back', onPressed: _back),
      );
    } else if (selected != null) {
      body = _ConfirmPurchase(
        tier: selected,
        solPriceUsd: ref.exists(marketsProvider)
            ? ref.watch(marketsProvider).priceFor('SOL-PERP')
            : 0,
        treasury: ref.read(intelligencePaymentServiceProvider).treasuryAddress,
        onBack: _back,
        onPay: () => _pay(selected),
      );
    } else {
      body = _TierList(
        pending: state.pendingCreditTx != null,
        onSelect: (tier) => setState(() => _selected = tier),
        onRetry: _retry,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: dc.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        border: Border(
          top: BorderSide(color: dc.stroke.withValues(alpha: 0.6)),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        24.w,
        0,
        24.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.paddingOf(context).bottom +
            24.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Padding(
              padding: EdgeInsets.only(top: 12.h, bottom: 28.h),
              child: Container(
                width: 40.w,
                height: 4.h,
                decoration: BoxDecoration(
                  color: dc.stroke,
                  borderRadius: BorderRadius.circular(2.r),
                ),
              ),
            ),
          ),
          body,
        ],
      ),
    );
  }
}

class _TierList extends StatelessWidget {
  final bool pending;
  final ValueChanged<CreditTier> onSelect;
  final VoidCallback onRetry;

  const _TierList({
    required this.pending,
    required this.onSelect,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final dc = context.dreamColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Credits', style: DreamType.title(22.sp, color: dc.onSurface)),
        SizedBox(height: 6.h),
        Text(
          'Each live trade an agent opens uses 1 credit. Practice is free. '
          'Credits never expire.',
          style: DreamType.body(13.sp, color: dc.muted),
        ),
        SizedBox(height: 24.h),
        if (pending) ...[
          Text(
            'Your last payment went through but its credits were not added.',
            style: DreamType.body(13.sp, color: dc.onSurface),
          ),
          SizedBox(height: 12.h),
          DreamButton(
            label: 'Add credits',
            tone: DreamButtonTone.accent,
            onPressed: onRetry,
          ),
          SizedBox(height: 24.h),
        ],
        ...CreditTier.tiers.asMap().entries.map(
          (e) => _TierRow(
            tier: e.value,
            tierIndex: e.key,
            isBuying: pending,
            onSelect: () => onSelect(e.value),
          ),
        ),
      ],
    );
  }
}

/// What is about to be paid and to whom, before the wallet signs.
class _ConfirmPurchase extends StatelessWidget {
  final CreditTier tier;

  /// Live SOL price in USD, or 0 when the app has none (then SOL only).
  final double solPriceUsd;
  final String treasury;
  final VoidCallback onBack;
  final VoidCallback onPay;

  const _ConfirmPurchase({
    required this.tier,
    required this.solPriceUsd,
    required this.treasury,
    required this.onBack,
    required this.onPay,
  });

  @override
  Widget build(BuildContext context) {
    final dc = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final sol = formatSol(tier.solPrice);
    final usd = solPriceUsd > 0
        ? '~\$${(tier.solPrice * solPriceUsd).toStringAsFixed(2)}'
        : null;
    final canPay = treasury.isNotEmpty;

    Widget label(String text) =>
        Text(text, style: DreamType.body(12.sp, color: dc.muted));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Buy ${tier.credits} credits',
          style: DreamType.title(22.sp, color: dc.onSurface),
        ),
        SizedBox(height: 20.h),
        Container(
          padding: EdgeInsets.all(16.r),
          decoration: ShapeDecoration(color: s.card, shape: dreamShape(18.r)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label('You pay'),
              SizedBox(height: 4.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '$sol SOL',
                    style: DreamType.number(24.sp, color: dc.onSurface),
                  ),
                  if (usd != null) ...[
                    SizedBox(width: 8.w),
                    Text(usd, style: DreamType.body(13.sp, color: dc.muted)),
                  ],
                ],
              ),
              SizedBox(height: 14.h),
              label('To'),
              SizedBox(height: 4.h),
              if (canPay)
                SelectableText(
                  treasury,
                  style: TextStyle(
                    color: dc.onSurface,
                    fontSize: 13.sp,
                    fontFamily: 'monospace',
                    height: 1.35,
                  ),
                )
              else
                Text(
                  'Payments are unavailable right now.',
                  style: DreamType.body(13.sp, color: dc.error),
                ),
              SizedBox(height: 6.h),
              Text(
                'Plus a small network fee.',
                style: DreamType.body(12.sp, color: dc.muted),
              ),
            ],
          ),
        ),
        SizedBox(height: 22.h),
        Row(
          children: [
            Expanded(
              child: DreamButton(
                label: 'Back',
                size: DreamButtonSize.medium,
                onPressed: onBack,
              ),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: DreamButton(
                label: 'Pay $sol SOL',
                size: DreamButtonSize.medium,
                tone: canPay ? DreamButtonTone.accent : DreamButtonTone.raised,
                onPressed: canPay ? onPay : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// SOL with no trailing zeros: 0.02, 0.25, 1.
String formatSol(double sol) {
  final fixed = sol.toStringAsFixed(4);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

class _Paying extends StatelessWidget {
  const _Paying();

  @override
  Widget build(BuildContext context) {
    final dc = context.dreamColors;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 24.h),
      child: Column(
        children: [
          SizedBox(
            width: 28.r,
            height: 28.r,
            child: CircularProgressIndicator(strokeWidth: 2, color: dc.primary),
          ),
          SizedBox(height: 16.h),
          Text(
            'Paying. Approve in your wallet if asked.',
            textAlign: TextAlign.center,
            style: DreamType.body(14.sp, color: dc.muted),
          ),
        ],
      ),
    );
  }
}

class _Result extends StatelessWidget {
  final String title;
  final String text;
  final Widget action;

  const _Result({
    required this.title,
    required this.text,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    final dc = context.dreamColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: DreamType.title(22.sp, color: dc.onSurface)),
        SizedBox(height: 6.h),
        Text(text, style: DreamType.body(14.sp, color: dc.muted)),
        SizedBox(height: 22.h),
        action,
      ],
    );
  }
}

class _TierRow extends StatelessWidget {
  final CreditTier tier;
  final bool isBuying;
  final VoidCallback onSelect;
  final int tierIndex;

  const _TierRow({
    required this.tier,
    required this.isBuying,
    required this.onSelect,
    required this.tierIndex,
  });

  Color _tierColor(BuildContext context, int i) => switch (i) {
    0 => const Color(0xFF94A3B8),
    1 => context.dreamColors.primary,
    _ => context.dreamColors.warning,
  };

  static IconData _tierIcon(int i) => switch (i) {
    0 => PhosphorIcons.batteryLow(PhosphorIconsStyle.fill),
    1 => PhosphorIcons.batteryMedium(PhosphorIconsStyle.fill),
    _ => PhosphorIcons.batteryFull(PhosphorIconsStyle.fill),
  };

  @override
  Widget build(BuildContext context) {
    final color = _tierColor(context, tierIndex.clamp(0, 2));
    final icon = _tierIcon(tierIndex.clamp(0, 2));
    final dc = context.dreamColors;

    return GestureDetector(
      onTap: isBuying ? null : onSelect,
      child: AnimatedOpacity(
        opacity: isBuying ? 0.5 : 1.0,
        duration: const Duration(milliseconds: 200),
        child: Container(
          margin: EdgeInsets.only(bottom: 12.h),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color.withValues(alpha: 0.14), dc.surface],
            ),
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: color.withValues(alpha: 0.3)),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.10),
                blurRadius: 18.r,
                offset: Offset(0, 6.h),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 8.r,
                offset: Offset(0, 2.h),
              ),
            ],
          ),
          padding: EdgeInsets.all(16.r),
          child: Row(
            children: [
              // Tier icon bubble
              Container(
                width: 42.r,
                height: 42.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.15),
                ),
                child: Icon(icon, color: color, size: 20.r),
              ),
              SizedBox(width: 14.w),

              // Name + credits
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tier.label,
                      style: TextStyle(
                        color: dc.onSurface,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 3.h),
                    Text(
                      '${tier.credits} trades',
                      style: TextStyle(color: dc.muted, fontSize: 12.sp),
                    ),
                  ],
                ),
              ),

              // Price
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${formatSol(tier.solPrice)} SOL',
                    style: TextStyle(
                      color: color,
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Battery credits indicator ─────────────────────────────────────────────────

class _BatteryCredits extends StatelessWidget {
  final int credits;
  final bool isLoading;

  const _BatteryCredits({required this.credits, required this.isLoading});

  @override
  Widget build(BuildContext context) {
    final dc = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final (icon, color) = switch (credits) {
      0 => (PhosphorIcons.batteryWarning(PhosphorIconsStyle.fill), dc.error),
      < 10 => (PhosphorIcons.batteryLow(PhosphorIconsStyle.fill), dc.warning),
      < 50 => (
        PhosphorIcons.batteryMedium(PhosphorIconsStyle.fill),
        dc.primaryContainer,
      ),
      _ => (PhosphorIcons.batteryFull(PhosphorIconsStyle.fill), dc.success),
    };
    return Container(
      padding: const EdgeInsets.all(1),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [s.rimLight, s.rimLight.withValues(alpha: 0)],
        ),
        shadows: [
          BoxShadow(
            color: s.shadow.withValues(alpha: 0.45),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Container(
        height: 36.h,
        padding: EdgeInsets.symmetric(horizontal: 12.w),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [s.raisedTop, s.raisedBottom],
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 16.r,
                height: 16.r,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: dc.muted,
                ),
              )
            else
              Icon(icon, size: 20.r, color: color),
            SizedBox(width: 6.w),
            Text(
              isLoading ? '…' : '$credits',
              style: DreamType.title(
                15.sp,
                color: dc.onSurface,
                weight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
