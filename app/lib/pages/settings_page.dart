import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'configuration_page.dart';
import 'numbers_page.dart';
import 'setup_page.dart';
import 'whatsapp_link_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<SimCard> _sims = const [];

  @override
  void initState() {
    super.initState();
    Native.sims().then((sims) {
      if (mounted) setState(() => _sims = sims);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final status = app.status;
    final colors = AppColors.of(context);

    if (status == null) {
      return const CupertinoPageScaffold(
        child: Center(child: CupertinoActivityIndicator()),
      );
    }

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(largeTitle: Text('Settings')),
          CupertinoSliverRefreshControl(onRefresh: app.refresh),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _automationAndRules(app, status, colors),
                _schedulesAndMessages(app, status),
                _callsAndFiltering(app, status, colors),
                _safeguardsAndPrivacy(app, status),
                _backupAndDiagnostics(colors),
                _systemAndAppearance(app, status, colors),
                const SizedBox(height: AppSpace.lg),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _automationAndRules(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => InsetSection(
    header: 'Automation & Rules',
    margin: const EdgeInsetsDirectional.fromSTEB(
      AppSpace.page,
      AppSpace.sm,
      AppSpace.page,
      0,
    ),
    footer: 'Calling the person back before a delayed reply sends cancels it.',
    children: [
      InsetTile(
        title: 'Advanced rules',
        subtitle: 'Conditions, custom schedules, and rule simulator',
        leading: const GlyphBadge(icon: CupertinoIcons.slider_horizontal_3),
        showChevron: true,
        onTap: () => Navigator.of(context).push(
          CupertinoPageRoute<void>(builder: (_) => const ConfigurationPage()),
        ),
      ),
      InsetTile(
        title: 'Wait before replying',
        value: When.duration(status.delaySeconds),
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'Wait before replying',
          options: const [0, 30, 60, 120, 300, 600],
          labels: const [
            'Immediate',
            '30 seconds',
            '1 minute',
            '2 minutes',
            '5 minutes',
            '10 minutes',
          ],
          current: status.delaySeconds,
          onPicked: (v) => app.set('default_delay_seconds', '$v'),
        ),
      ),
      InsetTile(
        title: 'Ignore repeats within',
        value: status.dedupeMinutes == 0
            ? 'Off'
            : '${status.dedupeMinutes} min',
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'Ignore repeats within',
          options: const [0, 5, 10, 30, 60],
          labels: const [
            'Off',
            '5 minutes',
            '10 minutes',
            '30 minutes',
            '1 hour',
          ],
          current: status.dedupeMinutes,
          onPicked: (v) => app.set('dedupe_minutes', '$v'),
        ),
      ),
      InsetTile(
        title: 'Count attempts since',
        value: switch (status.counterResetMode) {
          '6h' => '6 hours',
          '12h' => '12 hours',
          '24h' => '24 hours',
          '7d' => '7 days',
          'never' => 'Never',
          _ => 'Last answered call',
        },
        showChevron: true,
        onTap: () => _pickAndSave<String>(
          title: 'Reset attempt counter',
          options: const ['answered', '6h', '12h', '24h', '7d', 'never'],
          labels: const [
            'Last answered call',
            '6 hours',
            '12 hours',
            '24 hours',
            '7 days',
            'Never',
          ],
          current: status.counterResetMode,
          onPicked: (v) => app.set('counter_reset_mode', v),
        ),
      ),
      InsetTile(
        title: 'Rule priority',
        value: status.rulePriorityMode == 'manual_order'
            ? 'Manual order'
            : 'Timed rules first',
        showChevron: true,
        onTap: () => _pickAndSave<String>(
          title: 'Rule priority',
          options: const ['timed_first', 'manual_order'],
          labels: const ['Timed rules first', 'Manual order'],
          current: status.rulePriorityMode,
          onPicked: (v) => app.set('rule_priority_mode', v),
        ),
      ),
      InsetTile(
        title: 'Auto-cut scheduled calls',
        subtitle: 'Ends ringing calls after 6s during a schedule and sends reply',
        trailing: BrandSwitch(
          value: status.autoCutOnSchedule,
          onChanged: (v) => app.set('auto_cut_on_schedule', v ? '1' : '0'),
        ),
      ),
      InsetTile(
        title: 'Reply to rejected calls',
        subtitle: 'Declined calls stay silent when off',
        trailing: BrandSwitch(
          value: status.replyOnRejected,
          onChanged: (v) => app.set('reply_on_rejected', v ? '1' : '0'),
        ),
      ),
      InsetTile(
        title: 'Expire pending replies after',
        value: status.replyExpiryMinutes == 0
            ? 'Never'
            : '${status.replyExpiryMinutes} min',
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'Reply expiration',
          options: const [15, 30, 60, 120, 0],
          labels: const [
            '15 minutes',
            '30 minutes',
            '1 hour',
            '2 hours',
            'Never',
          ],
          current: status.replyExpiryMinutes,
          onPicked: (v) => app.set('reply_expiry_minutes', '$v'),
        ),
      ),
    ],
  );

  Widget _schedulesAndMessages(
    AppController app,
    AppStatus status,
  ) => InsetSection(
    header: 'Schedules & Messages',
    footer: status.quietEnabled
        ? 'Regular replies stay silent between ${When.minuteOfDay(status.quietStart)} and ${When.minuteOfDay(status.quietEnd)}.'
        : null,
    children: [
      InsetTile(
        title: 'Stay silent overnight',
        trailing: BrandSwitch(
          value: status.quietEnabled,
          onChanged: (v) => app.set('quiet_enabled', v ? '1' : '0'),
        ),
      ),
      if (status.quietEnabled) ...[
        InsetTile(
          title: 'Quiet hours start',
          value: When.minuteOfDay(status.quietStart),
          showChevron: true,
          onTap: () async {
            final m = await showTimeWheelPicker(
              context: context,
              title: 'Quiet hours start',
              currentMinute: status.quietStart,
            );
            if (m != null) await app.set('quiet_start', '$m');
          },
        ),
        InsetTile(
          title: 'Quiet hours end',
          value: When.minuteOfDay(status.quietEnd),
          showChevron: true,
          onTap: () async {
            final m = await showTimeWheelPicker(
              context: context,
              title: 'Quiet hours end',
              currentMinute: status.quietEnd,
            );
            if (m != null) await app.set('quiet_end', '$m');
          },
        ),
      ],
      InsetTile(
        title: 'Availability reason',
        subtitle: 'Substituted for {reason} placeholder',
        value: status.availabilityReason,
        showChevron: true,
        onTap: () => _editReason(app, status.availabilityReason),
      ),
      InsetTile(
        title: 'Callback estimate',
        subtitle: 'Substituted for {callback_time} placeholder',
        value: '${status.callbackEtaMinutes} min',
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'Callback estimate',
          options: const [5, 10, 15, 30, 60],
          labels: const [
            '5 minutes',
            '10 minutes',
            '15 minutes',
            '30 minutes',
            '1 hour',
          ],
          current: status.callbackEtaMinutes,
          onPicked: (v) => app.set('callback_eta_minutes', '$v'),
        ),
      ),
      InsetTile(
        title: 'Daily activity summary',
        subtitle: status.dailySummaryEnabled
            ? 'Sent only on days with missed calls'
            : null,
        trailing: BrandSwitch(
          value: status.dailySummaryEnabled,
          onChanged: (v) => app.set('daily_summary_enabled', v ? '1' : '0'),
        ),
      ),
      if (status.dailySummaryEnabled)
        InsetTile(
          title: 'Summary time',
          value: When.minuteOfDay(status.dailySummaryMinute),
          showChevron: true,
          onTap: () async {
            final m = await showTimeWheelPicker(
              context: context,
              title: 'Summary time',
              currentMinute: status.dailySummaryMinute,
            );
            if (m != null) await app.set('daily_summary_minute', '$m');
          },
        ),
      InsetTile(
        title: 'WhatsApp delivery',
        subtitle: status.whatsappMode == 'bridge'
            ? (status.bridgeLinked
                  ? 'Background link active (works when locked)'
                  : 'Tap to pair for silent background sending')
            : (status.whatsappInstalled
                  ? (status.accessibilityEnabled
                        ? 'On-screen tap ready (needs phone unlocked)'
                        : 'Tap to configure Background link or Accessibility')
                  : 'WhatsApp is not installed'),
        value: status.whatsappMode == 'bridge'
            ? (status.bridgeLinked ? 'Linked' : 'Pair')
            : (status.accessibilityEnabled ? 'Ready' : 'Setup'),
        showChevron: true,
        onTap: () => Navigator.of(
          context,
        ).push(CupertinoPageRoute<void>(builder: (_) => const WhatsAppLinkPage())),
      ),
    ],
  );

  Widget _callsAndFiltering(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) {
    final currentSimLabel = switch (status.simSubscriptionId) {
      -2 => 'Match incoming SIM',
      -1 => 'Default',
      _ =>
        _sims
            .firstWhere(
              (s) => s.id == status.simSubscriptionId,
              orElse: () => const SimCard(id: -1, label: 'Default'),
            )
            .label,
    };

    final countryValue = status.countryCodeSetting == 'auto'
        ? 'Auto (+${status.resolvedCountryCode})'
        : '+${status.countryCodeSetting}';

    final listLabel = switch (status.listMode) {
      'blocklist' => 'Blocklist',
      'allowlist' => 'Allowlist only',
      _ => 'Off',
    };

    return InsetSection(
      header: 'Calls & Filtering',
      children: [
        InsetTile(
          title: 'Default country code',
          value: countryValue,
          showChevron: true,
          onTap: () => _pickCountry(app, status.countryCodeSetting),
        ),
        if (_sims.length > 1)
          InsetTile(
            title: 'Send SMS from',
            value: currentSimLabel,
            showChevron: true,
            onTap: () => _pickAndSave<int>(
              title: 'Send SMS from',
              options: [-2, -1, ..._sims.map((s) => s.id)],
              labels: [
                'Match incoming SIM',
                'Default',
                ..._sims.map((s) => s.label),
              ],
              current: status.simSubscriptionId,
              onPicked: (v) => app.set('sim_subscription_id', '$v'),
            ),
          ),
        InsetTile(
          title: 'Number filter list',
          value: listLabel,
          showChevron: true,
          onTap: () => Navigator.of(
            context,
          ).push(CupertinoPageRoute<void>(builder: (_) => const NumbersPage())),
        ),
      ],
    );
  }

  Widget _safeguardsAndPrivacy(
    AppController app,
    AppStatus status,
  ) => InsetSection(
    header: 'Safeguards & Privacy',
    footer: 'Daily limits prevent reply loops and unexpected carrier charges.',
    children: [
      InsetTile(
        title: 'Max replies / caller / day',
        value: status.maxRepliesPerNumberDay == 0
            ? 'Unlimited'
            : '${status.maxRepliesPerNumberDay}',
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'Per-caller daily limit',
          options: const [3, 5, 10, 20, 0],
          labels: const ['3', '5', '10', '20', 'Unlimited'],
          current: status.maxRepliesPerNumberDay,
          onPicked: (v) => app.set('max_replies_per_number_day', '$v'),
        ),
      ),
      InsetTile(
        title: 'Max total SMS / day',
        value: status.maxSmsPerDay == 0
            ? 'Unlimited'
            : '${status.maxSmsPerDay}',
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'Daily SMS cap',
          options: const [25, 50, 100, 200, 0],
          labels: const ['25', '50', '100', '200', 'Unlimited'],
          current: status.maxSmsPerDay,
          onPicked: (v) => app.set('max_sms_per_day', '$v'),
        ),
      ),
      InsetTile(
        title: 'Auto-retry no-service SMS',
        subtitle: 'Retries up to 2 times when cellular signal returns',
        trailing: BrandSwitch(
          value: status.autoRetrySms,
          onChanged: (v) => app.set('auto_retry_sms', v ? '1' : '0'),
        ),
      ),
      InsetTile(
        title: 'Hide details on lock screen',
        trailing: BrandSwitch(
          value: status.notificationPrivacy == 'hide_details',
          onChanged: (v) =>
              app.set('notification_privacy', v ? 'hide_details' : 'full'),
        ),
      ),
      InsetTile(
        title: 'Keep call history',
        value: status.historyRetentionDays == 0
            ? 'Forever'
            : '${status.historyRetentionDays} days',
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'History retention',
          options: const [0, 7, 30, 90, 365],
          labels: const ['Forever', '7 days', '30 days', '90 days', '1 year'],
          current: status.historyRetentionDays,
          onPicked: (v) => app.set('history_retention_days', '$v'),
        ),
      ),
    ],
  );

  Widget _backupAndDiagnostics(AppColors colors) => InsetSection(
    header: 'Backup & Diagnostics',
    footer:
        'Backups are encrypted with AES-256-GCM and exclude bridge session credentials. Diagnostics redact phone numbers.',
    children: [
      InsetTile(
        title: 'Export configuration backup',
        showChevron: true,
        onTap: _exportConfig,
      ),
      InsetTile(
        title: 'Restore configuration backup',
        showChevron: true,
        onTap: () => _importConfig(AppScope.of(context)),
      ),
      InsetTile(title: 'Copy redacted diagnostics', onTap: _exportDiagnostics),
      InsetTile(
        title: 'Send a test message',
        showChevron: true,
        onTap: _showTestSheet,
      ),
    ],
  );

  Widget _systemAndAppearance(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => Column(
    children: [
      InsetSection(
        header: 'System & Appearance',
        children: [
          InsetTile(
            title: 'Permissions & background access',
            subtitle: status.health.looksHealthy
                ? null
                : 'Action needed for reliable background operation',
            leading: GlyphBadge(
              icon: CupertinoIcons.checkmark_shield_fill,
              color: status.health.looksHealthy
                  ? colors.secondaryLabel
                  : colors.warning,
            ),
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) =>
                    SetupPage(reviewMode: true, onFinished: () async {}),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.page,
              12,
              AppSpace.page,
              12,
            ),
            child: BrandSegmentedControl<String>(
              groupValue: status.theme,
              onValueChanged: (v) => v == null ? null : app.set('theme', v),
              labels: const {
                'dark': 'Dark',
                'light': 'Light',
                'system': 'System',
              },
            ),
          ),
          InsetTile(
            title: 'ReplyX',
            value: 'Version ${status.appVersion}',
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/brand/icon_256.png',
                width: 24,
                height: 24,
              ),
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 22, AppSpace.page, 0),
        child: Text(
          'Built by Arunaw Rishe M and Srishanth PM.',
          textAlign: TextAlign.center,
          style: AppText.footnote.copyWith(
            color: colors.secondaryLabel,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ],
  );

  Future<void> _pickAndSave<T>({
    required String title,
    required List<T> options,
    required List<String> labels,
    required T current,
    required Future<void> Function(T) onPicked,
  }) async {
    final picked = await showOptionPicker<T>(
      context: context,
      title: title,
      options: options,
      labels: labels,
      current: current,
    );
    if (picked == null) return;
    try {
      await onPicked(picked);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _pickCountry(AppController app, String currentSetting) async {
    try {
      final payload = await Native.countries();
      if (!mounted) return;
      final options = ['auto', ...payload.countries.map((c) => c.code)];
      final labels = [
        'Auto (detected +${payload.detected})',
        ...payload.countries.map((c) => '${c.name} (+${c.code})'),
      ];
      await _pickAndSave<String>(
        title: 'Default country',
        options: options,
        labels: labels,
        current: options.contains(currentSetting) ? currentSetting : 'auto',
        onPicked: (v) => app.set('default_country_code', v),
      );
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _editReason(AppController app, String current) async {
    final controller = TextEditingController(text: current);
    final saved = await showAppDialog<bool>(
      context: context,
      title: 'Availability reason',
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: CupertinoTextField(
          controller: controller,
          placeholder: 'e.g. in a meeting',
          autofocus: true,
          style: const TextStyle(fontFamily: 'Inter'),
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
          child: const Text('Save'),
        ),
      ],
    );
    if (saved == true && controller.text.trim().isNotEmpty) {
      await app.set('availability_reason', controller.text.trim());
    }
    controller.dispose();
  }

  Future<void> _exportConfig() async {
    final pass1 = TextEditingController();
    final pass2 = TextEditingController();
    final errorNotifier = ValueNotifier<String?>(null);
    final passphrase = await showAppDialog<String>(
      context: context,
      title: 'Encrypt backup',
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Choose a passphrase (at least 6 characters). AES-256-GCM protects exported rules, numbers, and settings.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13),
            ),
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: pass1,
              placeholder: 'Passphrase (min 6 chars)',
              obscureText: true,
              onChanged: (_) => errorNotifier.value = null,
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: pass2,
              placeholder: 'Confirm passphrase',
              obscureText: true,
              onChanged: (_) => errorNotifier.value = null,
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: errorNotifier,
              builder: (ctx, err, _) {
                if (err == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    err,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppColors.of(ctx).danger,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () {
            final a = pass1.text;
            final b = pass2.text;
            if (a.trim().length < 6) {
              errorNotifier.value = 'Passphrase must be at least 6 characters.';
              return;
            }
            if (a != b) {
              errorNotifier.value = 'Passphrases do not match.';
              return;
            }
            Navigator.of(context).pop(a);
          },
          child: const Text('Encrypt & copy'),
        ),
      ],
    );
    errorNotifier.dispose();
    pass1.dispose();
    pass2.dispose();
    if (passphrase == null) return;

    try {
      final data = await Native.exportConfig(passphrase: passphrase);
      await Clipboard.setData(ClipboardData(text: jsonEncode(data)));
      if (mounted) {
        await showAppDialog<void>(
          context: context,
          title: 'Encrypted backup copied',
          content: const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Your AES-256-GCM encrypted backup envelope was copied to clipboard.',
            ),
          ),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _importConfig(AppController app) async {
    final payloadController = TextEditingController();
    final raw = await showAppDialog<String>(
      context: context,
      title: 'Restore backup',
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: CupertinoTextField(
          controller: payloadController,
          placeholder: 'Paste ReplyX JSON backup',
          maxLines: 4,
          style: const TextStyle(fontFamily: 'Inter'),
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(context).pop(payloadController.text),
          child: const Text('Continue'),
        ),
      ],
    );
    payloadController.dispose();
    if (!mounted || raw == null || raw.trim().isEmpty) return;

    final trimmed = raw.trim();
    Map<String, dynamic> envelope;
    try {
      envelope = jsonDecode(trimmed) as Map<String, dynamic>;
    } catch (_) {
      if (mounted) await showError(context, 'Invalid JSON backup payload.');
      return;
    }

    final isEncrypted = envelope['format'] == 'replyx-backup';
    String? passphrase;
    var allowPlaintext = false;

    if (isEncrypted) {
      if (!mounted) return;
      final passController = TextEditingController();
      passphrase = await showAppDialog<String>(
        context: context,
        title: 'Enter backup passphrase',
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: passController,
            placeholder: 'Passphrase',
            obscureText: true,
            autofocus: true,
            style: const TextStyle(fontFamily: 'Inter'),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(context).pop(passController.text),
            child: const Text('Decrypt & restore'),
          ),
        ],
      );
      passController.dispose();
      if (passphrase == null || passphrase.isEmpty) return;
    } else {
      if (!mounted) return;
      final confirmed = await showAppDialog<bool>(
        context: context,
        title: 'Unencrypted legacy backup',
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'This backup is not encrypted (legacy v1 format). Restore it anyway?',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restore unencrypted'),
          ),
        ],
      );
      if (confirmed != true) return;
      allowPlaintext = true;
    }

    try {
      await Native.importConfig(
        trimmed,
        passphrase: passphrase,
        allowPlaintext: allowPlaintext,
      );
      await app.refresh();
    } catch (e) {
      if (mounted) await showError(context, e, title: 'Restore failed');
    }
  }

  Future<void> _exportDiagnostics() async {
    try {
      final data = await Native.exportDiagnostics();
      await Clipboard.setData(
        ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)),
      );
      if (mounted) {
        await showAppDialog<void>(
          context: context,
          title: 'Diagnostics copied',
          content: const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Redacted diagnostics snapshot copied to clipboard.'),
          ),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _showTestSheet() async {
    final numberController = TextEditingController();
    final textController = TextEditingController(text: 'ReplyX test message.');
    var channel = 'sms';
    var sending = false;

    await showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final colors = AppColors.of(sheetContext);
          return FormSheet(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.page,
              14,
              AppSpace.page,
              16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Send a test message',
                      style: AppText.headline.copyWith(color: colors.label),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 32),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: Text(
                        'Cancel',
                        style: AppText.subhead.copyWith(
                          color: colors.secondaryLabel,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                BrandSegmentedControl<String>(
                  groupValue: channel,
                  onValueChanged: (value) {
                    if (value != null) setSheetState(() => channel = value);
                  },
                  labels: const {'sms': 'SMS', 'whatsapp': 'WhatsApp'},
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    border: Border.all(color: colors.border, width: 0.8),
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: CupertinoTextField.borderless(
                          controller: numberController,
                          placeholder: 'Recipient phone number',
                          placeholderStyle: AppText.body.copyWith(
                            color: colors.tertiaryLabel,
                          ),
                          style: AppText.body.copyWith(color: colors.label),
                          keyboardType: TextInputType.phone,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                      Container(height: 0.8, color: colors.separator),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: CupertinoTextField.borderless(
                          controller: textController,
                          placeholder: 'Message',
                          placeholderStyle: AppText.body.copyWith(
                            color: colors.tertiaryLabel,
                          ),
                          style: AppText.body.copyWith(color: colors.label),
                          maxLines: 3,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                PrimaryButton(
                  label: channel == 'whatsapp'
                      ? 'Send test WhatsApp'
                      : 'Send test SMS',
                  busy: sending,
                  onPressed: () async {
                    setSheetState(() => sending = true);
                    try {
                      await Native.testSend(
                        channel: channel,
                        to: numberController.text,
                        text: textController.text,
                      );
                      if (sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                      }
                      if (mounted) {
                        final isBridge =
                            AppScope.of(context).status?.whatsappMode == 'bridge';
                        await showAppDialog<void>(
                          context: context,
                          title: channel == 'whatsapp'
                              ? (isBridge
                                    ? 'Test WhatsApp sent'
                                    : 'WhatsApp test launched')
                              : 'Test SMS submitted',
                          content: Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              channel == 'whatsapp'
                                  ? (isBridge
                                        ? 'Sent silently via your linked WhatsApp session.'
                                        : 'Opened WhatsApp on this phone to send the message.')
                                  : 'SMS handed to your carrier. Delivery confirmation depends on your mobile network.',
                            ),
                          ),
                          actions: [
                            CupertinoDialogAction(
                              isDefaultAction: true,
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('OK'),
                            ),
                          ],
                        );
                      }
                    } catch (e) {
                      setSheetState(() => sending = false);
                      if (sheetContext.mounted) {
                        await showError(
                          sheetContext,
                          e,
                          title: 'Could not send',
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );

    numberController.dispose();
    textController.dispose();
  }
}
