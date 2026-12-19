import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/byte_formatter.dart';
import '../../intelligence/workers/gallery_indexer.dart';
import '../deck/deck_controller.dart';
import '../deck/widgets/photo_zoom_modal.dart';
import '../tray/round_complete_sheet.dart';
import '../tray/trash_tray_screen.dart';
import 'autopilot_controller.dart';
import 'widgets/autopilot_bucket_card.dart';
import 'widgets/protected_vault_sheet.dart';

/// Pitch-black AMOLED Auto-Pilot Confirm & Delete Dashboard.
///
/// AI pre-sorts Safe Auto-Clean (pre-checked), Smart Suggestions (unchecked),
/// and Protected Vault (locked safe). User glances, unchecks any keeper, and
/// confirms in one tap through Android's single native batch Recycle Bin call.
class AutopilotScreen extends ConsumerWidget {
  const AutopilotScreen({super.key});

  Future<void> _handleConfirmAndRecycle(
    BuildContext context,
    WidgetRef ref,
  ) async {
    unawaited(HapticFeedback.mediumImpact());
    final result = await ref
        .read(autopilotControllerProvider.notifier)
        .confirmAndRecycle();

    if (!context.mounted) {
      return;
    }

    if (result.didTrashAny) {
      ref.read(thumbnailCacheProvider).removeIds(result.trashedIds);
    }

    final messenger = ScaffoldMessenger.of(context);
    if (result.unsupported) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.errorMessage ??
                'Batch Recycle Bin requires Android 11 or newer.',
          ),
        ),
      );
      return;
    }
    if (result.errorMessage != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(result.errorMessage!)),
      );
      return;
    }
    if (result.cancelled) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Cancelled — selected photos remain safely in your Trash Tray.',
          ),
        ),
      );
      return;
    }
    final summary = result.summary;
    if (summary != null) {
      await RoundCompleteSheet.show(context, summary);
    }
  }

  Future<void> _handleReviewInTray(
    BuildContext context,
    WidgetRef ref,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final count = ref
        .read(autopilotControllerProvider.notifier)
        .stageSelectedInTray();
    if (count == 0 || !context.mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const TrashTrayScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autoState = ref.watch(autopilotControllerProvider);
    final deckState = ref.watch(deckControllerProvider);
    final cache = ref.watch(thumbnailCacheProvider);
    final autoController = ref.read(autopilotControllerProvider.notifier);
    final deckController = ref.read(deckControllerProvider.notifier);

    final plan = autoState.plan;
    final selectedCount = autoState.selectedCount;
    final selectedBytes = autoState.selectedBytes;
    final photoNoun = selectedCount == 1 ? 'Photo' : 'Photos';

    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
            children: <Widget>[
              _HeroReadinessCard(
                totalActionableCount: plan.totalActionableCount,
                totalActionableBytes: plan.totalActionableBytes,
                safeCleanCount: plan.safeCleanCount,
                safeCleanBytes: plan.safeCleanBytes,
                smartCount: plan.smartSuggestionCount,
                smartBytes: plan.smartSuggestionBytes,
                neuralProgress: deckState.neuralIndexingProgress,
                tier1Progress: deckState.indexingProgress,
                neuralEnabled: deckState.neuralEmbeddingsEnabled,
                isPaused: deckState.isNeuralScanPaused,
                rescueMessage: autoState.lastRescueMessage,
                rescueNonce: autoState.rescueNonce,
                onTogglePause: deckController.toggleNeuralScanPause,
              ),
              const SizedBox(height: 12),
              if (plan.safeAutoCleanBuckets.isNotEmpty) ...<Widget>[
                _ZoneHeader(
                  title: 'Safe Auto-Clean',
                  subtitle: 'Pre-checked high-confidence junk • Tap to rescue',
                  accentColor: AppColors.trash,
                  trailing:
                      '${plan.safeCleanCount} · '
                      '${ByteFormatter.format(plan.safeCleanBytes)}',
                ),
                const SizedBox(height: 8),
                for (final bucket in plan.safeAutoCleanBuckets) ...<Widget>[
                  AutopilotBucketCard(
                    bucket: bucket,
                    selectedIds: autoState.selectedIds,
                    mediaById: autoState.mediaById,
                    thumbnailCache: cache,
                    onToggleItem: autoController.toggleItem,
                    onToggleBucket: () => autoController.toggleBucket(bucket),
                    onLongPressZoom: (item) => PhotoZoomModal.show(context, item),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 4),
              ],
              if (plan.smartSuggestionBuckets.isNotEmpty) ...<Widget>[
                _ZoneHeader(
                  title: 'Smart Suggestions',
                  subtitle: 'Unchecked by default • Your call',
                  accentColor: AppColors.skip,
                  trailing:
                      '${plan.smartSuggestionCount} · '
                      '${ByteFormatter.format(plan.smartSuggestionBytes)}',
                ),
                const SizedBox(height: 8),
                for (final bucket in plan.smartSuggestionBuckets) ...<Widget>[
                  AutopilotBucketCard(
                    bucket: bucket,
                    selectedIds: autoState.selectedIds,
                    mediaById: autoState.mediaById,
                    thumbnailCache: cache,
                    onToggleItem: autoController.toggleItem,
                    onToggleBucket: () => autoController.toggleBucket(bucket),
                    onLongPressZoom: (item) => PhotoZoomModal.show(context, item),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 4),
              ],
              if (plan.totalActionableCount == 0)
                _AutopilotEmptyCard(
                  isScanning:
                      deckState.indexingProgress.isRunning ||
                      deckState.neuralIndexingProgress.isRunning,
                  protectedCount: plan.protectedSummary.totalCount,
                  onSwitchToLightTable: () =>
                      deckController.setMode(CleanupMode.lightTable),
                ),
              const SizedBox(height: 6),
              _ProtectedVaultBar(
                protectedCount: plan.protectedSummary.totalCount,
                onTap: () => ProtectedVaultSheet.show(
                  context,
                  summary: plan.protectedSummary,
                  mediaById: autoState.mediaById,
                  thumbnailCache: cache,
                ),
              ),
            ],
          ),
        ),
        _StickyConfirmBar(
          selectedCount: selectedCount,
          selectedBytes: selectedBytes,
          photoNoun: photoNoun,
          isCommitting: autoState.isCommitting,
          onConfirm: () => _handleConfirmAndRecycle(context, ref),
          onReviewInTray: () => _handleReviewInTray(context, ref),
        ),
      ],
    );
  }
}

