import 'package:flutter/cupertino.dart';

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
    required this.glassStart,
    required this.glassEnd,
    required this.glassBorder,
    required this.glassSeparator,
    required this.glassPressed,
    required this.glassShadow,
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
  final Color glassStart;
  final Color glassEnd;
  final Color glassBorder;
  final Color glassSeparator;
  final Color glassPressed;
  final Color glassShadow;

  static const Color obsidian = Color(0xFF111111);
  static const Color cloud = Color(0xFFF2F2F2);

  static const AppColors dark = AppColors(
    background: Color(0xFF000000),
    card: Color(0xFF101010),
    cardPressed: Color(0xFF1A1A1A),
    border: Color(0xFF262626),
    label: cloud,
    secondaryLabel: Color(0xFFAAAAAA),
    tertiaryLabel: Color(0xFF8E929B),
    separator: Color(0xFF222222),
    tint: cloud,
    onTint: obsidian,
    switchOffTrack: Color(0xFF3A3A3A),
    success: Color(0xFF32D74B),
    warning: Color(0xFFFFB020),
    danger: Color(0xFFFF453A),
    fill: Color(0xFF1A1A1A),
    glassStart: Color(0x24FFFFFF),
    glassEnd: Color(0x0EFFFFFF),
    glassBorder: Color(0x2EFFFFFF),
    glassSeparator: Color(0x22FFFFFF),
    glassPressed: Color(0x1CFFFFFF),
    glassShadow: Color(0x00000000),
  );

  static const AppColors light = AppColors(
    background: cloud,
    card: Color(0xFFFFFFFF),
    cardPressed: Color(0xFFE6E8EF),
    border: Color(0xFFD5D8E2),
    label: obsidian,
    secondaryLabel: Color(0xFF4B5563),
    tertiaryLabel: Color(0xFF6B7280),
    separator: Color(0xFFDDE0E8),
    tint: obsidian,
    onTint: cloud,
    switchOffTrack: Color(0xFFC9CDD8),
    success: Color(0xFF178A2E),
    warning: Color(0xFFB86B00),
    danger: Color(0xFFC9251B),
    fill: Color(0xFFE5E7EF),
    glassStart: Color(0xDDFFFFFF),
    glassEnd: Color(0xAAFFFFFF),
    glassBorder: Color(0xD9FFFFFF),
    glassSeparator: Color(0x1F000000),
    glassPressed: Color(0x12000000),
    glassShadow: Color(0x14000000),
  );

  static AppColors of(BuildContext context) =>
      CupertinoTheme.brightnessOf(context) == Brightness.dark ? dark : light;
}

class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double page = 16;
  static const double section = 24;
  static const double lg = 32;
}

class AppRadius {
  static const double chip = 8;
  static const double control = 10;
  static const double card = 12;
  static const double sheet = 16;
}

class AppMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 220);
  static const Curve curve = Curves.easeOutCubic;
}

class AppText {
  static const TextStyle largeTitle = TextStyle(
    fontSize: 30,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    height: 1.12,
  );
  static const TextStyle title = TextStyle(
    fontSize: 21,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.25,
    height: 1.2,
  );
  static const TextStyle headline = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.15,
    height: 1.25,
  );
  static const TextStyle body = TextStyle(
    fontSize: 15.5,
    height: 1.38,
    letterSpacing: -0.05,
  );
  static const TextStyle callout = TextStyle(fontSize: 15, height: 1.35);
  static const TextStyle subhead = TextStyle(fontSize: 14, height: 1.35);
  static const TextStyle footnote = TextStyle(fontSize: 13, height: 1.36);
  static const TextStyle caption = TextStyle(fontSize: 12, height: 1.3);
  static const TextStyle sectionHeader = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.15,
  );

  static TextStyle numeric(TextStyle base) =>
      base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

String? _cachedThemePref;
Brightness? _cachedThemeBrightness;
CupertinoThemeData? _cachedTheme;

/// Resolves theme brightness from user preference (`dark` by default).
CupertinoThemeData appTheme(String preference, Brightness platformBrightness) {
  if (_cachedTheme != null &&
      _cachedThemePref == preference &&
      _cachedThemeBrightness == platformBrightness) {
    return _cachedTheme!;
  }
  final brightness = switch (preference) {
    'light' => Brightness.light,
    'dark' => Brightness.dark,
    _ => platformBrightness,
  };
  final colors = brightness == Brightness.dark
      ? AppColors.dark
      : AppColors.light;
  final textTheme = CupertinoTextThemeData(primaryColor: colors.tint);
  const appFont = 'Inter';
  final body = textTheme.textStyle.copyWith(
    color: colors.label,
    fontFamily: appFont,
    fontSize: AppText.body.fontSize,
    height: AppText.body.height,
    letterSpacing: AppText.body.letterSpacing,
    inherit: false,
  );

  final resolved = CupertinoThemeData(
    brightness: brightness,
    primaryColor: colors.tint,
    primaryContrastingColor: colors.onTint,
    scaffoldBackgroundColor: colors.background,
    barBackgroundColor: colors.background,
    textTheme: textTheme.copyWith(
      textStyle: body,
      navTitleTextStyle: textTheme.navTitleTextStyle.copyWith(
        color: colors.label,
        fontFamily: appFont,
        fontSize: AppText.headline.fontSize,
        fontWeight: AppText.headline.fontWeight,
        letterSpacing: AppText.headline.letterSpacing,
        height: AppText.headline.height,
        inherit: false,
      ),
      navLargeTitleTextStyle: textTheme.navLargeTitleTextStyle.copyWith(
        color: colors.label,
        fontFamily: appFont,
        fontSize: AppText.largeTitle.fontSize,
        fontWeight: AppText.largeTitle.fontWeight,
        letterSpacing: AppText.largeTitle.letterSpacing,
        height: AppText.largeTitle.height,
        inherit: false,
      ),
      actionTextStyle: textTheme.actionTextStyle.copyWith(
        color: colors.tint,
        fontFamily: appFont,
        fontSize: AppText.body.fontSize,
        fontWeight: FontWeight.w600,
        height: AppText.body.height,
        letterSpacing: AppText.body.letterSpacing,
        inherit: false,
      ),
      actionSmallTextStyle: textTheme.actionSmallTextStyle.copyWith(
        fontFamily: appFont,
      ),
      navActionTextStyle: textTheme.navActionTextStyle.copyWith(
        fontFamily: appFont,
      ),
      tabLabelTextStyle: textTheme.tabLabelTextStyle.copyWith(
        fontFamily: appFont,
      ),
      pickerTextStyle: textTheme.pickerTextStyle.copyWith(fontFamily: appFont),
      dateTimePickerTextStyle: textTheme.dateTimePickerTextStyle.copyWith(
        fontFamily: appFont,
      ),
    ),
  );
  _cachedThemePref = preference;
  _cachedThemeBrightness = platformBrightness;
  _cachedTheme = resolved;
  return resolved;
}

/// Clock helpers used across the screens.
class When {
  static String time(int epochMs) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    return _format12h(d.hour, d.minute);
  }

  static String minuteOfDay(int minutes) {
    final total = ((minutes % 1440) + 1440) % 1440;
    return _format12h(total ~/ 60, total % 60);
  }

  static String _format12h(int hour24, int minute) {
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final h12 = switch (hour24 % 12) {
      0 => 12,
      final h => h,
    };
    return '$h12:${minute.toString().padLeft(2, '0')} $period';
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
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

  static String stamp(int epochMs) =>
      '${dayLabel(epochMs)} at ${time(epochMs)}';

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
