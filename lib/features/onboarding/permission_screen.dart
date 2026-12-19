import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/review_status.dart';
import '../deck/deck_controller.dart';

class PermissionScreen extends ConsumerWidget {
  const PermissionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(deckControllerProvider);
    final controller = ref.read(deckControllerProvider.notifier);
    final status = state.permissionStatus;
    final isDenied = status == GalleryPermissionStatus.denied;
    final isPermanentlyDenied =
        status == GalleryPermissionStatus.permanentlyDenied;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Spacer(),
                Center(
                  child: Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: AppColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/branding/cull_icon.png',
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'Cull',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Clear thousands of photos like a game.\n100% offline. Zero ads. Zero uploads.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.45,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 36),
                const _PrivacyCard(),
                const Spacer(),
                if (isPermanentlyDenied) ...<Widget>[
                  const _StatusBanner(
                    icon: Icons.lock_outline_rounded,
                    color: AppColors.trash,
                    message:
                        'Gallery permission is disabled in Android Settings. '
                        'Enable Photos and videos access for Cull to start cleaning.',
                  ),
                  const SizedBox(height: 16),
                  _PrimaryPillButton(
                    label: 'Open App Settings',
                    onPressed: controller.openAppSettings,
                  ),
                ] else if (isDenied) ...<Widget>[
                  const _StatusBanner(
                    icon: Icons.info_outline_rounded,
                    color: AppColors.skip,
                    message:
                        'Cull needs on-device gallery access to show your photos '
                        'and stage cleanup batches. Nothing ever leaves your phone.',
                  ),
                  const SizedBox(height: 16),
                  _PrimaryPillButton(
                    label: state.isInitializing ? 'Checking...' : 'Allow Gallery Access',
                    onPressed: state.isInitializing
                        ? null
                        : controller.requestPermission,
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: controller.openAppSettings,
                    child: const Text(
                      'Open App Settings',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ] else ...<Widget>[
                  _PrimaryPillButton(
                    label: state.isInitializing ? 'Checking...' : 'Allow Gallery Access',
                    onPressed: state.isInitializing
                        ? null
                        : controller.requestPermission,
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'No internet permission • Works completely offline',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                    letterSpacing: 0.1,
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

class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: const Column(
        children: <Widget>[
          _FeatureRow(
            icon: Icons.swipe_rounded,
            color: AppColors.keep,
            title: 'Fast tactile swiping',
            subtitle: 'Swipe left to stage, right to keep, up to skip.',
          ),
          SizedBox(height: 16),
          Divider(color: AppColors.borderSubtle),
          SizedBox(height: 16),
          _FeatureRow(
            icon: Icons.restore_from_trash_rounded,
            color: AppColors.trash,
            title: 'One-tap Recycle Bin',
            subtitle:
                'No annoying popups per photo. Move staged items in one batch.',
          ),
          SizedBox(height: 16),
          Divider(color: AppColors.borderSubtle),
          SizedBox(height: 16),
          _FeatureRow(
            icon: Icons.shield_outlined,
            color: AppColors.skip,
            title: 'Strictly on-device',
            subtitle: 'No accounts, no trackers, no cloud uploads ever.',
          ),
        ],
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 19),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                height: 1.35,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryPillButton extends StatelessWidget {
  const _PrimaryPillButton({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.textPrimary,
          foregroundColor: AppColors.background,
          disabledBackgroundColor: AppColors.surfaceElevated,
          disabledForegroundColor: AppColors.textMuted,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
        child: Text(label),
      ),
    );
  }
}
