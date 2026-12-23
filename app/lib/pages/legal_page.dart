import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../theme.dart';
import '../widgets.dart';

/// In-app Privacy Policy & Data Handling screen describing ReplyX's actual
/// on-device storage, permissions, optional WhatsApp transports, retention,
/// and user deletion controls.
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Privacy policy'),
        backgroundColor: colors.background.withValues(alpha: 0.78),
      ),
      child: GlassPageBackdrop(
        child: SafeArea(
          child: ListView(
            children: [
              InsetSection(
                margin: const EdgeInsets.fromLTRB(
                  AppSpace.page,
                  AppSpace.sm,
                  AppSpace.page,
                  0,
                ),
                header: 'Summary',
                children: [
                  _ProseBlock(
                    colors: colors,
                    text:
                        'ReplyX is built local-first. It has no user accounts, '
                        'no advertising SDKs, no Firebase, and no analytics or '
                        'crash-reporting telemetry. In standard SMS-only mode, '
                        'call logs, contacts, and reply messages never leave '
                        'your device.',
                  ),
                ],
              ),
              InsetSection(
                header: 'Data stored on your device',
                children: [
                  _ProseBlock(
                    colors: colors,
                    text:
                        'Automation rules, reply templates, allow/block lists, '
                        'settings, missed-call logs, SMS dispatch status, and '
                        'up to 500 bounded diagnostic health events are stored '
                        'locally in autoreply.db inside app-private storage.',
                  ),
                  _ProseBlock(
                    colors: colors,
                    text:
                        'Android cloud backup and device-to-device transfer are '
                        'disabled (allowBackup=false). Optional configuration '
                        'exports are encrypted locally with AES-256-GCM before '
                        'copying to clipboard and exclude session credentials.',
                  ),
                ],
              ),
              InsetSection(
                header: 'Permissions & why they are used',
                children: [
                  _PermissionNote(
                    colors: colors,
                    title: 'Phone state',
                    detail:
                        'Detects ringing, answered, and idle call transitions '
                        'and identifies the active SIM card.',
                  ),
                  _PermissionNote(
                    colors: colors,
                    title: 'Call log',
                    detail:
                        'Confirms missed versus answered/rejected calls, reads '
                        'the caller number, and cancels pending replies if you '
                        'call back first.',
                  ),
                  _PermissionNote(
                    colors: colors,
                    title: 'Contacts',
                    detail:
                        'Resolves caller display names and evaluates known / '
                        'unknown caller automation rules on device.',
                  ),
                  _PermissionNote(
                    colors: colors,
                    title: 'Send SMS',
                    detail:
                        'Sends your configured SMS replies silently through '
                        'your carrier SIM. Standard carrier SMS rates apply.',
                  ),
                  _PermissionNote(
                    colors: colors,
                    title: 'Answer / end calls (optional)',
                    detail:
                        'Used only when you enable scheduled auto-reject to '
                        'end incoming calls before replying.',
                  ),
                  _PermissionNote(
                    colors: colors,
                    title: 'Notifications',
                    detail:
                        'Shows the quiet background watcher status, delivery '
                        'failures, and optional daily summary. Enable "Hide '
                        'details on lock screen" to mask names and previews.',
                  ),
                  _PermissionNote(
                    colors: colors,
                    title: 'Calendar & Bluetooth (optional)',
                    detail:
                        'Used only by calendar-busy and Bluetooth-connected '
                        'automation modes when you configure them.',
                  ),
                  _PermissionNote(
                    colors: colors,
                    title: 'Accessibility service (optional)',
                    detail:
                        'Disabled by default and not required for SMS or '
                        'WhatsApp Server Bridge. Used solely when you opt into '
                        'on-screen WhatsApp automation.',
                  ),
                ],
              ),
              InsetSection(
                header: 'Optional WhatsApp transports',
                children: [
                  _ProseBlock(
                    colors: colors,
                    text:
                        'ReplyX does not send data to external servers unless '
                        'you explicitly link WhatsApp:',
                  ),
                  _ProseBlock(
                    colors: colors,
                    text:
                        '• Server Bridge: pairing sessions and outbound '
                        'WhatsApp message payloads transit your configured '
                        'HTTPS bridge (ctm.ubermensch.cc by default).\n'
                        '• On-device Linked Device: connects directly from your '
                        'phone to WhatsApp servers using your paired session.',
                  ),
                ],
              ),
              InsetSection(
                header: 'Retention, control & deletion',
                footer:
                    'You can revoke any permission at any time in Android '
                    'Settings › Apps › ReplyX › Permissions.',
                children: [
                  _ProseBlock(
                    colors: colors,
                    text:
                        'Call and reply history is automatically pruned after '
                        '90 days by default (adjustable in Settings › Advanced '
                        '› Keep call history to 7, 30, 90, 365 days, or '
                        'Forever).',
                  ),
                  _ProseBlock(
                    colors: colors,
                    text:
                        'Delete all history immediately from Log › Clear. '
                        'Unlink WhatsApp from Settings › Communication to '
                        'remove session credentials. Uninstall ReplyX to delete '
                        'all local databases and settings.',
                  ),
                ],
              ),
              InsetSection(
                header: 'Security & diagnostics',
                children: [
                  _ProseBlock(
                    colors: colors,
                    text:
                        'Diagnostics copied from Settings redact phone numbers. '
                        'Cleartext HTTP traffic is blocked in release builds '
                        'and network trust is limited to system certificate '
                        'authorities.',
                  ),
                ],
              ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
            ],
          ),
        ),
      ),
    );
  }
}

