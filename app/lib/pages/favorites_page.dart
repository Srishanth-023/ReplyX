import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'modes_page.dart';
import 'voicemail_page.dart';

/// Lists favorite contacts; pick contacts from phone Contacts and tap any favorite to set custom messages.
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  List<FavoritePerson> _favorites = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await Native.favorites();
      if (!mounted) return;
      setState(() {
        _favorites = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showError(context, e);
    }
  }

  Future<void> _pickFromContacts() async {
    final selected = await Navigator.of(context).push<PhoneContact>(
      CupertinoPageRoute<PhoneContact>(
        builder: (_) => const ContactPickerPage(),
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final res = await Native.saveFavorite(
        number: selected.e164,
        name: selected.name,
      );
      if (!mounted) return;
      setState(() => _favorites = res.favorites);
      await AppScope.of(context).refresh();
      final person = res.favorites.cast<FavoritePerson?>().firstWhere(
        (f) => f?.id == res.id,
        orElse: () => null,
      );
      if (person != null && mounted) {
        await _openPerson(person);
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _addManually() async {
    final numberCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('Add favorite number'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoTextField(
                controller: numberCtrl,
                placeholder: 'Phone number',
                keyboardType: TextInputType.phone,
                autofocus: true,
              ),
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: nameCtrl,
                placeholder: 'Name (optional)',
                textCapitalization: TextCapitalization.words,
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    final number = numberCtrl.text.trim();
    final name = nameCtrl.text.trim();
    numberCtrl.dispose();
    nameCtrl.dispose();
    if (ok != true || number.isEmpty) return;

    try {
      final res = await Native.saveFavorite(
        number: number,
        name: name.isEmpty ? null : name,
      );
      if (!mounted) return;
      setState(() => _favorites = res.favorites);
      await AppScope.of(context).refresh();
      final person = res.favorites.cast<FavoritePerson?>().firstWhere(
        (f) => f?.id == res.id,
        orElse: () => null,
      );
      if (person != null && mounted) {
        await _openPerson(person);
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openPerson(FavoritePerson person) async {
    await Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) => FavoriteDetailPage(favoriteId: person.id),
      ),
    );
    if (mounted) {
      await Future.wait([_load(), AppScope.of(context).refresh()]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Favorites'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: _pickFromContacts,
          child: const Icon(CupertinoIcons.person_add_solid),
        ),
      ),
      child: SafeArea(
        child: _loading
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                children: [
                  if (_favorites.isEmpty)
                    const EmptyState(
                      icon: CupertinoIcons.heart_fill,
                      title: 'No favorites yet',
                      message:
                          'Add the people who matter. They always get their own personal reply.',
                    )
                  else
                    InsetSection(
                      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      footer:
                          'Favorites always get their own message instead of the default or schedule reply.',
                      children: [
                        for (final fav in _favorites)
                          InsetTile(
                            title: fav.displayName,
                            subtitle: _describeFavorite(fav),
                            leading: GlyphBadge(
                              icon: CupertinoIcons.heart_fill,
                              color: colors.tint,
                            ),
                            value: '${fav.messages.length}',
                            showChevron: true,
                            onTap: () => _openPerson(fav),
                          ),
                      ],
                    ),
                  InsetSection(
                    children: [
                      InsetTile(
                        title: 'Add a favorite',
                        leading: GlyphBadge(
                          icon: CupertinoIcons.person_crop_circle_badge_plus,
                          color: colors.tint,
                        ),
                        showChevron: true,
                        onTap: _chooseAddMethod,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
      ),
    );
  }

  /// One entry point instead of two near-identical rows.
  Future<void> _chooseAddMethod() async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _pickFromContacts();
            },
            child: const Text('From Contacts'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _addManually();
            },
            child: const Text('Type a phone number'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  String _describeFavorite(FavoritePerson fav) {
    if (fav.messages.isEmpty) return '${fav.pretty} · Tap to add message';
    final selected = fav.messages.cast<FavoriteMessage?>().firstWhere(
      (m) => m!.isSelected && m.modeId == null,
      orElse: () => fav.messages.first,
    );
    return selected == null ? fav.pretty : '${fav.pretty} · ${selected.body}';
  }
}

class ContactPickerPage extends StatefulWidget {
  const ContactPickerPage({super.key});

  @override
  State<ContactPickerPage> createState() => _ContactPickerPageState();
}

class _ContactPickerPageState extends State<ContactPickerPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  ContactsPayload? _payload;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final q = _searchCtrl.text.trim();
      final payload = await Native.contacts(search: q.isEmpty ? null : q);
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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final payload = _payload;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: const CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: Text('Select contact'),
      ),
      child: SafeArea(
        child: _loading || payload == null
            ? const Center(child: CupertinoActivityIndicator())
            : !payload.granted
            ? EmptyState(
                icon: CupertinoIcons.person_crop_circle_badge_exclam,
                title: 'Contacts permission needed',
                message:
                    'Grant Contacts access so you can pick favorite callers.',
                actionLabel: 'Grant permission',
                onAction: () async {
                  await Native.requestPermissions();
                  await Future<void>.delayed(const Duration(milliseconds: 500));
                  await _load();
                },
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: CupertinoSearchTextField(
                      controller: _searchCtrl,
                      placeholder: 'Search contacts by name or number',
                      backgroundColor: colors.fill.withValues(alpha: 0.7),
                      style: AppText.subhead.copyWith(color: colors.label),
                      onChanged: (_) => _load(),
                    ),
                  ),
                  Expanded(
                    child: payload.contacts.isEmpty
                        ? const EmptyState(
                            icon: CupertinoIcons.person_2,
                            title: 'No matching contacts',
                          )
                        : ListView.builder(
                            itemCount: payload.contacts.length,
                            itemBuilder: (context, index) {
                              final c = payload.contacts[index];
                              return InsetTile(
                                title: c.name,
                                subtitle: c.pretty,
                                showChevron: true,
                                onTap: () => Navigator.of(context).pop(c),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Detail screen for a single Favorite person: multiple custom messages + mode mappings.
class FavoriteDetailPage extends StatefulWidget {
  const FavoriteDetailPage({super.key, required this.favoriteId});

  final int favoriteId;

  @override
  State<FavoriteDetailPage> createState() => _FavoriteDetailPageState();
}

class _FavoriteDetailPageState extends State<FavoriteDetailPage> {
  FavoritePerson? _person;
  List<ModeItem> _modes = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([Native.favorites(), Native.modes()]);
      final favs = results[0] as List<FavoritePerson>;
      final modesPayload = results[1] as ModesPayload;
      if (!mounted) return;
      final found = favs.cast<FavoritePerson?>().firstWhere(
        (f) => f?.id == widget.favoriteId,
        orElse: () => null,
      );
      setState(() {
        _person = found;
        _modes = modesPayload.modes;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showError(context, e);
    }
  }

  Future<void> _selectGeneralMessage(FavoriteMessage msg) async {
    try {
      await Native.selectFavoriteMessage(
        favoriteId: widget.favoriteId,
        messageId: msg.id,
      );
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openMessageEditor(FavoriteMessage? existing) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => _FavoriteMessageSheet(
        favoriteId: widget.favoriteId,
        existing: existing,
        modes: _modes,
        onSaved: _load,
      ),
    );
  }

  Future<void> _removeFavorite() async {
    final person = _person;
    if (person == null) return;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: 'Remove ${person.displayName}?',
      content: const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'Removes this contact and their custom messages from Favorites.',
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
          child: const Text('Remove'),
        ),
      ],
    );
    if (confirmed != true) return;
    try {
      await Native.deleteFavorite(person.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final person = _person;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: Text(person?.displayName ?? 'Favorite'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: () => _openMessageEditor(null),
          child: const Icon(CupertinoIcons.add),
        ),
      ),
      child: SafeArea(
        child: _loading || person == null
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                children: [
                  InsetSection(
                    margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    header: 'Contact',
                    footer:
                        'When ${person.displayName} calls, ReplyX sends their custom message here instead of your common default or schedule reply.',
                    children: [
                      InsetTile(
                        title: person.displayName,
                        subtitle: person.pretty,
                        leading: GlyphBadge(
                          icon: CupertinoIcons.heart_fill,
                          color: colors.tint,
                        ),
                      ),
                    ],
                  ),
                  InsetSection(
                    header: 'Custom messages',
                    footer:
                        'Tap any General message to select which one is sent. Mode-mapped messages automatically send when that Mode is active.',
                    children: [
                      for (final msg in person.messages)
                        InsetTile(
                          title: msg.body,
                          maxTitleLines: 3,
                          subtitle: [
                            if (msg.modeName != null)
                              'Mode: ${msg.modeName}'
                            else if (msg.isSelected)
                              'Selected default'
                            else
                              'Tap to select',
                            if (msg.voiceFilePath != null &&
                                msg.voiceFilePath!.isNotEmpty)
                              'Voice recording',
                          ].join(' · '),
                          leading: msg.modeId != null
                              ? GlyphBadge(
                                  icon: CupertinoIcons.sparkles,
                                  color: colors.tint,
                                )
                              : (msg.isSelected
                                    ? GlyphBadge(
                                        icon: CupertinoIcons.check_mark,
                                        color: colors.success,
                                      )
                                    : const SizedBox(width: 22)),
                          trailing: CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: () => _openMessageEditor(msg),
                            child: Icon(
                              CupertinoIcons.pencil,
                              size: 18,
                              color: colors.secondaryLabel,
                            ),
                          ),
                          onTap: msg.modeId == null
                              ? () => _selectGeneralMessage(msg)
                              : () => _openMessageEditor(msg),
                        ),
                      InsetTile(
                        title: 'Add custom message',
                        leading: const GlyphBadge(icon: CupertinoIcons.add),
                        onTap: () => _openMessageEditor(null),
                      ),
                    ],
                  ),
                  InsetSection(
                    children: [
                      InsetTile(
                        title: 'Remove from favorites',
                        titleColor: colors.danger,
                        onTap: _removeFavorite,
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

class _FavoriteMessageSheet extends StatefulWidget {
  const _FavoriteMessageSheet({
    required this.favoriteId,
    required this.existing,
    required this.modes,
    required this.onSaved,
  });

  final int favoriteId;
  final FavoriteMessage? existing;
  final List<ModeItem> modes;
  final Future<void> Function() onSaved;

  @override
  State<_FavoriteMessageSheet> createState() => _FavoriteMessageSheetState();
}

class _FavoriteMessageSheetState extends State<_FavoriteMessageSheet> {
  late final TextEditingController _controller;
  late final TextEditingController _voicemailTextCtrl;
  late List<ModeItem> _modes;
  int? _selectedModeId;
  String? _voiceFilePath;
  bool _isSelected = true;
  MessageShape? _shape;
  bool _saving = false;
  // Voice options stay hidden unless this message already has one.
  late bool _showVoice =
      (widget.existing?.voiceFilePath?.isNotEmpty ?? false) ||
      (widget.existing?.voicemailText?.trim().isNotEmpty ?? false);

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    _modes = widget.modes;
    _selectedModeId = widget.existing?.modeId;
    _voiceFilePath = widget.existing?.voiceFilePath;
    _isSelected = widget.existing?.isSelected ?? true;
    _controller = TextEditingController(text: widget.existing?.body ?? '');
    _voicemailTextCtrl = TextEditingController(
      text: widget.existing?.voicemailText ?? '',
    );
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
    _voicemailTextCtrl.dispose();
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
    await widget.onSaved();
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      await showError(
        context,
        'Enter a custom message first.',
        title: 'Empty message',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await Native.saveFavoriteMessage(
        id: widget.existing?.id,
        favoriteId: widget.favoriteId,
        body: text,
        modeId: _selectedModeId,
        isSelected: _isSelected,
        voiceFilePath: _voiceFilePath,
        updateVoiceFile: true,
        voicemailText: _voicemailTextCtrl.text.trim().isEmpty
            ? null
            : _voicemailTextCtrl.text.trim(),
        updateVoicemailText: true,
      );
      await widget.onSaved();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  Future<void> _delete() async {
    final id = widget.existing?.id;
    if (id == null) return;
    setState(() => _saving = true);
    try {
      await Native.deleteFavoriteMessage(id);
      await widget.onSaved();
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
                  _isNew ? 'New message' : 'Edit message',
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
            placeholder: 'Message for this person',
            shape: _shape,
            autofocus: true,
          ),
          const SizedBox(height: 12),
          Text(
            'USE FOR MODE',
            style: AppText.sectionHeader.copyWith(color: colors.secondaryLabel),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _modeChip(colors, label: 'General (default)', modeId: null),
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
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 10),
            onPressed: () => setState(() => _showVoice = !_showVoice),
            child: Text(
              _showVoice ? 'Hide voicemail voice' : 'Voicemail voice',
              style: AppText.subhead.copyWith(color: colors.tint),
            ),
          ),
          if (_showVoice) ...[
          CupertinoTextField(
            controller: _voicemailTextCtrl,
            placeholder: 'Spoken greeting (defaults to message above)',
            maxLines: 2,
            minLines: 1,
            style: AppText.subhead.copyWith(color: colors.label),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(AppRadius.control),
              border: Border.all(color: colors.border, width: 0.8),
            ),
          ),
          const SizedBox(height: 8),
          VoiceGreetingRecorderControl(
            prefix: 'fav_${widget.favoriteId}',
            filePath: _voiceFilePath,
            ttsPreviewText: () {
              final custom = _voicemailTextCtrl.text.trim();
              return custom.isNotEmpty ? custom : _controller.text.trim();
            },
            onFileChanged: (newPath) =>
                setState(() => _voiceFilePath = newPath),
          ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Use as selected reply',
                  style: AppText.subhead.copyWith(color: colors.label),
                ),
              ),
              BrandSwitch(
                value: _isSelected,
                onChanged: (v) => setState(() => _isSelected = v),
              ),
            ],
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Save',
            busy: _saving,
            onPressed: _save,
          ),
          if (!_isNew) ...[
            const SizedBox(height: 6),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 8),
              onPressed: _saving ? null : _delete,
              child: Text(
                'Delete message',
                style: AppText.subhead.copyWith(
                  color: colors.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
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
