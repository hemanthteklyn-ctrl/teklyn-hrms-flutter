import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_router.dart';
import '../../controllers/attendance_controller.dart';
import '../../controllers/first_run_controller.dart';
import '../../controllers/journey_controller.dart';
import '../../models/attendance.dart';
import '../../models/attendance_history.dart';
import '../../models/field_work.dart';
import '../../models/journey.dart';
import '../../services/attendance_device.dart';
import '../../services/attendance_service.dart';
import '../../widgets/first_run_components.dart';
import '../attendance/attendance_components.dart';
import '../attendance/check_in_page.dart';
import 'journey_map.dart';
import 'package:uuid/uuid.dart';

Future<void> openJourney(BuildContext context, DateTime date) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => JourneyPage(initialDate: date, standalone: true),
      ),
    );

enum _JourneyTab { timeline, visits, stops }

class JourneyPage extends StatefulWidget {
  const JourneyPage({super.key, this.initialDate, this.standalone = false});
  final DateTime? initialDate;
  final bool standalone;

  @override
  State<JourneyPage> createState() => _JourneyPageState();
}

class _JourneyPageState extends State<JourneyPage> {
  late DateTime? _date = _dateOnly(widget.initialDate);
  DateTime? _requested;
  String? _lastSessionId;
  String? _lastBreakId;
  String? _syncedSessionId;
  String? _endingBreakId;
  String? _endRequest;
  _JourneyTab _tab = _JourneyTab.timeline;
  bool _openingCheckIn = false;
  Timer? _playback;
  int? _replayIndex;

