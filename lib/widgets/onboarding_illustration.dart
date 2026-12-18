import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import 'first_run_components.dart';

/// The sample cards are part of the onboarding artwork.
class OnboardingIllustration extends StatelessWidget {
  const OnboardingIllustration({super.key, required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final copy = AppLocalizations.of(context);
    final layers = switch (index) {
      0 => [
        const Positioned(
          left: 20,
          right: 20,
          top: 22,
          height: 252,
          child: ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(20)),
            child: CustomPaint(painter: _RouteMap()),
          ),
        ),
        PositionedDirectional(
          start: 22,
          top: 236,
          width: 205,
          child: _PreviewCard(
            icon: Icons.login_rounded,
            color: _green,
            background: _mint,
            title: copy.checkedIn,
            subtitle: copy.sampleCheckIn,
          ),
        ),
        PositionedDirectional(
          end: 28,
          top: 310,
          width: 151,
          child: _PreviewCard(
            icon: Icons.route_outlined,
            color: FirstRunColors.blue,
            background: _blueTint,
            title: copy.sampleDistance,
            subtitle: copy.trackedToday,
          ),
        ),
      ],
      1 => [
        PositionedDirectional(
          start: 40,
          end: 40,
          top: 48,
          child: _PreviewCard(
            icon: Icons.event_busy_outlined,
            color: Color(0xFFC76864),
            background: Color(0xFFFFEEEC),
            title: copy.casualLeave,
            subtitle: copy.sampleLeaveDates,
            footer: _StatusRow(
              label: copy.rajaMistry,
              status: copy.approved,
              color: _green,
              background: _mint,
            ),
          ),
        ),
        PositionedDirectional(
          start: 70,
          end: 30,
          top: 197,
          child: _PreviewCard(
            icon: Icons.receipt_long_outlined,
            color: Color(0xFF865BDF),
            background: Color(0xFFF2EAFE),
            title: copy.travelClaim,
            subtitle: copy.receiptAttached,
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  copy.sampleTravelAmount,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                _StatusChip(
                  label: copy.pendingReview,
                  color: _amber,
                  background: _peach,
                ),
              ],
            ),
          ),
        ),
        PositionedDirectional(
          end: 39,
          bottom: 33,
          child: _Bubble(
            copy.approvalsWaiting,
            Icons.notifications_none_rounded,
            FirstRunColors.blue,
          ),
        ),
      ],
      _ => [
        PositionedDirectional(
          start: 40,
          end: 40,
          top: 56,
          child: _PreviewCard(
            icon: Icons.wifi_off_rounded,
            color: _amber,
            background: _peach,
            title: copy.noNetwork,
            subtitle: copy.trackingOffline,
            footer: _StatusRow(
              label: copy.sampleOffline,
              status: copy.queued,
              color: FirstRunColors.secondary,
              background: FirstRunColors.quiet,
            ),
          ),
        ),
        PositionedDirectional(
          start: 69,
          end: 30,
          top: 211,
          child: _PreviewCard(
            icon: Icons.sync_rounded,
            color: _green,
            background: _mint,
            title: copy.backOnline,
            subtitle: copy.everythingSynced,
          ),
        ),
        PositionedDirectional(
          end: 72,
          bottom: 44,
          child: _Bubble(
            copy.noItemsPending,
            Icons.check_circle_outline_rounded,
            _green,
          ),
        ),
      ],
    };

    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: 350 / 400,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFEBEEFE), Color(0xFFF0EAFE)],
            ),
            borderRadius: BorderRadius.circular(32),
          ),
          child: MediaQuery.withNoTextScaling(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 350,
                height: 400,
                child: Stack(children: layers),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _mint = Color(0xFFE4F7EE);
const _green = Color(0xFF22A56E);
const _peach = Color(0xFFFFF2E1);
const _amber = Color(0xFFC96911);
const _blueTint = Color(0xFFEBF1FE);

BoxDecoration _cardDecoration(double radius) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(radius),
  boxShadow: const [
    BoxShadow(color: Color(0x111D2859), blurRadius: 10, offset: Offset(0, 3)),
  ],
);

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.subtitle,
    this.footer,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String title;
  final String subtitle;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Container(
    decoration: _cardDecoration(19),
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              height: 34,
              width: 34,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: color),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 10,
                      color: FirstRunColors.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (footer case final footer?) ...[const SizedBox(height: 11), footer],
      ],
    ),
  );
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.label,
    required this.status,
    required this.color,
    required this.background,
  });

  final String label;
  final String status;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 10, color: FirstRunColors.secondary),
        ),
      ),
      const SizedBox(width: 5),
      _StatusChip(label: status, color: color, background: background),
    ],
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, color: color, size: 5),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 9,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    decoration: _cardDecoration(24),
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

