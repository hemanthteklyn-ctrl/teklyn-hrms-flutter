import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/attendance.dart';
import '../../widgets/first_run_components.dart';
import 'office_maps_browser_stub.dart'
    if (dart.library.js_interop) 'office_maps_browser.dart';

String formatDistanceMetres(double value) => !value.isFinite
    ? '--'
    : value >= 1000
    ? '${(value / 1000).toStringAsFixed(1)} km'
    : '${value.round()} m';

String? formatTravelDuration(int? seconds) {
  if (seconds == null || seconds <= 0) return null;
  if (seconds < 60) return '< 1 min';
  final totalMinutes = (seconds / 60).ceil();
  if (totalMinutes < 60) return '$totalMinutes min';
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  return minutes == 0 ? '${hours}h' : '${hours}h ${minutes}m';
}

bool movedForRoute(AttendanceFix a, AttendanceFix b) {
  if (!a.latitude.isFinite ||
      !a.longitude.isFinite ||
      !b.latitude.isFinite ||
      !b.longitude.isFinite) {
    return false;
  }
  return Geolocator.distanceBetween(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
      ) >=
      50;
}

class OfficeRoute {
  const OfficeRoute(this.metres, this.seconds, this.points);

  final double metres;
  final int? seconds;
  final List<LatLng> points;

  factory OfficeRoute.fromJson(Map<String, dynamic> row) {
    final rawMetres = row['metres'];
    if (rawMetres is! num || !rawMetres.isFinite || rawMetres < 0) {
      throw const FormatException('Invalid route distance');
    }
    final rawSeconds = row['seconds'];
    final seconds = rawSeconds is num && rawSeconds.isFinite && rawSeconds > 0
        ? rawSeconds.ceil()
        : null;
    final rawCoordinates = row['coordinates'];
    if (rawCoordinates is! List) {
      throw const FormatException('Missing route coordinates');
    }
    final points = <LatLng>[];
    for (final entry in rawCoordinates) {
      if (entry is List && entry.length >= 2) {
        final lng = entry[0];
        final lat = entry[1];
        if (lat is num &&
            lng is num &&
            lat.isFinite &&
            lng.isFinite &&
            lat.abs() <= 90 &&
            lng.abs() <= 180) {
          points.add(LatLng(lat.toDouble(), lng.toDouble()));
        }
      }
    }
    if (points.length < 2) {
      throw const FormatException(
        'Route must include at least two coordinates',
      );
    }
    return OfficeRoute(rawMetres.toDouble(), seconds, points);
  }
}

Uri buildOfficeNavigationUri({
  required AttendanceWorksite site,
  AttendanceFix? fix,
}) {
  final hasOrigin =
      fix != null &&
      fix.latitude.isFinite &&
      fix.longitude.isFinite &&
      fix.latitude.abs() <= 90 &&
      fix.longitude.abs() <= 180;
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    if (hasOrigin) 'origin': '${fix.latitude},${fix.longitude}',
    'destination': '${site.latitude},${site.longitude}',
    'travelmode': 'driving',
    'dir_action': 'navigate',
  });
}

Future<bool> openOfficeNavigation(
  AttendanceWorksite site, [
  AttendanceFix? fix,
]) async {
  if (!site.hasValidCoordinates) return false;
  final webUri = buildOfficeNavigationUri(site: site, fix: fix);
  try {
    if (await launchUrl(webUri, mode: LaunchMode.externalApplication)) {
      return true;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final nativeNav = Uri.parse(
        'google.navigation:q=${site.latitude},${site.longitude}&mode=d',
      );
      if (await launchUrl(nativeNav, mode: LaunchMode.externalApplication)) {
        return true;
      }
    }
    return await launchUrl(webUri, mode: LaunchMode.platformDefault);
  } catch (_) {
    return false;
  }
}

class OfficeMap extends StatefulWidget {
  const OfficeMap({
    super.key,
    required this.site,
    required this.fix,
    required this.route,
    this.checkResult,
    this.topPadding = 0,
    this.bottomPadding = 0,
    this.controlsBottomOffset = 16,
    this.mapsConfiguredOverride,
    this.unavailableBuilder,
  });

