import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';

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
      navigationBar: const CupertinoNavigationBar(middle: Text('Number list')),
      child: SafeArea(
        child: status == null
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                children: [
                  InsetSection(
                    margin: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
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
                          style: AppText.subhead.copyWith(color: colors.label),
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
                            ? 'Add phone numbers to block or allow replies.'
                            : null,
                        actionLabel: numbers.isEmpty
                            ? 'Add a number'
                            : 'Clear filter',
                        onAction: numbers.isEmpty
                            ? _addNumber
                            : () => setState(() => _searchController.clear()),
                      )
                    else
                      InsetSection(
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
                    if (numbers.isNotEmpty)
                      InsetSection(
                        children: [
                          InsetTile(
                            title: 'Add a number',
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

  Future<void> _addNumber() async {
    final numberController = TextEditingController();
    final noteController = TextEditingController();

    final added = await showAppDialog<bool>(
      context: context,
      title: 'Add a number',
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          children: [
            CupertinoTextField(
              controller: numberController,
              placeholder: 'Phone number',
              keyboardType: TextInputType.phone,
              autofocus: true,
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: noteController,
              placeholder: 'Note (optional)',
              style: const TextStyle(fontFamily: 'Inter'),
            ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Add'),
        ),
      ],
    );

    if (added == true) {
      try {
        final numbers = await Native.addNumber(
          numberController.text,
          note: noteController.text.trim().isEmpty
              ? null
              : noteController.text.trim(),
        );
        if (mounted) setState(() => _numbers = numbers);
      } catch (e) {
        if (mounted) await showError(context, e);
      }
    }

    numberController.dispose();
    noteController.dispose();
  }
}
