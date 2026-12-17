import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';

/// Prompts the user to create or rename a reply Mode, returning the updated payload if saved.
Future<ModesPayload?> showModeEditorDialog(
  BuildContext context, {
  ModeItem? existing,
}) async {
  final controller = TextEditingController(text: existing?.name ?? '');
  final colors = AppColors.of(context);
  const presets = ['Meeting', 'Driving', 'Sleeping', 'Busy'];

  final name = await showCupertinoDialog<String>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: Text(existing == null ? 'New mode' : 'Rename mode'),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoTextField(
              controller: controller,
              placeholder: 'e.g. Driving, Meeting, Sleeping',
              autofocus: true,
              textCapitalization: TextCapitalization.words,
            ),
            if (existing == null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (final preset in presets)
                    GestureDetector(
                      onTap: () => controller.text = preset,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.fill,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          preset,
                          style: AppText.caption.copyWith(color: colors.label),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () =>
              Navigator.of(dialogContext).pop(controller.text.trim()),
          child: Text(existing == null ? 'Create' : 'Save'),
        ),
      ],
    ),
  );
  controller.dispose();

  if (name == null || name.isEmpty) return null;
  try {
    return await Native.saveMode(id: existing?.id, name: name);
  } catch (e) {
    if (context.mounted) await showError(context, e);
    return null;
  }
}

/// Manages reply Modes and picks the currently active Mode.
class ModesPage extends StatefulWidget {
  const ModesPage({super.key});

  @override
  State<ModesPage> createState() => _ModesPageState();
}

class _ModesPageState extends State<ModesPage> {
  ModesPayload? _payload;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final payload = await Native.modes();
      if (!mounted) return;
      setState(() {
        _payload = payload;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showError(context, e);
    }
  }

  Future<void> _selectMode(int modeId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = await Native.setActiveMode(modeId);
      if (!mounted) return;
      AppScope.of(context).adopt(updated);
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createOrEdit({ModeItem? existing}) async {
    final updated = await showModeEditorDialog(context, existing: existing);
    if (updated == null || !mounted) return;
    setState(() => _payload = updated);
    await AppScope.of(context).refresh();
  }

  Future<void> _deleteMode(ModeItem mode) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: 'Delete "${mode.name}"?',
      content: const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'Templates and favorite messages mapped to this mode will keep their text as unmapped.',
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
          child: const Text('Delete'),
        ),
      ],
    );
    if (confirmed != true) return;
    try {
      final updated = await Native.deleteMode(mode.id);
      if (!mounted) return;
      setState(() => _payload = updated);
      await AppScope.of(context).refresh();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final payload = _payload;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Reply modes'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: () => _createOrEdit(),
          child: const Icon(CupertinoIcons.add),
        ),
      ),
      child: SafeArea(
        child: _loading || payload == null
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                children: [
                  InsetSection(
                    margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    header: 'Current mode',
                    footer:
                        'When a mode is active, replies automatically use that mode\'s mapped template (or each favorite person\'s mode message) without changing schedules or default settings.',
                    children: [
                      InsetTile(
                        title: 'Normal (no mode)',
                        subtitle: 'Uses schedules and default reply',
                        leading: payload.activeModeId == 0
                            ? GlyphBadge(
                                icon: CupertinoIcons.check_mark,
                                color: colors.tint,
                              )
                            : const SizedBox(width: 22),
                        onTap: () => _selectMode(0),
                      ),
                      for (final mode in payload.modes)
                        InsetTile(
                          title: mode.name,
                          subtitle: mode.templateBody?.isNotEmpty == true
                              ? mode.templateBody!
                              : 'No template mapped yet',
                          maxSubtitleLines: 2,
                          leading: payload.activeModeId == mode.id
                              ? GlyphBadge(
                                  icon: CupertinoIcons.check_mark,
                                  color: colors.tint,
                                )
                              : const SizedBox(width: 22),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CupertinoButton(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                minimumSize: Size.zero,
                                onPressed: () => _createOrEdit(existing: mode),
                                child: Icon(
                                  CupertinoIcons.pencil,
                                  size: 18,
                                  color: colors.secondaryLabel,
                                ),
                              ),
                              CupertinoButton(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                minimumSize: Size.zero,
                                onPressed: () => _deleteMode(mode),
                                child: Icon(
                                  CupertinoIcons.trash,
                                  size: 17,
                                  color: colors.danger,
                                ),
                              ),
                            ],
                          ),
                          onTap: () => _selectMode(mode.id),
                        ),
                      InsetTile(
                        title: 'Create mode',
                        leading: const GlyphBadge(icon: CupertinoIcons.add),
                        onTap: () => _createOrEdit(),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
