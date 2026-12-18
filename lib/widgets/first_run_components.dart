import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class FirstRunColors {
  static const blue = Color(0xFF2F5BFF);
  static const purple = Color(0xFF7C5CFF);
  static const ink = Color(0xFF101828);
  static const secondary = Color(0xFF667085);
  static const border = Color(0xFFE7EBF1);
  static const error = Color(0xFFB42318);
  static const quiet = Color(0xFFF6F8FC);
  static const success = Color(0xFF198A59);
  static const successSurface = Color(0xFFE8F8F0);
}

class FirstRunScaffold extends StatelessWidget {
  const FirstRunScaffold({super.key, required this.child, this.footer});

  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final footer = this.footer;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 450),
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: FirstRunColors.ink),
                child: Column(
                  children: [
                    Expanded(child: child),
                    if (footer != null)
                      DecoratedBox(
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: FirstRunColors.border),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                          child: SizedBox(
                            width: double.infinity,
                            child: footer,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TeklynMark extends StatelessWidget {
  const TeklynMark({super.key, required this.size, this.inverted = false});

  final double size;
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .21),
      decoration: BoxDecoration(
        color: inverted ? Colors.white : null,
        gradient: inverted
            ? null
            : const LinearGradient(
                colors: [Color(0xFF5360FF), FirstRunColors.purple],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        borderRadius: BorderRadius.circular(size * .26),
      ),
      child: CustomPaint(
        painter: _TeklynPin(inverted ? FirstRunColors.blue : Colors.white),
      ),
    );
  }
}

class _TeklynPin extends CustomPainter {
  const _TeklynPin(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 28, size.height / 28);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(14, 25.5)
        ..cubicTo(12, 23.5, 5.4, 17, 5.4, 11.5)
        ..cubicTo(5.4, .8, 22.6, .8, 22.6, 11.5)
        ..cubicTo(22.6, 17, 16, 23.5, 14, 25.5)
        ..close(),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(10.8, 11.8)
        ..lineTo(13.3, 14.2)
        ..lineTo(17.9, 9.2),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TeklynPin oldDelegate) => oldDelegate.color != color;
}

class FirstRunButton extends StatelessWidget {
  const FirstRunButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.pill = false,
    this.showArrow = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool pill;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: FirstRunColors.blue,
        foregroundColor: Colors.white,
        disabledBackgroundColor: loading
            ? const Color(0xFF4568FE)
            : const Color(0xFFE7EAF0),
        disabledForegroundColor: loading
            ? Colors.white
            : FirstRunColors.secondary,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(pill ? 28 : 13),
        ),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      onPressed: loading ? null : onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: Text(label, textAlign: TextAlign.center)),
          if (loading || (showArrow && onPressed != null))
            const SizedBox(width: 9),
          if (loading)
            const SizedBox.square(
              dimension: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          else if (showArrow && onPressed != null)
            const Icon(Icons.arrow_forward_rounded, size: 17),
        ],
      ),
    );
  }
}

class FirstRunDots extends StatelessWidget {
  const FirstRunDots({
    super.key,
    required this.active,
    this.onGradient = false,
  });

  final int active;
  final bool onGradient;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (index) {
        final selected = active == index;
        final color = onGradient ? Colors.white : FirstRunColors.blue;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsetsDirectional.only(end: 5),
          width: selected ? 22 : 5,
          height: 5,
          decoration: BoxDecoration(
            color: selected
                ? color
                : onGradient
                ? Colors.white38
                : const Color(0xFFCBD5E1),
            borderRadius: BorderRadius.circular(6),
          ),
        );
      }),
    );
  }
}

InputDecoration firstRunInput({
  required String hint,
  required IconData icon,
  bool invalid = false,
  bool active = false,
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(
      color: invalid
          ? FirstRunColors.error
          : active
          ? FirstRunColors.blue
          : FirstRunColors.border,
    ),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: FirstRunColors.secondary, fontSize: 13),
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    isDense: true,
    prefixIcon: Icon(
      icon,
      size: 19,
      color: active ? FirstRunColors.blue : FirstRunColors.secondary,
    ),
    prefixIconConstraints: const BoxConstraints(minWidth: 45, minHeight: 46),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(
        color: invalid ? FirstRunColors.error : FirstRunColors.blue,
        width: 1.4,
      ),
    ),
  );
}
