import 'package:flutter/cupertino.dart';

import '../../main.dart';
import '../../native.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'tutorial_catalog.dart';
import 'tutorial_controller.dart';
import 'tutorial_models.dart';
import 'tutorial_overlay.dart';

/// Help & tutorials directory launched from Settings, organizing interactive replayable
/// modules and tutorial preferences without touching live application settings.
class HelpTutorialsPage extends StatelessWidget {
  const HelpTutorialsPage({super.key});

  Future<void> _launchModule(BuildContext context, String moduleId) async {
    final ctrl = TutorialScope.of(context);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    await ctrl.startModule(moduleId);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ctrl = TutorialScope.of(context);
    final status = AppScope.of(context).status;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Help & tutorials'),
        backgroundColor: colors.background,
      ),
      child: GlassPageBackdrop(
        child: SafeArea(
          child: AnimatedBuilder(
            animation: ctrl,
            builder: (context, _) {
              final progress = ctrl.progress;
              return ListView(
                children: [
                  _section(
                    context,
                    colors,
                    header: 'Getting Started',
                    modules: [
                      TutorialCatalog.essentialWalkthrough,
                      ...TutorialCatalog.featureModules.where(
                        (m) => m.category == TutorialCategory.gettingStarted,
                      ),
                    ],
                    progress: progress,
                    status: status,
                  ),
                  _section(
                    context,
                    colors,
                    header: 'Automation',
                    modules: TutorialCatalog.featureModules
                        .where((m) => m.category == TutorialCategory.automation)
                        .toList(),
                    progress: progress,
                    status: status,
                  ),
                  _section(
                    context,
                    colors,
                    header: 'Communication',
                    modules: TutorialCatalog.featureModules
                        .where(
                          (m) => m.category == TutorialCategory.communication,
                        )
                        .toList(),
                    progress: progress,
                    status: status,
                  ),
                  _section(
                    context,
                    colors,
                    header: 'Privacy & Reliability',
                    modules: TutorialCatalog.featureModules
                        .where(
                          (m) =>
                              m.category == TutorialCategory.privacyReliability,
                        )
                        .toList(),
                    progress: progress,
                    status: status,
                  ),
                  InsetSection(
                    header: 'Tutorial Preferences',
                    footer:
                        'Resetting tutorial progress clears only tour checkpoints and seen tips. Your rules, templates, call history, and settings stay untouched.',
                    children: [
                      InsetTile(
                        title: 'Contextual feature tips',
                        subtitle:
                            'Show a brief tip the first time you open an advanced screen',
                        leading: const GlyphBadge(
                          icon: CupertinoIcons.lightbulb,
                        ),
                        trailing: BrandSwitch(
                          value: progress.contextualTipsEnabled,
                          onChanged: ctrl.setContextualTipsEnabled,
                        ),
                      ),
                      InsetTile(
                        title: 'Replay essential walkthrough',
                        leading: const GlyphBadge(
                          icon: CupertinoIcons.play_circle,
                        ),
                        showChevron: true,
                        onTap: () =>
                            _launchModule(context, TutorialCatalog.essentialId),
                      ),
                      InsetTile(
                        title: 'Reset tutorial progress',
                        titleColor: colors.danger,
                        leading: GlyphBadge(
                          icon: CupertinoIcons.arrow_counterclockwise,
                          color: colors.danger,
                        ),
                        onTap: () => _confirmReset(context, ctrl),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    AppColors colors, {
    required String header,
    required List<TutorialModule> modules,
    required TutorialProgress progress,
    required AppStatus? status,
  }) {
    final visible = modules
        .where((m) => m.activeSteps(status).isNotEmpty)
        .toList();
    if (visible.isEmpty) return const SizedBox.shrink();

    return InsetSection(
      header: header,
      children: [
        for (final module in visible)
          InsetTile(
            title: module.title,
            subtitle: module.subtitle,
            leading: GlyphBadge(
              icon: progress.completedModules.contains(module.id)
                  ? CupertinoIcons.checkmark_circle_fill
                  : CupertinoIcons.book,
              color: progress.completedModules.contains(module.id)
                  ? colors.success
                  : colors.tint,
            ),
            value: progress.completedModules.contains(module.id)
                ? 'Done'
                : '${module.activeSteps(status).length}',
            showChevron: true,
            onTap: () => _launchModule(context, module.id),
          ),
      ],
    );
  }

  Future<void> _confirmReset(
    BuildContext context,
    TutorialController ctrl,
  ) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: 'Reset tutorial progress?',
      content: const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'Your rules, templates, settings, and call log will not be affected.',
        ),
      ),
      actionsBuilder: (dialogContext) => [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Reset'),
        ),
      ],
    );
    if (confirmed == true) {
      await ctrl.resetTutorialProgress();
    }
  }
}
