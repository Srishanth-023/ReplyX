import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'voicemail_page.dart';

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

/// Manages reply Modes, per-mode Voicemail greetings, active Mode selection,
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

  Future<void> _editModeVoicemail(ModeItem mode) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => _ModeVoicemailSheet(
        mode: mode,
        onSaved: (updated) async {
          if (mounted) setState(() => _payload = updated);
          if (mounted) await AppScope.of(context).refresh();
        },
      ),
    );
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

  String _describeModeSubtitle(ModeItem mode) {
    final smsPart = mode.templateBody?.isNotEmpty == true
        ? mode.templateBody!
        : 'No template mapped yet';
    final vmPart = !mode.voicemailEnabled
        ? 'VM: Off'
        : switch (mode.voicemailGreetingMode) {
            'recording' when (mode.voicemailFilePath?.isNotEmpty ?? false) =>
              'VM: Custom voice',
            'tts' when (mode.voicemailText?.trim().isNotEmpty ?? false) =>
              'VM: Custom text voice',
            _ when (mode.voicemailFilePath?.isNotEmpty ?? false) =>
              'VM: Custom voice',
            _ when (mode.voicemailText?.trim().isNotEmpty ?? false) =>
              'VM: Custom text voice',
            _ => 'VM: Inherit',
          };
    return '$smsPart\n$vmPart';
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
                        'When a mode is active, SMS and voicemail automatically switch to that mode\'s message or voice greeting. Tap the mic icon on any mode to set its voicemail.',
                    children: [
                      InsetTile(
                        title: 'Normal (no mode)',
                        subtitle: 'Uses schedules, default SMS & default voicemail',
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
                          maxSubtitleLines: 3,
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
                                onPressed: () => _editModeVoicemail(mode),
                                child: Icon(
                                  mode.voicemailEnabled
                                      ? CupertinoIcons.recordingtape
                                      : CupertinoIcons.mic_slash_fill,
                                  size: 18,
                                  color: mode.hasCustomVoicemail
                                      ? colors.tint
                                      : colors.secondaryLabel,
                                ),
                              ),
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
                  InsetSection(
                    header: 'Quick switching',
                    footer:
                        'You can also add the "ReplyX Mode" tile to Android Quick Settings by pulling down the notification shade and tapping Edit.',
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

class _ModeVoicemailSheet extends StatefulWidget {
  const _ModeVoicemailSheet({
    required this.mode,
    required this.onSaved,
  });

  final ModeItem mode;
  final Future<void> Function(ModesPayload updated) onSaved;

  @override
  State<_ModeVoicemailSheet> createState() => _ModeVoicemailSheetState();
}

class _ModeVoicemailSheetState extends State<_ModeVoicemailSheet> {
  late bool _vmEnabled;
  late String _greetingMode;
  late final TextEditingController _textCtrl;
  String? _filePath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _vmEnabled = widget.mode.voicemailEnabled;
    _greetingMode = widget.mode.voicemailGreetingMode;
    _textCtrl = TextEditingController(text: widget.mode.voicemailText ?? '');
    _filePath = widget.mode.voicemailFilePath;
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final updated = await Native.saveModeVoicemail(
        id: widget.mode.id,
        voicemailEnabled: _vmEnabled,
        voicemailGreetingMode: _greetingMode,
        voicemailText: _textCtrl.text.trim().isEmpty
            ? null
            : _textCtrl.text.trim(),
        voicemailFilePath: _filePath,
        updateFilePath: true,
      );
      await widget.onSaved(updated);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 14, AppSpace.page, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  '${widget.mode.name} voicemail',
                  style: AppText.headline.copyWith(color: colors.label),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 32),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Cancel',
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Allow voicemail in ${widget.mode.name} mode',
                  style: AppText.subhead.copyWith(color: colors.label),
                ),
              ),
              BrandSwitch(
                value: _vmEnabled,
                onChanged: (v) => setState(() => _vmEnabled = v),
              ),
            ],
          ),
          if (_vmEnabled) ...[
            const SizedBox(height: 14),
            Text(
              'GREETING SOURCE',
              style: AppText.sectionHeader.copyWith(
                color: colors.secondaryLabel,
              ),
            ),
            const SizedBox(height: 8),
            BrandSegmentedControl<String>(
              groupValue: _greetingMode,
              onValueChanged: (v) {
                if (v != null) setState(() => _greetingMode = v);
              },
              labels: const {
                'inherit': 'Auto',
                'tts': 'Text voice',
                'recording': 'Recording',
              },
            ),
            const SizedBox(height: 12),
            if (_greetingMode != 'recording') ...[
              CupertinoTextField(
                controller: _textCtrl,
                placeholder:
                    'Spoken text for ${widget.mode.name} (blank uses template/default)',
                maxLines: 3,
                minLines: 2,
                style: AppText.subhead.copyWith(color: colors.label),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: colors.border, width: 0.8),
                ),
              ),
              const SizedBox(height: 10),
            ],
            VoiceGreetingRecorderControl(
              prefix: 'mode_${widget.mode.id}',
              filePath: _filePath,
              ttsPreviewText: () {
                final custom = _textCtrl.text.trim();
                if (custom.isNotEmpty) return custom;
                return widget.mode.templateBody?.trim() ??
                    "Hi, I'm in ${widget.mode.name} mode right now. Please leave a message.";
              },
              onFileChanged: (newPath) => setState(() {
                _filePath = newPath;
                if (newPath != null && newPath.isNotEmpty) {
                  _greetingMode = 'recording';
                } else if (_greetingMode == 'recording') {
                  _greetingMode = 'inherit';
                }
              }),
            ),
          ],
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Save mode voicemail',
            busy: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
