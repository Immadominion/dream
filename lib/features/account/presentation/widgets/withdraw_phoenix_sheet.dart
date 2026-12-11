import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/providers/wallet/wallet_balance_provider.dart';
import '../../../../core/services/phoenix/phoenix_collateral_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../positions/providers/positions_provider.dart';

/// What this wallet holds on Phoenix, fetched fresh each time the sheet opens.
final phoenixWithdrawableProvider = FutureProvider.autoDispose
    .family<PhoenixWithdrawable, String>((ref, authority) {
      return ref
          .read(phoenixCollateralServiceProvider)
          .fetchWithdrawable(authority);
    });

/// Withdraw Phoenix collateral to the Dream wallet, or straight on to any
/// Solana address (an exchange deposit address works too).
class WithdrawPhoenixSheet extends ConsumerStatefulWidget {
  final String walletAddress;

  const WithdrawPhoenixSheet({super.key, required this.walletAddress});

  static Future<bool?> show(
    BuildContext context, {
    required String walletAddress,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.dreamColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (_) => WithdrawPhoenixSheet(walletAddress: walletAddress),
    );
  }

  @override
  ConsumerState<WithdrawPhoenixSheet> createState() =>
      _WithdrawPhoenixSheetState();
}

class _WithdrawPhoenixSheetState extends ConsumerState<WithdrawPhoenixSheet> {
  final _amountController = TextEditingController();
  final _addressController = TextEditingController();
  bool _toOtherAddress = false;
  bool _busy = false;
  String? _error;

  /// The dry run for the current inputs; the confirm step signs exactly this.
  PhoenixWithdrawResult? _preview;

  @override
  void dispose() {
    _amountController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  double get _amount => double.tryParse(_amountController.text.trim()) ?? 0;

  String? get _destination =>
      _toOtherAddress ? _addressController.text.trim() : null;

  void _inputsChanged() {
    setState(() {
      _error = null;
      _preview = null;
    });
  }

  void _setMax(PhoenixWithdrawable plan) {
    _amountController.text = _formatInput(plan.maxWithdraw);
    _amountController.selection = TextSelection.fromPosition(
      TextPosition(offset: _amountController.text.length),
    );
    _inputsChanged();
  }

  Future<void> _pasteAddress() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    _addressController.text = text;
    _inputsChanged();
  }

  String? _validate(PhoenixWithdrawable plan) {
    final amount = _amount;
    if (amount <= 0) return 'Enter an amount';
    if (amount > plan.maxWithdraw + 0.000001) {
      return 'You can withdraw up to ${formatUsdc(plan.maxWithdraw)}';
    }
    if (_toOtherAddress) {
      final to = _destination ?? '';
      if (to.isEmpty) return 'Paste the address to send to';
      if (to.length < 32 || to.length > 44) return 'That address is not valid';
    }
    return null;
  }