/// In-app Open-Source Licenses & Attribution screen combining bundled native
/// libraries, font/brand attributions, and Flutter's dynamic LicenseRegistry.
class OpenSourceLicensesPage extends StatefulWidget {
  const OpenSourceLicensesPage({super.key});

  @override
  State<OpenSourceLicensesPage> createState() => _OpenSourceLicensesPageState();
}

class _OpenSourceLicensesPageState extends State<OpenSourceLicensesPage> {
  late final Future<List<_LicensePackage>> _packagesFuture = _loadPackages();

  static const _bundledEntries = <_LicenseEntryInfo>[
    _LicenseEntryInfo(
      name: 'libphonenumber (com.googlecode.libphonenumber)',
      license: 'Apache License 2.0',
      detail: 'International phone number parsing and E.164 normalization.',
    ),
    _LicenseEntryInfo(
      name: 'whatsmeow / wanative.aar',
      license: 'Mozilla Public License 2.0',
      detail: 'Optional on-device WhatsApp Linked Device protocol library.',
    ),
    _LicenseEntryInfo(
      name: 'Inter Typeface',
      license: 'SIL Open Font License 1.1',
      detail: 'Bundled UI typography (Regular, Medium, SemiBold, Bold).',
    ),
    _LicenseEntryInfo(
      name: 'Qiyas CC',
      license: 'Upstream attribution',
      detail: 'Core design and heritage inspiration credited by ReplyX.',
    ),
  ];

  static Future<List<_LicensePackage>> _loadPackages() async {
    final byPackage = <String, List<String>>{};
    await for (final entry in LicenseRegistry.licenses) {
      final text = entry.paragraphs.map((p) => p.text).join('\n\n').trim();
      if (text.isEmpty) continue;
      for (final pkg in entry.packages) {
        byPackage.putIfAbsent(pkg, () => <String>[]).add(text);
      }
    }
    final list =
        byPackage.entries
            .map((e) => _LicensePackage(name: e.key, texts: e.value))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return list;
  }

  void _showLicenseText(String title, String body) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => _LicenseDetailPage(title: title, body: body),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Open-source licenses'),
        backgroundColor: colors.background.withValues(alpha: 0.78),
      ),
      child: GlassPageBackdrop(
        child: SafeArea(
          child: ListView(
            children: [
              InsetSection(
                margin: const EdgeInsets.fromLTRB(
                  AppSpace.page,
                  AppSpace.sm,
                  AppSpace.page,
                  0,
                ),
                header: 'Native, fonts & attribution',
                children: [
                  for (final entry in _bundledEntries)
                    InsetTile(
                      title: entry.name,
                      subtitle: '${entry.license} · ${entry.detail}',
                    ),
                ],
              ),
              FutureBuilder<List<_LicensePackage>>(
                future: _packagesFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return InsetSection(
                      header: 'Flutter & Dart packages',
                      children: const [
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(child: CupertinoActivityIndicator()),
                        ),
                      ],
                    );
                  }
                  final packages = snapshot.data ?? const [];
                  if (packages.isEmpty) {
                    return InsetSection(
                      header: 'Flutter & Dart packages',
                      children: [
                        _ProseBlock(
                          colors: colors,
                          text: 'No registered Dart package licenses found.',
                        ),
                      ],
                    );
                  }
                  return InsetSection(
                    header: 'Flutter & Dart packages (${packages.length})',
                    children: [
                      for (final pkg in packages)
                        InsetTile(
                          title: pkg.name,
                          subtitle:
                              '${pkg.texts.length} license notice'
                              '${pkg.texts.length == 1 ? '' : 's'}',
                          showChevron: true,
                          onTap: () => _showLicenseText(
                            pkg.name,
                            pkg.texts.join('\n\n──────────\n\n'),
                          ),
                        ),
                    ],
                  );
                },
              ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _LicenseDetailPage extends StatelessWidget {
  const _LicenseDetailPage({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: Text(title),
        backgroundColor: colors.background.withValues(alpha: 0.78),
      ),
      child: GlassPageBackdrop(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.page),
            child: GlassContainer(
              padding: const EdgeInsets.all(AppSpace.page),
              child: Text(
                body,
                style: AppText.footnote.copyWith(
                  color: colors.label,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProseBlock extends StatelessWidget {
  const _ProseBlock({required this.colors, required this.text});

  final AppColors colors;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.page,
      vertical: 12,
    ),
    child: Text(
      text,
      style: AppText.footnote.copyWith(color: colors.label, height: 1.42),
    ),
  );
}

class _PermissionNote extends StatelessWidget {
  const _PermissionNote({
    required this.colors,
    required this.title,
    required this.detail,
  });

  final AppColors colors;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.page,
      vertical: 11,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppText.subhead.copyWith(
            color: colors.label,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          detail,
          style: AppText.footnote.copyWith(
            color: colors.secondaryLabel,
            height: 1.38,
          ),
        ),
      ],
    ),
  );
}

class _LicenseEntryInfo {
  const _LicenseEntryInfo({
    required this.name,
    required this.license,
    required this.detail,
  });

  final String name;
  final String license;
  final String detail;
}

class _LicensePackage {
  const _LicensePackage({required this.name, required this.texts});

  final String name;
  final List<String> texts;
}
