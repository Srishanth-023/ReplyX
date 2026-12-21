import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'native.dart';
import 'theme.dart';

/// Ensures a clean pitch-black (dark) or cloud (light) canvas behind glassmorphism cards.
class GlassPageBackdrop extends StatelessWidget {
  const GlassPageBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ColoredBox(color: colors.background, child: child);
  }
}

/// Grouped card container with subtle monochrome surface gradient and crisp border.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = AppRadius.sheet,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final radius = BorderRadius.circular(borderRadius);
    final hasShadow = colors.glassShadow.a > 0;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.glassStart, colors.glassEnd],
        ),
        border: Border.all(color: colors.glassBorder, width: 0.9),
        boxShadow: hasShadow
            ? [
                BoxShadow(
                  color: colors.glassShadow,
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: padding == EdgeInsets.zero
            ? child
            : Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Rows grouped inside a glassmorphism container with an optional heading outside above it.
class InsetSection extends StatelessWidget {
  const InsetSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.margin = const EdgeInsetsDirectional.fromSTEB(
      AppSpace.page,
      AppSpace.section,
      AppSpace.page,
      0,
    ),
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
        rows.add(
          Container(
            height: 0.8,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: colors.glassSeparator,
          ),
        );
      }
    }

    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                4,
                0,
                4,
                AppSpace.sm,
              ),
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
          if (rows.isNotEmpty)
            GlassContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
          if (footer != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                4,
                AppSpace.sm,
                4,
                0,
              ),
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

    final content = AnimatedContainer(
      duration: AppMotion.fast,
      curve: AppMotion.curve,
      color: _pressed ? colors.glassPressed : const Color(0x00000000),
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: widget.dense ? 8 : 11,
      ),
      child: Row(
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: AppSpace.md),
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
                    style: AppText.footnote.copyWith(
                      color: colors.secondaryLabel,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.value != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpace.sm),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  widget.value!,
                  textAlign: TextAlign.end,
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ),
          if (widget.trailing != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpace.sm),
              child: widget.trailing!,
            ),
          if (widget.showChevron)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: Icon(
                CupertinoIcons.chevron_forward,
                size: 14,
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
      onChanged: onChanged == null
          ? null
          : (next) {
              HapticFeedback.selectionClick();
              onChanged!(next);
            },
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
      onValueChanged: (next) {
        HapticFeedback.selectionClick();
        onValueChanged(next);
      },
      children: {
        for (final entry in labels.entries)
          entry.key: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                entry.value,
                maxLines: 1,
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
    this.size = 9,
  });

  final Color color;
  // Kept for shared-component compatibility with excluded WhatsApp screens.
  final bool pulsing;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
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
                style: AppText.numeric(
                  AppText.largeTitle,
                ).copyWith(color: color ?? colors.label, fontSize: 25),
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
  const GlyphBadge({super.key, required this.icon, this.color, this.size = 22});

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
        size: size * 0.85,
        color: color ?? colors.secondaryLabel,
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
        borderRadius: BorderRadius.circular(AppRadius.control),
        color: bg,
        disabledColor: colors.fill,
        onPressed: busy || onPressed == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                onPressed!();
              },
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
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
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
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 44, 32, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: colors.tertiaryLabel),
          const SizedBox(height: AppSpace.md),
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
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: AppSpace.md),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              minimumSize: const Size(0, 36),
              color: colors.fill,
              borderRadius: BorderRadius.circular(AppRadius.control),
              onPressed: onAction,
              child: Text(
                actionLabel!,
                style: AppText.subhead.copyWith(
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
}

void insertPlaceholderToken(TextEditingController controller, String token) {
  final sel = controller.selection;
  final text = controller.text;
  final start = sel.isValid ? sel.start : text.length;
  final end = sel.isValid ? sel.end : text.length;
  final next = text.replaceRange(start, end, token);
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: start + token.length),
  );
}

/// Interactive placeholder chips for SMS template & rule editors.
class PlaceholderChipBar extends StatelessWidget {
  const PlaceholderChipBar({super.key, required this.onInsert});

