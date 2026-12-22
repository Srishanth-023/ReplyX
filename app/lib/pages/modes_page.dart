import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'auto_modes_page.dart';
import 'setup_page.dart';

/// Opens a compact Quick Access Settings sheet showing all available ReplyX modes,
/// actual operational status, and direct 1-tap mode switching without leaving the current screen.
Future<void> showQuickAccessModesSheet(BuildContext context) async {
  await showCupertinoModalPopup<void>(
    context: context,
    builder: (_) => QuickAccessModesSheet(
      onOpenManageModes: () {
        Navigator.of(
          context,
        ).push(CupertinoPageRoute<void>(builder: (_) => const ModesPage()));
      },
      onOpenPermissions: () {
        Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (_) =>
                SetupPage(reviewMode: true, onFinished: () async {}),
          ),
        );
      },
    ),
  );
}

class QuickAccessModesSheet extends StatefulWidget {
  const QuickAccessModesSheet({
    super.key,
    this.onOpenManageModes,
    this.onOpenPermissions,
  });

  final VoidCallback? onOpenManageModes;
  final VoidCallback? onOpenPermissions;

  @override
  State<QuickAccessModesSheet> createState() => _QuickAccessModesSheetState();
}

class _QuickAccessModesSheetState extends State<QuickAccessModesSheet> {
  ModesPayload? _payload;
  bool _loading = true;
  bool _busy = false;
  int? _pendingModeId;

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
    final app = AppScope.of(context);
    final status = app.status;
    final permsReady =
        status == null ||
        (status.health.permissionsGranted && status.health.smsReady);
    if (modeId > 0 && !permsReady) {
      await showError(
        context,
        'Grant Phone, Call log, and SMS permissions before activating a mode.',
        title: 'Permissions required',
      );
      return;
    }

