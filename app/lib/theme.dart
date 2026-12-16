import 'package:flutter/cupertino.dart';

/// ReplyX visual system: obsidian black (#02030A) as the primary canvas with
/// crisp white (#F0F1F4) for foreground typography, controls, and primary actions.
class AppColors {
  const AppColors({
    required this.background,
    required this.card,
    required this.cardPressed,
    required this.border,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.separator,
    required this.tint,
    required this.onTint,
    required this.switchOffTrack,
    required this.success,
    required this.warning,
    required this.danger,
    required this.fill,
  });

  final Color background;
  final Color card;
  final Color cardPressed;
  final Color border;
  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;
  final Color separator;
  final Color tint;
  final Color onTint;
  final Color switchOffTrack;
  final Color success;
  final Color warning;
  final Color danger;
  final Color fill;

  static const Color obsidian = Color(0xFF02030A);
  static const Color cloud = Color(0xFFF0F1F4);

  static const AppColors dark = AppColors(
    background: obsidian,
    card: Color(0xFF0A0C15),
    cardPressed: Color(0xFF141726),
    border: Color(0xFF1A1E2E),
    label: cloud,
    secondaryLabel: Color(0xFF8C92A4),
    tertiaryLabel: Color(0xFF4D5366),
    separator: Color(0xFF1A1E2E),
    tint: cloud,
    onTint: obsidian,
    switchOffTrack: Color(0xFF1C2030),
    success: Color(0xFF32D74B),
    warning: Color(0xFFFFB020),
    danger: Color(0xFFFF453A),
    fill: Color(0xFF131624),
  );

  static const AppColors light = AppColors(
    background: cloud,
    card: Color(0xFFFFFFFF),
    cardPressed: Color(0xFFE6E8EF),
    border: Color(0xFFDCDFE8),
    label: obsidian,
    secondaryLabel: Color(0xFF5D6375),
    tertiaryLabel: Color(0xFF9EA4B3),
    separator: Color(0xFFE2E4EC),
    tint: obsidian,
    onTint: cloud,
    switchOffTrack: Color(0xFFD0D4DF),
    success: Color(0xFF1FA83A),
    warning: Color(0xFFD98200),
    danger: Color(0xFFD92B20),
    fill: Color(0xFFE4E6EE),
  );

  static AppColors of(BuildContext context) =>
      CupertinoTheme.brightnessOf(context) == Brightness.dark ? dark : light;
}

class AppText {
  static const TextStyle largeTitle =
      TextStyle(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.7, height: 1.1);
  static const TextStyle title =
      TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.4);
  static const TextStyle headline =
      TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.2);
  static const TextStyle body = TextStyle(fontSize: 16, letterSpacing: -0.15, height: 1.38);
  static const TextStyle callout = TextStyle(fontSize: 15, letterSpacing: -0.15);
  static const TextStyle subhead = TextStyle(fontSize: 14.5, letterSpacing: -0.1);
  static const TextStyle footnote = TextStyle(fontSize: 13, height: 1.35);
  static const TextStyle caption = TextStyle(fontSize: 12);
  static const TextStyle sectionHeader = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.7,
  );
}

/// Resolves theme brightness from user preference (`dark` by default).
CupertinoThemeData appTheme(String preference, Brightness platformBrightness) {
  final brightness = switch (preference) {
    'light' => Brightness.light,
    'dark' => Brightness.dark,
    _ => platformBrightness,
  };
  final colors = brightness == Brightness.dark ? AppColors.dark : AppColors.light;

  return CupertinoThemeData(
    brightness: brightness,
    primaryColor: colors.tint,
    primaryContrastingColor: colors.onTint,
    scaffoldBackgroundColor: colors.background,
    barBackgroundColor: colors.background.withValues(alpha: 0.94),
    textTheme: CupertinoTextThemeData(
      primaryColor: colors.tint,
      textStyle: AppText.body.copyWith(color: colors.label),
      navTitleTextStyle: AppText.headline.copyWith(color: colors.label),
      navLargeTitleTextStyle: AppText.largeTitle.copyWith(color: colors.label),
      actionTextStyle: AppText.body.copyWith(color: colors.tint, fontWeight: FontWeight.w600),
    ),
  );
}

/// Clock helpers used across the screens.
class When {
  static String time(int epochMs) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  static String minuteOfDay(int minutes) {
    final h = (minutes ~/ 60) % 24;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String dayLabel(int epochMs) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final startOfThat = DateTime(d.year, d.month, d.day);
    final diff = startOfToday.difference(startOfThat).inDays;

    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff < 7) {
      const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return names[d.weekday - 1];
    }
    if (d.year == today.year) return '${_months[d.month - 1]} ${d.day}';
    return '${_months[d.month - 1]} ${d.day}, ${d.year}';
  }

  static String stamp(int epochMs) => '${dayLabel(epochMs)} at ${time(epochMs)}';

  static String relative(int epochMs) {
    final delta = DateTime.now().millisecondsSinceEpoch - epochMs;
    if (delta < 60_000) return 'just now';
    if (delta < 3_600_000) return '${delta ~/ 60_000} min ago';
    if (delta < 86_400_000) return '${delta ~/ 3_600_000} h ago';
    return dayLabel(epochMs);
  }

  static String duration(int seconds) {
    if (seconds <= 0) return 'Immediate';
    if (seconds < 60) return '$seconds seconds';
    if (seconds % 60 == 0) {
      final m = seconds ~/ 60;
      return m == 1 ? '1 minute' : '$m minutes';
    }
    return '${seconds ~/ 60} min ${seconds % 60} s';
  }
}
