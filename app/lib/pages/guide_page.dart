import 'package:flutter/cupertino.dart';

import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'modes_page.dart';
import 'setup_page.dart';
import 'voicemail_page.dart';

/// In-app Help & Setup Guide explaining auto-reply, voicemail, modes, widgets,
/// Quick Settings tiles, permissions, battery reliability, and troubleshooting.
class GuidePage extends StatefulWidget {
  const GuidePage({super.key});

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> {
  final Set<String> _expanded = {'quick_start', 'modes_widgets'};

  void _toggle(String key) {
    setState(() {
      if (!_expanded.add(key)) _expanded.remove(key);
    });
  }

  Future<void> _pinModeWidget() async {
    try {
      final supported = await Native.requestPinModeWidget();
      if (!mounted) return;
      if (!supported) {
        await showAppDialog<void>(
          context: context,
          title: 'Add widget manually',
          content: const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Long-press an empty space on your home screen → Widgets → ReplyX → drag "ReplyX Mode" onto your screen.',
            ),
          ),
          actionsBuilder: (ctx) => [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Guide & Help'),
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
                header: 'Quick actions',
                children: [
                  InsetTile(
                    title: 'Add Mode widget to home screen',
                    subtitle: 'Switch modes with one tap from your home screen',
                    leading: GlyphBadge(
                      icon: CupertinoIcons.square_grid_2x2_fill,
                      color: colors.tint,
                    ),
                    showChevron: true,
                    onTap: _pinModeWidget,
                  ),
                  InsetTile(
                    title: 'Review permissions & battery setup',
                    subtitle: 'Grant phone, SMS, microphone & background access',
                    leading: GlyphBadge(
                      icon: CupertinoIcons.checkmark_shield_fill,
                      color: colors.success,
                    ),
                    showChevron: true,
                    onTap: () => Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) =>
                            SetupPage(reviewMode: true, onFinished: () async {}),
                      ),
                    ),
                  ),
                  InsetTile(
                    title: 'Open Reply modes',
                    subtitle: 'Set SMS & voicemail greeting per mode',
                    leading: const GlyphBadge(icon: CupertinoIcons.sparkles),
                    showChevron: true,
                    onTap: () => Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => const ModesPage(),
                      ),
                    ),
                  ),
                  InsetTile(
                    title: 'Open Voicemail',
                    subtitle: 'Record your voice, preview TTS & listen to replies',
                    leading:
                        const GlyphBadge(icon: CupertinoIcons.recordingtape),
                    showChevron: true,
                    onTap: () => Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => const VoicemailPage(),
                      ),
                    ),
                  ),
                ],
              ),
              _guideSection(
                colors,
                keyName: 'quick_start',
                title: '1. Quick start (3 steps)',
                icon: CupertinoIcons.rocket_fill,
                steps: const [
                  'Grant permissions in Settings → Permissions & background access so ReplyX can watch calls and reply.',
                  'Turn on Auto-reply on Home and customize your Default reply message (supports {name}, {reason}, {callback_time}).',
                  'Optionally enable Voicemail to answer calls near the end of ringing, speak your greeting, and store caller replies on your phone.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'modes_widgets',
                title: '2. Home screen widget & Quick Settings',
                icon: CupertinoIcons.square_grid_2x2_fill,
                steps: const [
                  'Mode Widget: Tap "Add Mode widget to home screen" above — or long-press your home screen → Widgets → ReplyX → "ReplyX Mode". Tap ‹ / › to cycle modes or "Off" to return to Normal.',
                  'Status Widget: Add the "ReplyX" widget to see today\'s count, active mode, and pause/resume in 1 tap.',
                  'Quick Settings tiles: Swipe down your notification shade → tap Edit (pencil icon) → drag "ReplyX Mode" (cycles modes) and "ReplyX" (pause/resume) into your Quick Settings.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'voicemail',
                title: '3. Voicemail & per-mode voice',
                icon: CupertinoIcons.recordingtape,
                steps: const [
                  'Go to Voicemail to enable auto-answer and pick how many seconds of ringing to wait (e.g. 20s) before voicemail answers.',
                  'Default greeting: choose "Text to voice" (type any message and preview it) or "My recording" (record your own voice directly).',
                  'Per-Mode voicemail: open Reply modes → tap the speaker/mic icon on any mode to turn voicemail on/off for that mode or set a dedicated spoken text or voice recording.',
                  'Per-Favorite voicemail: open Favorites → select a contact → add a custom message (General or for a specific Mode) and attach a personal voice recording or custom spoken text.',
                  'Storage & privacy: all recordings are compressed for voice (~240 KB/min) and stored privately inside ReplyX. Old voicemails auto-clean based on your retention setting.',
                  'Android note: on stock (non-rooted) phones, ReplyX uses speakerphone audio coupling because Android restricts direct cellular audio injection.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'priority',
                title: '4. How ReplyX chooses which message to send',
                icon: CupertinoIcons.list_number,
                steps: const [
                  '1st: Favorite caller\'s message for the active Mode (or their selected General message).',
                  '2nd: Active Mode\'s custom voicemail greeting (for voicemail) or mapped template.',
                  '3rd: Time-based Schedules and Advanced rules (top to bottom).',
                  '4th: Your Default reply SMS or Default voicemail greeting.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'battery',
                title: '5. Low battery & reliability tips',
                icon: CupertinoIcons.battery_100,
                steps: const [
                  'ReplyX widgets and Quick Settings tiles are 100% event-driven (zero background polling).',
                  'Set Battery usage to "Unrestricted" so Android does not kill call detection after long idle periods.',
                  'On Xiaomi, Vivo, OPPO, Realme, or OnePlus phones, enable Autostart and lock ReplyX in Recents (shown in Permissions & access).',
                  'Use Voicemail → Storage to auto-prune old recordings and keep storage small.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'faq',
                title: '6. Troubleshooting',
                icon: CupertinoIcons.question_circle_fill,
                steps: const [
                  'Permission dialog won\'t open? Android hides the popup after two denials — tap "Open Settings" on that permission row to grant it manually.',
                  'Voicemail didn\'t answer? Check Microphone + Answer/end calls permissions, verify Voicemail is ON, and check "Who gets voicemail" (Everyone vs Favorites vs Active mode).',
                  'Duplicate SMS after voicemail? ReplyX automatically skips the missed-call SMS when voicemail answers the call.',
                  'No sound in TTS preview? Install or enable Google Speech Services / Text-to-Speech in Android System Settings → Languages.',
                ],
              ),
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }

  Widget _guideSection(
    AppColors colors, {
    required String keyName,
    required String title,
    required IconData icon,
    required List<String> steps,
  }) {
    final open = _expanded.contains(keyName);
    return InsetSection(
      children: [
        InsetTile(
          title: title,
          leading: GlyphBadge(
            icon: icon,
            color: open ? colors.tint : colors.secondaryLabel,
          ),
          trailing: Icon(
            open ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
            size: 16,
            color: colors.tertiaryLabel,
          ),
          onTap: () => _toggle(keyName),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.page,
              4,
              AppSpace.page,
              14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  Text(
                    '• ${steps[i]}',
                    style: AppText.footnote.copyWith(
                      color: colors.secondaryLabel,
                      height: 1.4,
                    ),
                  ),
                  if (i != steps.length - 1) const SizedBox(height: 8),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
