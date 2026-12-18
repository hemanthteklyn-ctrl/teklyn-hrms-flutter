import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, StorageException;
import 'package:uuid/uuid.dart';

import '../../config/office_geofence_config.dart';
import '../../controllers/journey_controller.dart';
import '../../controllers/login_controller.dart';
import '../../models/attendance.dart';
import '../../models/attendance_history.dart';
import '../../models/auth_user.dart';
import '../../models/workspace.dart';
import '../../services/attendance_device.dart';
import '../../services/attendance_service.dart';
import '../../widgets/employee_auth_components.dart';
import '../../widgets/first_run_components.dart';
import 'office_map.dart';

class CheckInPage extends StatefulWidget {
  const CheckInPage({
    super.key,
    required this.member,
    required this.site,
    required this.service,
    required this.device,
    required this.planCount,
    this.initialRemotePending = false,
    this.officeMapsConfiguredOverride,
    this.geofenceConfig,
    this.navigationLauncher,
  });

  final WorkspaceMembership member;
  final AttendanceWorksite site;
  final AttendanceService service;
  final AttendanceDevice device;
  final int planCount;
  final bool initialRemotePending;
  final bool? officeMapsConfiguredOverride;
  final OfficeGeofenceConfig? geofenceConfig;
  final Future<bool> Function(AttendanceWorksite site, AttendanceFix? fix)?
  navigationLauncher;

  @override
  State<CheckInPage> createState() => _CheckInPageState();
}

class _CheckInPageState extends State<CheckInPage> with WidgetsBindingObserver {
  final _note = TextEditingController();
  final _reason = TextEditingController();
  final _remarks = TextEditingController();
  String? _checkInId;
  final _remoteId = const Uuid().v4();

  late DateTime _requestDate;
  AttendanceFix? _fix;
  LocationProblem? _locationProblem;
  AttendanceSession? _session;
  Uint8List? _selfie;
  bool _locating = false;
  bool _submitting = false;
  bool _remoteForm = false;
  bool _remoteSent = false;
  bool _loadingRemoteStatus = false;
  DateTime? _confirmedAt;
  RemoteWorkStatusInfo? _remoteStatus;
  String? _error;
  OfficeRoute? _route;
  bool _routing = false;
  bool _directions = false;
  bool _fullMap = false;
  AttendanceFix? _routeOrigin;
  Timer? _poll;
  StreamSubscription<AttendanceFix>? _locationSub;
  StreamSubscription<bool>? _serviceSub;
  bool _foreground = true;

  OfficeGeofenceConfig get _config =>
      widget.geofenceConfig ?? OfficeGeofenceConfig.current;

  AttendanceWorksite get _effectiveSite =>
      _config.applyTo(widget.site) ?? widget.site;

  void _discardCapture() {
    _selfie = null;
    _confirmedAt = null;
    _checkInId = null;
  }

  bool get _hasValidSiteConfig =>
      !_config.hasInvalidConfiguration && _effectiveSite.hasValidCoordinates;

  ({String employeeId, String? employeeName}) _employeeIdentity() {
    AuthUser? authUser;
    String? syncedName;
    try {
      final login = context.read<LoginController?>();
      authUser = login?.authenticatedUser;
      syncedName = login?.syncedProfile?.fullName;
    } on ProviderNotFoundException {
      authUser = null;
      syncedName = null;
    }
    final employeeId = (authUser?.employeeId?.trim().isNotEmpty ?? false)
        ? authUser!.employeeId!.trim()
        : widget.member.clerkUserId;
    final candidateName = (syncedName?.trim().isNotEmpty ?? false)
        ? syncedName!.trim()
        : authUser?.displayName.trim();
    return (
      employeeId: employeeId,
      employeeName: (candidateName != null && candidateName.isNotEmpty)
          ? candidateName
          : null,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _requestDate = DateUtils.dateOnly(DateTime.now());
    if (widget.initialRemotePending) {
      _remoteStatus = const RemoteWorkStatusInfo(status: 'pending');
    }
    _startServiceWatcher();
    _startFallbackPolling();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_refresh(requestPermission: true));
      unawaited(_loadRemoteStatus(silent: true));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopLocationUpdates();
    _serviceSub?.cancel();
    _serviceSub = null;
    _note.dispose();
    _reason.dispose();
    _remarks.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    _foreground = active;
    if (active) {
      _startServiceWatcher();
      _startFallbackPolling();
      if (!_submitting && _session == null && !_remoteSent) {
        unawaited(_refresh());
      }
    } else {
      _stopLocationUpdates();
    }
  }

