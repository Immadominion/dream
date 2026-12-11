import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/providers/solana/wallet_name_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../models/copy_signal.dart';
import '../../models/intelligence_models.dart';
import '../../models/smart_copy_models.dart';
import '../../utils/smart_copy_format.dart';
import 'before_you_copy_panel.dart';
import 'smart_copy_widgets.dart';

/// What confirming the sheet does.
enum CopySheetMode { start, update, resume }

/// Bottom sheet for configuring copy settings before following a leader.
///
/// Top to bottom: who you copy, the amount per trade, the market check,
/// the two limits (slippage, stop), and one confirm button.
class CopySettingsSheet extends ConsumerStatefulWidget {
  final LeaderProfile leader;
  final CopySettings initial;
  final ValueChanged<CopySettings> onConfirm;
  final CopySheetMode mode;

  /// Markets the leader is in; each gets a "Before you copy" check.
  final List<CopyCheckTarget> checkTargets;
  final String? focusTargetKey;

  /// Set when the sheet opens from a trade alert.
  final CopySignal? signal;

  /// When set, the confirm button is disabled and says why.
  final String? blockedReason;

  const CopySettingsSheet({
    super.key,
    required this.leader,
    required this.initial,
    required this.onConfirm,
    this.mode = CopySheetMode.start,
    this.checkTargets = const [],
    this.focusTargetKey,
    this.signal,
    this.blockedReason,
  });

  static Future<void> show(
    BuildContext context, {
    required LeaderProfile leader,
    CopySettings initial = const CopySettings(),
    required ValueChanged<CopySettings> onConfirm,
    CopySheetMode mode = CopySheetMode.start,
    List<CopyCheckTarget> checkTargets = const [],
    String? focusTargetKey,
    CopySignal? signal,
    String? blockedReason,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => CopySettingsSheet(
        leader: leader,
        initial: initial,
        onConfirm: onConfirm,
        mode: mode,
        checkTargets: _withSignal(checkTargets, signal),
        focusTargetKey: focusTargetKey,
        signal: signal,
        blockedReason: blockedReason,
      ),
    );
  }

  /// The alert's market first, then the leader's other open markets.
  static List<CopyCheckTarget> _withSignal(
    List<CopyCheckTarget> targets,
    CopySignal? signal,
  ) {
    if (signal == null) return targets;
    final focus = signal.target;
    return [focus, ...targets.where((t) => t.key != focus.key)];
  }

  @override
  ConsumerState<CopySettingsSheet> createState() => _CopySettingsSheetState();
}

class _CopySettingsSheetState extends ConsumerState<CopySettingsSheet> {
  /// Null while the field holds no amount the server would take.
  double? _copyUSDC;