  AttendanceController? _watchAttendance(BuildContext context) {
    try {
      return context.watch<AttendanceController>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _endBreak({
    required JourneyController journey,
    required AttendanceBreak activeBreak,
    required DateTime? date,
    AttendanceController? attendance,
  }) async {
    if (attendance?.updating == true) return;
    if (_endingBreakId != activeBreak.id) {
      _endingBreakId = activeBreak.id;
      _endRequest = const Uuid().v4();
    }
    try {
      if (attendance != null && attendance.data?.session != null) {
        await attendance.mutate(
          attendance.data!.session!,
          _endRequest!,
          AttendanceAction.resume,
          breakId: activeBreak.id,
        );
      } else {
        final member = context.read<FirstRunController>().membership;
        final sessionId = journey.context?.session?.id;
        if (member == null || sessionId == null) return;
        await context.read<AttendanceService>().mutate(
          member,
          sessionId,
          _endRequest!,
          AttendanceAction.resume,
          breakId: activeBreak.id,
        );
        journey.attendanceChanged(AttendanceAction.resume);
      }
      _endingBreakId = null;
      _endRequest = null;
      if (mounted && date != null) unawaited(journey.loadDay(date));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t end the break. Tap End break to try again.'),
          ),
        );
      }
    }
  }

  static DateTime? _dateOnly(DateTime? date) =>
      date == null ? null : DateTime(date.year, date.month, date.day);

  @override
  void didUpdateWidget(JourneyPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialDate != widget.initialDate) {
      _resetReplay();
      _date = _dateOnly(widget.initialDate);
      _requested = null;
    }
  }

  @override
  void dispose() {
    _playback?.cancel();
    super.dispose();
  }

  void _resetReplay() {
    _playback?.cancel();
    _playback = null;
    _replayIndex = null;
  }

  void _toggleReplay(int length) {
    setState(() {
      if (_playback != null) {
        _playback!.cancel();
        _playback = null;
        return;
      }
      if ((_replayIndex ?? length) >= length - 1) _replayIndex = 0;
      final step = (length / 35).ceil();
      _playback = Timer.periodic(const Duration(milliseconds: 300), (_) {
        setState(() {
          _replayIndex = (_replayIndex! + step).clamp(0, length - 1);
          if (_replayIndex == length - 1) {
            _playback?.cancel();
            _playback = null;
          }
        });
      });
    });
  }

  Future<void> _pickDate(JourneyController controller) async {
    final today = controller.today;
    if (today == null) return;
    final first = DateTime(today.year, today.month, today.day - 89);
    final selected = _date ?? controller.currentDate ?? today;
    final result = await showAttendanceSheet<DateTime>(
      context,
      _JourneyDateSheet(
        first: first,
        today: today,
        selected: selected.isBefore(first) || selected.isAfter(today)
            ? today
            : selected,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _resetReplay();
      _date = result == controller.currentDate ? null : result;
      _requested = null;
      _tab = _JourneyTab.timeline;
    });
  }

  Future<void> _checkIn(JourneyController controller, JourneyDay? day) async {
    if (_openingCheckIn) return;
    final flow = context.read<FirstRunController>();
    if (!flow.deviceSetupComplete) {
      context.go(AppRoutes.setupPermissions);
      return;
    }
    final site = controller.context?.worksite;
    final member = flow.membership;
    if (site == null || member == null) return;
    final attendance = context.read<AttendanceService>();
    final attendanceController = () {
      try {
        return context.read<AttendanceController>();
      } on ProviderNotFoundException {
        return null;
      }
    }();
    final device = context.read<AttendanceDevice>();
    _openingCheckIn = true;
    try {
      await Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(
          builder: (_) => CheckInPage(
            member: member,
            site: site,
            service: attendance,
            device: device,
            planCount: day?.visits.length ?? 0,
          ),
        ),
      );
    } finally {
      _openingCheckIn = false;
      if (mounted) {
        await controller.refresh();
        if (mounted && attendanceController != null) {
          unawaited(attendanceController.load());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<JourneyController>();
    final attendance = _watchAttendance(context);
    final attData = attendance?.data;
    final attSession = attData?.session;
    if (attSession != null &&
        controller.context?.session == null &&
        !controller.offline &&
        _syncedSessionId != attSession.id) {
      _syncedSessionId = attSession.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          controller.checkedIn(attSession, worksite: attData?.worksite);
        }
      });
    }
    final date = _date ?? controller.currentDate;
    final today = controller.today;
    final available =
        date != null &&
        today != null &&
        !date.isAfter(today) &&
        !date.isBefore(DateTime(today.year, today.month, today.day - 89));
    final currentSessionId = controller.context?.session?.id;
    final day = date == null ? null : controller.day(date);
    final live =
        date != null &&
        date == controller.currentDate &&
        currentSessionId != null;
    final activeBreak = live
        ? (attData?.session?.id == currentSessionId
                  ? attData?.activeDay?.activeBreak
                  : null) ??
              day?.attendance.activeBreak
        : null;
    final currentBreakId = activeBreak?.id;
    if (available &&
        (_requested != date ||
            _lastSessionId != currentSessionId ||
            _lastBreakId != currentBreakId)) {
      _requested = date;
      _lastSessionId = currentSessionId;
      _lastBreakId = currentBreakId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _requested == date) unawaited(controller.loadDay(date));
      });
    }
    final route = !available
        ? JourneyRoute(const [], const [])
        : controller.route(date);
    final sessionNotStarted =
        date != null &&
        date == controller.currentDate &&
        currentSessionId == null &&
        attSession == null &&
        day != null &&
        day.attendance.localIn == null &&
        route.points.isEmpty;
    final onBreak =
        live &&
        (activeBreak != null ||
            controller.status == JourneyStatus.breakPaused);
    final paused =
        live && (controller.status != JourneyStatus.recording || onBreak);
    final playback =
        !live && _replayIndex != null && _replayIndex! < route.points.length
        ? route.points[_replayIndex!]
        : null;
    final loadError = date != null && controller.dayFailed(date);
    return Scaffold(
      backgroundColor: attendanceBackground,
      body: SafeArea(
        bottom: widget.standalone,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                children: [
                  SizedBox(
                    height: (constraints.maxHeight * .46).clamp(150.0, 460.0),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        JourneyMap(
                          key: ValueKey(date),
                          route: route,
                          site:
                              day?.context.worksite ??
                              controller.context?.worksite,
                          paused: paused,
                          playback: playback,
                        ),
                        PositionedDirectional(
                          top: 8,
                          start: 10,
                          child: IconButton.filled(
                            tooltip: 'Back',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: FirstRunColors.ink,
                            ),
                            onPressed: () {
                              if (widget.standalone) {
                                Navigator.pop(context);
                              } else {
                                context.go(AppRoutes.home);
                              }
                            },
                            icon: const Icon(Icons.chevron_left),
                          ),
                        ),
                        Positioned(
                          top: 8,
                          left: 65,
                          right: 65,
                          child: Center(
                            child: FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: FirstRunColors.ink,
                              ),
                              onPressed: today == null
                                  ? null
                                  : () => _pickDate(controller),
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                                size: 15,
                              ),
                              label: Text(
                                date == null
                                    ? 'Journey'
                                    : '${date == today ? 'Today, ' : ''}${DateFormat('d MMM').format(date)}',
                              ),
                            ),
                          ),
                        ),
                        if (live)
                          PositionedDirectional(
                            start: 14,
                            bottom: 12,
                            child: _LiveBadge(
                              paused: paused,
                              onBreakLabel: onBreak
                                  ? 'On break · ${activeBreak?.kind.label ?? 'Break'}'
                                  : null,
                              offline: controller.offline,
                              time: controller.lastRecorded,
                              offset:
                                  controller.context?.utcOffset ??
                                  Duration.zero,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Material(
                      color: Colors.white,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: RefreshIndicator(
                        onRefresh: () async {
                          await controller.refresh();
                          if (available && date != controller.currentDate) {
                            await controller.loadDay(date);
                          }
                        },
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          children: [
                            Center(
                              child: Container(
                                width: 33,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: FirstRunColors.border,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton.icon(
                                  onPressed: () =>
                                      context.push(AppRoutes.customers),
                                  icon: const Icon(
                                    Icons.people_outline,
                                    size: 17,
                                  ),
                                  label: const Text('Customers'),
                                ),
                                TextButton.icon(
                                  onPressed: () =>
                                      context.push(AppRoutes.visitHistory),
                                  icon: const Icon(Icons.history, size: 17),
                                  label: const Text('Visit history'),
                                ),
                              ],
                            ),
                            if (sessionNotStarted)
                              _NotStarted(
                                onCheckIn:
                                    controller.context?.worksite == null ||
                                        controller.offline
                                    ? null
                                    : () => _checkIn(controller, day),
                              )
                            else if (date == null)
                              if (controller.status == JourneyStatus.loading)
                                const LinearProgressIndicator()
                              else
                                _JourneyNotice(
                                  icon: Icons.cloud_off_outlined,
                                  title: 'Journey unavailable',
                                  message:
                                      controller.contextError ??
                                      'Couldn’t load your workspace journey.',
                                  action: 'Retry',
                                  onAction: () async {
                                    await controller.refresh();
                                    if (mounted && attendance != null) {
                                      await attendance.load();
                                    }
                                  },
                                )
                            else if (!available)
                              const Center(
                                child: Text(
                                  'Journey history is available for the last 90 days.',
                                ),
                              )
                            else ...[
                              if (paused)
                                _warning(
                                  controller,
                                  route: route,
                                  activeBreak: activeBreak,
                                  attendance: attendance,
                                  date: date,
                                ),
                              if (live && controller.offline)
                                _JourneyNotice(
                                  icon: Icons.cloud_upload_outlined,
                                  title: 'Waiting to sync',
                                  message:
                                      '${controller.pendingCount} points saved on this device.',
                                  action: 'Retry',
                                  onAction: controller.refresh,
                                ),
                              if (live && controller.incompleteSync)
                                const _JourneyNotice(
                                  icon: Icons.info_outline,
                                  title: 'Some points could not be synced',
                                  message: 'The saved route reflects your workspace recording rules.',
                                ),
                              if (loadError)
                                _JourneyNotice(
                                  icon: Icons.cloud_off_outlined,
                                  title: day == null
                                      ? 'Journey history unavailable'
                                      : 'Showing last loaded journey',
                                  message:
                                      controller.dayError(date) ??
                                      'Refresh to load the latest saved route.',
                                  action: 'Retry',
                                  onAction: () async {
                                    await controller.refresh();
                                    if (mounted &&
                                        available &&
                                        date != controller.currentDate) {
                                      await controller.loadDay(date);
                                    }
                                  },
                                ),
                              if (controller.dayLoading(date) && day == null)
                                const LinearProgressIndicator(),
                              if (day != null ||
                                  route.points.isNotEmpty ||
                                  live) ...[
                                _Summary(route: route),
                                if (!live && route.points.length > 1)
                                  Row(
                                    children: [
                                      TextButton.icon(
                                        onPressed: () =>
                                            _toggleReplay(route.points.length),
                                        icon: Icon(
                                          _playback == null
                                              ? Icons.play_arrow
                                              : Icons.pause,
                                        ),
                                        label: Text(
                                          _playback == null
                                              ? 'Play route'
                                              : 'Pause playback',
                                        ),
                                      ),
                                      if (playback != null)
                                        Expanded(
                                          child: Text(
                                            _localTime(
                                              playback,
                                              controller.context?.utcOffset ??
                                                  Duration.zero,
                                            ),
                                            textAlign: TextAlign.end,
                                          ),
                                        ),
                                    ],
                                  ),
                                const SizedBox(height: 9),
                                _tabs(day, route),
                                const SizedBox(height: 7),
                                ...switch (_tab) {
                                  _JourneyTab.timeline => _timeline(
                                    day,
                                    route,
                                    controller.context?.utcOffset ??
                                        Duration.zero,
                                  ),
                                  _JourneyTab.visits => _visits(day),
                                  _JourneyTab.stops => _stops(
                                    route,
                                    controller.context?.utcOffset ??
                                        Duration.zero,
                                  ),
                                },
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _warning(
    JourneyController controller, {
    required JourneyRoute route,
    AttendanceBreak? activeBreak,
    AttendanceController? attendance,
    DateTime? date,
  }) {
    if (controller.status == JourneyStatus.breakPaused ||
        activeBreak != null) {
      return _JourneyNotice(
        icon: Icons.coffee_outlined,
        title: 'On break · ${activeBreak?.kind.label ?? 'Break'}',
        message: 'Tracking paused. Recording resumes when your break ends.',
        color: const Color(0xFFFFF4E5),
        accent: attendanceOrange,
        action: activeBreak == null
            ? null
            : attendance?.updating == true
            ? 'Ending…'
            : 'End break',
        onAction: activeBreak == null || attendance?.updating == true
            ? null
            : () => _endBreak(
                journey: controller,
                activeBreak: activeBreak,
                attendance: attendance,
                date: date,
              ),
      );
    }
    return switch (controller.status) {
      JourneyStatus.locationOff ||
      JourneyStatus.permissionDenied => _JourneyNotice(
        icon: Icons.location_disabled_outlined,
        title: 'Tracking paused',
        message: controller.status == JourneyStatus.locationOff
            ? 'Location services are off. Turn them on to resume.'
            : 'Allow location access to resume recording.',
        action: 'Turn on',
        onAction: controller.resolveLocation,
      ),
      JourneyStatus.outsideWorkday => const _JourneyNotice(
        icon: Icons.schedule,
        title: 'Tracking paused',
        message: 'Your workspace’s recording window has ended.',
      ),
      JourneyStatus.disabledByWorkspace => const _JourneyNotice(
        icon: Icons.location_disabled_outlined,
        title: 'Tracking paused',
        message: 'Journey recording is turned off for this session.',
      ),
      JourneyStatus.storageUnavailable => _JourneyNotice(
        icon: Icons.sd_storage_outlined,
        title: 'Tracking paused',
        message: 'This device couldn’t save route points.',
        action: 'Retry',
        onAction: controller.refresh,
      ),
      _ when route.points.isEmpty && controller.lastRecorded == null =>
        _JourneyNotice(
          icon: Icons.my_location,
          title: 'Waiting for location',
          message:
              'Checked in. Recording starts automatically when a GPS fix arrives.',
          color: const Color(0xFFEEF3FF),
          accent: FirstRunColors.blue,
          action: 'Retry',
          onAction: () {
            unawaited(controller.refresh());
            if (date != null) unawaited(controller.loadDay(date));
          },
        ),
      _ => _JourneyNotice(
        icon: Icons.gps_off,
        title: 'Waiting for GPS',
        message: 'Recording resumes when an accurate location is available.',
        action: 'Retry',
        onAction: controller.refresh,
      ),
    };
  }

  Widget _tabs(JourneyDay? day, JourneyRoute route) =>
      SegmentedButton<_JourneyTab>(
        selected: {_tab},
        showSelectedIcon: false,
        onSelectionChanged: (value) => setState(() => _tab = value.single),
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? FirstRunColors.blue
                : attendanceBackground,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.white
                : FirstRunColors.ink,
          ),
          side: const WidgetStatePropertyAll(
            BorderSide(color: FirstRunColors.border),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
          ),
        ),
        segments: [
          const ButtonSegment(
            value: _JourneyTab.timeline,
            label: Text('Timeline'),
          ),
          ButtonSegment(
            value: _JourneyTab.visits,
            label: Text('Visits (${day?.visits.length ?? 0})'),
          ),
          ButtonSegment(
            value: _JourneyTab.stops,
            label: Text('Stops (${route.stops.length})'),
          ),
        ],
      );

  List<Widget> _timeline(JourneyDay? day, JourneyRoute route, Duration offset) {
    final entries =
        <_JourneyEvent>[
          for (final event
              in day?.attendance.timeline ?? const <AttendanceEvent>[])
            _JourneyEvent(
              event.label,
              event.localTime,
              event.at,
              Icons.schedule,
              FirstRunColors.blue,
            ),
          for (final line in route.lines)
            _JourneyEvent(
              'Travel · ${journeyDistance(_lineDistance(line))}',
              _localTime(line.first, offset),
              line.first.time,
              Icons.route_outlined,
              FirstRunColors.blue,
              description: attendanceDuration(
                line.last.time.difference(line.first.time).inSeconds,
              ),
            ),
          for (final stop in route.stops)
            _JourneyEvent(
              'Stop · ${attendanceDuration(stop.duration.inSeconds)}',
              _localTime(stop.first, offset),
              stop.first.time,
              Icons.pause_circle_outline,
              attendanceOrange,
            ),
        ]..sort((a, b) {
          if (a.at != null && b.at != null) return a.at!.compareTo(b.at!);
          return a.time.compareTo(b.time);
        });
    if (entries.isEmpty) {
      return const [_EmptySection('No activity recorded for this day.')];
    }
    return [for (final event in entries) event];
  }

  List<Widget> _visits(JourneyDay? day) {
    final visits = day?.visits ?? const <JourneyVisit>[];
    if (visits.isEmpty) {
      return const [_EmptySection('No visits scheduled for this day.')];
    }
    return [
      for (final visit in visits)
        _JourneyEvent(
          visit.title,
          visit.localTime,
          null,
          Icons.place_outlined,
          visit.completed ? attendanceSuccess : FirstRunColors.purple,
          description: [
            if (visit.address != null) visit.address!,
            VisitOutcome.values
                    .where((outcome) => outcome.code == visit.outcome)
                    .firstOrNull
                    ?.label ??
                (visit.completed
                    ? 'Completed'
                    : visit.id == null
                    ? 'Scheduled'
                    : 'In progress'),
          ].join(' · '),
          onTap: () {
            if (visit.id case final id?) {
              context.push(AppRoutes.visit(id));
            } else if (visit.customerId case final id?) {
              context.push(AppRoutes.customer(id));
            } else {
              showAttendanceSheet<void>(
                context,
                AttendanceSheet(
                  title: visit.title,
                  children: [
                    Text(
                      visit.completed
                          ? 'Completed at ${visit.localTime}'
                          : 'Scheduled for ${visit.localTime}',
                    ),
                    if (visit.address case final address?) ...[
                      const SizedBox(height: 8),
                      Text(address),
                    ],
                  ],
                ),
              );
            }
          },
        ),
    ];
  }

  List<Widget> _stops(JourneyRoute route, Duration offset) =>
      route.stops.isEmpty
      ? const [_EmptySection('No stops of at least three minutes recorded.')]
      : [
          for (final stop in route.stops)
            _JourneyEvent(
              'Stop',
              _localTime(stop.first, offset),
              stop.first.time,
              Icons.pause_circle_outline,
              attendanceOrange,
              description:
                  '${attendanceDuration(stop.duration.inSeconds)} · until ${_localTime(stop.last, offset)}',
            ),
        ];

  double _lineDistance(List<JourneyPoint> line) {
    double distance = 0;
    for (var index = 1; index < line.length; index++) {
      distance += line[index - 1].distanceTo(line[index]);
    }
    return distance;
  }
}

String _localTime(JourneyPoint point, Duration offset) =>
    point.localTime ?? DateFormat.Hm().format(point.time.toUtc().add(offset));

class _JourneyDateSheet extends StatefulWidget {
  const _JourneyDateSheet({
    required this.first,
    required this.today,
    required this.selected,
  });
  final DateTime first;
  final DateTime today;
  final DateTime selected;

  @override
  State<_JourneyDateSheet> createState() => _JourneyDateSheetState();
}

class _JourneyDateSheetState extends State<_JourneyDateSheet> {
  late DateTime _selected = widget.selected;

  @override
  Widget build(BuildContext context) => AttendanceSheet(
    title: 'Select date',
    children: [
      CalendarDatePicker(
        initialDate: _selected,
        firstDate: widget.first,
        lastDate: widget.today,
        currentDate: widget.today,
        onDateChanged: (date) => _selected = date,
      ),
      const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Text(
          'Journey history is available for the last 90 days.',
          style: TextStyle(color: FirstRunColors.secondary, fontSize: 12),
        ),
      ),
      FirstRunButton(
        label: 'Show journey',
        onPressed: () => Navigator.pop(context, _selected),
        showArrow: false,
      ),
    ],
  );
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({
    required this.paused,
    this.onBreakLabel,
    required this.offline,
    required this.time,
    required this.offset,
  });
  final bool paused;
  final String? onBreakLabel;
  final bool offline;
  final DateTime? time;
  final Duration offset;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.circle,
            size: 8,
            color: onBreakLabel != null
                ? attendanceOrange
                : paused
                ? FirstRunColors.error
                : attendanceSuccess,
          ),
          const SizedBox(width: 5),
          Text(
            [
              if (onBreakLabel != null)
                onBreakLabel!
              else if (paused)
                'Paused'
              else if (offline)
                'Recording offline'
              else
                'Live',
              if (time != null)
                'Last point ${DateFormat.Hm().format(time!.toUtc().add(offset))}',
            ].join(' · '),
            style: const TextStyle(fontSize: 11),
          ),
        ],
      ),
    ),
  );
}