  final ValueChanged<String> onInsert;

  static const tokens = [
    '{name}',
    '{time}',
    '{date}',
    '{return_time}',
    '{day}',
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
            borderRadius: BorderRadius.circular(AppRadius.chip),
            onPressed: () {
              HapticFeedback.selectionClick();
              onInsert(token);
            },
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

/// Shared SMS composer box displaying character/part encoding, live variable preview,
/// and unknown-placeholder validation.
class MessageComposerField extends StatelessWidget {
  const MessageComposerField({
    super.key,
    required this.controller,
    required this.placeholder,
    this.shape,
    this.autofocus = false,
    this.minLines = 3,
    this.maxLines = 5,
    this.trailing,
  });

  final TextEditingController controller;
  final String placeholder;
  final MessageShape? shape;
  final bool autofocus;
  final int minLines;
  final int? maxLines;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: colors.border, width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: CupertinoTextField.borderless(
                      controller: controller,
                      autofocus: autofocus,
                      maxLines: maxLines,
                      minLines: minLines,
                      placeholder: placeholder,
                      placeholderStyle: AppText.body.copyWith(
                        color: colors.tertiaryLabel,
                      ),
                      style: AppText.body.copyWith(color: colors.label),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                  ?trailing,
                ],
              ),
              _LiveMessageMetrics(controller: controller, staticShape: shape),
            ],
          ),
        ),
        const SizedBox(height: 10),
        PlaceholderChipBar(
          onInsert: (token) => insertPlaceholderToken(controller, token),
        ),
      ],
    );
  }
}

/// Isolated keystroke listener displaying SMS count/parts & debounced placeholder preview
/// without rebuilding parent editor pages or invoking MethodChannel on plain typing.
class _LiveMessageMetrics extends StatefulWidget {
  const _LiveMessageMetrics({required this.controller, this.staticShape});

  final TextEditingController controller;
  final MessageShape? staticShape;

  @override
  State<_LiveMessageMetrics> createState() => _LiveMessageMetricsState();
}

class _LiveMessageMetricsState extends State<_LiveMessageMetrics> {
  final ValueNotifier<MessageShape?> _shape = ValueNotifier(null);
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    if (widget.staticShape == null) {
      widget.controller.addListener(_onTextChanged);
      _onTextChanged();
    }
  }

  @override
  void didUpdateWidget(_LiveMessageMetrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.staticShape != widget.staticShape) {
      oldWidget.controller.removeListener(_onTextChanged);
      _debounce?.cancel();
      if (widget.staticShape == null) {
        widget.controller.addListener(_onTextChanged);
        _onTextChanged();
      }
    }
  }

  void _onTextChanged() {
    _debounce?.cancel();
    final text = widget.controller.text;
    if (text.isEmpty) {
      _seq++;
      _shape.value = null;
      return;
    }
    _shape.value = MessageShape.localDescribe(text);
    if (!text.contains('{')) {
      _seq++;
      return;
    }
    final requestSeq = ++_seq;
    _debounce = Timer(const Duration(milliseconds: 150), () async {
      try {
        final remote = await Native.describeMessage(text, substitute: true);
        if (mounted && requestSeq == _seq) {
          _shape.value = remote;
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.controller.removeListener(_onTextChanged);
    _shape.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.staticShape != null) {
      return _renderShape(context, widget.staticShape!, widget.controller.text);
    }
    return ValueListenableBuilder<MessageShape?>(
      valueListenable: _shape,
      builder: (context, s, _) {
        if (s == null) return const SizedBox.shrink();
        return _renderShape(context, s, widget.controller.text);
      },
    );
  }

  Widget _renderShape(BuildContext context, MessageShape s, String rawText) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Text(
          '${s.chars}/${s.perPart} · ${s.parts} '
          '${s.parts == 1 ? 'SMS part' : 'SMS parts'}'
          '${s.unicode ? ' · unicode' : ''}',
          style: AppText.numeric(AppText.caption).copyWith(
            color: s.parts > 1 ? colors.warning : colors.secondaryLabel,
          ),
        ),
        if (s.preview != null && rawText.contains('{')) ...[
          const SizedBox(height: 5),
          Text(
            'Preview: ${s.preview}',
            style: AppText.caption.copyWith(color: colors.secondaryLabel),
          ),
        ],
        if (s.unknownPlaceholders.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Unknown placeholder: ${s.unknownPlaceholders.join(', ')}',
            style: AppText.caption.copyWith(color: colors.warning),
          ),
        ],
      ],
    );
  }
}

