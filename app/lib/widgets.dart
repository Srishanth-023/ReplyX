import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Rows grouped under an optional heading and separated by dividers.
class InsetSection extends StatelessWidget {
  const InsetSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.margin = const EdgeInsetsDirectional.fromSTEB(20, 24, 20, 0),
  });

  final List<Widget> children;
  final String? header;
  final String? footer;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (children.isEmpty && header == null && footer == null) {
      return const SizedBox.shrink();
    }

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i != children.length - 1) {
        rows.add(Container(height: 0.8, color: colors.separator));
      }
    }

    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                header: true,
                child: Text(
                  header!,
                  style: AppText.sectionHeader.copyWith(
                    color: colors.secondaryLabel,
                  ),
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: colors.separator, width: 0.8),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                footer!,
                style: AppText.footnote.copyWith(color: colors.secondaryLabel),
              ),
            ),
        ],
      ),
    );
  }
}

/// A single row inside an [InsetSection].
class InsetTile extends StatefulWidget {
  const InsetTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.value,
    this.onTap,
    this.showChevron = false,
    this.titleColor,
    this.dense = false,
    this.maxTitleLines = 2,
    this.maxSubtitleLines = 3,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final String? value;
  final VoidCallback? onTap;
  final bool showChevron;
  final Color? titleColor;
  final bool dense;
  final int maxTitleLines;
  final int maxSubtitleLines;

  @override
  State<InsetTile> createState() => _InsetTileState();
}

class _InsetTileState extends State<InsetTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final interactive = widget.onTap != null;

    final content = Container(
      color: _pressed ? colors.cardPressed : null,
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsets.symmetric(
        horizontal: 2,
        vertical: widget.dense ? 8 : 11,
      ),
      child: Row(
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: 12),
          ],
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: widget.maxTitleLines,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(
                    color: widget.titleColor ?? colors.label,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (widget.subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.subtitle!,
                    maxLines: widget.maxSubtitleLines,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.footnote.copyWith(
                      color: colors.secondaryLabel,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.value != null)
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Text(
                  widget.value!,
                  textAlign: TextAlign.end,
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ),
          if (widget.trailing != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: widget.trailing!,
            ),
          if (widget.showChevron)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: Icon(
                CupertinoIcons.chevron_forward,
                size: 15,
                color: colors.tertiaryLabel,
              ),
            ),
        ],
      ),
    );

    if (!interactive) {
      return Semantics(container: true, child: content);
    }

    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: content,
      ),
    );
  }
}

class BrandSwitch extends StatelessWidget {
  const BrandSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return CupertinoSwitch(
      value: value,
      activeTrackColor: colors.tint,
      inactiveTrackColor: colors.switchOffTrack,
      thumbColor: value ? colors.onTint : colors.label,
      onChanged: onChanged,
    );
  }
}

class BrandSegmentedControl<T extends Object> extends StatelessWidget {
  const BrandSegmentedControl({
    super.key,
    required this.groupValue,
    required this.onValueChanged,
    required this.labels,
  });

  final T groupValue;
  final ValueChanged<T?> onValueChanged;
  final Map<T, String> labels;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return CupertinoSlidingSegmentedControl<T>(
      groupValue: groupValue,
      backgroundColor: colors.fill,
      thumbColor: colors.tint,
      onValueChanged: onValueChanged,
      children: {
        for (final entry in labels.entries)
          entry.key: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
            child: Text(
              entry.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: entry.key == groupValue
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: entry.key == groupValue
                    ? colors.onTint
                    : colors.secondaryLabel,
              ),
            ),
          ),
      },
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({
    super.key,
    required this.color,
    this.pulsing = false,
    this.size = 10,
  });

  final Color color;
  final bool pulsing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    if (!pulsing) return dot;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) return dot;
    return _Pulse(child: dot);
  }
}

class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween<double>(
      begin: 1,
      end: 0.3,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
    child: widget.child,
  );
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.color,
    this.onTap,
  });

  final int value;
  final String label;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      button: onTap != null,
      label: '$value $label',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            children: [
              Text(
                '$value',
                textAlign: TextAlign.center,
                style: AppText.largeTitle.copyWith(
                  color: color ?? colors.label,
                  fontSize: 26,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: colors.secondaryLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class GlyphBadge extends StatelessWidget {
  const GlyphBadge({super.key, required this.icon, this.color, this.size = 24});

  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Icon(
        icon,
        size: size * 0.8,
        color: color == null || color == colors.tint
            ? colors.secondaryLabel
            : color,
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.busy = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = onPressed != null && !busy;
    final bg = destructive ? colors.danger : colors.tint;
    final fg = destructive ? const Color(0xFFFFFFFF) : colors.onTint;

    return SizedBox(
      width: double.infinity,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(vertical: 14),
        borderRadius: BorderRadius.circular(11),
        color: bg,
        disabledColor: colors.fill,
        onPressed: busy ? null : onPressed,
        child: busy
            ? CupertinoActivityIndicator(color: fg)
            : Text(
                label,
                style: AppText.body.copyWith(
                  color: enabled ? fg : colors.tertiaryLabel,
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }
}

class FormSheet extends StatelessWidget {
  const FormSheet({
    super.key,
    this.padding = EdgeInsets.zero,
    required this.child,
  });

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      bottom: false,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border(top: BorderSide(color: colors.border, width: 0.8)),
        ),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(padding: padding, child: child),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 48, 36, 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 38, color: colors.tertiaryLabel),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppText.headline.copyWith(color: colors.secondaryLabel),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: AppText.footnote.copyWith(color: colors.tertiaryLabel),
            ),
          ],
        ],
      ),
    );
  }
}

/// Interactive placeholder chips for SMS template & rule editors.
class PlaceholderChipBar extends StatelessWidget {
  const PlaceholderChipBar({super.key, required this.onInsert});

  final ValueChanged<String> onInsert;

  static const tokens = [
    '{name}',
    '{time}',
    '{date}',
    '{callback_time}',
    '{reason}',
    '{attempt}',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final token in tokens)
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            minimumSize: const Size(0, 32),
            color: colors.fill,
            borderRadius: BorderRadius.circular(8),
            onPressed: () => onInsert(token),
            child: Text(
              token,
              style: AppText.caption.copyWith(
                color: colors.label,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    );
  }
}

/// CupertinoAlertDialog wrapper that enforces the app font (Inter) instead of
/// falling back to CupertinoSystemText on Android.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required String title,
  Widget? content,
  required List<CupertinoDialogAction> actions,
}) => showCupertinoDialog<T>(
  context: context,
  builder: (ctx) => CupertinoAlertDialog(
    title: Text(title, style: const TextStyle(fontFamily: 'Inter')),
    content: content == null
        ? null
        : DefaultTextStyle.merge(
            style: const TextStyle(fontFamily: 'Inter'),
            child: content,
          ),
    actions: actions
        .map(
          (a) => CupertinoDialogAction(
            onPressed: a.onPressed,
            isDefaultAction: a.isDefaultAction,
            isDestructiveAction: a.isDestructiveAction,
            textStyle: const TextStyle(fontFamily: 'Inter'),
            child: a.child,
          ),
        )
        .toList(),
  ),
);

Future<void> showError(
  BuildContext context,
  Object error, {
  String title = 'Something went wrong',
}) {
  final message = switch (error) {
    PlatformException e => e.message ?? e.code,
    _ => error.toString(),
  };
  return showAppDialog<void>(
    context: context,
    title: title,
    content: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(message),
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
