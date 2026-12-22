import 'package:flutter/cupertino.dart';

import '../native.dart';
import '../theme.dart';
import '../widgets.dart';

/// Replies sent and missed calls per day, plus the people who call most.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  int _days = 7;
  Map<String, dynamic>? _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Native.replyStats(days: _days);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final data = _data;
    final days = ((data?['days'] as List?) ?? const []).cast<Map>();
    final top = ((data?['topCallers'] as List?) ?? const []).cast<Map>();
    final missed = (data?['totalMissed'] as num?)?.toInt() ?? 0;
    final sent = (data?['totalSent'] as num?)?.toInt() ?? 0;
    final peak = days.fold<int>(
      1,
      (m, d) =>
          (d['missed'] as num).toInt() > m ? (d['missed'] as num).toInt() : m,
    );

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: const CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: Text('Stats'),
      ),
      child: SafeArea(
        child: data == null
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: CupertinoSlidingSegmentedControl<int>(
                      groupValue: _days,
                      children: const {7: Text('7 days'), 30: Text('30 days')},
                      onValueChanged: (v) {
                        if (v == null) return;
                        setState(() => _days = v);
                        _load();
                      },
                    ),
                  ),
                  InsetSection(
                    header: 'Summary',
                    children: [
                      InsetTile(title: 'Missed calls', value: '$missed'),
                      InsetTile(title: 'Replies sent', value: '$sent'),
                    ],
                  ),
                  InsetSection(
                    header: 'Missed calls per day',
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: SizedBox(
                          height: 96,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (final d in days)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Container(
                                          height:
                                              4 +
                                              72 * (d['missed'] as num) / peak,
                                          decoration: BoxDecoration(
                                            color: colors.tint,
                                            borderRadius: BorderRadius.circular(
                                              3,
                                            ),
                                          ),
                                        ),
                                        if (_days == 7) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            _weekdays[DateTime.fromMillisecondsSinceEpoch(
                                                  (d['day'] as num).toInt(),
                                                ).weekday -
                                                1],
                                            style: AppText.caption.copyWith(
                                              color: colors.secondaryLabel,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (top.isNotEmpty)
                    InsetSection(
                      header: 'Calls you missed most',
                      children: [
                        for (final t in top)
                          InsetTile(
                            title: (t['name'] as String?)?.isNotEmpty == true
                                ? t['name'] as String
                                : t['number'] as String,
                            value: '${t['count']}',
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
