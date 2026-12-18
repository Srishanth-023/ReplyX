import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'detail_page.dart';

/// Searchable, filterable, paginated call and reply history grouped by day.
class LogPage extends StatefulWidget {
  const LogPage({super.key, this.initialDayFilter});

  final int? initialDayFilter;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  static const int _pageSize = 100;

  String _filter = 'all';
  int? _dayFilter;
  final TextEditingController _searchController = TextEditingController();
  List<LogEntry>? _entries;
  bool _hasMore = false;
  bool _loadingMore = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _dayFilter = widget.initialDayFilter;
    _load();
  }

  @override
  void didUpdateWidget(LogPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialDayFilter != widget.initialDayFilter) {
      _dayFilter = widget.initialDayFilter;
      _load();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final statusParam = _filter == 'all' ? null : _filter;
      final search = _searchController.text.trim();
      final entries = await Native.log(
        limit: _pageSize,
        offset: 0,
        dayStart: _dayFilter,
        status: statusParam,
        search: search.isEmpty ? null : search,
      );
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _hasMore = entries.length == _pageSize;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _entries == null) return;
    setState(() => _loadingMore = true);
    try {
      final statusParam = _filter == 'all' ? null : _filter;
      final search = _searchController.text.trim();
      final last = _entries!.last;
      final next = await Native.log(
        limit: _pageSize,
        beforeOccurredAt: last.occurredAt,
        beforeId: last.id,
        dayStart: _dayFilter,
        status: statusParam,
        search: search.isEmpty ? null : search,
      );
      if (!mounted) return;
      setState(() {
        _entries = [..._entries!, ...next];
        _hasMore = next.length == _pageSize;
      });
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final app = AppScope.of(context);
    final today = app.status?.today;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: GlassPageBackdrop(
        child: CustomScrollView(
          slivers: [
            CupertinoSliverNavigationBar(
              largeTitle: const Text('Log'),
              backgroundColor: colors.background.withValues(alpha: 0.78),
              border: Border(
                bottom: BorderSide(color: colors.glassSeparator, width: 0.6),
              ),
              trailing:
                  ((today?.missed ?? 0) > 0 || (_entries?.isNotEmpty ?? false))
                  ? CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      onPressed: _confirmClear,
                      child: Text(
                        'Clear',
                        style: AppText.body.copyWith(color: colors.danger),
                      ),
                    )
                  : null,
            ),
            CupertinoSliverRefreshControl(
              onRefresh: () => Future.wait([app.refresh(), _load()]),
            ),
            if (today != null)
              SliverToBoxAdapter(child: _todaySection(today, colors)),
            SliverToBoxAdapter(child: _controls(colors)),
            ..._body(colors),
            if (_hasMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: PrimaryButton(
                    label: 'Load more',
                    busy: _loadingMore,
                    onPressed: _loadMore,
                  ),
                ),
              ),
            if (_entries != null && _entries!.isNotEmpty)
              SliverToBoxAdapter(
                child: InsetSection(
                  children: [
                    InsetTile(
                      title: 'Clear log history',
                      titleColor: colors.danger,
                      leading: GlyphBadge(
                        icon: CupertinoIcons.trash,
                        color: colors.danger,
                      ),
                      onTap: _confirmClear,
                    ),
                  ],
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.paddingOf(context).bottom + 36,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _todaySection(DayCounts today, AppColors colors) => InsetSection(
    header: 'Today',
    margin: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: StatTile(
                value: today.missed,
                label: 'missed',
                onTap: () {
                  setState(() => _filter = 'all');
                  _load();
                },
              ),
            ),
            Container(width: 0.8, height: 30, color: colors.glassSeparator),
            Expanded(
              child: StatTile(
                value: today.sent,
                label: 'sent',
                color: today.sent > 0 ? colors.success : null,
                onTap: () {
                  setState(() => _filter = 'sent');
                  _load();
                },
              ),
            ),
            Container(width: 0.8, height: 30, color: colors.glassSeparator),
            Expanded(
              child: StatTile(
                value: today.failed,
                label: 'failed',
                color: today.failed > 0 ? colors.danger : null,
                onTap: () {
                  setState(() => _filter = 'failed');
                  _load();
                },
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _controls(AppColors colors) => InsetSection(
    header: 'Filter',
    margin: const EdgeInsetsDirectional.fromSTEB(16, 20, 16, 0),
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            CupertinoSearchTextField(
              controller: _searchController,
              placeholder: 'Search caller, number, or rule',
              backgroundColor: colors.fill.withValues(alpha: 0.7),
              style: AppText.subhead.copyWith(color: colors.label),
              placeholderStyle: AppText.subhead.copyWith(
                color: colors.tertiaryLabel,
              ),
              onChanged: (_) => _load(),
            ),
            const SizedBox(height: 10),
            BrandSegmentedControl<String>(
              groupValue: _filter,
              onValueChanged: (value) {
                if (value == null) return;
                setState(() => _filter = value);
                _load();
              },
              labels: const {
                'all': 'All',
                'sent': 'Sent',
                'failed': 'Failed',
                'cancelled': 'Skipped',
              },
            ),
            if (_dayFilter != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Showing ${When.dayLabel(_dayFilter!)}',
                      style: AppText.footnote.copyWith(
                        color: colors.secondaryLabel,
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      onPressed: () {
                        setState(() => _dayFilter = null);
                        _load();
                      },
                      child: Text(
                        'Show all',
                        style: AppText.footnote.copyWith(color: colors.tint),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  );

  List<Widget> _body(AppColors colors) {
    if (_error != null) {
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: CupertinoIcons.exclamationmark_triangle,
            title: 'Could not load the log',
            message: '$_error',
          ),
        ),
      ];
    }

    final entries = _entries;
    if (entries == null) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        ),
      ];
    }

    if (entries.isEmpty) {
      final hasFilter =
          _filter != 'all' ||
          _searchController.text.isNotEmpty ||
          _dayFilter != null;
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: CupertinoIcons.tray,
            title: !hasFilter ? 'No activity yet' : 'No matching calls',
            message: !hasFilter
                ? 'Missed calls and automated replies will appear here.'
                : null,
            actionLabel: hasFilter ? 'Reset filters' : null,
            onAction: hasFilter
                ? () {
                    setState(() {
                      _filter = 'all';
                      _dayFilter = null;
                      _searchController.clear();
                    });
                    _load();
                  }
                : null,
          ),
        ),
      ];
    }

    final groups = <int, List<LogEntry>>{};
    for (final entry in entries) {
      final d = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
      final key = DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
      groups.putIfAbsent(key, () => []).add(entry);
    }

    return groups.entries
        .map(
          (group) => SliverToBoxAdapter(
            child: InsetSection(
              header: When.dayLabel(group.key),
              children: group.value.map((e) => _tile(e, colors)).toList(),
            ),
          ),
        )
        .toList();
  }

  Widget _tile(LogEntry entry, AppColors colors) {
    final (icon, color, summary) = describeEntry(entry, colors);
    return InsetTile(
      title: entry.display,
      subtitle: entry.callbackDone ? '$summary · Called back' : summary,
      leading: GlyphBadge(icon: icon, color: color),
      value: When.time(entry.occurredAt),
      showChevron: true,
      onTap: () async {
        await Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (_) => DetailPage(callId: entry.id),
          ),
        );
        if (mounted) {
          await Future.wait([AppScope.of(context).refresh(), _load()]);
        }
      },
    );
  }

  Future<void> _confirmClear() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: 'Clear history?',
      content: const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'This deletes every recorded call and reply. Your rules and settings are kept.',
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
          child: const Text('Clear'),
        ),
      ],
    );

    if (confirmed != true) return;
    try {
      await Native.clearHistory();
      if (mounted) await AppScope.of(context).refresh();
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }
}

(IconData, Color, String) describeEntry(LogEntry entry, AppColors colors) {
  final attempt = entry.attemptIndex;
  final attemptText = attempt == null ? '' : ' · #$attempt';

  return switch (entry.state) {
    'dispatched' when entry.failedCount > 0 => (
      CupertinoIcons.exclamationmark,
      colors.danger,
      'Failed$attemptText',
    ),
    'dispatched' => (
      entry.channels?.contains('whatsapp') ?? false
          ? CupertinoIcons.chat_bubble_fill
          : CupertinoIcons.text_bubble_fill,
      colors.success,
      '${entry.ruleName ?? 'Sent'}$attemptText',
    ),
    'cancelled' => (
      CupertinoIcons.clear,
      colors.secondaryLabel,
      entry.cancelReason ?? 'Cancelled',
    ),
    'skipped' => (
      CupertinoIcons.minus,
      colors.secondaryLabel,
      entry.cancelReason ?? 'No rule matched',
    ),
    _ => (CupertinoIcons.clock, colors.warning, 'Pending$attemptText'),
  };
}
