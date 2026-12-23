import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../features/tutorial/tutorial_models.dart';
import '../features/tutorial/tutorial_overlay.dart';
import '../features/tutorial/tutorial_target_registry.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'legal_page.dart';

/// First-run onboarding and enhanced re-openable permission/background checklist.
///
/// Features per-permission Grant buttons, a single required list,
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
  String? _requestingPermission;
  String _selectedMode = 'sms';
  final Set<String> _triedAndStillDenied = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Native.permissionChangeTick.addListener(_load);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    Native.permissionChangeTick.removeListener(_load);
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

  Future<void> _requestSinglePermission(PermissionItem item) async {
    if (_requestingPermission != null) return;
    HapticFeedback.selectionClick();
    if (_triedAndStillDenied.contains(item.permission)) {
      await Native.openSystemPage('app_settings');
      return;
    }
    setState(() => _requestingPermission = item.permission);
    try {
      await Native.requestPermissions(permission: item.permission);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await _load();
      final stillDenied =
          _status?.permissions.any(
            (p) => p.permission == item.permission && !p.granted,
          ) ??
          false;
      if (stillDenied && mounted) {
        setState(() => _triedAndStillDenied.add(item.permission));
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _requestingPermission = null);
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
              backgroundColor: colors.background,
            )
          : null,
      child: GlassPageBackdrop(
        child: SafeArea(
          child: status == null
              ? const Center(child: CupertinoActivityIndicator())
              : ListView(
                  children: [
                    if (!widget.reviewMode) ...[
                      _welcome(colors),
                      _communicationChoice(colors),
                    ],
                    _permissionsSection(colors, status),
                    _privacyDisclosureSection(colors),
                    _backgroundSection(colors, status),
                    if (!widget.reviewMode && _selectedMode == 'device')
                      _optionalAccessibilitySection(colors, status),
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

  Widget _welcome(AppColors colors) {
    final tutorial = TutorialScope.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 32, 28, 8),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset(
              'assets/brand/icon_256.png',
              width: 68,
              height: 68,
            ),
          ),
          const SizedBox(height: AppSpace.page),
          Text(
            'ReplyX',
            style: AppText.largeTitle.copyWith(color: colors.label),
          ),
          const SizedBox(height: 6),
          Text(
            'Automatic SMS replies for missed calls.',
            textAlign: TextAlign.center,
            style: AppText.callout.copyWith(color: colors.secondaryLabel),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            'Grant phone, call log, and SMS access to continue.',
            textAlign: TextAlign.center,
            style: AppText.footnote.copyWith(color: colors.tertiaryLabel),
          ),
          if (tutorial != null) ...[
            const SizedBox(height: 12),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: colors.fill,
              borderRadius: BorderRadius.circular(AppRadius.control),
              onPressed: tutorial.showWelcome,
              child: Text(
                'Try interactive walkthrough',
                style: AppText.footnote.copyWith(
                  color: colors.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _communicationChoice(AppColors colors) => InsetSection(
    header: 'Reply channel',
    footer: switch (_selectedMode) {
      'bridge' =>
        'Uses the recommended WhatsApp Server Bridge without Android Accessibility. Pair anytime after setup.',
      'device' =>
        'Optional: enabling Android Accessibility may cause Google Pay and banking apps to block transactions.',
      _ =>
        'Native SMS works immediately with zero Accessibility permissions and full Google Pay compatibility.',
    },
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.page,
          12,
          AppSpace.page,
          12,
        ),
        child: BrandSegmentedControl<String>(
          groupValue: _selectedMode,
          onValueChanged: (v) {
            if (v != null) setState(() => _selectedMode = v);
          },
          labels: const {
            'sms': 'SMS only',
            'bridge': 'SMS + Bridge',
            'device': 'On-screen',
          },
        ),
      ),
    ],
  );

  Widget _optionalAccessibilitySection(
    AppColors colors,
    SetupStatus status,
  ) => InsetSection(
    header: 'Optional Accessibility access',
    footer:
        'Only required if you choose on-screen WhatsApp automation. Skipping does not affect SMS or Server Bridge.',
    children: [
      InsetTile(
        title: 'Accessibility service',
        subtitle: status.accessibilityEnabled
            ? 'Enabled — may restrict Google Pay / banking apps'
            : 'Optional — tap to configure in Android Accessibility settings',
        leading: GlyphBadge(
          icon: status.accessibilityEnabled
              ? CupertinoIcons.checkmark_alt
              : CupertinoIcons.hand_draw,
          color: status.accessibilityEnabled ? colors.warning : colors.tint,
        ),
        showChevron: true,
        onTap: () => Native.openSystemPage('accessibility'),
      ),
    ],
  );

  Widget _permissionsSection(AppColors colors, SetupStatus status) =>
      InsetSection(
        header: 'Permissions',
        footer: status.allPermissionsGranted
            ? null
            : 'Required to detect missed calls and send SMS automatically.',
        children: [
          ...status.permissions.map(
            (p) => InsetTile(
              title: p.label,
              subtitle: p.why,
              leading: _PermissionStatusToggle(
                permission: p,
                colors: colors,
                busy: _requestingPermission == p.permission,
                onTap: p.granted ? null : () => _requestSinglePermission(p),
              ),
            ),
          ),
          if (!status.allPermissionsGranted)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Text(
                'Grant missing permissions',
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(
                  color: colors.tint,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      );

  Widget _privacyDisclosureSection(AppColors colors) => InsetSection(
    header: 'Data access & privacy',
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.page,
          vertical: 12,
        ),
        child: Text(
          'ReplyX reads phone state, call log, and contacts locally to detect '
          'missed calls, show caller names, and send SMS replies when you are '
          'unavailable. In SMS-only mode this data stays on your device. You '
          'can revoke access or clear saved history anytime in Settings.',
          style: AppText.footnote.copyWith(
            color: colors.secondaryLabel,
            height: 1.38,
          ),
        ),
      ),
      InsetTile(
        title: 'Read privacy policy',
        subtitle: 'Storage, optional WhatsApp transports & deletion',
        leading: const GlyphBadge(icon: CupertinoIcons.hand_raised_fill),
        showChevron: true,
        onTap: () => Navigator.of(context).push(
          CupertinoPageRoute<void>(builder: (_) => const PrivacyPolicyPage()),
        ),
      ),
    ],
  );

  Widget _backgroundSection(
    AppColors colors,
    SetupStatus status,
  ) => TutorialTarget(
    id: TutorialTargetId.permissionsBackgroundSection,
    child: InsetSection(
      header: 'Background execution',
      footer:
          'Needed so delayed replies and daily summaries run reliably while the device is locked.',
      children: [
        InsetTile(
          title: 'Unrestricted battery use',
          subtitle: status.batteryUnrestricted
              ? 'Granted'
              : 'Required — prevents Android from stopping the call watcher',
          leading: GlyphBadge(
            icon: status.batteryUnrestricted
                ? CupertinoIcons.checkmark_alt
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
              : 'Recommended — avoids system delays on scheduled replies',
          leading: GlyphBadge(
            icon: status.exactAlarms
                ? CupertinoIcons.checkmark_alt
                : CupertinoIcons.alarm_fill,
            color: status.exactAlarms ? colors.success : colors.warning,
          ),
          showChevron: !status.exactAlarms,
          onTap: status.exactAlarms
              ? null
              : () => Native.openSystemPage('exact_alarms'),
        ),
      ],
    ),
  );

  Widget _vendorSection(AppColors colors, SetupStatus status) => InsetSection(
    header: '${status.manufacturer} extra steps',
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
            title: 'Open Android app settings',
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
        label: ready ? 'Get started' : 'Turn on required permissions',
        busy: _finishing,
        onPressed: ready ? _finish : null,
      ),
    );
  }

  Future<void> _finish() async {
    setState(() => _finishing = true);
    try {
      await Native.completeSetup(selectedMode: _selectedMode);
      await widget.onFinished();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }
}

class _PermissionStatusToggle extends StatelessWidget {
  const _PermissionStatusToggle({
    required this.permission,
    required this.colors,
    required this.busy,
    this.onTap,
  });

  final PermissionItem permission;
  final AppColors colors;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badge = busy
        ? const CupertinoActivityIndicator(radius: 9)
        : GlyphBadge(
            icon: permission.granted
                ? CupertinoIcons.checkmark_alt
                : CupertinoIcons.circle,
            color: permission.granted ? colors.success : colors.secondaryLabel,
          );

    return Semantics(
      button: !permission.granted,
      label: permission.granted
          ? '${permission.label} granted'
          : 'Grant ${permission.label} permission',
      child: GestureDetector(
        key: ValueKey('permission_circle_${permission.permission}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(width: 36, height: 36, child: Center(child: badge)),
      ),
    );
  }
}