class _NotStarted extends StatelessWidget {
  const _NotStarted({required this.onCheckIn});
  final VoidCallback? onCheckIn;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(
        child: CircleAvatar(
          backgroundColor: Color(0xFFE9EDFF),
          radius: 25,
          child: Icon(Icons.route_outlined, color: FirstRunColors.blue),
        ),
      ),
      const SizedBox(height: 13),
      const Text(
        'Your journey starts at check-in',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 19,
          color: FirstRunColors.ink,
        ),
      ),
      const SizedBox(height: 5),
      const Text(
        'Your route, stops and visits appear here during your workday.',
        textAlign: TextAlign.center,
        style: TextStyle(color: FirstRunColors.secondary),
      ),
      const SizedBox(height: 14),
      FirstRunButton(
        label: 'Check in now',
        onPressed: onCheckIn,
        showArrow: false,
      ),
    ],
  );
}

class _Summary extends StatelessWidget {
  const _Summary({required this.route});
  final JourneyRoute route;

  @override
  Widget build(BuildContext context) => AttendanceCard(
    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
    child: Row(
      children: [
        _metric(journeyDistance(route.distance), 'Distance'),
        _metric('${route.stops.length}', 'Stops'),
        _metric(attendanceDuration(route.movingSeconds), 'Moving'),
      ],
    ),
  );

