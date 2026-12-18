import 'package:flutter/cupertino.dart';

import '../../theme.dart';
import '../../widgets.dart';
import 'tutorial_catalog.dart';
import 'tutorial_overlay.dart';

/// Displays a concise, single-occurrence contextual bottom sheet when entering
/// a supported advanced screen outside an active walkthrough.
Future<void> maybeShowContextualFeatureTip({
  required BuildContext context,
  required String featureKey,
  required String title,
  required String summary,
  List<String> highlights = const [],
}) async {
  final ctrl = TutorialScope.maybeOf(context);
  if (ctrl == null) return;
  final progress = ctrl.progress;
  if (!progress.storageAvailable ||
      !progress.contextualTipsEnabled ||
      ctrl.isActive ||
      ctrl.isContextualSheetOpen ||
      progress.seenFeatures.contains(featureKey)) {
    return;
  }

  ctrl.markContextualSheetOpen(true);
  await ctrl.markFeatureSeen(featureKey);
  if (!context.mounted) {
    ctrl.markContextualSheetOpen(false);
    return;
  }

  final matchingModule = TutorialCatalog.findByFeatureKey(featureKey);
  var launchInteractive = false;

  try {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetCtx) {
        final colors = AppColors.of(sheetCtx);
        return FormSheet(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.page,
            16,
            AppSpace.page,
            20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: AppText.headline.copyWith(color: colors.label),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 32),
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                    child: Text(
                      'Close',
                      style: AppText.subhead.copyWith(
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                summary,
                style: AppText.body.copyWith(color: colors.secondaryLabel),
              ),
              if (highlights.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final point in highlights)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '• ',
                          style: AppText.footnote.copyWith(color: colors.label),
                        ),
                        Expanded(
                          child: Text(
                            point,
                            style: AppText.footnote.copyWith(
                              color: colors.label,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              if (matchingModule != null) ...[
                PrimaryButton(
                  label: 'Start interactive tutorial',
                  onPressed: () {
                    launchInteractive = true;
                    Navigator.of(sheetCtx).pop();
                  },
                ),
                const SizedBox(height: 6),
              ],
              CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 10),
                onPressed: () => Navigator.of(sheetCtx).pop(),
                child: Text(
                  matchingModule != null ? 'Dismiss' : 'Got it',
                  style: AppText.subhead.copyWith(
                    color: colors.secondaryLabel,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  } finally {
    ctrl.markContextualSheetOpen(false);
  }

  if (launchInteractive && matchingModule != null && context.mounted) {
    await ctrl.startModule(matchingModule.id);
  }
}
