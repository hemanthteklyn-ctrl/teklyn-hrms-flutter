import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'first_run_components.dart';

class AuthHeading extends StatelessWidget {
  const AuthHeading(
    this.title,
    this.description, {
    super.key,
    this.centered = false,
    this.large = false,
  });

  final String title;
  final String description;
  final bool centered;
  final bool large;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        textAlign: centered ? TextAlign.center : null,
        style: TextStyle(
          fontSize: large ? 32 : 24,
          fontWeight: FontWeight.w800,
          height: 1.15,
          letterSpacing: -.6,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        description,
        textAlign: centered ? TextAlign.center : null,
        style: const TextStyle(
          color: FirstRunColors.secondary,
          fontSize: 14,
          height: 1.4,
        ),
      ),
    ],
  );
}

class AuthIcon extends StatelessWidget {
  const AuthIcon(this.icon, {super.key});
  final IconData icon;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        color: const Color(0xFFEEF2FF),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(icon, color: FirstRunColors.blue, size: 26),
    ),
  );
}

class FlowMedallion extends StatelessWidget {
  const FlowMedallion({
    super.key,
    required this.icon,
    required this.color,
    required this.surface,
    this.filled = false,
  });
  final IconData icon;
  final Color color;
  final Color surface;
  final bool filled;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 64,
    backgroundColor: surface,
    child: CircleAvatar(
      radius: 31,
      backgroundColor: filled ? color : Colors.white,
      child: Icon(icon, size: 31, color: filled ? Colors.white : color),
    ),
  );
}

class AuthNotice extends StatelessWidget {
  const AuthNotice(this.message, {super.key, this.error = true});
  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? FirstRunColors.error : FirstRunColors.blue;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: error ? const Color(0xFFFEECEB) : const Color(0xFFEEF2FF),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              error ? Icons.warning_amber_rounded : Icons.info_outline,
              color: color,
              size: 17,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: color, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.controller,
    required this.icon,
    this.validator,
    this.inputKey,
    this.keyboardType,
    this.obscure = false,
    this.onVisibility,
    this.enabled = true,
    this.invalid = false,
    this.onChanged,
    this.onSubmitted,
    this.autofillHints,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final IconData icon;
  final FormFieldValidator<String>? validator;
  final Key? inputKey;
  final TextInputType? keyboardType;
  final bool obscure;
  final VoidCallback? onVisibility;
  final bool enabled;
  final bool invalid;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 5),
      Semantics(
        label: label,
        child: TextFormField(
          key: inputKey,
          controller: controller,
          enabled: enabled,
          style: const TextStyle(color: FirstRunColors.ink, fontSize: 15),
          decoration: firstRunInput(hint: '', icon: icon, invalid: invalid)
              .copyWith(
                suffixIcon: onVisibility == null
                    ? suffix
                    : IconButton(
                        tooltip: obscure ? 'Show password' : 'Hide password',
                        onPressed: enabled ? onVisibility : null,
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 19,
                        ),
                        color: FirstRunColors.secondary,
                      ),
              ),
          keyboardType: keyboardType,
          validator: validator,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: autofillHints,
          onChanged: onChanged,
          onFieldSubmitted: onSubmitted,
          textInputAction: onSubmitted == null
              ? TextInputAction.next
              : TextInputAction.done,
        ),
      ),
    ],
  );
}

/// One native text field supports pasting, autofill and keyboard navigation.
/// The six visible cells reflect that field rather than splitting the input.
class OtpCodeField extends StatefulWidget {
  const OtpCodeField({
    super.key,
    required this.controller,
    required this.inputKey,
    this.enabled = true,
    this.invalid = false,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final Key inputKey;
  final bool enabled;
  final bool invalid;
  final ValueChanged<String>? onSubmitted;

  @override
  State<OtpCodeField> createState() => _OtpCodeFieldState();
}

class _OtpCodeFieldState extends State<OtpCodeField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(
      height: 55,
      child: Stack(
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              alwaysIncludeSemantics: true,
              child: TextField(
                key: widget.inputKey,
                controller: widget.controller,
                focusNode: _focus,
                enabled: widget.enabled,
                decoration: const InputDecoration(
                  labelText: 'Verification code',
                ),
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                onSubmitted: widget.onSubmitted,
              ),
            ),
          ),
          IgnorePointer(
            child: ExcludeSemantics(
              child: ListenableBuilder(
                listenable: Listenable.merge([widget.controller, _focus]),
                builder: (context, _) {
                  final code = widget.controller.text;
                  final cursor = widget.controller.selection.extentOffset.clamp(
                    0,
                    5,
                  );
                  return Row(
                    spacing: 7,
                    children: [
                      for (var i = 0; i < 6; i++)
                        Expanded(
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: widget.invalid
                                  ? const Color(0xFFFFF4F3)
                                  : i < code.length
                                  ? const Color(0xFFEEF2FF)
                                  : Colors.white,
                              border: Border.all(
                                color: widget.invalid
                                    ? FirstRunColors.error
                                    : _focus.hasFocus && i == cursor
                                    ? FirstRunColors.blue
                                    : FirstRunColors.border,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              i < code.length ? code[i] : '',
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                                color: widget.invalid
                                    ? FirstRunColors.error
                                    : FirstRunColors.ink,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

String authCountdown(int seconds) {
  final minutes = seconds ~/ 60;
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$remainder';
}
