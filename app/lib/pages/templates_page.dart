import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'modes_page.dart';
import 'voicemail_page.dart';

/// Dedicated Templates screen: view, add, edit, set as default, and map each template to a Mode.
class TemplatesPage extends StatefulWidget {
  const TemplatesPage({super.key});

  @override
  State<TemplatesPage> createState() => _TemplatesPageState();
}

class _TemplatesPageState extends State<TemplatesPage> {
  List<ModeItem> _modes = const [];

  @override
  void initState() {
    super.initState();
    _loadModes();
  }

  Future<void> _loadModes() async {
    try {
      final payload = await Native.modes();
      if (mounted) setState(() => _modes = payload.modes);
    } catch (_) {}
  }

  Future<void> _applyTemplate(
    AppController app,
    MessageTemplate template,
  ) async {
    try {
      await app.set('default_sms_message', template.body);
      if (!(app.status?.defaultSmsEnabled ?? true)) {
        await app.set('default_sms_enabled', '1');
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openTemplateSheet(
    AppController app,
    MessageTemplate? template,
  ) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => _TemplateEditorSheet(
        app: app,
        template: template,
        modes: _modes,
        onModesChanged: _loadModes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final status = app.status;
    final colors = AppColors.of(context);
    final activeDefault = status?.defaultSmsMessage.trim() ?? '';
    final defaultEnabled = status?.defaultSmsEnabled ?? true;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Templates'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: () => _openTemplateSheet(app, null),
          child: const Icon(CupertinoIcons.add),
        ),
      ),
      child: SafeArea(
        child: ListView(
          children: [
            InsetSection(
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              footer: 'Tap a message to use it as your default reply.',
              children: [
                for (final template in app.templates)
                  InsetTile(
                    title: template.body,
                    maxTitleLines: 3,
                    subtitle: [
                      if (template.modeName != null)
                        'Mode: ${template.modeName}',
                      if (template.voiceFilePath != null &&
                          template.voiceFilePath!.isNotEmpty)
                        'Voice recording',
                    ].join(' · ').isEmpty
                        ? null
                        : [
                            if (template.modeName != null)
                              'Mode: ${template.modeName}',
                            if (template.voiceFilePath != null &&
                                template.voiceFilePath!.isNotEmpty)
                              'Voice recording',
                          ].join(' · '),
                    leading:
                        defaultEnabled && template.body.trim() == activeDefault
                        ? GlyphBadge(
                            icon: CupertinoIcons.check_mark,
                            color: colors.tint,
                          )
                        : const SizedBox(width: 22),
                    trailing: CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => _openTemplateSheet(app, template),
                      child: Icon(
                        CupertinoIcons.pencil,
                        color: colors.secondaryLabel,
                        size: 18,
                        semanticLabel: 'Edit template',
                      ),
                    ),
                    onTap: () => _applyTemplate(app, template),
                  ),
                InsetTile(
                  title: 'Add template',
                  leading: const GlyphBadge(icon: CupertinoIcons.add),
                  onTap: () => _openTemplateSheet(app, null),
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

class _TemplateEditorSheet extends StatefulWidget {
  const _TemplateEditorSheet({
    required this.app,
    required this.template,
    required this.modes,
    required this.onModesChanged,
  });

  final AppController app;
  final MessageTemplate? template;
  final List<ModeItem> modes;
  final Future<void> Function() onModesChanged;

  @override
  State<_TemplateEditorSheet> createState() => _TemplateEditorSheetState();
}

class _TemplateEditorSheetState extends State<_TemplateEditorSheet> {
  late final TextEditingController _controller;
  late List<ModeItem> _modes;
  int? _selectedModeId;
  String? _voiceFilePath;
  MessageShape? _shape;
  bool _saving = false;
  // Mode mapping and voice are rarely needed; show them only when already set.
  late bool _more =
      widget.template?.modeId != null ||
      (widget.template?.voiceFilePath?.isNotEmpty ?? false);

  bool get _isNew => widget.template == null;

  @override
  void initState() {
    super.initState();
    _modes = widget.modes;
    _selectedModeId = widget.template?.modeId;
    _voiceFilePath = widget.template?.voiceFilePath;
    _controller = TextEditingController(text: widget.template?.body ?? '');
    _controller.addListener(_describe);
    _describe();
  }

  Future<void> _describe() async {
    final text = _controller.text;
    if (text.isEmpty) {
      if (mounted) setState(() => _shape = null);
      return;
    }
    try {
      final shape = await Native.describeMessage(
        text,
        substitute: text.contains('{'),
      );
      if (mounted) setState(() => _shape = shape);
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _createModeInline() async {
    final updated = await showModeEditorDialog(context);
    if (updated == null || !mounted) return;
    setState(() {
      _modes = updated.modes;
      if (_modes.isNotEmpty) {
        _selectedModeId = _modes.last.id;
      }
    });
    await widget.onModesChanged();
  }

  Future<void> _submit({required bool secondary}) async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      await showError(
        context,
        'Enter a template message first.',
        title: 'Empty message',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final updated = await Native.saveTemplate(
        id: widget.template?.id,
        body: text,
        modeId: _selectedModeId,
        voiceFilePath: _voiceFilePath,
        updateVoiceFile: true,
      );
      widget.app.adoptTemplates(updated);
      if (!secondary) {
        await widget.app.set('default_sms_message', text);
        await widget.app.set('default_sms_enabled', '1');
      } else {
        await widget.app.refresh();
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  Future<void> _deleteTemplate() async {
    final id = widget.template?.id;
    if (id == null) return;
    setState(() => _saving = true);
    try {
      final updated = await Native.deleteTemplate(id);
      widget.app.adoptTemplates(updated);
      await widget.app.refresh();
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
                  _isNew ? 'New template' : 'Edit template',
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
          const SizedBox(height: 14),
          MessageComposerField(
            controller: _controller,
            placeholder: 'Reusable reply template',
            shape: _shape,
            autofocus: true,
          ),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 10),
            onPressed: () => setState(() => _more = !_more),
            child: Text(
              _more ? 'Hide options' : 'More options',
              style: AppText.subhead.copyWith(color: colors.tint),
            ),
          ),
          if (_more) ...[
          Text(
            'USE FOR MODE',
            style: AppText.sectionHeader.copyWith(color: colors.secondaryLabel),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _modeChip(colors, label: 'None', modeId: null),
              for (final m in _modes)
                _modeChip(colors, label: m.name, modeId: m.id),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 32),
                color: colors.fill,
                borderRadius: BorderRadius.circular(AppRadius.chip),
                onPressed: _createModeInline,
                child: Text(
                  '+ New mode',
                  style: AppText.caption.copyWith(
                    color: colors.tint,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'VOICEMAIL VOICE',
            style: AppText.sectionHeader.copyWith(color: colors.secondaryLabel),
          ),
          const SizedBox(height: 8),
          VoiceGreetingRecorderControl(
            prefix: 'tpl',
            filePath: _voiceFilePath,
            ttsPreviewText: () => _controller.text.trim(),
            onFileChanged: (newPath) =>
                setState(() => _voiceFilePath = newPath),
          ),
          ],
          const SizedBox(height: 8),
          PrimaryButton(
            label: 'Save & use',
            busy: _saving,
            onPressed: () => _submit(secondary: false),
          ),
          const SizedBox(height: 6),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 10),
            onPressed: _saving ? null : () => _submit(secondary: true),
            child: Text(
              'Just save',
              style: AppText.subhead.copyWith(
                color: colors.secondaryLabel,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (!_isNew)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 8),
              onPressed: _saving ? null : _deleteTemplate,
              child: Text(
                'Delete template',
                style: AppText.subhead.copyWith(
                  color: colors.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _modeChip(
    AppColors colors, {
    required String label,
    required int? modeId,
  }) {
    final active = _selectedModeId == modeId;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      minimumSize: const Size(0, 32),
      color: active ? colors.tint : colors.fill,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      onPressed: () => setState(() => _selectedModeId = modeId),
      child: Text(
        label,
        style: AppText.caption.copyWith(
          color: active ? colors.onTint : colors.label,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
