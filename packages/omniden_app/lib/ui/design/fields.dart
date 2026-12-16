import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'buttons.dart';
import 'icons.dart';
import 'tokens.dart';

/// The kind of text an [OmniTextField] takes.
enum OmniFieldKind { text, number, secret, multiline }

/// Every text input: the [label] above the field (never on its border),
/// the value in 16, then the [helper] or the [error] under it in 14, the
/// error read out when it appears. [unit] sits at the end of a number
/// ("%", "°C"); [action] at the end of the field (a send button). The
/// edge is the outline colour, the accent when focused, red on an error.
class OmniTextField extends StatelessWidget {
  const OmniTextField({
    super.key,
    required this.label,
    this.controller,
    this.fieldKey,
    this.kind = OmniFieldKind.text,
    this.hint,
    this.helper,
    this.error,
    this.unit,
    this.action,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    this.maxLength,
    this.enabled = true,
    this.readOnly = false,
    this.autofocus = false,
    this.keyboardType,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.none,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.onTap,
    this.helperLine,
    this.focusNode,
    this.style,
    this.textAlign = TextAlign.start,
  });

  final String label;
  final TextEditingController? controller;

  /// The key of the field itself, for tests.
  final Key? fieldKey;
  final OmniFieldKind kind;
  final String? hint;
  final String? helper;
  final String? error;
  final String? unit;
  final Widget? action;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final int? maxLength;
  final bool enabled;
  final bool readOnly;
  final bool autofocus;

  /// In place of the keyboard [kind] picks (a web address, a password
  /// that can be shown).
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;
  final bool autocorrect;
  final bool enableSuggestions;
  final GestureTapCallback? onTap;

  /// A helper line with more than words (a help button), in place of
  /// [helper].
  final Widget? helperLine;
  final FocusNode? focusNode;

  /// The value's style when it is not body text (a pairing code).
  final TextStyle? style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    // Large text takes more lines rather than cutting the help off.
    final lines = MediaQuery.textScalerOf(context).scale(10) >= 13 ? 8 : 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: OmniText.label.copyWith(
            color: enabled ? palette.text : palette.muted,
          ),
        ),
        const SizedBox(height: OmniGap.text),
        TextField(
          key: fieldKey,
          controller: controller,
          enabled: enabled,
          readOnly: readOnly,
          autofocus: autofocus,
          maxLength: maxLength,
          focusNode: focusNode,
          onTap: onTap,
          inputFormatters: inputFormatters,
          textCapitalization: textCapitalization,
          autocorrect: autocorrect,
          enableSuggestions: enableSuggestions,
          textAlign: textAlign,
          obscureText: kind == OmniFieldKind.secret,
          keyboardType:
              keyboardType ??
              switch (kind) {
                OmniFieldKind.number => const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                OmniFieldKind.multiline => TextInputType.multiline,
                _ => TextInputType.text,
              },
          minLines: kind == OmniFieldKind.multiline ? 3 : 1,
          maxLines: kind == OmniFieldKind.multiline ? 8 : 1,
          textInputAction: textInputAction,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: (style ?? OmniText.bodyLarge).copyWith(color: palette.text),
          decoration: InputDecoration(
            hintText: hint,
            helper: helperLine,
            helperText: helperLine == null ? helper : null,
            helperMaxLines: lines,
            errorText: error,
            errorMaxLines: lines,
            counterText: '',
            suffixText: unit,
            suffixIcon: action,
          ),
        ),
      ],
    );
  }
}

/// The one search look: a pill with a magnifier, apart from a form field
/// so the two are never confused, and a clear button once it holds text.
/// [onChanged] filters in place; [onSubmitted] runs a page search.
class OmniSearchField extends StatefulWidget {
  const OmniSearchField({
    super.key,
    required this.hint,
    this.controller,
    this.fieldKey,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.clearKey,
  });

  /// What it searches: "Find a device".
  final String hint;
  final TextEditingController? controller;
  final Key? fieldKey;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  /// The clear button's key, for tests.
  final Key? clearKey;

  @override
  State<OmniSearchField> createState() => _OmniSearchFieldState();
}

class _OmniSearchFieldState extends State<OmniSearchField> {
  TextEditingController? _own;

