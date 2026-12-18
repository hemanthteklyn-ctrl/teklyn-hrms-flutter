import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/env_config.dart';
import '../../controllers/first_run_controller.dart';
import '../../models/field_work.dart';
import '../../models/workspace.dart';
import '../../widgets/employee_auth_components.dart';
import '../../widgets/first_run_components.dart';
import '../attendance/attendance_components.dart';

Widget fieldScope(
  BuildContext context,
  Widget Function(WorkspaceMembership) builder,
) {
  final member = context.select((FirstRunController flow) => flow.membership);
  if (member == null) return const SizedBox.shrink();
  return KeyedSubtree(
    key: ValueKey((member.workspaceId, member.clerkUserId)),
    child: builder(member),
  );
}

class FieldMapPin {
  const FieldMapPin(
    this.point, {
    this.color = FirstRunColors.blue,
    this.onTap,
    this.selected = false,
  });
  final LatLng point;
  final Color color;
  final VoidCallback? onTap;
  final bool selected;
}

class FieldMap extends StatelessWidget {
  const FieldMap({
    super.key,
    required this.pins,
    this.center,
    this.controller,
    this.interactive = true,
    this.onTap,
    this.onPan,
  });
  final List<FieldMapPin> pins;
  final LatLng? center;
  final MapController? controller;
  final bool interactive;
  final ValueChanged<LatLng>? onTap;
  final ValueChanged<LatLng>? onPan;

  LatLng _visible(LatLng position) =>
      LatLng(position.latitude.clamp(-85, 85).toDouble(), position.longitude);

  @override
  Widget build(BuildContext context) {
    final bounds = pins.length < 2
        ? null
        : LatLngBounds.fromPoints(
            pins.map((pin) => _visible(pin.point)).toList(),
          );
    final tiles =
        EnvConfig.journeyTileUrl.startsWith('https://') &&
        EnvConfig.journeyTileAttribution.isNotEmpty;
    final point = center ?? pins.firstOrNull?.point;
    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: controller,
          options: MapOptions(
            initialCenter: point == null
                ? const LatLng(20, 0)
                : _visible(point),
            initialZoom: point == null ? 2 : 15,
            initialCameraFit: bounds != null && bounds.east - bounds.west < 180
                ? CameraFit.bounds(
                    bounds: bounds,
                    padding: const EdgeInsets.all(45),
                    maxZoom: 16,
                  )
                : null,
            interactionOptions: InteractionOptions(
              flags: interactive
                  ? InteractiveFlag.all & ~InteractiveFlag.rotate
                  : InteractiveFlag.none,
            ),
            backgroundColor: const Color(0xFFE6ECF6),
            onTap: (_, point) => onTap?.call(point),
            onPositionChanged: (camera, gesture) {
              if (gesture) onPan?.call(camera.center);
            },
          ),
          children: [
            if (tiles)
              TileLayer(
                urlTemplate: EnvConfig.journeyTileUrl,
                userAgentPackageName: 'com.example.attendence_poc',
              )
            else
              const IgnorePointer(child: CustomPaint(painter: _FieldGrid())),
            MarkerLayer(
              markers: [
                for (final pin in pins)
                  Marker(
                    point: _visible(pin.point),
                    width: 38,
                    height: 38,
                    child: GestureDetector(
                      onTap: pin.onTap,
                      child: Icon(
                        Icons.location_on,
                        size: pin.selected ? 37 : 29,
                        color: pin.selected ? FirstRunColors.ink : pin.color,
                        shadows: const [
                          Shadow(color: Colors.white, blurRadius: 5),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        PositionedDirectional(
          bottom: 6,
          end: 7,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .94),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
              child: Text(
                tiles ? EnvConfig.journeyTileAttribution : 'Location grid',
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FieldGrid extends CustomPainter {
  const _FieldGrid();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: .75);
    for (var x = 0.0; x < size.width; x += 34) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y < size.height; y += 34) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_FieldGrid oldDelegate) => false;
}

class FieldCustomerTile extends StatelessWidget {
  const FieldCustomerTile({
    super.key,
    required this.name,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });
  final String name;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
    return ListTile(
      onTap: onTap,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
      leading: CircleAvatar(
        backgroundColor: const Color(0xFFE9EDFF),
        foregroundColor: FirstRunColors.blue,
        child: Text(
          initials,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
        ),
      ),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: trailing,
    );
  }
}

class FieldError extends StatelessWidget {
  const FieldError(this.message, {super.key, this.retry});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AuthNotice(message),
      if (retry != null)
        TextButton(onPressed: retry, child: const Text('Retry')),
    ],
  );
}

Future<void> launchFieldAction(BuildContext context, Uri uri) async {
  var success = false;
  try {
    success = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // The platform may have no handler for this action.
  }
  if (!success && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Couldn’t open this action.')));
  }
}

Future<void> customerDirections(BuildContext context, LatLng point) =>
    launchFieldAction(
      context,
      Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': '${point.latitude},${point.longitude}',
        'travelmode': 'driving',
      }),
    );

String fieldTime(DateTime timestamp, FieldVisit visit) =>
    DateFormat.Hm().format(timestamp.toUtc().add(visit.utcOffset));

Color customerStatusColor(FieldCustomer customer) => customer.due
    ? attendanceOrange
    : customer.lastVisited == null
    ? FirstRunColors.blue
    : attendanceSuccess;