class _HeroReadinessCard extends StatelessWidget {
  const _HeroReadinessCard({
    required this.totalActionableCount,
    required this.totalActionableBytes,
    required this.safeCleanCount,
    required this.safeCleanBytes,
    required this.smartCount,
    required this.smartBytes,
    required this.neuralProgress,
    required this.tier1Progress,
    required this.neuralEnabled,
    required this.isPaused,
    required this.rescueNonce,
    required this.onTogglePause,
    this.rescueMessage,
  });

  final int totalActionableCount;
  final int totalActionableBytes;
  final int safeCleanCount;
  final int safeCleanBytes;
  final int smartCount;
  final int smartBytes;
  final IndexingProgress neuralProgress;
  final IndexingProgress tier1Progress;
  final bool neuralEnabled;
  final bool isPaused;
  final String? rescueMessage;
  final int rescueNonce;
  final VoidCallback onTogglePause;

  @override
  Widget build(BuildContext context) {
    final showNeuralBar =
        neuralEnabled &&
        neuralProgress.total > 0 &&
        (neuralProgress.isRunning || isPaused) &&
        neuralProgress.completed < neuralProgress.total;
    final showTier1Bar = !showNeuralBar && tier1Progress.isRunning;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppColors.keep,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'AI Auto-Pilot',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: AppColors.keep,
                  ),
                ),
              ),
              if (rescueMessage != null) ...<Widget>[
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    key: ValueKey<int>(rescueNonce),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.keep.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      rescueMessage!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.keep,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            totalActionableCount > 0
                ? '$totalActionableCount Photos Ready · '
                      '${ByteFormatter.format(totalActionableBytes)}'
                : 'Gallery Looks Clean',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              _BreakdownPill(
                color: AppColors.trash,
                label:
                    'Safe Auto-Clean: $safeCleanCount · '
                    '${ByteFormatter.format(safeCleanBytes)}',
              ),
              _BreakdownPill(
                color: AppColors.skip,
                label:
                    'Smart Suggestions: $smartCount · '
                    '${ByteFormatter.format(smartBytes)}',
              ),
            ],
          ),
          if (showNeuralBar) ...<Widget>[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 3,
                child: LinearProgressIndicator(
                  value: neuralProgress.fraction,
                  backgroundColor: AppColors.surfaceElevated,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.keep,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Text(
                  'Neural scan: ${neuralProgress.completed} / '
                  '${neuralProgress.total}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  key: const ValueKey<String>('autopilot-pause-neural'),
                  onTap: onTogglePause,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      isPaused ? 'Resume' : 'Pause',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ] else if (showTier1Bar) ...<Widget>[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 3,
                child: LinearProgressIndicator(
                  value: tier1Progress.fraction,
                  backgroundColor: AppColors.surfaceElevated,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.keep,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Scanning: ${tier1Progress.completed} / ${tier1Progress.total}',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BreakdownPill extends StatelessWidget {
  const _BreakdownPill({
    required this.color,
    required this.label,
  });

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoneHeader extends StatelessWidget {
  const _ZoneHeader({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final Color accentColor;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: <Widget>[
          Container(
            width: 4,
            height: 28,
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            trailing,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: accentColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProtectedVaultBar extends StatelessWidget {
  const _ProtectedVaultBar({
    required this.protectedCount,
    required this.onTap,
  });

  final int protectedCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.keep.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: const ValueKey<String>('autopilot-protected-bar'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.keep.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.shield_rounded,
                size: 19,
                color: AppColors.keep,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${protectedCount == 1 ? '1 Photo' : '$protectedCount Photos'} Locked Safe '
                  '(Documents, Portraits, Pets)',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.keep,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AutopilotEmptyCard extends StatelessWidget {
  const _AutopilotEmptyCard({
    required this.isScanning,
    required this.protectedCount,
    required this.onSwitchToLightTable,
  });

  final bool isScanning;
  final int protectedCount;
  final VoidCallback onSwitchToLightTable;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: <Widget>[
          Icon(
            isScanning
                ? Icons.radar_rounded
                : Icons.verified_user_rounded,
            size: 36,
            color: AppColors.keep,
          ),
          const SizedBox(height: 12),
          Text(
            isScanning
                ? 'Analyzing your gallery on-device…'
                : 'No obvious junk found',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isScanning
                ? 'Safe Auto-Clean buckets appear live as photos are scored.'
                : '$protectedCount safe photos checked. Try Light Table to curate manually.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: AppColors.textSecondary,
            ),
          ),
          if (!isScanning) ...<Widget>[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onSwitchToLightTable,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
              ),
              child: const Text('Open Light Table'),
            ),
          ],
        ],
      ),
    );
  }
}

class _StickyConfirmBar extends StatelessWidget {
  const _StickyConfirmBar({
    required this.selectedCount,
    required this.selectedBytes,
    required this.photoNoun,
    required this.isCommitting,
    required this.onConfirm,
    required this.onReviewInTray,
  });

  final int selectedCount;
  final int selectedBytes;
  final String photoNoun;
  final bool isCommitting;
  final VoidCallback onConfirm;
  final VoidCallback onReviewInTray;

  @override
  Widget build(BuildContext context) {
    final enabled = selectedCount > 0 && !isCommitting;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          if (selectedCount > 0) ...<Widget>[
            Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(24),
              child: InkWell(
                key: const ValueKey<String>('autopilot-review-tray'),
                onTap: enabled ? onReviewInTray : null,
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Center(
                    child: Text(
                      'Review in Tray',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: SizedBox(
              height: 52,
              child: ElevatedButton(
                key: const ValueKey<String>('autopilot-confirm-recycle'),
                onPressed: enabled ? onConfirm : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.trash,
                  foregroundColor: AppColors.textPrimary,
                  disabledBackgroundColor: AppColors.surfaceElevated,
                  disabledForegroundColor: AppColors.textMuted,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                child: isCommitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.textPrimary,
                        ),
                      )
                    : Text(
                        selectedCount == 0
                            ? 'Select Photos to Recycle'
                            : 'Confirm & Recycle $selectedCount $photoNoun '
                                  '(${ByteFormatter.format(selectedBytes)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