  /// The last good amount, so the market check does not jump while typing.
  late double _checkUSDC;
  String? _amountProblem;
  late double _slippage;
  late double _stopLoss;
  final _usdcController = TextEditingController();
  final _usdcFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Open inside the server's limits, so what is shown is what is sent.
    final initial = widget.initial.clamped(maxStop: _maxStop);
    _copyUSDC = initial.copyUSDC;
    _checkUSDC = initial.copyUSDC;
    _slippage = initial.maxSlippage;
    _stopLoss = initial.stopLossRatio;
    _usdcController.text = _formatAmount(initial.copyUSDC);
  }

  static String _formatAmount(double usdc) => usdc == usdc.roundToDouble()
      ? usdc.toStringAsFixed(0)
      : usdc.toStringAsFixed(2);

  void _onAmountChanged(String text) {
    final problem = copyAmountProblem(text);
    setState(() {
      _amountProblem = problem;
      _copyUSDC = problem == null ? parseCopyAmount(text) : null;
      if (_copyUSDC != null) _checkUSDC = _copyUSDC!;
    });
  }

  @override
  void dispose() {
    _usdcController.dispose();
    _usdcFocus.dispose();
    super.dispose();
  }

  static const _minStop = CopyLimits.minStopLoss;
  static const _maxStop = 0.5;

  /// One-tap amounts under the field, in USDC.
  static const _presets = [25.0, 50.0, 100.0, 250.0];

  void _confirm() {
    final usdc = _copyUSDC;
    if (usdc == null) return;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop();
    widget.onConfirm(
      CopySettings(
        copyUSDC: usdc,
        maxSlippage: _slippage,
        stopLossRatio: _stopLoss,
      ).clamped(maxStop: _maxStop),
    );
  }

  /// One-tap fill from the suggested stop. Percent in, ratio stored.
  void _useSuggestedStop(double pct) {
    setState(() => _stopLoss = (pct / 100).clamp(_minStop, _maxStop));
  }

  /// A preset writes the same value typing would.
  void _usePreset(double usdc) {
    FocusManager.instance.primaryFocus?.unfocus();
    final text = usdc.toStringAsFixed(0);
    _usdcController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {
      _copyUSDC = usdc;
      _checkUSDC = usdc;
      _amountProblem = null;
    });
  }

  /// [name] is the title the sheet shows: label, then domain, then address.
  String _confirmLabel(String name) => switch (widget.mode) {
    CopySheetMode.start => 'Copy $name',
    CopySheetMode.update => 'Save settings',
    CopySheetMode.resume => 'Resume copying',
  };

  IconData get _confirmIcon => widget.blockedReason != null
      ? PhosphorIcons.lockSimple(PhosphorIconsStyle.fill)
      : _amountProblem != null
      ? PhosphorIcons.warningCircle(PhosphorIconsStyle.fill)
      : switch (widget.mode) {
          CopySheetMode.start => PhosphorIcons.copy(PhosphorIconsStyle.fill),
          CopySheetMode.update => PhosphorIcons.floppyDisk(
            PhosphorIconsStyle.fill,
          ),
          CopySheetMode.resume => PhosphorIcons.play(PhosphorIconsStyle.fill),
        };

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final leader = widget.leader;
    final domain = ref.watch(walletNameProvider(leader.address)).asData?.value;
    final signal = widget.signal;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colors.surface,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(30.r)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16.w,
              8.h,
              16.w,
              MediaQuery.of(context).viewInsets.bottom + 16.h,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _DragHandle(),
                SizedBox(height: 14.h),
                if (signal != null) ...[
                  _SignalBanner(signal: signal),
                  SizedBox(height: 8.h),
                ],
                _LeaderIdentity(
                  leader: leader,
                  domain: domain,
                  mode: widget.mode,
                ),
                if (_hasStats(leader)) ...[
                  SizedBox(height: 8.h),
                  _StatStrip(leader: leader),
                ],
                SizedBox(height: 22.h),
                const _SectionLabel('Amount per copied trade'),
                SizedBox(height: 10.h),
                _AmountField(
                  controller: _usdcController,
                  focusNode: _usdcFocus,
                  onChanged: _onAmountChanged,
                ),
                SizedBox(height: 10.h),
                _Presets(
                  values: _presets,
                  current: _copyUSDC ?? -1,
                  onPick: _usePreset,
                ),
                SizedBox(height: 8.h),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4.w),
                  child: Text(
                    'Per trade they open. ${CopyLimits.worstCase}',
                    style: DreamType.body(11.5.sp, color: colors.muted),
                  ),
                ),
                if (widget.checkTargets.isNotEmpty) ...[
                  SizedBox(height: 24.h),
                  const _SectionLabel('Before you copy'),
                  SizedBox(height: 10.h),
                  BeforeYouCopyPanel(
                    targets: widget.checkTargets,
                    initialTargetKey: widget.focusTargetKey,
                    sizeUsd: _checkUSDC,
                    onUseStop: _useSuggestedStop,
                    currentStopPct: _stopLoss * 100,
                  ),
                ] else ...[
                  SizedBox(height: 14.h),
                  const _NoOpenTradesNote(),
                ],
                SizedBox(height: 24.h),
                const _SectionLabel('Limits'),
                SizedBox(height: 10.h),
                _SettingTile(
                  icon: PhosphorIcons.gauge(PhosphorIconsStyle.fill),
                  label: 'Max slippage',
                  valueText: '${(_slippage * 100).toStringAsFixed(1)}%',
                  accent: AppColors.primary,
                  value: _slippage,
                  min: CopyLimits.minSlippage,
                  max: CopyLimits.maxSlippage,
                  divisions: 19,
                  onChanged: (v) => setState(() => _slippage = v),
                ),
                SizedBox(height: 8.h),
                _SettingTile(
                  icon: PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill),
                  label: 'Stop-loss from entry',
                  valueText: _stopLabel(_stopLoss),
                  accent: AppColors.warning,
                  value: _stopLoss.clamp(_minStop, _maxStop),
                  min: _minStop,
                  max: _maxStop,
                  divisions: 49,
                  onChanged: (v) => setState(() => _stopLoss = v),
                ),
                SizedBox(height: 22.h),
                const _MirrorNote(),
                SizedBox(height: 12.h),
                _ConfirmButton(
                  label:
                      widget.blockedReason ??
                      _amountProblem ??
                      _confirmLabel(
                        leader.label ?? domain ?? leader.displayLabel,
                      ),
                  icon: _confirmIcon,
                  onTap: widget.blockedReason == null && _copyUSDC != null
                      ? _confirm
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _hasStats(LeaderProfile leader) =>
      leader.hasPnlHistory || leader.copierCount > 0 || leader.winRate > 0;

  /// Whole percents read as `20%`; a filled suggestion like 7.5 keeps its
  /// decimal so the slider shows exactly what was offered.
  static String _stopLabel(double ratio) {
    final pct = ratio * 100;
    final whole = (pct - pct.roundToDouble()).abs() < 0.05;
    return '${pct.toStringAsFixed(whole ? 0 : 1)}%';
  }
}