class _RouteMap extends CustomPainter {
  const _RouteMap();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 310, size.height / 252);
    canvas.drawColor(const Color(0xFFEBEFF4), BlendMode.src);
    final cityBlock = Paint()..color = const Color(0xFFE0E6ED);
    for (final block in const [
      Rect.fromLTWH(0, 0, 30, 92),
      Rect.fromLTWH(52, 0, 44, 38),
      Rect.fromLTWH(150, 0, 58, 38),
      Rect.fromLTWH(81, 91, 34, 55),
      Rect.fromLTWH(153, 149, 63, 28),
      Rect.fromLTWH(280, 83, 30, 78),
      Rect.fromLTWH(17, 99, 21, 57),
      Rect.fromLTWH(235, 183, 75, 48),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(block, const Radius.circular(5)),
        cityBlock,
      );
    }
    canvas.drawRect(
      const Rect.fromLTWH(217, 0, 93, 56),
      Paint()..color = const Color(0xFFD5F0DE),
    );
    final streets = Paint()
      ..color = Colors.white
      ..strokeWidth = 6;
    canvas.drawLine(const Offset(39, 0), const Offset(42, 252), streets);
    canvas.drawLine(const Offset(65, 40), const Offset(65, 252), streets);
    canvas.drawLine(const Offset(210, 0), const Offset(212, 252), streets);
    canvas.drawLine(const Offset(258, 0), const Offset(277, 252), streets);
    canvas.drawLine(const Offset(0, 89), const Offset(310, 63), streets);
    canvas.drawLine(const Offset(0, 172), const Offset(310, 161), streets);
    canvas.drawLine(const Offset(0, 213), const Offset(310, 204), streets);
    final avenues = Paint()
      ..color = const Color(0xFFFFDEA0)
      ..strokeWidth = 3;
    canvas.drawLine(const Offset(0, 78), const Offset(310, 44), avenues);
    canvas.drawLine(const Offset(124, 0), const Offset(127, 252), avenues);

    final route = Path()
      ..moveTo(32, 212)
      ..cubicTo(75, 197, 103, 135, 141, 130)
      ..cubicTo(185, 126, 226, 129, 244, 75)
      ..cubicTo(265, 28, 283, 28, 301, 28);
    final routePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      route,
      routePaint
        ..color = Colors.white
        ..strokeWidth = 8,
    );
    canvas.drawPath(
      route,
      routePaint
        ..color = FirstRunColors.blue
        ..strokeWidth = 4,
    );
    final outer = Paint()..color = Colors.white;
    for (final node in const [
      (position: Offset(32, 212), radius: 14.0, color: _green),
      (position: Offset(141, 130), radius: 14.0, color: FirstRunColors.blue),
      (position: Offset(242, 76), radius: 28.0, color: FirstRunColors.blue),
    ]) {
      canvas.drawCircle(node.position, node.radius + 3, outer);
      canvas.drawCircle(
        node.position,
        node.radius,
        Paint()..color = node.color,
      );
      canvas.drawCircle(node.position, node.radius * .36, outer);
      canvas.drawCircle(
        node.position,
        node.radius * .20,
        Paint()..color = node.color,
      );
    }
  }

  @override
  bool shouldRepaint(_RouteMap oldDelegate) => false;
}
