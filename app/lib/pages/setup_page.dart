import 'package:flutter/cupertino.dart';

import '../native.dart';
import '../theme.dart';
import '../widgets.dart';

/// First-run onboarding and enhanced re-openable permission/background checklist.
///
/// Features per-permission Grant buttons, core vs optional (voicemail) grouping,
/// automatic "Open Settings" fallback when Android stops showing the system dialog,
/// and live refresh whenever the user returns from system dialogs or settings.
class SetupPage extends StatefulWidget {
  const SetupPage({
    super.key,
    required this.onFinished,
    this.reviewMode = false,
  });

  final Future<void> Function() onFinished;
  final bool reviewMode;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> with WidgetsBindingObserver {
  SetupStatus? _status;
  bool _finishing = false;
  bool _requestingAll = false;
  String? _requestingOne;
  final Set<String> _triedAndStillDenied = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final status = await Native.setupStatus();
      if (!mounted) return;
      for (final p in status.permissions) {
        if (p.granted) _triedAndStillDenied.remove(p.permission);
      }
      setState(() => _status = status);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _grantAll() async {
    if (_requestingAll) return;
    setState(() => _requestingAll = true);
    try {
      await Native.requestPermissions();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _requestingAll = false);
    }
  }

  Future<void> _grantSingle(PermissionItem item) async {
    if (_requestingOne != null) return;
    if (_triedAndStillDenied.contains(item.permission)) {
      await Native.openSystemPage('app_settings');
      return;
    }
    setState(() => _requestingOne = item.permission);
    try {
      final res = await Native.requestSinglePermission(item.permission);
      final shouldShow = res['shouldShowRationale'] as bool? ?? true;
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await _load();
      final stillDenied =
          _status?.permissions.any(
            (p) => p.permission == item.permission && !p.granted,
          ) ??
          false;
      if (stillDenied && !shouldShow && mounted) {
        setState(() => _triedAndStillDenied.add(item.permission));
      } else if (stillDenied && mounted) {
        // Track attempt so if user taps again after Android blocks the dialog, we offer App Settings.
        setState(() => _triedAndStillDenied.add(item.permission));
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _requestingOne = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final status = _status;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: widget.reviewMode
          ? CupertinoNavigationBar(
              middle: const Text('Permissions & access'),
              backgroundColor: colors.background.withValues(alpha: 0.78),
            )
          : null,
      child: GlassPageBackdrop(
        child: SafeArea(
          child: status == null
              ? const Center(child: CupertinoActivityIndicator())
              : ListView(
                  children: [
                    if (!widget.reviewMode) _welcome(colors),
                    _progressCard(colors, status),
                    _corePermissionsSection(colors, status),
                    _voicemailPermissionsSection(colors, status),
                    _backgroundSection(colors, status),
                    if (status.vendorSteps.isNotEmpty)
                      _vendorSection(colors, status),
                    _finishSection(colors, status),
                    const SizedBox(height: AppSpace.lg),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _welcome(AppColors colors) => Padding(
    padding: const EdgeInsets.fromLTRB(28, 28, 28, 4),
    child: Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.asset(
            'assets/brand/icon_256.png',
            width: 64,
            height: 64,
          ),
        ),
        const SizedBox(height: 12),
        Text('ReplyX', style: AppText.largeTitle.copyWith(color: colors.label)),
        const SizedBox(height: 4),
        Text(
          'Auto-reply SMS & voicemail for missed calls.',
          textAlign: TextAlign.center,
          style: AppText.callout.copyWith(color: colors.secondaryLabel),
        ),
      ],
    ),
  );

  Widget _progressCard(AppColors colors, SetupStatus status) {
    final total = status.permissions.length + 2; // + battery + exact alarms
    final done =
        status.grantedCount +
        (status.batteryUnrestricted ? 1 : 0) +
        (status.exactAlarms ? 1 : 0);
    final fraction = total == 0 ? 1.0 : (done / total).clamp(0.0, 1.0);
    final readyLabel = status.ready
        ? 'All required access granted — ready to run'
        : '${status.coreGrantedCount} of ${status.coreTotalCount} core permissions granted';

    return InsetSection(
      margin: const EdgeInsetsDirectional.fromSTEB(
        AppSpace.page,
        AppSpace.section,
        AppSpace.page,
        0,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      readyLabel,
                      style: AppText.subhead.copyWith(
                        color: status.ready ? colors.success : colors.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '$done/$total',
                    style: AppText.caption.copyWith(
                      color: colors.secondaryLabel,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 6,
                  width: double.infinity,
                  color: colors.fill,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: fraction,
                    child: Container(
                      color: status.ready ? colors.success : colors.tint,
                    ),
                  ),
                ),
              ),
              if (!status.allPermissionsGranted) ...[
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'Grant all missing permissions',
                  busy: _requestingAll,
                  onPressed: _grantAll,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _corePermissionsSection(AppColors colors, SetupStatus status) {
    final core = status.permissions.where((p) => !p.optional).toList();
    return InsetSection(
      header: 'Required for Auto-Reply',
      footer:
          'Tap Grant next to any permission. If Android hides the popup after previous denials, the button switches to Settings.',
      children: [for (final p in core) _permissionTile(colors, p)],
    );
  }

  Widget _voicemailPermissionsSection(AppColors colors, SetupStatus status) {
    final optional = status.permissions.where((p) => p.optional).toList();
    if (optional.isEmpty) return const SizedBox.shrink();
    return InsetSection(
      header: 'Optional — Voicemail',
      footer:
          'Only needed if you use Voicemail auto-answer or record your own custom voice greeting.',
      children: [for (final p in optional) _permissionTile(colors, p)],
    );
  }

  Widget _permissionTile(AppColors colors, PermissionItem p) {
    final busy = _requestingOne == p.permission;
    final useSettings = _triedAndStillDenied.contains(p.permission);

    return InsetTile(
      title: p.label,
      subtitle: p.why,
      leading: GlyphBadge(
        icon: p.granted
            ? CupertinoIcons.checkmark_circle_fill
            : CupertinoIcons.circle,
        color: p.granted ? colors.success : colors.warning,
      ),
      trailing: p.granted
          ? Text(
              'Granted',
              style: AppText.caption.copyWith(
                color: colors.success,
                fontWeight: FontWeight.w600,
              ),
            )
          : busy
          ? const CupertinoActivityIndicator(radius: 8)
          : CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 30),
              color: useSettings ? colors.warning : colors.tint,
              borderRadius: BorderRadius.circular(AppRadius.chip),
              onPressed: () => _grantSingle(p),
              child: Text(
                useSettings ? 'Settings' : 'Grant',
                style: AppText.caption.copyWith(
                  color: useSettings ? CupertinoColors.black : colors.onTint,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
    );
  }

  Widget _backgroundSection(
    AppColors colors,
    SetupStatus status,
  ) => InsetSection(
    header: 'Background & battery reliability',
    footer:
        'Unrestricted battery keeps call detection fast while consuming minimal power (event-driven, zero polling).',
    children: [
      InsetTile(
        title: 'Unrestricted battery use',
        subtitle: status.batteryUnrestricted
            ? 'Granted — reliable background detection'
            : 'Recommended — stops Android from pausing call watching',
        leading: GlyphBadge(
          icon: status.batteryUnrestricted
              ? CupertinoIcons.checkmark_circle_fill
              : CupertinoIcons.bolt_fill,
          color: status.batteryUnrestricted ? colors.success : colors.warning,
        ),
        showChevron: !status.batteryUnrestricted,
        onTap: status.batteryUnrestricted
            ? null
            : () => Native.openSystemPage('battery'),
      ),
      InsetTile(
        title: 'Exact alarms',
        subtitle: status.exactAlarms
            ? 'Granted'
            : 'Recommended — avoids delays on scheduled replies',
        leading: GlyphBadge(
          icon: status.exactAlarms
              ? CupertinoIcons.checkmark_circle_fill
              : CupertinoIcons.alarm_fill,
          color: status.exactAlarms ? colors.success : colors.warning,
        ),
        showChevron: !status.exactAlarms,
        onTap: status.exactAlarms
            ? null
            : () => Native.openSystemPage('exact_alarms'),
      ),
    ],
  );

  Widget _vendorSection(AppColors colors, SetupStatus status) => InsetSection(
    header: '${status.manufacturer} background settings',
    footer:
        'These OEM settings control whether background receivers stay active on '
        '${status.model}.',
    children: status.vendorSteps
        .map(
          (step) => InsetTile(
            title: step.title,
            subtitle: step.detail,
            leading: GlyphBadge(
              icon: step.manualOnly
                  ? CupertinoIcons.hand_point_right_fill
                  : CupertinoIcons.arrow_up_right_square_fill,
              color: colors.warning,
            ),
            showChevron: !step.manualOnly,
            onTap: step.manualOnly
                ? null
                : () => Native.openSystemPage(step.key),
          ),
        )
        .toList(),
  );

  Widget _finishSection(AppColors colors, SetupStatus status) {
    if (widget.reviewMode) {
      return InsetSection(
        footer:
            '${status.manufacturer} ${status.model} · Android '
            '${status.androidVersion}.',
        children: [
          InsetTile(
            title: 'Open Android app info',
            subtitle: 'Manually toggle any permission or battery option',
            titleColor: colors.tint,
            showChevron: true,
            onTap: () => Native.openSystemPage('app_settings'),
          ),
        ],
      );
    }

    final ready = status.ready;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 24, AppSpace.page, 0),
      child: PrimaryButton(
        label: ready ? 'Start watching for calls' : 'Complete required setup',
        busy: _finishing,
        onPressed: ready ? _finish : null,
      ),
    );
  }

  Future<void> _finish() async {
    setState(() => _finishing = true);
    try {
      await Native.completeSetup();
      await widget.onFinished();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }
}