// ── Alert context ─────────────────────────────────────────────────────────────

class _SignalBanner extends StatelessWidget {
  final CopySignal signal;

  const _SignalBanner({required this.signal});

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final isLong = signal.side == 'long';
    final sideColor = isLong ? AppColors.bullish : AppColors.bearish;
    final lev = signal.leverage == null
        ? ''
        : ' at ${scLeverage(signal.leverage)}';

    return DreamTile(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      color: colors.primary.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(
            PhosphorIcons.bellRinging(PhosphorIconsStyle.fill),
            size: 20.sp,
            color: AppColors.primaryLight,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'New trade: '),
                  TextSpan(
                    text: '${signal.symbol} ${isLong ? 'Long' : 'Short'}',
                    style: TextStyle(
                      color: sideColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextSpan(text: lev),
                ],
              ),
              style: DreamType.title(
                14.sp,
                color: colors.onSurface,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoOpenTradesNote extends StatelessWidget {
  const _NoOpenTradesNote();

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return DreamTile(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Row(
        children: [
          Icon(
            PhosphorIcons.hourglass(PhosphorIconsStyle.fill),
            size: 20.sp,
            color: colors.muted,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              'No open trades right now. Each new trade is copied at this amount.',
              style: DreamType.body(12.5.sp, color: colors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Identity ──────────────────────────────────────────────────────────────────

class _LeaderIdentity extends StatelessWidget {
  final LeaderProfile leader;
  final String? domain;
  final CopySheetMode mode;

  const _LeaderIdentity({
    required this.leader,
    this.domain,
    this.mode = CopySheetMode.start,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final title = leader.label ?? domain ?? leader.displayLabel;
    final named = switch ((leader.label, domain)) {
      (String _, String d) => d,
      (String _, null) => _short(leader.address),
      (null, String _) => _short(leader.address),
      _ => null,
    };
    // A label that is the domain itself would show the same name twice.
    final subtitle = named == title ? _short(leader.address) : named;
    final paused = mode == CopySheetMode.resume;

    return DreamTile(
      padding: EdgeInsets.all(12.r),
      child: Row(
        children: [
          SmartAvatar(label: title, size: 44.r),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DreamType.title(
                    17.sp,
                    color: colors.onSurface,
                    weight: FontWeight.w800,
                  ),
                ),
                if (subtitle != null) ...[
                  SizedBox(height: 3.h),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DreamType.body(12.sp, color: colors.muted),
                  ),
                ],
              ],
            ),
          ),
          if (leader.isBroadcaster || mode != CopySheetMode.start) ...[
            SizedBox(width: 10.w),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leader.isBroadcaster)
                  DreamChip(
                    text: 'Broadcaster',
                    color: AppColors.primaryLight,
                    icon: PhosphorIcons.broadcast(PhosphorIconsStyle.fill),
                  ),
                if (leader.isBroadcaster && mode != CopySheetMode.start)
                  SizedBox(height: 6.h),
                if (mode != CopySheetMode.start)
                  DreamChip(
                    text: paused ? 'Copying paused' : 'You copy them',
                    color: paused ? AppColors.warning : AppColors.bullish,
                    icon: paused
                        ? PhosphorIcons.pause(PhosphorIconsStyle.fill)
                        : PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _short(String address) {
    if (address.length <= 10) return address;
    return '${address.substring(0, 4)}…${address.substring(address.length - 4)}';
  }
}

// ── Stat strip ────────────────────────────────────────────────────────────────

class _StatStrip extends StatelessWidget {
  final LeaderProfile leader;
  const _StatStrip({required this.leader});

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];

    if (leader.hasPnlHistory) {
      items.add(
        DreamStat(
          label: '7d PnL',
          value: formatPnl(leader.pnl7d),
          valueSize: 18.sp,
          valueColor: leader.pnl7d >= 0 ? AppColors.bullish : AppColors.bearish,
        ),
      );
    }
    if (leader.winRate > 0) {
      final pct = leader.winRate <= 1 ? leader.winRate * 100 : leader.winRate;
      items.add(
        DreamStat(
          label: 'Win',
          value: '${pct.toStringAsFixed(0)}%',
          valueSize: 18.sp,
        ),
      );
    }
    if (leader.copierCount > 0) {
      items.add(
        DreamStat(
          label: 'Copiers',
          value: '${leader.copierCount}',
          valueSize: 18.sp,
        ),
      );
    }

    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) SizedBox(width: 8.w),
          Expanded(
            child: DreamTile(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 11.h),
              child: items[i],
            ),
          ),
        ],
      ],
    );
  }
}

// ── Inputs ────────────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Text(
        text.toUpperCase(),
        style: DreamType.label(11.sp, color: context.dreamColors.muted),
      ),
    );
  }
}

