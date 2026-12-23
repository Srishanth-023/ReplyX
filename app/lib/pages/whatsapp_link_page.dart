import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../features/tutorial/tutorial_feature_sheet.dart';
import '../features/tutorial/tutorial_models.dart';
import '../features/tutorial/tutorial_target_registry.dart';
import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';

/// Configures WhatsApp delivery:
/// - `local`: on-device Linked Devices client (whatsmeow) — no external server, works when locked.
/// - `device`: on-screen Accessibility tap — requires unlocked screen & no WhatsApp lock.
/// - `bridge`: preserved optional remote bridge server.
class WhatsAppLinkPage extends StatefulWidget {
  const WhatsAppLinkPage({super.key});

  @override
  State<WhatsAppLinkPage> createState() => _WhatsAppLinkPageState();
}

class _WhatsAppLinkPageState extends State<WhatsAppLinkPage>
    with WidgetsBindingObserver {
  final TextEditingController _inviteController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _localPhoneController = TextEditingController();

  // Remote bridge state
  PairingSession? _session;
  String? _pairingCode;
  String _sessionState = 'none';

  // On-device Linked Devices state
  String? _localPairingCode;
  bool _localLinked = false;
  bool _localConnected = false;
  String _localState = 'none';
  String _localJid = '';
  String _localError = '';

  Timer? _poll;
  bool? _pollLocal;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      maybeShowContextualFeatureTip(
        context: context,
        featureKey: 'communication',
        title: 'WhatsApp delivery & payment safety',
        summary:
            'Choose between On-device Linked Devices or WhatsApp Server Bridge without Android Accessibility.',
        highlights: const [
          'On-screen Accessibility mode is strictly optional and may restrict Google Pay / banking apps',
          'Native SMS always operates independently even if WhatsApp is unlinked',
        ],
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final local = _pollLocal;
    if (local == null) return;
    if (state == AppLifecycleState.resumed) {
      if (_poll == null || !_poll!.isActive) {
        _poll = Timer.periodic(
          const Duration(seconds: 2),
          (_) => local ? _refreshLocal() : _refreshBridge(),
        );
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _poll?.cancel();
      _poll = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _poll = null;
    _inviteController.dispose();
    _phoneController.dispose();
    _localPhoneController.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    await Future.wait([_refreshLocal(), _refreshBridge()]);
  }

  Future<void> _refreshLocal() async {
    try {
      final json = await Native.localWaStatus();
      if (!mounted) return;
      final linked = json['linked'] as bool? ?? false;
      final connected = json['connected'] as bool? ?? false;
      final state = json['status'] as String? ?? 'none';
      setState(() {
        _localLinked = linked;
        _localConnected = connected;
        _localState = state;
        _localJid = json['jid'] as String? ?? '';
        _localError = json['lastError'] as String? ?? '';
        if (linked) {
          _localPairingCode = null;
        }
      });
      if (linked && connected) {
        _poll?.cancel();
        _poll = null;
        _pollLocal = null;
        if (mounted) await AppScope.of(context).refresh();
      }
    } catch (_) {
      // Safe fallback when native client has not initialized yet.
    }
  }

  Future<void> _refreshBridge() async {
    try {
      final json = await Native.bridgeSessionStatus();
      if (!mounted) return;
      setState(() => _sessionState = json['status'] as String? ?? 'none');
      if (_sessionState == 'connected') {
        _poll?.cancel();
        _poll = null;
        _pollLocal = null;
        if (mounted) await AppScope.of(context).refresh();
      }
    } catch (_) {
      // Offline is normal when bridge mode is unused.
    }
  }

  void _startPolling({required bool local}) {
    _poll?.cancel();
    _pollLocal = local;
    _poll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => local ? _refreshLocal() : _refreshBridge(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final status = app.status;
    final colors = AppColors.of(context);

    final mode = switch (status?.whatsappMode) {
      'bridge' => 'bridge',
      'device' => 'device',
      _ => 'local',
    };

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('WhatsApp'),
        backgroundColor: colors.background.withValues(alpha: 0.78),
      ),
      child: GlassPageBackdrop(
        child: SafeArea(
          child: status == null
              ? const Center(child: CupertinoActivityIndicator())
              : ListView(
                  children: [
                    InsetSection(
                      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      header: 'How to send',
                      footer: switch (mode) {
                        'bridge' =>
                          'Server bridge (Recommended for Google Pay & banking compatibility): sends via your linked server in the background without Android Accessibility.',
                        'local' =>
                          'Direct Linked Devices: connects directly from this phone via embedded WhatsApp Web multi-device protocol with no Accessibility or external server.',
                        _ =>
                          'Optional On-screen automation: uses Android Accessibility to tap Send inside WhatsApp. Enabling Accessibility may cause Google Pay and banking apps to block transactions.',
                      },
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          child: TutorialTarget(
                            id: TutorialTargetId.whatsappModeSegment,
                            child: BrandSegmentedControl<String>(
                              groupValue: mode,
                              onValueChanged: (value) {
                                if (value != null &&
                                    value != status.whatsappMode) {
                                  app.set('whatsapp_mode', value);
                                }
                              },
                              labels: const {
                                'local': 'On-device',
                                'device': 'On-screen',
                                'bridge': 'Bridge',
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (mode == 'local')
                      ..._localMode(status, colors)
                    else if (mode == 'bridge')
                      ..._bridgeMode(status, colors)
                    else
                      ..._deviceMode(status, colors),
                  ],
                ),
        ),
      ),
    );
  }

  // ---- on-device Linked Devices mode (whatsmeow) -----------------------------------

  List<Widget> _localMode(AppStatus status, AppColors colors) {
    if (_localLinked || status.localWaLinked) {
      return _localConnectedStep(colors);
    }
    if (_localPairingCode != null) {
      return [_localCodeStep(colors)];
    }
    return [_localPhoneStep(status, colors)];
  }

  Widget _localPhoneStep(AppStatus status, AppColors colors) => Column(
    children: [
      _hero(
        colors,
        icon: CupertinoIcons.lock_shield_fill,
        title: 'Connect WhatsApp',
        message: 'Link once. After that, replies send by themselves.',
      ),
      InsetSection(
        footer:
            'Your WhatsApp number, with country code (e.g. +${status.countryCode} …).',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: CupertinoTextField.borderless(
              controller: _localPhoneController,
              placeholder: '+${status.countryCode} …',
              keyboardType: TextInputType.phone,
              padding: const EdgeInsets.symmetric(vertical: 14),
              style: AppText.body.copyWith(color: colors.label),
            ),
          ),
        ],
      ),
      if (_localError.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Text(
            _localError,
            textAlign: TextAlign.center,
            style: AppText.footnote.copyWith(color: colors.danger),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        child: PrimaryButton(
          label: 'Get pairing code',
          busy: _busy,
          onPressed: () => _run(() async {
            final phone = _localPhoneController.text.trim();
            final code = await Native.localWaStartPairing(phone);
            if (!mounted) return;
            if (code == null || code.isEmpty) {
              await showError(
                context,
                'Could not get a pairing code from WhatsApp.',
              );
              return;
            }
            setState(() {
              _localPairingCode = code;
              _localState = 'pairing';
              _localError = '';
            });
            _startPolling(local: true);
          }),
        ),
      ),
    ],
  );

  Widget _localCodeStep(AppColors colors) {
    final code = _localPairingCode;

    return Column(
      children: [
        _hero(
          colors,
          icon: CupertinoIcons.number_square_fill,
          title: 'Enter this in WhatsApp',
          message: null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: code == null
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: CupertinoActivityIndicator(),
                )
              : Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final char in code.split(''))
                      Container(
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 46,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.fill,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(
                            char,
                            style: AppText.title.copyWith(
                              color: colors.label,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        InsetSection(
          header: 'How',
          children: const [
            _Step(number: 1, text: 'Open WhatsApp on this phone'),
            _Step(number: 2, text: 'Go to Settings › Linked devices'),
            _Step(
              number: 3,
              text: 'Tap Link a device, then Link with phone number instead',
            ),
            _Step(number: 4, text: 'Type the code above'),
          ],
        ),
        InsetSection(
          footer:
              'Waiting for WhatsApp to confirm. This page updates automatically.',
          children: [
            InsetTile(
              title: switch (_localState) {
                'connecting' => 'Finishing encrypted handshake…',
                'logged_out' => 'Session ended — tap Start over',
                _ => 'Waiting for the code to be entered',
              },
              leading: StatusDot(
                color: _localState == 'logged_out'
                    ? colors.danger
                    : colors.warning,
                pulsing: _localState != 'logged_out',
                size: 11,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: CupertinoButton(
            onPressed: () {
              _poll?.cancel();
              setState(() {
                _localPairingCode = null;
                _localState = 'none';
              });
            },
            child: const Text('Start over'),
          ),
        ),
      ],
    );
  }

  List<Widget> _localConnectedStep(AppColors colors) {
    final accountLabel = _localJid.isEmpty
        ? 'Linked'
        : '+${_localJid.split(RegExp(r'[:@]')).first}';

    return [
      _hero(
        colors,
        icon: CupertinoIcons.checkmark_seal_fill,
        title: 'WhatsApp is connected',
        message: 'Replies send by themselves, even when your phone is locked.',
        iconColor: colors.success,
      ),
      InsetSection(
        children: [
          InsetTile(
            title: accountLabel,
            subtitle: _localConnected ? 'Connected' : 'Ready',
            leading: StatusDot(
              color: _localConnected ? colors.success : colors.tint,
              size: 11,
            ),
          ),
          if (!_localConnected)
            InsetTile(
              title: 'Test connection now',
              titleColor: colors.tint,
              onTap: () => _run(() async {
                await Native.localWaReconnect();
                await _refreshLocal();
              }),
            ),
        ],
      ),
      InsetSection(
        footer: 'You can connect again any time.',
        children: [
          InsetTile(
            title: 'Unlink WhatsApp',
            titleColor: colors.danger,
            onTap: () => _run(() async {
              final updated = await Native.localWaLogout();
              if (!mounted) return;
              AppScope.of(context).adopt(updated);
              setState(() {
                _localLinked = false;
                _localConnected = false;
                _localPairingCode = null;
                _localState = 'none';
                _localJid = '';
              });
            }),
          ),
        ],
      ),
    ];
  }

  // ---- on-screen Accessibility mode ------------------------------------------------

  List<Widget> _deviceMode(AppStatus status, AppColors colors) => [
    InsetSection(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      header: 'Optional on-screen automation',
      footer:
          'Pausing replies inside ReplyX does not hide an enabled Accessibility Service from banking apps. Turn off Accessibility below whenever using Google Pay or UPI.',
      children: [
        InsetTile(
          title: 'WhatsApp installed',
          leading: GlyphBadge(
            icon: CupertinoIcons.chat_bubble_fill,
            color: status.whatsappInstalled ? colors.success : colors.danger,
          ),
          value: status.whatsappInstalled ? 'Yes' : 'No',
        ),
        InsetTile(
          title: 'Accessibility service',
          subtitle: status.accessibilityEnabled
              ? 'Active — may cause Google Pay / banking apps to block transactions'
              : 'Off — payment and banking apps are unaffected',
          leading: GlyphBadge(
            icon: CupertinoIcons.hand_draw_fill,
            color: status.accessibilityEnabled
                ? colors.warning
                : colors.secondaryLabel,
          ),
          value: status.accessibilityEnabled ? 'On' : 'Off',
          showChevron: true,
          onTap: () => Native.openSystemPage('accessibility'),
        ),
        if (status.accessibilityEnabled)
          InsetTile(
            title: 'Turn off Accessibility service',
            subtitle: 'Immediately disables ReplyX Accessibility via Android',
            titleColor: colors.danger,
            onTap: () => _run(() async {
              final res = await Native.disableAccessibility();
              if (!mounted) return;
              if (res.status != null) {
                AppScope.of(context).adopt(res.status!);
              } else {
                await AppScope.of(context).refresh();
              }
              if (!res.disabled && mounted) {
                await Native.openSystemPage('accessibility');
              }
            }),
          ),
      ],
    ),
  ];

  // ---- preserved remote bridge mode ------------------------------------------------

  List<Widget> _bridgeMode(AppStatus status, AppColors colors) {
    final registered = status.settings['bridge_token']?.isNotEmpty ?? false;

    if (!registered) return [_inviteStep(status, colors)];
    if (_sessionState == 'connected') return _connectedStep(status, colors);
    if (_session != null) return [_codeStep(colors)];
    return [_phoneStep(status, colors)];
  }

  Future<bool> _ensureBridgeConsent(AppController app, AppStatus status) async {
    if (status.bridgeConsentAccepted) return true;
    final accepted = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('Server Bridge disclosure'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'The Baileys Server Bridge links your WhatsApp session through your '
            'configured server so replies work without Android Accessibility. '
            'This is an unofficial WhatsApp integration and may experience '
            'disconnects or account limits.\n\nOnly link an account you own and trust.',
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
            child: const Text('Agree & continue'),
          ),
        ],
      ),
    );
    if (accepted == true) {
      await app.set('bridge_consent_accepted', '1');
      return true;
    }
    return false;
  }

  Widget _inviteStep(AppStatus status, AppColors colors) => Column(
    children: [
      _hero(
        colors,
        icon: CupertinoIcons.link,
        title: 'Link via bridge server',
        message:
            'Recommended for Google Pay & banking compatibility. Register with an invite code so messages route through your bridge server without Accessibility.',
      ),
      InsetSection(
        footer:
            'Requires explicit consent before linking. Uses the unofficial Baileys WhatsApp protocol over HTTPS.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: CupertinoTextField.borderless(
              controller: _inviteController,
              placeholder: 'Invite code (XXXX-XXXX-XXXX)',
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              padding: const EdgeInsets.symmetric(vertical: 14),
              style: AppText.body.copyWith(
                color: colors.label,
                letterSpacing: 1.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          InsetTile(
            title: 'Bridge server',
            value: Uri.tryParse(status.bridgeUrl)?.host ?? status.bridgeUrl,
            showChevron: true,
            onTap: () => _editBridgeUrl(status.bridgeUrl),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: PrimaryButton(
          label: 'Register',
          busy: _busy,
          onPressed: () async {
            final app = AppScope.of(context);
            if (!await _ensureBridgeConsent(app, status)) return;
            await _run(() async {
              final updated = await Native.bridgeRegister(
                _inviteController.text.trim(),
                'ReplyX phone',
              );
              if (mounted) app.adopt(updated);
            });
          },
        ),
      ),
    ],
  );

  Future<void> _editBridgeUrl(String current) async {
    final controller = TextEditingController(text: current);
    final updated = await showCupertinoDialog<String>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('Bridge server URL'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: controller,
            placeholder: 'https://ctm.ubermensch.cc',
            keyboardType: TextInputType.url,
            autocorrect: false,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated == null || updated.isEmpty) return;
    final parsed = Uri.tryParse(updated);
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      if (mounted) {
        await showError(context, 'Enter a valid https:// bridge server URL.');
      }
      return;
    }
    if (mounted) await AppScope.of(context).set('bridge_url', updated);
  }

  Widget _phoneStep(AppStatus status, AppColors colors) => Column(
    children: [
      _hero(
        colors,
        icon: CupertinoIcons.phone_fill,
        title: 'Which WhatsApp number?',
        message:
            'The number replies will be sent from — normally this phone\'s own '
            'WhatsApp account.',
      ),
      InsetSection(
        footer: 'Include the country code, for example +90 532 111 22 33.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: CupertinoTextField.borderless(
              controller: _phoneController,
              placeholder: '+${status.countryCode} …',
              keyboardType: TextInputType.phone,
              padding: const EdgeInsets.symmetric(vertical: 14),
              style: AppText.body.copyWith(color: colors.label),
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: PrimaryButton(
          label: 'Get pairing code',
          busy: _busy,
          onPressed: () async {
            final app = AppScope.of(context);
            if (!await _ensureBridgeConsent(app, status)) return;
            await _run(() async {
              final session = await Native.bridgeCreateSession(
                _phoneController.text.trim(),
              );
              if (!mounted) return;
              setState(() => _session = session);
              _startPolling(local: false);
              await _requestCode();
            });
          },
        ),
      ),
    ],
  );

  Widget _codeStep(AppColors colors) {
    final code = _pairingCode;

    return Column(
      children: [
        _hero(
          colors,
          icon: CupertinoIcons.number_square_fill,
          title: 'Enter this in WhatsApp',
          message: null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: code == null
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: CupertinoActivityIndicator(),
                )
              : Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final char in code.split(''))
                      Container(
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 46,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.fill,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(
                            char,
                            style: AppText.title.copyWith(
                              color: colors.label,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        InsetSection(
          header: 'How',
          children: const [
            _Step(number: 1, text: 'Open WhatsApp on this phone'),
            _Step(number: 2, text: 'Go to Settings › Linked devices'),
            _Step(
              number: 3,
              text: 'Tap Link a device, then Link with phone number instead',
            ),
            _Step(number: 4, text: 'Type the code above'),
          ],
        ),
        InsetSection(
          footer:
              'Waiting for WhatsApp to confirm. This page updates by itself.',
          children: [
            InsetTile(
              title: switch (_sessionState) {
                'pairing' => 'Waiting for the code to be entered',
                'disconnected' => 'Reconnecting…',
                'logged_out' => 'Session ended — start again',
                _ => 'Connecting…',
              },
              leading: StatusDot(
                color: _sessionState == 'logged_out'
                    ? colors.danger
                    : colors.warning,
                pulsing: _sessionState != 'logged_out',
                size: 11,
              ),
            ),
            if (_session != null)
              InsetTile(
                title: 'Copy browser link instead',
                subtitle: 'Pair from a computer with a QR code',
                titleColor: colors.tint,
                onTap: () async {
                  await Clipboard.setData(
                    ClipboardData(text: _session!.linkUrl),
                  );
                  if (mounted) {
                    await showCupertinoDialog<void>(
                      context: context,
                      builder: (c) => CupertinoAlertDialog(
                        title: const Text('Link copied'),
                        content: const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Open it in a browser within 10 minutes. It works once.',
                          ),
                        ),
                        actions: [
                          CupertinoDialogAction(
                            isDefaultAction: true,
                            onPressed: () => Navigator.of(c).pop(),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    );
                  }
                },
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: CupertinoButton(
            onPressed: () => setState(() {
              _session = null;
              _pairingCode = null;
              _poll?.cancel();
            }),
            child: const Text('Start over'),
          ),
        ),
      ],
    );
  }

  List<Widget> _connectedStep(AppStatus status, AppColors colors) => [
    _hero(
      colors,
      icon: CupertinoIcons.checkmark_seal_fill,
      title: 'WhatsApp is bonded',
      message:
          'Replies send silently in the background without opening WhatsApp — even with the phone or WhatsApp locked.',
      iconColor: colors.success,
    ),
    InsetSection(
      children: [
        InsetTile(
          title: 'Status',
          value: 'Connected',
          leading: StatusDot(color: colors.success, size: 11),
        ),
        InsetTile(
          title: 'Bridge',
          value: Uri.tryParse(status.bridgeUrl)?.host ?? status.bridgeUrl,
          leading: GlyphBadge(
            icon: CupertinoIcons.cloud_fill,
            color: colors.tint,
          ),
        ),
        InsetTile(
          title: 'Reconnect session',
          subtitle: 'Refresh bridge WebSocket connection if replies fail',
          titleColor: colors.tint,
          onTap: () => _run(() async {
            await Native.bridgeReconnect();
            await _refreshBridge();
          }),
        ),
      ],
    ),
    InsetSection(
      footer:
          'Unlinking logs the bridge out of WhatsApp. You can pair again any time.',
      children: [
        InsetTile(
          title: 'Unlink WhatsApp',
          titleColor: colors.danger,
          onTap: () => _run(() async {
            final updated = await Native.bridgeLogout();
            if (!mounted) return;
            AppScope.of(context).adopt(updated);
            setState(() {
              _session = null;
              _pairingCode = null;
              _sessionState = 'none';
            });
          }),
        ),
      ],
    ),
  ];

  Future<void> _requestCode() async {
    for (var attempt = 0; attempt < 8; attempt++) {
      try {
        final code = await Native.bridgePairingCode();
        if (code != null) {
          if (mounted) setState(() => _pairingCode = code);
          return;
        }
      } catch (e) {
        if (attempt == 7 && mounted) {
          await showError(context, e, title: 'Could not get a code');
          return;
        }
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
    }
  }

  Widget _hero(
    AppColors colors, {
    required IconData icon,
    required String title,
    required String? message,
    Color? iconColor,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 28, 32, 4),
    child: Column(
      children: [
        Icon(icon, size: 46, color: iconColor ?? colors.tint),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppText.title.copyWith(color: colors.label),
        ),
        if (message != null) ...[
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppText.footnote.copyWith(color: colors.secondaryLabel),
          ),
        ],
      ],
    ),
  );

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.fill,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: AppText.caption.copyWith(
                color: colors.secondaryLabel,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: AppText.subhead.copyWith(color: colors.label),
            ),
          ),
        ],
      ),
    );
  }
}