  final AttendanceWorksite site;
  final AttendanceFix? fix;
  final OfficeRoute? route;
  final LocationCheck? checkResult;
  final double topPadding;
  final double bottomPadding;
  final double controlsBottomOffset;
  final bool? mapsConfiguredOverride;
  final WidgetBuilder? unavailableBuilder;

  @override
  State<OfficeMap> createState() => _OfficeMapState();
}

class _OfficeMapState extends State<OfficeMap> {
  GoogleMapController? _controller;
  late Future<bool> _ready;
  Timer? _configTimeout;
  bool _userInteracted = false;

  @override
  void initState() {
    super.initState();
    _ready = _configured();
  }

  @override
  void dispose() {
    _configTimeout?.cancel();
    _configTimeout = null;
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  Future<bool> _configured() async {
    _configTimeout?.cancel();
    if (!widget.site.hasValidCoordinates) return false;
    if (widget.mapsConfiguredOverride != null) {
      return widget.mapsConfiguredOverride!;
    }
    if (kIsWeb) return loadBrowserOfficeMap();
    if (![
      TargetPlatform.android,
      TargetPlatform.iOS,
    ].contains(defaultTargetPlatform)) {
      return false;
    }
    final completer = Completer<bool>();
    _configTimeout = Timer(const Duration(milliseconds: 250), () {
      if (!completer.isCompleted) completer.complete(false);
    });
    try {
      unawaited(
        const MethodChannel('teklyn_hr/device_setup')
            .invokeMethod<bool>('mapsConfigured')
            .then(
              (value) {
                _configTimeout?.cancel();
                if (!completer.isCompleted) completer.complete(value ?? false);
              },
              onError: (_) {
                _configTimeout?.cancel();
                if (!completer.isCompleted) completer.complete(false);
              },
            ),
      );
    } catch (_) {
      _configTimeout?.cancel();
      if (!completer.isCompleted) completer.complete(false);
    }
    return completer.future;
  }

  @override
  void didUpdateWidget(OfficeMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mapsConfiguredOverride != oldWidget.mapsConfiguredOverride) {
      _ready = _configured();
    }
    final routeChanged =
        widget.route != oldWidget.route && widget.route != null;
    final gotFirstFix = oldWidget.fix == null && widget.fix != null;
    final checkChanged = widget.checkResult != oldWidget.checkResult;
    if (routeChanged) {
      _userInteracted = false;
      unawaited(_fitCamera());
    } else if ((gotFirstFix || checkChanged) && !_userInteracted) {
      unawaited(_fitCamera());
    }
  }

  AttendanceFix? get _validFix {
    final fix = widget.fix;
    if (fix == null ||
        !fix.latitude.isFinite ||
        !fix.longitude.isFinite ||
        fix.latitude.abs() > 90 ||
        fix.longitude.abs() > 180) {
      return null;
    }
    return fix;
  }

  Future<void> _animate(CameraUpdate update) async {
    final controller = _controller;
    if (controller == null || !mounted) return;
    try {
      await controller.animateCamera(update);
    } catch (_) {
      // Ignore camera animation errors if map controller detaches mid-frame.
    }
  }

  Future<void> _fitCamera() async {
    final site = widget.site;
    if (!site.hasValidCoordinates) return;
    final office = LatLng(site.latitude, site.longitude);
    final route = widget.route;
    if (route != null && route.points.length >= 2) {
      await _animate(
        CameraUpdate.newLatLngBounds(_boundsFor(route.points), 56),
      );
      return;
    }
    final fix = _validFix;
    if (fix == null) {
      await _animate(CameraUpdate.newLatLngZoom(office, 16.2));
      return;
    }
    final employee = LatLng(fix.latitude, fix.longitude);
    final metres = site.distanceFrom(fix);
    if (metres <= math.max(site.radius * 1.15, 110)) {
      await _animate(CameraUpdate.newLatLngZoom(office, 17.0));
      return;
    }
    await _animate(
      CameraUpdate.newLatLngBounds(_boundsFor([office, employee]), 64),
    );
  }

  Future<void> _centerOnEmployee() async {
    final fix = _validFix;
    if (fix == null) {
      if (widget.site.hasValidCoordinates) {
        await _animate(
          CameraUpdate.newLatLngZoom(
            LatLng(widget.site.latitude, widget.site.longitude),
            16.5,
          ),
        );
      }
      return;
    }
    _userInteracted = true;
    await _animate(
      CameraUpdate.newLatLngZoom(LatLng(fix.latitude, fix.longitude), 17.2),
    );
  }