  Future<void> _review(PhoenixWithdrawable plan) async {
    final problem = _validate(plan);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(phoenixCollateralServiceProvider)
        .withdrawUsdc(
          authority: widget.walletAddress,
          amountUsdc: _amount,
          toAddress: _destination,
          dryRun: true,
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.success) {
        _preview = result;
      } else {
        _error = result.error ?? 'Could not prepare the withdrawal';
      }
    });
  }

  Future<void> _confirm() async {
    final preview = _preview;
    if (preview == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(phoenixCollateralServiceProvider)
        .withdrawUsdc(
          authority: widget.walletAddress,
          amountUsdc: preview.withdrawnUsdc,
          toAddress: _destination,
        );
    if (!mounted) return;
    if (!result.success) {
      setState(() {
        _busy = false;
        _preview = null;
        _error = result.error ?? 'Withdrawal failed';
      });
      return;
    }

    ref.invalidate(walletUsdcBalanceProvider(widget.walletAddress));
    ref.invalidate(phoenixWithdrawableProvider(widget.walletAddress));
    await ref.read(positionsProvider.notifier).refresh();
    if (!mounted) return;

    final where = result.sentTo == null
        ? 'your Dream wallet'
        : _shortAddress(result.sentTo!);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${formatUsdc(result.receivedUsdc)} sent to $where'),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.all(16.w),
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final planAsync = ref.watch(
      phoenixWithdrawableProvider(widget.walletAddress),
    );
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final colors = context.dreamColors;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40.w,
                  height: 4.h,
                  margin: EdgeInsets.only(bottom: 16.h),
                  decoration: BoxDecoration(
                    color: colors.stroke,
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
              ),
              Text(
                'Withdraw from Phoenix',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 18.h),
              planAsync.when(
                loading: () => Padding(
                  padding: EdgeInsets.symmetric(vertical: 32.h),
                  child: const Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => _Message(
                  text:
                      'Could not reach Phoenix. Pull down to refresh and '
                      'try again.',
                  onRetry: () => ref.invalidate(
                    phoenixWithdrawableProvider(widget.walletAddress),
                  ),
                ),
                data: (plan) => _body(context, plan),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, PhoenixWithdrawable plan) {
    final colors = context.dreamColors;
    if (!plan.registered || plan.available <= 0) {
      return _Message(
        text: plan.inOpenTrades > 0
            ? 'Everything is in open trades (${formatUsdc(plan.inOpenTrades)}). '
                  'Close a trade to free it.'
            : 'Nothing to withdraw from Phoenix.',
      );
    }
    final preview = _preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BalanceRow(
          label: 'Ready to withdraw',
          value: formatUsdc(plan.available),
          strong: true,
        ),
        if (plan.inOpenTrades > 0.005) ...[
          SizedBox(height: 8.h),
          _BalanceRow(
            label: 'In open trades',
            value: formatUsdc(plan.inOpenTrades),
          ),
        ],
        SizedBox(height: 14.h),
        TextField(
          controller: _amountController,
          enabled: !_busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,6}')),
          ],
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 22.sp,
            fontWeight: FontWeight.w700,
          ),
          decoration: _fieldDecoration(
            context,
            label: 'Amount',
            suffix: TextButton(
              onPressed: _busy ? null : () => _setMax(plan),
              child: const Text('Max'),
            ),
          ),
          onChanged: (_) => _inputsChanged(),
        ),
        SizedBox(height: 14.h),
        _DestinationToggle(
          toOther: _toOtherAddress,
          enabled: !_busy,
          onChanged: (value) {
            _toOtherAddress = value;
            _inputsChanged();
          },
        ),
        if (_toOtherAddress) ...[
          SizedBox(height: 10.h),
          TextField(
            controller: _addressController,
            enabled: !_busy,
            autocorrect: false,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 13.sp,
              fontFamily: 'monospace',
            ),
            decoration: _fieldDecoration(
              context,
              label: 'Solana address',
              suffix: IconButton(
                tooltip: 'Paste',
                onPressed: _busy ? null : _pasteAddress,
                icon: const Icon(Icons.content_paste_rounded),
              ),
            ),
            onChanged: (_) => _inputsChanged(),
          ),
          SizedBox(height: 6.h),
          Text(
            'USDC on Solana. For an exchange, use its Solana USDC deposit '
            'address.',
            style: TextStyle(color: colors.mutedSecondary, fontSize: 11.sp),
          ),
        ],
        if (preview != null) ...[
          SizedBox(height: 14.h),
          _BalanceRow(
            label: preview.sentTo == null ? 'You receive' : 'They receive',
            value: formatUsdc(preview.receivedUsdc),
            strong: true,
          ),
          if (preview.sentTo != null) ...[
            SizedBox(height: 8.h),
            _FullAddress(address: preview.sentTo!),
          ],
        ],
        if (_error != null) ...[
          SizedBox(height: 10.h),
          Text(
            _error!,
            style: TextStyle(color: AppColors.bearish, fontSize: 12.sp),
          ),
        ],
        SizedBox(height: 16.h),
        ElevatedButton(
          onPressed: _busy
              ? null
              : preview == null
              ? () => _review(plan)
              : _confirm,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(vertical: 14.h),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12.r),
            ),
          ),
          child: _busy
              ? SizedBox(
                  height: 18.r,
                  width: 18.r,
                  child: const CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  preview == null
                      ? 'Review'
                      : 'Withdraw ${formatUsdc(preview.receivedUsdc)}',
                ),
        ),
        SizedBox(height: 12.h),
        Text(
          'Keep a little SOL in your Dream wallet for the network fee.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.mutedSecondary,
            fontSize: 11.sp,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  InputDecoration _fieldDecoration(
    BuildContext context, {
    required String label,
    Widget? suffix,
  }) {
    final colors = context.dreamColors;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12.r),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      labelText: label,
      suffixIcon: suffix,
      filled: true,
      fillColor: colors.surfaceVariant,
      border: border(colors.stroke),
      enabledBorder: border(colors.stroke),
      focusedBorder: border(AppColors.primary),
    );
  }
}

class _DestinationToggle extends StatelessWidget {
  final bool toOther;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _DestinationToggle({
    required this.toOther,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    Widget option(String label, bool value) {
      final selected = toOther == value;
      return Expanded(
        child: GestureDetector(
          onTap: enabled ? () => onChanged(value) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.symmetric(vertical: 10.h),
            decoration: BoxDecoration(
              color: selected ? colors.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(9.r),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: selected ? colors.onSurface : colors.muted,
                fontSize: 13.sp,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(3.r),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: colors.stroke),
      ),
      child: Row(
        children: [
          option('To my wallet', false),
          option('To an address', true),
        ],
      ),
    );
  }
}

class _BalanceRow extends StatelessWidget {
  final String label;
  final String value;
  final bool strong;

  const _BalanceRow({
    required this.label,
    required this.value,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(10.r),
        border: Border.all(color: colors.stroke),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(color: colors.muted, fontSize: 12.sp),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: strong ? 15.sp : 13.sp,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// The whole destination, so it can be checked character by character
/// before anything is sent.
class _FullAddress extends StatelessWidget {
  final String address;

  const _FullAddress({required this.address});

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(10.r),
        border: Border.all(color: colors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sending to',
            style: TextStyle(color: colors.muted, fontSize: 12.sp),
          ),
          SizedBox(height: 4.h),
          SelectableText(
            address,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 13.sp,
              fontFamily: 'monospace',
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;

  const _Message({required this.text, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 16.h),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.dreamColors.muted,
              fontSize: 13.sp,
              height: 1.4,
            ),
          ),
          if (onRetry != null) ...[
            SizedBox(height: 10.h),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    );
  }
}

String _shortAddress(String address) => address.length <= 10
    ? address
    : '${address.substring(0, 4)}...${address.substring(address.length - 4)}';

String _formatInput(double value) {
  return value.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
}
