import 'package:flutter/cupertino.dart';

import '../features/tutorial/tutorial_feature_sheet.dart';
import '../features/tutorial/tutorial_models.dart';
import '../features/tutorial/tutorial_target_registry.dart';
import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'favorites_page.dart';

/// Searchable block/allow number filter list.
class NumbersPage extends StatefulWidget {
  const NumbersPage({super.key});

  @override
  State<NumbersPage> createState() => _NumbersPageState();
}

class _NumbersPageState extends State<NumbersPage> {
  List<ListedNumber>? _numbers;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      maybeShowContextualFeatureTip(
        context: context,
        featureKey: 'numbers',
        title: 'Allowlist & blocklist',
        summary:
            'Filter who receives automated replies using E.164 normalized numbers without modifying your phone contacts.',
        highlights: const [
          'Block these: ignores listed numbers and replies to everyone else',
          'Only these: replies exclusively to numbers on your allowlist',
        ],
      );
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final numbers = await Native.numberList();
      if (mounted) setState(() => _numbers = numbers);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final status = app.status;
    final colors = AppColors.of(context);
    final numbers = _numbers;
    final query = _searchController.text.trim().toLowerCase();
    final filtered = numbers?.where((n) {
      if (query.isEmpty) return true;
      return n.pretty.toLowerCase().contains(query) ||
          n.e164.contains(query) ||
          (n.note?.toLowerCase().contains(query) ?? false);
    }).toList();

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Number list'),
        backgroundColor: colors.background,
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: _showAddOptions,
          child: const Icon(CupertinoIcons.add),
        ),
      ),
      child: GlassPageBackdrop(
        child: SafeArea(
          child: status == null
              ? const Center(child: CupertinoActivityIndicator())
              : ListView(
                  children: [
                    InsetSection(
                      margin: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        16,
                        16,
                        0,
                      ),
                      header: 'Mode',
                      footer: switch (status.listMode) {
                        'blocklist' =>
                          'Everyone gets replies except the numbers below.',
                        'allowlist' =>
                          'Only the numbers below get replies. Everyone else is ignored.',
                        _ => 'The list is ignored. Everyone gets replies.',
                      },
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          child: TutorialTarget(
                            id: TutorialTargetId.numbersModeSegment,
                            child: BrandSegmentedControl<String>(
                              groupValue: status.listMode,
                              onValueChanged: (v) =>
                                  v == null ? null : app.set('list_mode', v),
                              labels: const {
                                'off': 'Off',
                                'blocklist': 'Block these',
                                'allowlist': 'Only these',
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (numbers == null)
                      const Padding(
                        padding: EdgeInsets.only(top: 40),
                        child: Center(child: CupertinoActivityIndicator()),
                      )
                    else ...[
                      if (numbers.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: CupertinoSearchTextField(
                            controller: _searchController,
                            placeholder: 'Filter numbers or notes',
                            backgroundColor: colors.fill,
                            style: AppText.subhead.copyWith(
                              color: colors.label,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      if (filtered == null || filtered.isEmpty)
                        EmptyState(
                          icon: CupertinoIcons.person_2,
                          title: numbers.isEmpty
                              ? 'No numbers added'
                              : 'No matching numbers',
                          message: numbers.isEmpty
                              ? 'Select people from Contacts or enter phone numbers to block or allow.'
                              : null,
                          actionLabel: numbers.isEmpty
                              ? 'Add from Contacts'
                              : 'Clear filter',
                          onAction: numbers.isEmpty
                              ? _addFromContacts
                              : () => setState(() => _searchController.clear()),
                        )
                      else
                        TutorialTarget(
                          id: TutorialTargetId.numbersListSection,
                          child: InsetSection(
                            header: 'Numbers',
                            children: filtered
                                .map(
                                  (n) => InsetTile(
                                    title: n.pretty,
                                    subtitle: n.note,
                                    trailing: CupertinoButton(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      onPressed: () => _remove(n.id),
                                      child: Icon(
                                        CupertinoIcons.minus_circle_fill,
                                        size: 19,
                                        color: colors.danger,
                                        semanticLabel: 'Remove ${n.pretty}',
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      InsetSection(
                        children: [
                          InsetTile(
                            title: 'Select from Contacts',
                            titleColor: colors.tint,
                            leading: GlyphBadge(
                              icon:
                                  CupertinoIcons.person_crop_circle_badge_plus,
                              color: colors.tint,
                            ),
                            showChevron: true,
                            onTap: _addFromContacts,
                          ),
                          InsetTile(
                            title: 'Enter a number',
                            titleColor: colors.tint,
                            leading: GlyphBadge(
                              icon: CupertinoIcons.add,
                              color: colors.tint,
                            ),
                            onTap: _addNumber,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 28),
                  ],
                ),
        ),
      ),
    );
  }

  Future<void> _remove(int id) async {
    try {
      final numbers = await Native.removeNumber(id);
      if (mounted) setState(() => _numbers = numbers);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _showAddOptions() async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Add to number list'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _addFromContacts();
            },
            child: const Text('Select from Contacts'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _addNumber();
            },
            child: const Text('Enter a number'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  Future<void> _addFromContacts() async {
    final selected = await Navigator.of(context).push<PhoneContact>(
      CupertinoPageRoute<PhoneContact>(
        builder: (_) => const ContactPickerPage(),
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final numbers = await Native.addNumber(
        selected.e164,
        note: selected.name,
      );
      if (mounted) setState(() => _numbers = numbers);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _addNumber() async {
    final result = await showCupertinoDialog<({String number, String note})>(
      context: context,
      builder: (_) => const _AddNumberDialog(),
    );

    if (result != null) {
      try {
        final numbers = await Native.addNumber(
          result.number,
          note: result.note.isEmpty ? null : result.note,
        );
        if (mounted) setState(() => _numbers = numbers);
      } catch (e) {
        if (mounted) await showError(context, e);
      }
    }
  }
}

class _AddNumberDialog extends StatefulWidget {
  const _AddNumberDialog();

  @override
  State<_AddNumberDialog> createState() => _AddNumberDialogState();
}

class _AddNumberDialogState extends State<_AddNumberDialog> {
  final TextEditingController _numberController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _numberController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: const Text('Add a number', style: TextStyle(fontFamily: 'Inter')),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          children: [
            CupertinoTextField(
              controller: _numberController,
              placeholder: 'Phone number',
              keyboardType: TextInputType.phone,
              autofocus: true,
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: _noteController,
              placeholder: 'Note (optional)',
              style: const TextStyle(fontFamily: 'Inter'),
            ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          textStyle: const TextStyle(fontFamily: 'Inter'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          textStyle: const TextStyle(fontFamily: 'Inter'),
          onPressed: () => Navigator.of(context).pop((
            number: _numberController.text,
            note: _noteController.text.trim(),
          )),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