    setState(() {
      _busy = true;
      _pendingModeId = modeId;
    });
    try {
      final updated = await Native.setActiveMode(modeId);
      if (!mounted) return;
      app.adopt(updated);
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pendingModeId = null;
        });
      }
    }
  }

  Future<void> _toggleAutomation(bool enabled) async {
    if (_busy) return;
    final app = AppScope.of(context);
    final status = app.status;
    if (enabled &&
        status != null &&
        (!status.health.permissionsGranted || !status.health.smsReady)) {
      await showError(
        context,
        'Grant Phone, Call log, and SMS permissions to turn on auto-reply.',
        title: 'Permissions required',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await app.setPause(untilMs: 0, masterEnabled: enabled);
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final status = app.status;
    final colors = AppColors.of(context);
    final payload = _payload;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    final permsOk =
        status == null ||
        (status.health.permissionsGranted && status.health.smsReady);
    final effectiveOn = status != null && !status.isEffectivelyPaused;
    final statusText = switch (status) {
      null => 'Loading…',
      _ when !status.masterEnabled => 'Auto-reply is off',
      _ when status.isTimedPaused =>
        'Paused until ${When.time(status.pauseUntil)}',
      _ when !permsOk => 'Permissions required',
      _ when !status.health.batteryUnrestricted =>
        'Active · Battery restricted',
      _ => 'Active & operational',
    };

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 14, AppSpace.page, 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quick Access',
                        style: AppText.headline.copyWith(color: colors.label),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        statusText,
                        style: AppText.caption.copyWith(
                          color: !permsOk
                              ? colors.warning
                              : (effectiveOn
                                    ? colors.success
                                    : colors.secondaryLabel),
                        ),
                      ),
                    ],
                  ),
                ),
                if (status != null)
                  Semantics(
                    label: 'Auto-reply',
                    child: BrandSwitch(
                      value: effectiveOn,
                      onChanged: _toggleAutomation,
                    ),
                  ),
              ],
            ),
            if (!permsOk) ...[
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onOpenPermissions?.call();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(
                      color: colors.warning.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.exclamationmark_triangle_fill,
                        size: 16,
                        color: colors.warning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Grant Phone, Call log & SMS permissions to activate modes',
                          style: AppText.caption.copyWith(color: colors.label),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Fix',
                        style: AppText.caption.copyWith(
                          color: colors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_loading || payload == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CupertinoActivityIndicator()),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _QuickModeRow(
                        name: 'Normal (Default)',
                        description: 'Uses schedules and your default reply',
                        selected: payload.activeModeId == 0,
                        available: true,
                        busy: _busy && _pendingModeId == 0,
                        onTap: () => _selectMode(0),
                      ),
                      for (final mode in payload.modes)
                        _QuickModeRow(
                          name: mode.name,
                          description: !permsOk
                              ? 'Unavailable until permissions are granted'
                              : (mode.templateBody?.isNotEmpty == true
                                    ? mode.templateBody!
                                    : 'Uses default reply'),
                          selected: payload.activeModeId == mode.id,
                          available: permsOk,
                          busy: _busy && _pendingModeId == mode.id,
                          onTap: () => _selectMode(mode.id),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  minimumSize: const Size(48, 36),
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onOpenManageModes?.call();
                  },
                  child: Text(
                    'Manage modes',
                    style: AppText.subhead.copyWith(
                      color: colors.secondaryLabel,
                    ),
                  ),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: const Size(64, 36),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Done',
                    style: AppText.subhead.copyWith(
                      color: colors.tint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickModeRow extends StatelessWidget {
  const _QuickModeRow({
    required this.name,
    required this.description,
    required this.selected,
    required this.available,
    required this.busy,
    required this.onTap,
  });

  final String name;
  final String description;
  final bool selected;
  final bool available;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: selected,
        label: '$name, ${selected ? "active" : "inactive"}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: selected
                  ? colors.tint.withValues(alpha: 0.12)
                  : colors.fill.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(AppRadius.control),
              border: Border.all(
                color: selected ? colors.tint : colors.glassSeparator,
                width: selected ? 1.2 : 0.8,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(
                          color: available
                              ? colors.label
                              : colors.secondaryLabel,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(
                          color: available
                              ? colors.secondaryLabel
                              : colors.warning,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (busy)
                  const CupertinoActivityIndicator(radius: 8)
                else
                  Icon(
                    selected
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.circle,
                    size: 20,
                    color: selected ? colors.tint : colors.tertiaryLabel,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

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

/// Manages reply Modes, active Mode selection,
/// and home-screen Mode widget pinning.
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

  Future<void> _pinModeWidget() async {
    try {
      final supported = await Native.requestPinModeWidget();
      if (!mounted) return;
      if (!supported) {
        await showAppDialog<void>(
          context: context,
          title: 'Add widget manually',
          content: const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Long-press an empty space on your home screen → Widgets → ReplyX → drag "ReplyX Mode" onto your screen.',
            ),
          ),
          actionsBuilder: (ctx) => [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  String _describeModeSubtitle(ModeItem mode) =>
      mode.templateBody?.isNotEmpty == true
      ? mode.templateBody!
      : 'No message yet';

  Future<void> _openModeActions(ModeItem mode) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(mode.name),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _createOrEdit(existing: mode);
            },
            child: const Text('Rename'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.of(ctx).pop();
              _deleteMode(mode);
            },
            child: const Text('Delete'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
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
                        'Tap a mode to use it. Replies switch to that mode\'s message. Tap ⋯ to edit.',
                    children: [
                      InsetTile(
                        title: 'Normal (no mode)',
                        subtitle: 'Uses schedules and your default reply',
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
                          subtitle: _describeModeSubtitle(mode),
                          maxSubtitleLines: 2,
                          leading: payload.activeModeId == mode.id
                              ? GlyphBadge(
                                  icon: CupertinoIcons.check_mark,
                                  color: colors.tint,
                                )
                              : const SizedBox(width: 22),
                          // One "more" button instead of three icons to decode.
                          trailing: CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(32, 32),
                            onPressed: () => _openModeActions(mode),
                            child: Icon(
                              CupertinoIcons.ellipsis,
                              size: 20,
                              color: colors.secondaryLabel,
                            ),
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
                  InsetSection(
                    header: 'Automatic',
                    children: [
                      InsetTile(
                        title: 'Switch modes automatically',
                        subtitle: 'During calendar events or in the car',
                        leading: GlyphBadge(
                          icon: CupertinoIcons.wand_stars,
                          color: colors.tint,
                        ),
                        showChevron: true,
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute<void>(
                            builder: (_) => const AutoModesPage(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  InsetSection(
                    header: 'Quick switching',
                    footer:
                        'You can also add the single "ReplyX" Quick Access tile to Android Quick Settings by pulling down the notification shade and tapping Edit.',
                    children: [
                      InsetTile(
                        title: 'Add Mode widget to home screen',
                        subtitle:
                            'Cycle modes right from your home screen with zero battery drain',
                        leading: GlyphBadge(
                          icon: CupertinoIcons.square_grid_2x2_fill,
                          color: colors.tint,
                        ),
                        showChevron: true,
                        onTap: _pinModeWidget,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
      ),
    );
  }
}