  Widget _metric(String value, String label) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
        ),
        Text(
          label,
          style: const TextStyle(color: FirstRunColors.secondary, fontSize: 11),
        ),
      ],
    ),
  );
}

class _JourneyNotice extends StatelessWidget {
  const _JourneyNotice({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.onAction,
    this.color = const Color(0xFFFFF1EC),
    this.accent = FirstRunColors.error,
  });
  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback? onAction;
  final Color color;
  final Color accent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: AttendanceCard(
      color: color,
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          Icon(icon, color: accent, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  message,
                  style: const TextStyle(
                    color: FirstRunColors.secondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    ),
  );
}

class _EmptySection extends StatelessWidget {
  const _EmptySection(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(14),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: const TextStyle(color: FirstRunColors.secondary),
    ),
  );
}

class _JourneyEvent extends StatelessWidget {
  const _JourneyEvent(
    this.label,
    this.time,
    this.at,
    this.icon,
    this.color, {
    this.description,
    this.onTap,
  });
  final String label;
  final String time;
  final DateTime? at;
  final IconData icon;
  final Color color;
  final String? description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    dense: true,
    minVerticalPadding: 4,
    leading: CircleAvatar(
      radius: 15,
      backgroundColor: color.withValues(alpha: .10),
      child: Icon(icon, color: color, size: 15),
    ),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: description == null ? null : Text(description!),
    trailing: Text(
      time,
      style: const TextStyle(color: FirstRunColors.secondary, fontSize: 12),
    ),
  );
}