  TextEditingController get _text =>
      widget.controller ?? (_own ??= TextEditingController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(OmniShape.full),
      borderSide: BorderSide(color: palette.outline),
    );
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _text,
      builder: (context, value, _) => TextField(
        key: widget.fieldKey,
        controller: _text,
        autofocus: widget.autofocus,
        textInputAction: TextInputAction.search,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: OmniText.bodyLarge.copyWith(color: palette.text),
        decoration: InputDecoration(
          hintText: widget.hint,
          border: pill,
          enabledBorder: pill,
          focusedBorder: pill.copyWith(
            borderSide: BorderSide(color: palette.accent, width: 2),
          ),
          prefixIcon: Icon(
            OmniIcons.search,
            size: OmniIconSize.control,
            color: palette.muted,
          ),
          suffixIcon: value.text.isEmpty
              ? null
              : OmniIconAction(
                  key: widget.clearKey,
                  icon: OmniIcons.close,
                  label: 'Clear the search',
                  onPressed: () {
                    _text.clear();
                    widget.onChanged?.call('');
                  },
                ),
        ),
      ),
    );
  }
}

/// A labelled value in a form, in place of a dropdown with its label on
/// its border: [label] above, then the [value] in a field-shaped box that
/// opens a picker sheet ([onTap]), or a stepper ([OmniFormRow.stepper]).
class OmniFormRow extends StatelessWidget {
  const OmniFormRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.helper,
  }) : onLess = null,
       onMore = null;

  /// − value + for a small number (a count, a temperature).
  const OmniFormRow.stepper({
    super.key,
    required this.label,
    required this.value,
    required this.onLess,
    required this.onMore,
    this.helper,
  }) : onTap = null;

  final String label;
  final String value;
  final String? helper;

  /// Opens the picker. Null with no stepper shows it off.
  final VoidCallback? onTap;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  bool get _stepper => onLess != null || onMore != null;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final radius = BorderRadius.circular(OmniRadii.field);
    final box = Material(
      color: palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _stepper ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: OmniTarget.primary),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: OmniSpace.lg),
            child: Row(
              children: [
                if (_stepper)
                  OmniIconAction(
                    icon: OmniIcons.remove,
                    label: 'Less $label',
                    onPressed: onLess,
                  ),
                Expanded(
                  child: Text(
                    value,
                    textAlign: _stepper ? TextAlign.center : TextAlign.start,
                    style: OmniText.bodyLarge.tabular.copyWith(
                      color: palette.text,
                    ),
                  ),
                ),
                if (_stepper)
                  OmniIconAction(
                    icon: OmniIcons.add,
                    label: 'More $label',
                    onPressed: onMore,
                  )
                else
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: OmniSpace.md,
                    ),
                    child: Icon(
                      OmniIcons.chevron,
                      size: OmniIconSize.standard,
                      color: palette.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: !_stepper,
      label: _stepper ? null : '$label, $value',
      excludeSemantics: !_stepper,
      onTap: _stepper ? null : onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: OmniText.label.copyWith(color: palette.text)),
          const SizedBox(height: OmniGap.text),
          box,
          if (helper != null) ...[
            const SizedBox(height: OmniGap.text),
            Text(helper!, style: OmniText.captionOf(context)),
          ],
        ],
      ),
    );
  }
}

/// A field that sends what is typed: [OmniTextField] with a send button,
/// cleared once [onSend] says it went. For a typed command.
class OmniSendField extends StatefulWidget {
  const OmniSendField({
    super.key,
    required this.label,
    required this.onSend,
    this.fieldKey,
    this.sendKey,
    this.hint,
  });

  final String label;
  final String? hint;

  /// Sends the text; true clears the field.
  final Future<bool> Function(String text) onSend;
  final Key? fieldKey;
  final Key? sendKey;

  @override
  State<OmniSendField> createState() => _OmniSendFieldState();
}

class _OmniSendFieldState extends State<OmniSendField> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    if (await widget.onSend(text) && mounted) _text.clear();
  }

  @override
  Widget build(BuildContext context) => OmniTextField(
    label: widget.label,
    hint: widget.hint,
    fieldKey: widget.fieldKey,
    controller: _text,
    textInputAction: TextInputAction.send,
    onSubmitted: (_) => _send(),
    action: OmniIconAction(
      key: widget.sendKey,
      icon: OmniIcons.enter,
      label: 'Send',
      color: OmniPalette.of(context).accent,
      onPressed: _send,
    ),
  );
}
