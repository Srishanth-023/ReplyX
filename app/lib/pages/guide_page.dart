import 'package:flutter/cupertino.dart';

import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'setup_page.dart';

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
                header: 'Shortcuts',
                children: [
                  InsetTile(
                    title: 'Add mode widget',
                    subtitle: 'Switch modes from your home screen',
                    leading: GlyphBadge(
                      icon: CupertinoIcons.square_grid_2x2_fill,
                      color: colors.tint,
                    ),
                    showChevron: true,
                    onTap: _pinModeWidget,
                  ),
                  InsetTile(
                    title: 'Check permissions',
                    subtitle: 'Make sure ReplyX can run in the background',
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
                ],
              ),
              _guideSection(
                colors,
                keyName: 'quick_start',
                title: 'Get started',
                icon: CupertinoIcons.rocket_fill,
                steps: const [
                  'Turn on the permissions in Settings > Permissions & background access.',
                  'Switch on Auto-reply on Home and write your Default reply. You can use {name}, {reason} and {callback_time}.',
                  'Optional: turn on Voicemail to answer calls and save messages.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'modes_widgets',
                title: 'Widgets and Quick Settings',
                icon: CupertinoIcons.square_grid_2x2_fill,
                steps: const [
                  'Long-press your home screen, tap Widgets, then pick ReplyX or ReplyX Mode.',
                  'Swipe down from the top, tap the pencil, and drag in the ReplyX tiles.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'priority',
                title: 'Which reply is sent',
                icon: CupertinoIcons.list_number,
                steps: const [
                  '1. A favorite\'s own message.',
                  '2. The active mode\'s message.',
                  '3. A schedule or rule that matches.',
                  '4. Your default reply.',
                ],
              ),
              _guideSection(
                colors,
                keyName: 'faq',
                title: 'Something not working?',
                icon: CupertinoIcons.question_circle_fill,
                steps: const [
                  'Replies stop after a while: set Battery to Unrestricted. On Xiaomi, Vivo, OPPO, Realme or OnePlus, also turn on Autostart.',
                  'Permission popup will not open: Android hides it after two denials. Tap Settings on that row.',
                  'Voicemail did not answer: check the Microphone and Answer calls permissions, and that Voicemail is on.',
                  'No voice in the preview: turn on Google Text-to-speech in Android Settings.',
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
