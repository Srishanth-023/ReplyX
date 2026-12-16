import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// A clean, high-contrast grouped section with crisp hairline borders.
class InsetSection extends StatelessWidget {
  const InsetSection({
    super.key,
    required this.children,
    this.header,
    this.headerTrailing,
    this.footer,
    this.margin = const EdgeInsets.fromLTRB(16, 20, 16, 0),
  });

  final List<Widget> children;
  final String? header;
  final Widget? headerTrailing;
  final String? footer;
  final EdgeInsets margin;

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
          if (header != null || headerTrailing != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Row(
                children: [
                  if (header != null)
                    Expanded(
                      child: Text(
                        header!.toUpperCase(),
                        style: AppText.sectionHeader.copyWith(color: colors.secondaryLabel),
                      ),
                    ),
                  ?headerTrailing,
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border, width: 0.8),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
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
      color: _pressed ? colors.cardPressed : colors.card,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: widget.dense ? 10 : 13),
      child: Row(
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: 12),
          ],
          Expanded(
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
                    style: AppText.footnote.copyWith(color: colors.secondaryLabel),
                  ),
                ],
              ],
            ),
          ),
          if (widget.value != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                widget.value!,
                style: AppText.subhead.copyWith(color: colors.secondaryLabel),
              ),
            ),
          if (widget.trailing != null)
            Padding(padding: const EdgeInsets.only(left: 8), child: widget.trailing!),
          if (widget.showChevron)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Icon(CupertinoIcons.chevron_right, size: 15, color: colors.tertiaryLabel),
            ),
        ],
      ),
    );

    if (!interactive) return content;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: content,
    );
  }
}

/// High-contrast monochrome switch: #F0F1F4 track with #02030A thumb when ON (dark mode).
class BrandSwitch extends StatelessWidget {
  const BrandSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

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

/// Segmented control with crisp black-on-white active segment contrast.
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
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Text(
              entry.value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: entry.key == groupValue ? FontWeight.w600 : FontWeight.w500,
                color: entry.key == groupValue ? colors.onTint : colors.secondaryLabel,
              ),
            ),
          ),
      },
    );
  }
}

/// Small circular status dot.
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.pulsing = false, this.size = 10});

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
        opacity: Tween<double>(begin: 1, end: 0.3).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
        ),
        child: widget.child,
      );
}

/// Compact counter on Home.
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          children: [
            Text(
              '$value',
              style: AppText.largeTitle.copyWith(
                color: color ?? colors.label,
                fontSize: 26,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: AppText.caption.copyWith(color: colors.secondaryLabel)),
          ],
        ),
      ),
    );
  }
}

/// Monochrome icon tile container — clean, restrained, no rainbow clutter.
class GlyphBadge extends StatelessWidget {
  const GlyphBadge({
    super.key,
    required this.icon,
    this.color,
    this.size = 28,
  });

  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isSemantic = color != null && color != colors.tint && color != colors.label;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isSemantic ? color!.withValues(alpha: 0.16) : colors.fill,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: isSemantic ? color!.withValues(alpha: 0.35) : colors.border,
          width: 0.8,
        ),
      ),
      child: Icon(
        icon,
        size: size * 0.56,
        color: isSemantic ? color : colors.label,
      ),
    );
  }
}

/// High-contrast primary button (#F0F1F4 with #02030A label in dark mode).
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

/// Empty-state placeholder.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message});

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

Future<void> showError(BuildContext context, Object error, {String title = 'Something went wrong'}) {
  final message = switch (error) {
    PlatformException e => e.message ?? e.code,
    _ => error.toString(),
  };
  return showCupertinoDialog(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(title),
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
    ),
  );
}