/// The amount, big, in a pressed-in well.
class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  const _AmountField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final numberStyle = DreamType.number(36.sp, color: colors.onSurface);

    return GestureDetector(
      onTap: focusNode.requestFocus,
      child: Container(
        height: 70.h,
        padding: EdgeInsets.symmetric(horizontal: 18.w),
        decoration: ShapeDecoration(
          shape: dreamShape(20.r),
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
            Text('\$', style: DreamType.number(26.sp, color: colors.muted)),
            SizedBox(width: 6.w),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  // Dollars and cents only: one point, two decimals.
                  TextInputFormatter.withFunction(
                    (old, next) =>
                        RegExp(r'^\d{0,7}(\.\d{0,2})?$').hasMatch(next.text)
                        ? next
                        : old,
                  ),
                ],
                onChanged: onChanged,
                cursorColor: colors.primary,
                textAlignVertical: TextAlignVertical.center,
                style: numberStyle,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  filled: false,
                  hintText: '50',
                  hintStyle: numberStyle.copyWith(color: colors.muted),
                  focusedBorder: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            Text('USDC', style: DreamType.label(12.sp, color: colors.muted)),
          ],
        ),
      ),
    );
  }
}

/// Raised one-tap amounts; the one in the field is the lighter face.
class _Presets extends StatelessWidget {
  final List<double> values;
  final double current;
  final ValueChanged<double> onPick;

  const _Presets({
    required this.values,
    required this.current,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < values.length; i++) ...[
          if (i > 0) SizedBox(width: 8.w),
          Expanded(
            child: DreamButton(
              label: '\$${values[i].toStringAsFixed(0)}',
              size: DreamButtonSize.small,
              tone: values[i] == current
                  ? DreamButtonTone.raisedHigh
                  : DreamButtonTone.raised,
              onPressed: () => onPick(values[i]),
            ),
          ),
        ],
      ],
    );
  }
}

/// One limit: icon, name and value on top, the slider under.
class _SettingTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String valueText;
  final Color accent;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  const _SettingTile({
    required this.icon,
    required this.label,
    required this.valueText,
    required this.accent,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final s = DreamSurfaces.of(context);
    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 13.h, 14.w, 10.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 20.sp, color: accent),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DreamType.title(
                    14.5.sp,
                    color: colors.onSurface,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              SizedBox(width: 8.w),
              Text(valueText, style: DreamType.number(19.sp, color: accent)),
            ],
          ),
          SizedBox(height: 10.h),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 6.h,
              activeTrackColor: accent,
              inactiveTrackColor: s.inset,
              thumbColor: Colors.white,
              overlayShape: SliderComponentShape.noOverlay,
              thumbShape: RoundSliderThumbShape(
                enabledThumbRadius: 10.r,
                elevation: 3,
                pressedElevation: 5,
              ),
              activeTickMarkColor: Colors.transparent,
              inactiveTickMarkColor: Colors.transparent,
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// What confirming means, kept next to the button.
class _MirrorNote extends StatelessWidget {
  const _MirrorNote();

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Row(
        children: [
          Icon(
            PhosphorIcons.lightning(PhosphorIconsStyle.fill),
            size: 18.sp,
            color: colors.muted,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              'New positions open automatically. Pause or unfollow anytime.',
              style: DreamType.body(12.sp, color: colors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfirmButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  const _ConfirmButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return DreamButton(
      label: label,
      icon: icon,
      // A blocked confirm reads as grey, not as a faded accent.
      tone: onTap == null ? DreamButtonTone.raised : DreamButtonTone.accent,
      onPressed: onTap,
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40.w,
        height: 5.h,
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: context.dreamColors.stroke,
        ),
      ),
    );
  }
}
