import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/providers/wallet/wallet_balance_provider.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../providers/account_provider.dart';
import 'deposit_phoenix_collateral_sheet.dart';
import 'receive_usdc_sheet.dart';
import 'withdraw_phoenix_sheet.dart';
import 'withdraw_usdc_sheet.dart';
import '../../../../core/theme/dream_colors.dart';

// ---------------------------------------------------------------------------
// Wallet balance card — wallet USDC + Phoenix deposited + collateral actions
// ---------------------------------------------------------------------------

class AccountBalanceCard extends ConsumerWidget {
  final String walletAddress;
  final AccountState accountState;
  const AccountBalanceCard({
    super.key,
    required this.walletAddress,
    required this.accountState,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usdcAsync = ref.watch(walletUsdcBalanceProvider(walletAddress));
    final walletUsdc = usdcAsync.value ?? 0.0;
    final phoenixDeposited = accountState.collateral;
    final available = accountState.availableMargin;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),

      child: Column(
        children: [
          // Balance stats row
          Row(
            children: [
              _BalanceStat(
                label: 'Wallet USDC',
                value: usdcAsync.isLoading ? '...' : formatUsdc(walletUsdc),
                icon: PhosphorIcons.wallet(),
              ),
              _VerticalDivider(),
              _BalanceStat(
                label: 'Deposited',
                value: formatUsdc(phoenixDeposited),
                icon: PhosphorIcons.piggyBank(),
              ),
              _VerticalDivider(),
              _BalanceStat(
                label: 'Available',
                value: formatUsdc(available),
                icon: PhosphorIcons.coin(),
                valueColor: AppColors.primary,
              ),
            ],
          ),

          SizedBox(height: 12.h),

          // Wallet USDC — Receive / Send buttons
          Row(
            children: [
              Expanded(
                child: _CollateralButton(
                  label: 'Receive',
                  icon: Icons.qr_code,
                  color: AppColors.bullish,
                  onTap: () async {
                    await ref
                        .read(notificationServiceProvider)
                        .requestPermission();
                    if (context.mounted) {
                      ReceiveUsdcSheet.show(context, walletAddress);
                    }
                  },
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: _CollateralButton(
                  label: 'Send',
                  icon: Icons.send_outlined,
                  color: context.dreamColors.muted,
                  onTap: () => WithdrawUsdcSheet.show(
                    context,
                    walletAddress: walletAddress,
                  ),
                ),
              ),
            ],
          ),

          SizedBox(height: 10.h),

          Row(
            children: [
              Expanded(
                child: _CollateralButton(
                  label: 'Deposit to Phoenix',
                  icon: Icons.savings_outlined,
                  color: AppColors.primary,
                  onTap: () => DepositPhoenixCollateralSheet.show(
                    context,
                    walletAddress: walletAddress,
                    initialAmountUsdc: walletUsdc > 0 ? walletUsdc : null,
                  ),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: _CollateralButton(
                  label: 'Withdraw',
                  icon: Icons.south_west_rounded,
                  color: AppColors.primary,
                  onTap: () => WithdrawPhoenixSheet.show(
                    context,
                    walletAddress: walletAddress,
                  ),
                ),
              ),
            ],
          ),
          if (walletUsdc > 0 && available <= 0) ...[
            SizedBox(height: 8.h),
            Text(
              'Wallet USDC is not tradable until it is deposited to Phoenix collateral.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.dreamColors.mutedSecondary,
                fontSize: 10.sp,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Wallet address card
// ---------------------------------------------------------------------------

class AccountWalletCard extends StatelessWidget {
  final String address;
  const AccountWalletCard({super.key, required this.address});

  @override
  Widget build(BuildContext context) {
    final short =
        '${address.substring(0, 8)}…${address.substring(address.length - 8)}';
    return GestureDetector(
      onTap: () {
        Clipboard.setData(ClipboardData(text: address));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Address copied to clipboard')),
        );
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
        decoration: BoxDecoration(
          color: context.dreamColors.surfaceVariant,
          borderRadius: BorderRadius.circular(10.r),
          border: Border.all(color: context.dreamColors.stroke),
        ),
        child: Row(
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              color: AppColors.primary,
              size: 18.sp,
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: Text(
                short,
                style: TextStyle(
                  color: context.dreamColors.onSurface,
                  fontSize: 13.sp,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            Icon(Icons.copy, color: context.dreamColors.muted, size: 14.sp),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Error banner
// ---------------------------------------------------------------------------

class AccountErrorBanner extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;
  const AccountErrorBanner({
    super.key,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: AppColors.bearish.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8.r),
        border: Border.all(color: AppColors.bearish.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: AppColors.bearish, size: 16.sp),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              error.length > 60 ? '${error.substring(0, 60)}…' : error,
              style: TextStyle(
                color: context.dreamColors.muted,
                fontSize: 12.sp,
              ),
            ),
          ),
          GestureDetector(
            onTap: onRetry,
            child: Text(
              'Retry',
              style: TextStyle(
                color: AppColors.primary,
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Private helpers
// ---------------------------------------------------------------------------

class _BalanceStat extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? valueColor;
  const _BalanceStat({
    required this.label,
    required this.value,
    required this.icon,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          PhosphorIcon(
            icon,
            size: 32.sp,
            color: context.dreamColors.mutedSecondary,
          ),
          SizedBox(height: 4.h),
          Text(
            value,
            style: TextStyle(
              color: valueColor ?? context.dreamColors.onSurface,
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            label,
            style: TextStyle(
              color: context.dreamColors.mutedSecondary,
              fontSize: 10.sp,
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 0.5,
      height: 36.h,
      color: context.dreamColors.stroke,
    );
  }
}

class _CollateralButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const _CollateralButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36.h,
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(24.r),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 14.sp),
            SizedBox(width: 4.w),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