/// Shared modal wheel picker. Returns the picked value ONLY when the user taps Done;
/// tapping Cancel or dismissing the backdrop returns null without mutating settings.
Future<T?> showOptionPicker<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required List<String> labels,
  required T current,
}) async {
  var index = options.indexOf(current);
  if (index < 0) index = 0;
  var selected = index;
  final colors = AppColors.of(context);

  final confirmed = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (ctx) => Container(
      height: 264,
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 32),
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(
                      'Cancel',
                      style: AppText.subhead.copyWith(
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.headline.copyWith(color: colors.label),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 32),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(
                      'Done',
                      style: AppText.subhead.copyWith(
                        color: colors.tint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.8, color: colors.separator),
            Expanded(
              child: CupertinoPicker(
                scrollController: FixedExtentScrollController(
                  initialItem: index,
                ),
                itemExtent: 36,
                onSelectedItemChanged: (i) {
                  selected = i;
                  HapticFeedback.selectionClick();
                },
                children: labels
                    .map(
                      (l) => Center(
                        child: Text(
                          l,
                          style: const TextStyle(fontFamily: 'Inter'),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  if (confirmed == true) return options[selected];
  return null;
}

/// Shared 12-hour time wheel picker. Returns minute of day on Done, or null on cancel.
Future<int?> showTimeWheelPicker({
  required BuildContext context,
  required String title,
  required int currentMinute,
}) async {
  final colors = AppColors.of(context);
  var chosen = currentMinute;
  final initial = DateTime(
    2026,
    1,
    1,
    (currentMinute ~/ 60) % 24,
    currentMinute % 60,
  );

  final confirmed = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (ctx) => Container(
      height: 264,
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 32),
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(
                      'Cancel',
                      style: AppText.subhead.copyWith(
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.headline.copyWith(color: colors.label),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 32),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(
                      'Done',
                      style: AppText.subhead.copyWith(
                        color: colors.tint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.8, color: colors.separator),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                use24hFormat: false,
                initialDateTime: initial,
                onDateTimeChanged: (dt) => chosen = dt.hour * 60 + dt.minute,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  return confirmed == true ? chosen : null;
}

/// CupertinoAlertDialog wrapper that enforces Inter typography and provides the
/// dialog's own [BuildContext] to [actionsBuilder] so popping never targets a nested navigator.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required String title,
  Widget? content,
  required List<CupertinoDialogAction> Function(BuildContext dialogContext)
  actionsBuilder,
}) => showCupertinoDialog<T>(
  context: context,
  builder: (dialogContext) => CupertinoAlertDialog(
    title: Text(title, style: const TextStyle(fontFamily: 'Inter')),
    content: content == null
        ? null
        : DefaultTextStyle.merge(
            style: const TextStyle(fontFamily: 'Inter'),
            child: content,
          ),
    actions: actionsBuilder(dialogContext)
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
  String title = 'Action failed',
}) {
  final message = switch (error) {
    PlatformException e => e.message ?? e.code,
    _ => error.toString(),
  };
  return showAppDialog<void>(
    context: context,
    title: title,
    content: Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Text(message),
    ),
    actionsBuilder: (dialogContext) => [
      CupertinoDialogAction(
        isDefaultAction: true,
        onPressed: () => Navigator.of(dialogContext).pop(),
        child: const Text('OK'),
      ),
    ],
  );
}