  LatLngBounds _boundsFor(List<LatLng> points) {
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final p in points.skip(1)) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }
    const minSpan = 0.0018;
    if ((maxLat - minLat) < minSpan) {
      final pad = (minSpan - (maxLat - minLat)) / 2;
      minLat -= pad;
      maxLat += pad;
    }
    if ((maxLng - minLng) < minSpan) {
      final pad = (minSpan - (maxLng - minLng)) / 2;
      minLng -= pad;
      maxLng += pad;
    }
    return LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
  }

  @override
  Widget build(BuildContext context) {
    final site = widget.site;
    if (!site.hasValidCoordinates) {
      return _StatusFallback(
        key: const ValueKey('office_map_invalid_site'),
        bottomPadding: widget.bottomPadding,
        icon: Icons.wrong_location_outlined,
        title: 'Invalid office coordinates',
        subtitle: 'The registered office location is outside valid map coordinates. Contact your workspace administrator.',
      );
    }

    if (widget.mapsConfiguredOverride != null) {
      return widget.mapsConfiguredOverride!
          ? _buildGoogleMap(context)
          : _buildUnavailable(context);
    }

    return FutureBuilder<bool>(
      future: _ready,
      builder: (context, state) {
        if (!state.hasData) {
          return const ColoredBox(color: Color(0xFFEAF0F6));
        }
        if (state.data != true) {
          return _buildUnavailable(context);
        }
        return _buildGoogleMap(context);
      },
    );
  }

  Widget _buildUnavailable(BuildContext context) {
    if (widget.unavailableBuilder != null) {
      return widget.unavailableBuilder!(context);
    }
    if (widget.topPadding > 100) {
      // The compact overlay already lists office, GPS and distance. Leave the
      // middle of the viewport free of configuration text behind the sheet.
      return ColoredBox(
        key: const ValueKey('office_map_unconfigured'),
        color: const Color(0xFFEFF3F8),
        child: Padding(
          padding: EdgeInsets.only(
            top: widget.topPadding + MediaQuery.paddingOf(context).top + 12,
          ),
          child: const Align(
            alignment: Alignment.topCenter,
            child: Text(
              'Map unavailable · Expand for details',
              style: TextStyle(color: FirstRunColors.secondary, fontSize: 12),
            ),
          ),
        ),
      );
    }
    final site = widget.site;
    final fix = _validFix;
    final distanceLabel = fix == null
        ? null
        : formatDistanceMetres(site.distanceFrom(fix));
    return _StatusFallback(
      key: const ValueKey('office_map_unconfigured'),
      bottomPadding: widget.bottomPadding,
      icon: Icons.map_outlined,
      title: 'Google Maps key required for map tiles',
      subtitle: 'Configure OFFICE_MAPS_ANDROID_KEY (Android) or Google Maps JS key (Web) to display interactive Google Maps roads and buildings.',
      details: [
        'Office: ${site.latitude.toStringAsFixed(5)}, ${site.longitude.toStringAsFixed(5)} (${formatDistanceMetres(site.radius)} radius)',
        if (fix != null)
          'Your GPS: ${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)} ($distanceLabel away)',
      ],
    );
  }

  Widget _buildGoogleMap(BuildContext context) {
    final site = widget.site;
    final office = LatLng(site.latitude, site.longitude);
    final fix = _validFix;
    final employee = fix == null ? null : LatLng(fix.latitude, fix.longitude);
    final route = widget.route;
    final inside = widget.checkResult == LocationCheck.eligible;
    final geofenceStroke = inside
        ? const Color(0xFF0E7C5B)
        : const Color(0xFF1D63DC);
    final geofenceFill = inside
        ? const Color(0x2812946E)
        : const Color(0x1E2F5BFF);

    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerDown: (_) => _userInteracted = true,
          child: GoogleMap(
            mapType: MapType.normal,
            buildingsEnabled: true,
            compassEnabled: true,
            rotateGesturesEnabled: true,
            tiltGesturesEnabled: false,
            zoomGesturesEnabled: true,
            scrollGesturesEnabled: true,
            mapToolbarEnabled: false,
            myLocationEnabled: !kIsWeb && fix != null,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            padding: EdgeInsets.only(
              top: widget.topPadding,
              bottom: widget.bottomPadding,
            ),
            initialCameraPosition: CameraPosition(
              target: employee ?? office,
              zoom: 16.2,
            ),
            onMapCreated: (controller) {
              _controller = controller;
              unawaited(_fitCamera());
            },
            markers: {
              Marker(
                markerId: const MarkerId('office'),
                position: office,
                icon: BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueRed,
                ),
                infoWindow: InfoWindow(
                  title: site.name,
                  snippet:
                      site.address ??
                      'Office geofence (${formatDistanceMetres(site.radius)})',
                ),
              ),
              if (employee != null && fix != null)
                Marker(
                  markerId: const MarkerId('employee'),
                  position: employee,
                  anchor: const Offset(0.5, 0.5),
                  icon: BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueAzure,
                  ),
                  infoWindow: InfoWindow(
                    title: 'Your Location',
                    snippet:
                        '${formatDistanceMetres(site.distanceFrom(fix))} from office',
                  ),
                ),
            },
            circles: {
              Circle(
                circleId: const CircleId('office_geofence'),
                center: office,
                radius: site.radius,
                fillColor: geofenceFill,
                strokeColor: geofenceStroke,
                strokeWidth: 2,
              ),
              if (employee != null && fix != null) ...[
                Circle(
                  circleId: const CircleId('employee_accuracy'),
                  center: employee,
                  radius: fix.accuracy.clamp(4.0, 250.0),
                  fillColor: const Color(0x1E1D63DC),
                  strokeColor: const Color(0x701D63DC),
                  strokeWidth: 1,
                ),
                Circle(
                  circleId: const CircleId('employee_dot'),
                  center: employee,
                  radius: 5,
                  fillColor: const Color(0xFF1D63DC),
                  strokeColor: Colors.white,
                  strokeWidth: 2,
                ),
              ],
            },
            polylines: {
              if (route != null && route.points.length >= 2)
                Polyline(
                  polylineId: const PolylineId('office_route'),
                  points: route.points,
                  color: const Color(0xFF1D63DC),
                  width: 6,
                  geodesic: true,
                  startCap: Cap.roundCap,
                  endCap: Cap.roundCap,
                  jointType: JointType.round,
                ),
            },
          ),
        ),
        Positioned(
          right: 12,
          bottom: widget.controlsBottomOffset,
          child: Material(
            color: Colors.white.withValues(alpha: 0.96),
            elevation: 3,
            shadowColor: Colors.black26,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: FirstRunColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Zoom in',
                  icon: const Icon(Icons.add, size: 20),
                  color: FirstRunColors.ink,
                  onPressed: () => _animate(CameraUpdate.zoomIn()),
                ),
                const Divider(height: 1, thickness: 1, indent: 8, endIndent: 8),
                IconButton(
                  tooltip: 'Zoom out',
                  icon: const Icon(Icons.remove, size: 20),
                  color: FirstRunColors.ink,
                  onPressed: () => _animate(CameraUpdate.zoomOut()),
                ),
                const Divider(height: 1, thickness: 1, indent: 8, endIndent: 8),
                IconButton(
                  tooltip: 'Center on my location',
                  icon: const Icon(Icons.my_location, size: 20),
                  color: FirstRunColors.blue,
                  onPressed: _centerOnEmployee,
                ),
                const Divider(height: 1, thickness: 1, indent: 8, endIndent: 8),
                IconButton(
                  tooltip: route != null
                      ? 'Fit route on map'
                      : 'Show office geofence',
                  icon: const Icon(
                    Icons.center_focus_strong_outlined,
                    size: 20,
                  ),
                  color: FirstRunColors.ink,
                  onPressed: () {
                    _userInteracted = false;
                    unawaited(_fitCamera());
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusFallback extends StatelessWidget {
  const _StatusFallback({
    super.key,
    required this.bottomPadding,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.details = const [],
  });

  final double bottomPadding;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFEFF3F8),
      padding: EdgeInsets.fromLTRB(20, 88, 20, bottomPadding + 20),
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: FirstRunColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 32, color: FirstRunColors.blue),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: FirstRunColors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: FirstRunColors.secondary,
                      fontSize: 12.5,
                    ),
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final item in details)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          item,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: FirstRunColors.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