  void _startServiceWatcher() {
    if (_serviceSub != null) return;
    final stream = widget.device.watchLocationService();
    if (stream == null) return;
    _serviceSub = stream.listen((enabled) {
      if (!mounted) return;
      if (!enabled) {
        _stopLocationStreamOnly();
        setState(() {
          _fix = null;
          _locationProblem = LocationProblem.disabled;
          _directions = false;
          _route = null;
          _routeOrigin = null;
        });
      } else if (!_submitting && _session == null && !_remoteSent) {
        unawaited(_refresh());
      }
    }, onError: (_) {});
  }

  void _startLocationStream() {
    if (_locationSub != null ||
        !_foreground ||
        _remoteSent ||
        _session != null) {
      return;
    }
    final stream = widget.device.watchLocation(distanceFilterMeters: 10);
    if (stream == null) return;
    _locationSub = stream.listen(
      (fix) {
        if (!mounted || !_foreground || _remoteSent || _session != null) return;
        _applyFix(fix);
      },
      onError: (Object error) {
        if (!mounted) return;
        if (error is LocationProblem) {
          setState(() {
            _fix = null;
            _locationProblem = error;
          });
        }
      },
    );
  }

  void _startFallbackPolling() {
    _poll?.cancel();
    if (_remoteSent || _session != null) return;
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_foreground || _remoteSent || _session != null) return;
      // When a live distance stream is running cleanly, avoid redundant polling
      // unless the cached reading is nearing staleness.
      final fix = _fix;
      final needsPoll =
          _locationSub == null ||
          fix == null ||
          DateTime.now().difference(fix.capturedAt) >
              const Duration(seconds: 45);
      if (needsPoll) {
        unawaited(_refresh(periodic: true));
      }
    });
  }

  void _stopLocationStreamOnly() {
    _locationSub?.cancel();
    _locationSub = null;
  }

  void _stopLocationUpdates() {
    _poll?.cancel();
    _poll = null;
    _stopLocationStreamOnly();
  }

  void _applyFix(AttendanceFix fix) {
    final site = _effectiveSite;
    final status = site.check(fix, DateTime.now());
    final enteredOffice = status == LocationCheck.eligible;
    setState(() {
      _fix = fix;
      _locationProblem = null;
      if (enteredOffice) {
        _directions = false;
        _route = null;
        _routeOrigin = null;
        if (_remoteForm) {
          _remoteForm = false;
          _error = null;
        }
      }
    });
    if (!enteredOffice &&
        _directions &&
        _routeOrigin != null &&
        movedForRoute(_routeOrigin!, fix)) {
      unawaited(_loadRoute(fix));
    }
  }

  Future<void> _loadRemoteStatus({bool silent = false}) async {
    if (_loadingRemoteStatus) return;
    setState(() {
      _loadingRemoteStatus = true;
      if (!silent) _error = null;
    });
    try {
      final info = await widget.service.remoteRequestDetail(widget.member);
      if (!mounted) return;
      setState(() => _remoteStatus = info);
    } catch (_) {
      if (!mounted || silent) return;
      setState(() {
        _error = 'Could not refresh remote request status. Check your internet connection.';
      });
    } finally {
      if (mounted) setState(() => _loadingRemoteStatus = false);
    }
  }

  Future<void> _loadRoute(AttendanceFix origin) async {
    if (_routing || !_hasValidSiteConfig) return;
    setState(() {
      _routing = true;
      _directions = true;
      _error = null;
    });
    try {
      final result = await widget.service.officeRoute(widget.member, origin);
      final parsed = OfficeRoute.fromJson(result);
      if (mounted && _directions) {
        setState(() {
          _route = parsed;
          _routeOrigin = origin;
        });
      }
    } on OfficeRouteException catch (error) {
      if (mounted && _directions) {
        setState(() {
          _route = null;
          _error = error.message;
        });
      }
    } on FormatException {
      if (mounted && _directions) {
        setState(() {
          _route = null;
          _error = 'Directions unavailable. Could not read route geometry — try opening Google Maps navigation.';
        });
      }
    } catch (_) {
      if (mounted && _directions) {
        setState(() {
          _route = null;
          _error = 'Directions unavailable. Check your connection or open Google Maps.';
        });
      }
    } finally {
      if (mounted) setState(() => _routing = false);
    }
  }

  Future<void> _refresh({
    bool requestPermission = false,
    bool periodic = false,
  }) async {
    if (_locating || _submitting || !mounted) return;
    setState(() {
      _locating = true;
      if (!periodic) _error = null;
      _locationProblem = null;
    });
    try {
      final fix = await widget.device.locate(
        requestPermission: requestPermission,
      );
      if (!mounted) return;
      _applyFix(fix);
      _startLocationStream();
    } on LocationProblem catch (problem) {
      if (mounted) {
        _stopLocationStreamOnly();
        setState(() {
          _fix = null;
          _locationProblem = problem;
          _directions = false;
          _route = null;
          _routeOrigin = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _fix = null;
          _locationProblem = LocationProblem.unavailable;
        });
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  String _composeRemoteNote(String reason, String remarks) {
    final parts = <String>[reason];
    if (remarks.isNotEmpty) {
      parts.add('Remarks: $remarks');
    }
    final today = DateUtils.dateOnly(DateTime.now());
    if (_requestDate != today) {
      parts.add('Date: ${attendanceDate(_requestDate)}');
    }
    return parts.join(' | ');
  }

  Future<void> _pickRequestDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _requestDate.isBefore(today) ? today : _requestDate,
      firstDate: today,
      lastDate: today.add(const Duration(days: 30)),
      helpText: 'Select remote work date',
    );
    if (picked != null && mounted) {
      setState(() => _requestDate = DateUtils.dateOnly(picked));
    }
  }

  Future<void> _submit({required bool remote}) async {
    var fix = _fix;
    if (_session != null ||
        _submitting ||
        _locating ||
        fix == null ||
        !_hasValidSiteConfig) {
      return;
    }
    final site = _effectiveSite;

    if (remote && (_remoteSent || _remoteStatus?.isPending == true)) {
      setState(
        () => _error = 'A remote work request is already Pending Approval.',
      );
      return;
    }

    var check = site.check(fix, DateTime.now());
    if (check != (remote ? LocationCheck.outside : LocationCheck.eligible)) {
      await _refresh();
      if (!mounted) return;
      fix = _fix;
      if (fix == null) return;
      check = site.check(fix, DateTime.now());
      if (check != (remote ? LocationCheck.outside : LocationCheck.eligible)) {
        return;
      }
    }

    final reason = _reason.text.trim();
    final remarks = _remarks.text.trim();
    String? remotePayload;
    if (remote) {
      if (reason.length < 3) {
        setState(() => _error = 'Enter a reason for your remote check-in.');
        return;
      }
      remotePayload = _composeRemoteNote(reason, remarks);
      if (remotePayload.length > 500) {
        setState(
          () => _error =
              'Reason and remarks together must be 500 characters or fewer.',
        );
        return;
      }
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (remote) {
        _discardCapture();
        await widget.service.requestRemote(
          widget.member,
          site,
          fix,
          requestId: _remoteId,
          reason: remotePayload!,
        );
        if (mounted) {
          _stopLocationUpdates();
          setState(() {
            _remoteSent = true;
            _remoteStatus = RemoteWorkStatusInfo(
              status: 'pending',
              requestedAt: DateTime.now(),
            );
          });
        }
        return;
      }

      // Only a retry of this exact confirmed capture keeps its request ID.
      if (_confirmedAt != null &&
          DateTime.now().difference(_confirmedAt!) >=
              const Duration(minutes: 5)) {
        _discardCapture();
      }
      if (_selfie == null) {
        final photo = await widget.device.captureSelfie(context);
        if (!mounted) return;
        if (photo == null || photo.isEmpty) {
          setState(
            () => _error = 'Selfie cancelled. Take a selfie when you’re ready.',
          );
          return;
        }
        setState(() {
          _selfie = photo;
          _confirmedAt = DateTime.now();
          _checkInId = const Uuid().v4();
        });
      }

      // Location may have changed while the camera covered this page.
      fix = await widget.device.locate(requestPermission: false);
      if (!mounted) return;
      _applyFix(fix);
      if (site.check(fix, DateTime.now()) != LocationCheck.eligible) {
        setState(_discardCapture);
        return;
      }
      final effectiveSite = site.copyWith(selfieRequired: true);
      final session = await widget.service.checkIn(
        widget.member,
        effectiveSite,
        fix,
        requestId: _checkInId!,
        note: _note.text.trim(),
        selfie: _selfie,
      );
      if (mounted) {
        _stopLocationUpdates();
        try {
          context.read<JourneyController?>()?.checkedIn(
            session,
            worksite: effectiveSite,
          );
        } on ProviderNotFoundException {
          // JourneyController is optional when CheckInPage is launched isolated.
        }
        setState(() {
          _discardCapture();
          _session = session;
        });
      }
    } on LocationProblem catch (problem) {
      if (mounted) {
        setState(() {
          _fix = null;
          _locationProblem = problem;
        });
      }
    } on StorageException {
      if (mounted) {
        setState(
          () => _error = 'Couldn’t upload your check-in selfie. Check your connection and try again.',
        );
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          if (error.message == 'location_too_weak_or_stale') _fix = null;
          if (error.message == 'selfie_required') {
            _discardCapture();
          }
          if (error.message == 'remote_request_pending' ||
              error.code == '23505') {
            _remoteStatus = const RemoteWorkStatusInfo(status: 'pending');
            _remoteForm = false;
          }
          _error = switch (error.message) {
            'location_too_weak_or_stale' =>
              'Your location is weak or expired. Refresh it and try again.',
            'outside_worksite' => 'Your location is outside the current geofence. Refresh the worksite and try again.',
            'inside_worksite' =>
              'You’re within the geofence. Refresh your worksite and location.',
            'selfie_required' => 'This worksite requires a selfie. Tap Confirm check-in to take your selfie.',
            'worksite_unavailable' => 'This worksite changed. Reopen check-in to load the current settings.',
            'employee_already_on_duty' => 'You have an active attendance session. Return to Home to refresh it.',
            'remote_request_pending' =>
              'A remote work request is already Pending Approval.',
            'remote_reason_required' =>
              'Enter a reason for requesting remote work (3–500 characters).',
            _ when error.code == '23505' =>
              'A remote work request is already Pending Approval.',
            _ =>
              remote
                  ? 'Couldn’t submit remote work request. Try again.'
                  : 'Couldn’t submit check-in. Try again.',
          };
        });
      }
    } on UnsupportedError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _error = remote
              ? 'Request timed out submitting remote work request. Check your connection and try again.'
              : 'Couldn’t submit check-in. Check your connection and try again.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = remote
              ? 'Couldn’t submit remote work request. Check your connection and try again.'
              : 'Couldn’t submit check-in. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_session != null || _remoteSent) return _success();

    final fix = _fix;
    final site = _effectiveSite;
    final validSite = _hasValidSiteConfig;
    final check = (!validSite || fix == null)
        ? null
        : site.check(fix, DateTime.now());
    final inside = check == LocationCheck.eligible;
    final outside = check == LocationCheck.outside;
    final weak = check == LocationCheck.weak;
    final distance = (validSite && fix != null && fix.latitude.isFinite)
        ? site.distanceFrom(fix)
        : null;

    final size = MediaQuery.sizeOf(context);
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final sheetMaxHeight = _remoteForm || viewInsetsBottom > 0
        ? math.min(size.height * 0.78, 560.0)
        : math.min(size.height * 0.56, 420.0);
    final mapTopPadding = _fullMap ? 68.0 : 148.0;
    final mapBottomPadding = _fullMap
        ? 16.0
        : math.min(sheetMaxHeight * 0.65, 220.0);
    final identity = _employeeIdentity();
    final remotePendingBlocked = _remoteStatus?.isPending == true;

    return PopScope(
      canPop: !_submitting,
      child: Scaffold(
        backgroundColor: const Color(0xFFEFF3F8),
        resizeToAvoidBottomInset: true,
        body: Stack(
          fit: StackFit.expand,
          children: [
            OfficeMap(
              site: site,
              fix: fix,
              route: _route,
              checkResult: check,
              topPadding: mapTopPadding,
              bottomPadding: mapBottomPadding,
              controlsBottomOffset: _fullMap ? 20 : mapBottomPadding + 14,
              mapsConfiguredOverride: widget.officeMapsConfiguredOverride,
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _mapButton(
                            Icons.arrow_back,
                            'Back',
                            _submitting
                                ? null
                                : () => Navigator.of(context).pop(),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _GeofenceStatusPill(
                              siteName: site.name,
                              check: check,
                              validSite: validSite,
                              locating: _locating,
                              radius: site.radius,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _mapButton(
                            _fullMap ? Icons.fullscreen_exit : Icons.fullscreen,
                            _fullMap
                                ? 'Show attendance panel'
                                : 'Full-screen map',
                            () => setState(() => _fullMap = !_fullMap),
                          ),
                          const SizedBox(width: 6),
                          _mapButton(
                            Icons.my_location,
                            'Refresh location',
                            _submitting || _locating ? null : () => _refresh(),
                          ),
                        ],
                      ),
                      if (!_fullMap) ...[
                        const SizedBox(height: 8),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: _MapInfoPanel(
                              fix: fix,
                              distance: distance,
                              site: site,
                              validSite: validSite,
                              problem: _locationProblem,
                              locating: _locating,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (!_fullMap)
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  top: false,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: sheetMaxHeight,
                      maxWidth: 540,
                    ),
                    child: Material(
                      color: Colors.white,
                      elevation: 10,
                      shadowColor: Colors.black26,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 38,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: FirstRunColors.border,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    !validSite
                                        ? 'Invalid office location'
                                        : _remoteForm && outside
                                        ? 'Remote work request'
                                        : outside
                                        ? 'Outside office geofence'
                                        : 'Confirm check-in',
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: FirstRunColors.ink,
                                    ),
                                  ),
                                ),
                                if (_remoteForm && outside)
                                  TextButton(
                                    onPressed: _submitting
                                        ? null
                                        : () => setState(() {
                                            _remoteForm = false;
                                            _error = null;
                                          }),
                                    child: const Text('Back to options'),
                                  ),
                              ],
                            ),
                            if (site.address case final address?) ...[
                              const SizedBox(height: 2),
                              Text(
                                address,
                                style: const TextStyle(
                                  color: FirstRunColors.secondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            if (_locating) ...[
                              const SizedBox(height: 10),
                              const LinearProgressIndicator(),
                              const SizedBox(height: 6),
                              const Text(
                                'Updating live GPS location…',
                                style: TextStyle(
                                  color: FirstRunColors.secondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            if (!validSite) ...[
                              const SizedBox(height: 10),
                              AuthNotice(
                                _config.invalidConfigurationReason ?? 'Invalid office coordinates configured. Contact your workspace administrator.',
                              ),
                            ],
                            if (_locationProblem case final problem?) ...[
                              const SizedBox(height: 10),
                              AuthNotice(switch (problem) {
                                LocationProblem.permission => 'Allow location access to confirm your check-in.',
                                LocationProblem.settings => 'Location access was denied. Allow it in device settings.',
                                LocationProblem.disabled =>
                                  'Turn on location services and try again.',
                                LocationProblem.unavailable => 'Couldn’t get a location fix. Try again near a window or outdoors.',
                              }),
                              if (problem == LocationProblem.settings ||
                                  problem == LocationProblem.disabled)
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: TextButton(
                                    onPressed: () async {
                                      try {
                                        final opened = await widget.device
                                            .openLocationSettings(problem);
                                        if (mounted && !opened) {
                                          setState(
                                            () => _error = 'Open device settings to update location access.',
                                          );
                                        }
                                      } catch (_) {
                                        if (mounted) {
                                          setState(
                                            () => _error = 'Open device settings to update location access.',
                                          );
                                        }
                                      }
                                    },
                                    child: const Text('Open settings'),
                                  ),
                                ),
                            ],
                            if (weak && validSite) ...[
                              const SizedBox(height: 10),
                              AuthNotice(
                                'Weak GPS signal or uncertain geofence boundary. Move clear of the boundary and refresh. Required accuracy is within ${attendanceMetres(site.maxAccuracy)}.',
                              ),
                            ],
                            if (outside && validSite) ...[
                              const SizedBox(height: 10),
                              const AuthNotice(
                                'You’re outside the worksite geofence. Travel to the office or request remote work permission.',
                              ),
                              if (_remoteStatus case final statusInfo?) ...[
                                const SizedBox(height: 10),
                                _RemoteStatusBanner(
                                  info: statusInfo,
                                  refreshing: _loadingRemoteStatus,
                                  onRefresh: () => _loadRemoteStatus(),
                                ),
                              ],
                              if (!_remoteForm && fix != null) ...[
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _routing || _submitting
                                      ? null
                                      : () => _loadRoute(fix),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(48),
                                    side: const BorderSide(
                                      color: FirstRunColors.blue,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.directions),
                                  label: Text(
                                    _routing
                                        ? 'Loading directions…'
                                        : 'Go to Office',
                                  ),
                                ),
                                if (_directions) ...[
                                  const SizedBox(height: 10),
                                  _RouteSummaryCard(
                                    route: _route,
                                    routing: _routing,
                                    onNavigate: () async {
                                      final launch =
                                          widget.navigationLauncher ??
                                          openOfficeNavigation;
                                      if (!await launch(site, fix) && mounted) {
                                        setState(
                                          () => _error =
                                              'Could not open Google Maps.',
                                        );
                                      }
                                    },
                                  ),
                                ],
                                const SizedBox(height: 10),
                                FirstRunButton(
                                  label: remotePendingBlocked
                                      ? 'Remote Request Pending Approval'
                                      : 'Request Remote Work Permission',
                                  showArrow: false,
                                  onPressed:
                                      _locating ||
                                          _submitting ||
                                          remotePendingBlocked
                                      ? null
                                      : () => setState(() {
                                          _remoteForm = true;
                                          _error = null;
                                        }),
                                ),
                              ],
                              if (_remoteForm && fix != null) ...[
                                const SizedBox(height: 12),
                                _EmployeeContextCard(
                                  employeeId: identity.employeeId,
                                  employeeName: identity.employeeName,
                                  requestDate: _requestDate,
                                  onPickDate: _submitting
                                      ? null
                                      : _pickRequestDate,
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  key: const ValueKey('remote_reason_field'),
                                  controller: _reason,
                                  enabled: !_submitting,
                                  maxLength: 350,
                                  minLines: 2,
                                  maxLines: 3,
                                  decoration: firstRunInput(
                                    hint: 'Reason for requesting remote work',
                                    icon: Icons.edit_outlined,
                                  ).copyWith(counterText: ''),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  key: const ValueKey('remote_remarks_field'),
                                  controller: _remarks,
                                  enabled: !_submitting,
                                  maxLength: 120,
                                  minLines: 1,
                                  maxLines: 2,
                                  decoration: firstRunInput(
                                    hint: 'Additional remarks (optional)',
                                    icon: Icons.notes_outlined,
                                  ).copyWith(counterText: ''),
                                ),
                                const SizedBox(height: 12),
                                FirstRunButton(
                                  label: _submitting
                                      ? 'Working…'
                                      : 'Submit request',
                                  loading: _submitting,
                                  showArrow: false,
                                  onPressed:
                                      _locating ||
                                          _submitting ||
                                          remotePendingBlocked
                                      ? null
                                      : () => _submit(remote: true),
                                ),
                              ],
                            ],
                            if (inside && validSite) ...[
                              const SizedBox(height: 10),
                              Container(
                                decoration: BoxDecoration(
                                  color: FirstRunColors.successSurface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: FirstRunColors.success.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                child: const ListTile(
                                  dense: true,
                                  leading: Icon(
                                    Icons.verified,
                                    color: FirstRunColors.success,
                                  ),
                                  title: Text(
                                    'Office location verified',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: FirstRunColors.ink,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'You are inside the office geofence and ready to check in.',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  _selfie == null
                                      ? Icons.face_retouching_natural
                                      : Icons.check_circle_outline,
                                  color: FirstRunColors.blue,
                                ),
                                trailing:
                                    _selfie != null &&
                                        !_submitting &&
                                        _error != null
                                    ? TextButton(
                                        onPressed: () => _submit(remote: false),
                                        child: const Text('Retry'),
                                      )
                                    : null,
                                title: Text(
                                  _selfie == null
                                      ? 'Take a selfie'
                                      : 'Selfie ready',
                                ),
                                subtitle: const Text(
                                  'A new selfie is required for every check-in',
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                key: const ValueKey('check_in_note_field'),
                                controller: _note,
                                enabled: !_submitting,
                                maxLength: 500,
                                minLines: 1,
                                maxLines: 3,
                                decoration: firstRunInput(
                                  hint: 'Add a note (optional)',
                                  icon: Icons.edit_outlined,
                                ).copyWith(counterText: ''),
                              ),
                              const SizedBox(height: 12),
                              FirstRunButton(
                                label: _submitting
                                    ? 'Working…'
                                    : 'Confirm check-in',
                                loading: _submitting,
                                showArrow: false,
                                onPressed: _locating || _submitting
                                    ? null
                                    : () => _submit(remote: false),
                              ),
                            ],
                            if (_error case final message?) ...[
                              const SizedBox(height: 10),
                              AuthNotice(message),
                            ],
                            if (!_locating) ...[
                              const SizedBox(height: 6),
                              TextButton(
                                onPressed: _submitting
                                    ? null
                                    : () => _refresh(requestPermission: true),
                                child: Text(
                                  _locationProblem == LocationProblem.permission
                                      ? 'Allow location'
                                      : 'Refresh location',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _success() {
    final session = _session;
    final active = session != null && session.checkedOutAt == null;
    final remoteStatusLabel = _remoteStatus?.label ?? 'Pending Approval';
    return FirstRunScaffold(
      footer: FirstRunButton(
        label: 'Go to home',
        showArrow: false,
        onPressed: () => Navigator.of(context).pop(true),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 68, 24, 24),
        children: [
          const Center(
            child: FlowMedallion(
              icon: Icons.check_rounded,
              color: FirstRunColors.success,
              surface: FirstRunColors.successSurface,
              filled: true,
            ),
          ),
          const SizedBox(height: 22),
          AuthHeading(
            session == null
                ? 'Request submitted'
                : active
                ? 'You’re checked in!'
                : 'Check-in already recorded',
            session == null
                ? 'Your remote check-in request is pending review.'
                : '${DateFormat.jm().format(session.checkedInAt.toLocal())} · ${session.worksiteName}',
            centered: true,
          ),
          if (session == null) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FirstRunColors.quiet,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: FirstRunColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Status',
                        style: TextStyle(
                          color: FirstRunColors.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF0C7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          remoteStatusLabel,
                          style: const TextStyle(
                            color: Color(0xFFB54708),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Request date: ${DateFormat.yMMMd().format(_requestDate)}',
                    style: const TextStyle(
                      color: FirstRunColors.ink,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Remote work requests require manager review and do not mark attendance as present automatically.',
                    style: TextStyle(
                      color: FirstRunColors.secondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: _loadingRemoteStatus
                        ? null
                        : () => _loadRemoteStatus(),
                    icon: const Icon(Icons.refresh, size: 17),
                    label: Text(
                      _loadingRemoteStatus ? 'Checking…' : 'Refresh status',
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FirstRunColors.quiet,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Today’s plan · ${widget.planCount} scheduled',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _mapButton(IconData icon, String label, VoidCallback? onPressed) =>
      IconButton.filled(
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.96),
          foregroundColor: FirstRunColors.ink,
          elevation: 2,
          shadowColor: Colors.black26,
          minimumSize: const Size(40, 40),
          maximumSize: const Size(40, 40),
          padding: EdgeInsets.zero,
        ),
        icon: Icon(icon, size: 20),
      );
}

class _GeofenceStatusPill extends StatelessWidget {
  const _GeofenceStatusPill({
    required this.siteName,
    required this.check,
    required this.validSite,
    required this.locating,
    required this.radius,
  });

  final String siteName;
  final LocationCheck? check;
  final bool validSite;
  final bool locating;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = !validSite
        ? (
            const Color(0xFFFFEEED),
            FirstRunColors.error,
            Icons.wrong_location_outlined,
          )
        : switch (check) {
            LocationCheck.eligible => (
              FirstRunColors.successSurface,
              FirstRunColors.success,
              Icons.verified_outlined,
            ),
            LocationCheck.outside => (
              const Color(0xFFFFEEED),
              const Color(0xFFB42318),
              Icons.near_me_outlined,
            ),
            LocationCheck.weak => (
              const Color(0xFFFEF0C7),
              const Color(0xFFB54708),
              Icons.gps_not_fixed,
            ),
            null => (
              Colors.white,
              FirstRunColors.blue,
              Icons.location_on_outlined,
            ),
          };
    final statusWord = !validSite
        ? 'Invalid'
        : switch (check) {
            LocationCheck.eligible => 'Verified',
            LocationCheck.outside => 'Outside',
            LocationCheck.weak => 'Weak GPS',
            null => locating ? 'Locating…' : 'Geofence',
          };

    return Material(
      color: Colors.white.withValues(alpha: 0.96),
      elevation: 2,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: 17, color: fg),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                siteName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: FirstRunColors.ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              flex: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  statusWord,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapInfoPanel extends StatelessWidget {
  const _MapInfoPanel({
    required this.fix,
    required this.distance,
    required this.site,
    required this.validSite,
    required this.problem,
    required this.locating,
  });

  final AttendanceFix? fix;
  final double? distance;
  final AttendanceWorksite site;
  final bool validSite;
  final LocationProblem? problem;
  final bool locating;

  @override
  Widget build(BuildContext context) {
    final hasFix =
        fix != null && fix!.latitude.isFinite && fix!.longitude.isFinite;
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      elevation: 3,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    hasFix && distance != null
                        ? 'Distance from office: ${attendanceMetres(distance!)}'
                        : !validSite
                        ? 'Office coordinates invalid'
                        : problem != null
                        ? 'GPS fix unavailable'
                        : locating
                        ? 'Getting current GPS coordinates…'
                        : 'Waiting for location fix',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: FirstRunColors.ink,
                    ),
                  ),
                ),
                Text(
                  '${attendanceMetres(site.radius)} zone',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: FirstRunColors.secondary,
                  ),
                ),
              ],
            ),
            if (hasFix) ...[
              const SizedBox(height: 3),
              Wrap(
                spacing: 12,
                runSpacing: 2,
                children: [
                  if (fix!.accuracy.isFinite)
                    Text(
                      'GPS accuracy: ±${attendanceMetres(fix!.accuracy)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: FirstRunColors.ink,
                      ),
                    ),
                  Text(
                    'GPS: ${fix!.latitude.toStringAsFixed(5)}, ${fix!.longitude.toStringAsFixed(5)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: FirstRunColors.secondary,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RouteSummaryCard extends StatelessWidget {
  const _RouteSummaryCard({
    required this.route,
    required this.routing,
    required this.onNavigate,
  });

  final OfficeRoute? route;
  final bool routing;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) {
    final current = route;
    final durationLabel = formatTravelDuration(current?.seconds);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: FirstRunColors.quiet,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: FirstRunColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (routing && current == null)
            const Text(
              'Calculating route to office…',
              style: TextStyle(color: FirstRunColors.secondary, fontSize: 13),
            )
          else if (current != null) ...[
            Text(
              durationLabel != null
                  ? '${attendanceMetres(current.metres)} by road · $durationLabel'
                  : '${attendanceMetres(current.metres)} by road',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: FirstRunColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Route updates automatically as your location moves.',
              style: TextStyle(color: FirstRunColors.secondary, fontSize: 11.5),
            ),
            const SizedBox(height: 6),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: onNavigate,
              icon: const Icon(Icons.navigation_outlined, size: 18),
              label: const Text('Open Google Maps navigation'),
            ),
          ),
        ],
      ),
    );
  }
}

class _RemoteStatusBanner extends StatelessWidget {
  const _RemoteStatusBanner({
    required this.info,
    required this.refreshing,
    required this.onRefresh,
  });

  final RemoteWorkStatusInfo info;
  final bool refreshing;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = info.isApproved
        ? (
            FirstRunColors.successSurface,
            FirstRunColors.success,
            Icons.check_circle_outline,
          )
        : info.isRejected
        ? (
            const Color(0xFFFFEEED),
            const Color(0xFFB42318),
            Icons.cancel_outlined,
          )
        : (
            const Color(0xFFFEF0C7),
            const Color(0xFFB54708),
            Icons.hourglass_top_rounded,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Remote request: ${info.label}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: fg,
                  ),
                ),
                if (info.requestedAt case final at?)
                  Text(
                    'Submitted ${DateFormat.yMMMd().add_jm().format(at.toLocal())}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: FirstRunColors.secondary,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh request status',
            visualDensity: VisualDensity.compact,
            onPressed: refreshing ? null : onRefresh,
            icon: const Icon(Icons.refresh, size: 18),
            color: fg,
          ),
        ],
      ),
    );
  }
}

class _EmployeeContextCard extends StatelessWidget {
  const _EmployeeContextCard({
    required this.employeeId,
    required this.employeeName,
    required this.requestDate,
    required this.onPickDate,
  });

  final String employeeId;
  final String? employeeName;
  final DateTime requestDate;
  final VoidCallback? onPickDate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: FirstRunColors.quiet,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: FirstRunColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (employeeName case final name?) ...[
            Text(
              name,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: FirstRunColors.ink,
              ),
            ),
            const SizedBox(height: 2),
          ],
          Text(
            'Employee ID: $employeeId',
            style: const TextStyle(
              color: FirstRunColors.secondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onPickDate,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today_outlined,
                    size: 16,
                    color: FirstRunColors.blue,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Request date: ${DateFormat.yMMMd().format(requestDate)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: FirstRunColors.ink,
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  const Text(
                    'Change',
                    style: TextStyle(
                      color: FirstRunColors.blue,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String attendanceMetres(double value) => formatDistanceMetres(value);
