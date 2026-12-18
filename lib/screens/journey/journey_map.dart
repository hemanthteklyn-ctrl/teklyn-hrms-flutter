import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../config/env_config.dart';
import '../../models/attendance.dart';
import '../../models/journey.dart';
import '../../widgets/first_run_components.dart';

class JourneyMap extends StatefulWidget {
  const JourneyMap({
    super.key,
    required this.route,
    required this.site,
    this.paused = false,
    this.interactive = true,
    this.recenter = true,
    this.playback,
  });

  final JourneyRoute route;
  final AttendanceWorksite? site;
  final bool paused;
  final bool interactive;
  final bool recenter;
  final JourneyPoint? playback;

  @override
  State<JourneyMap> createState() => _JourneyMapState();
}

class _JourneyMapState extends State<JourneyMap> {
  final _map = MapController();
  bool _ready = false;
  bool _follow = true;

  LatLng _point(JourneyPoint point) =>
      LatLng(point.latitude.clamp(-85, 85).toDouble(), point.longitude);

  LatLng get _center {
    if (widget.route.points.lastOrNull case final last?) return _point(last);
    final site = widget.site;
    return site == null
        ? const LatLng(0, 0)
        : LatLng(site.latitude.clamp(-85, 85).toDouble(), site.longitude);
  }

  CameraFit? get _fit {
    final points = widget.route.points.map(_point).toList();
    if (points.length < 2) return null;
    final bounds = LatLngBounds.fromPoints(points);
    if (bounds.east - bounds.west > 180) return null;
    return CameraFit.bounds(
      bounds: bounds,
      padding: const EdgeInsets.all(54),
      maxZoom: 16,
    );
  }

  void _recenter() {
    if (!_ready || !mounted) return;
    _follow = true;
    if (_fit case final fit?) {
      _map.fitCamera(fit);
    } else {
      _map.move(
        _center,
        widget.site == null && widget.route.points.isEmpty ? 3 : 15,
      );
    }
  }

  @override
  void didUpdateWidget(JourneyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_follow &&
        (oldWidget.route.points.lastOrNull?.id !=
                widget.route.points.lastOrNull?.id ||
            oldWidget.site?.id != widget.site?.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _recenter());
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.playback ?? widget.route.points.lastOrNull;
    final hasLocation = location != null || widget.site != null;
    final showTiles =
        EnvConfig.journeyTileUrl.startsWith('https://') &&
        EnvConfig.journeyTileAttribution.isNotEmpty &&
        hasLocation;
    final pathColor = widget.paused
        ? const Color(0xFF8794AD)
        : FirstRunColors.blue;
    final first = widget.route.points.firstOrNull;
    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: _center,
            initialZoom: hasLocation ? 15 : 3,
            initialCameraFit: _fit,
            backgroundColor: Colors.transparent,
            interactionOptions: InteractionOptions(
              flags: widget.interactive
                  ? InteractiveFlag.all & ~InteractiveFlag.rotate
                  : InteractiveFlag.none,
            ),
            onMapReady: () => _ready = true,
            onPositionChanged: (_, gesture) {
              if (gesture) _follow = false;
            },
          ),
          children: [
            if (showTiles)
              TileLayer(
                urlTemplate: EnvConfig.journeyTileUrl,
                userAgentPackageName: 'com.example.attendence_poc',
              )
            else
              const IgnorePointer(child: CustomPaint(painter: _MapGrid())),
            PolylineLayer(
              polylines: [
                for (final line in widget.route.lines)
                  Polyline(
                    points: line.map(_point).toList(),
                    color: pathColor,
                    strokeWidth: 4,
                    borderColor: Colors.white,
                    borderStrokeWidth: 2,
                  ),
              ],
            ),
            MarkerLayer(
              markers: [
                if (first != null && first != location)
                  Marker(
                    point: _point(first),
                    width: 24,
                    height: 24,
                    child: _MapPin(
                      color: pathColor,
                      icon: Icons.play_arrow_rounded,
                    ),
                  ),
                for (final stop in widget.route.stops)
                  Marker(
                    point: _point(stop.first),
                    width: 23,
                    height: 23,
                    child: const _MapPin(
                      color: Color(0xFFDD8917),
                      icon: Icons.pause_rounded,
                    ),
                  ),
                if (hasLocation)
                  Marker(
                    point: location == null ? _center : _point(location),
                    width: 30,
                    height: 30,
                    child: _MapPin(
                      color: pathColor,
                      icon: location == null
                          ? Icons.apartment
                          : Icons.radio_button_checked,
                    ),
                  ),
              ],
            ),
          ],
        ),
        PositionedDirectional(
          bottom: 7,
          end: 7,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .92),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                showTiles ? EnvConfig.journeyTileAttribution : 'Route view',
                style: const TextStyle(
                  color: FirstRunColors.secondary,
                  fontSize: 10,
                ),
              ),
            ),
          ),
        ),
        if (widget.recenter && hasLocation)
          PositionedDirectional(
            top: 10,
            end: 12,
            child: IconButton.filled(
              tooltip: 'Recenter map',
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: FirstRunColors.ink,
              ),
              onPressed: _recenter,
              icon: const Icon(Icons.my_location, size: 18),
            ),
          ),
      ],
    );
  }
}

class _MapPin extends StatelessWidget {
  const _MapPin({required this.color, required this.icon});
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
    ),
    child: Icon(icon, size: 13, color: Colors.white),
  );
}

class _MapGrid extends CustomPainter {
  const _MapGrid();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(const Color(0xFFE8EDF5), BlendMode.src);
    final grid = Paint()
      ..color = const Color(0xFFF7F9FD)
      ..strokeWidth = 1;
    for (double x = 0; x <= size.width; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y <= size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(_MapGrid oldDelegate) => false;
}
