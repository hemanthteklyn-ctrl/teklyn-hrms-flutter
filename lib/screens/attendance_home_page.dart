import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../controllers/attendance_controller.dart';
import '../config/app_router.dart';
import '../controllers/first_run_controller.dart';
import '../controllers/journey_controller.dart';
import '../controllers/login_controller.dart';
import '../models/attendance.dart';
import '../models/attendance_history.dart';
import '../services/attendance_device.dart';
import '../services/attendance_service.dart';
import '../widgets/employee_auth_components.dart';
import '../widgets/first_run_components.dart';
import 'attendance/attendance_components.dart';
import 'attendance/attendance_day_page.dart';
import 'attendance/attendance_workday_sheets.dart';
import 'attendance/check_in_page.dart';
import 'employee_shell.dart';
import 'journey/journey_page.dart';

const _background = Color(0xFFF5F7FB);
const _navy = Color(0xFF142143);

class AttendanceHomePage extends StatelessWidget {
  const AttendanceHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final member = context.select((FirstRunController flow) => flow.membership);
    if (member == null) return const SizedBox.shrink();
    AttendanceController? shared;
    try {
      shared = context.read<AttendanceController>();
    } on ProviderNotFoundException {
      shared = null;
    }
    if (shared != null &&
        shared.member.workspaceId == member.workspaceId &&
        shared.member.clerkUserId == member.clerkUserId) {
      return const _DashboardView(sharedController: true);
    }
    return ChangeNotifierProvider(
      key: ValueKey((member.workspaceId, member.clerkUserId)),
      create: (context) => AttendanceController(
        context.read<AttendanceService>(),
        member,
        onMutation: context.read<JourneyController?>()?.attendanceChanged,
      )..load(),
      child: const _DashboardView(sharedController: false),
    );
  }
}

class _DashboardView extends StatefulWidget {
  const _DashboardView({required this.sharedController});

  final bool sharedController;

  @override
  State<_DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<_DashboardView>
    with WidgetsBindingObserver {
  Timer? _clock;
  bool _openingCheckIn = false;
  bool _openingWorkdaySheet = false;
  String? _endingBreakId;
  String? _endRequest;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.sharedController &&
        state == AppLifecycleState.resumed &&
        !_openingCheckIn) {
      final controller = context.read<AttendanceController>();
      if (!controller.updating) unawaited(controller.load());
    }
  }

  Future<void> _checkIn(
    AttendanceController controller,
    AttendanceDashboard dashboard,
  ) async {
    final site = dashboard.worksite;
    if (_openingCheckIn || site == null || controller.loading) return;
    _openingCheckIn = true;
    try {
      await Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(
          builder: (_) => CheckInPage(
            member: controller.member,
            site: site,
            service: controller.service,
            device: context.read<AttendanceDevice>(),
            planCount: dashboard.plan.length,
            initialRemotePending: dashboard.remotePending,
          ),
        ),
      );
    } finally {
      _openingCheckIn = false;
      if (mounted) await controller.load();
    }
  }

  Future<void> _checkOut(
    AttendanceController controller,
    AttendanceSession session,
  ) async {
    if (_openingWorkdaySheet) return;
    _openingWorkdaySheet = true;
    final dashboard = controller.data;
    final activeDay = dashboard?.activeDay;
    final visits = activeDay != null && activeDay.date == dashboard?.day?.date
        ? dashboard?.plan.where((item) => item.completedAt != null).length
        : null;
    AttendanceDay? day;
    try {
      day = await showAttendanceSheet<AttendanceDay>(
        context,
        CheckoutSummarySheet(
          controller: controller,
          session: session,
          day: activeDay,
          visits: visits,
        ),
      );
    } finally {
      _openingWorkdaySheet = false;
    }
    final completed = day;
    if (!mounted || completed == null) return;
    final name = context.read<LoginController>().authenticatedUser?.displayName;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => CheckoutSuccessPage(
          day: completed,
          name: name?.split(' ').firstOrNull,
          visits: visits,
        ),
      ),
    );
    if (mounted) await controller.load();
  }

  Future<void> _takeBreak(
    AttendanceController controller,
    AttendanceSession session,
  ) async {
    if (_openingWorkdaySheet ||
        controller.updating ||
        controller.data?.activeDay?.activeBreak != null) {
      return;
    }
    _openingWorkdaySheet = true;
    try {
      await showAttendanceSheet<void>(
        context,
        BreakTypeSheet(controller: controller, session: session),
      );
    } finally {
      _openingWorkdaySheet = false;
    }
  }

  Future<void> _endBreak(
    AttendanceController controller,
    AttendanceSession session,
    AttendanceBreak activeBreak,
  ) async {
    if (controller.updating) return;
    if (_endingBreakId != activeBreak.id) {
      _endingBreakId = activeBreak.id;
      _endRequest = const Uuid().v4();
    }
    try {
      await controller.mutate(
        session,
        _endRequest!,
        AttendanceAction.resume,
        breakId: activeBreak.id,
      );
      _endingBreakId = null;
      _endRequest = null;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Couldn’t end the break. Tap End break to try again.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _openDay(
    AttendanceController controller,
    AttendanceDay day, {
    bool missed = false,
  }) async {
    await openAttendanceDay(
      context,
      controller.service,
      controller.member,
      day.date,
      initial: day,
      today: controller.data?.day?.date,
      missedCheckout: missed,
    );
    if (mounted) await controller.load();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AttendanceController>();
    final user = context.select(
      (LoginController login) => login.authenticatedUser,
    );
    final data = controller.data;
    final session = data?.session;
    final day = data?.day;
    final activeDay = data?.activeDay;
    final complete = session == null && day?.localOut != null;
    final off =
        !complete &&
        session == null &&
        (day?.holiday != null ||
            (day?.leave != null && day?.leaveHalf == null));
    final now = controller.now.toLocal();
    final plan = data?.plan ?? const <AttendancePlanItem>[];
    final next = plan.where((item) => item.completedAt == null).firstOrNull;
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: RefreshIndicator(
              onRefresh: controller.load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 13, 18, 22),
                children: [
                  if (data == null && controller.loading)
                    const _DashboardSkeleton()
                  else ...[
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 21,
                          backgroundColor: const Color(0xFFE8EEFF),
                          child: Text(
                            user?.initials ?? '',
                            style: const TextStyle(
                              color: FirstRunColors.blue,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                now.hour < 12
                                    ? 'Good morning'
                                    : now.hour < 17
                                    ? 'Good afternoon'
                                    : 'Good evening',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: FirstRunColors.secondary,
                                ),
                              ),
                              Text(
                                user?.displayName ?? 'Employee',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: FirstRunColors.ink,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton.filled(
                          tooltip: 'Today’s plan',
                          style: _headerButton,
                          onPressed: data == null
                              ? null
                              : () => _showPlan(plan),
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 19,
                          ),
                        ),
                        IconButton.filled(
                          tooltip: 'Notifications',
                          style: _headerButton,
                          onPressed: () =>
                              context.push(AppRoutes.notifications),
                          icon: const Icon(
                            Icons.notifications_none_rounded,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),
                    if (controller.error case final error?) ...[
                      AuthNotice(error),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: controller.loading
                              ? null
                              : controller.load,
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                    if (day?.leaveHalf case final half?) ...[
                      AttendanceCard(
                        child: Text(
                          '${day!.leave} · ${half == 'first' ? 'First' : 'Second'} half approved',
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (data != null)
                      if (session != null)
                        _onDuty(controller, session, activeDay)
                      else if (complete)
                        _dayComplete(
                          controller,
                          day!,
                          plan.where((item) => item.completedAt != null).length,
                        )
                      else if (off)
                        _dayOff(day!)
                      else
                        _beforeCheckIn(controller, data, now),
                    if (data != null) ...[
                      const SizedBox(height: 12),
                      if (session != null &&
                          activeDay?.activeBreak == null &&
                          activeDay?.missedCheckout != true)
                        _metrics(data, session),
                      const _QuickActions(),
                      const SizedBox(height: 15),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              off
                                  ? 'Up next'
                                  : complete
                                  ? 'Today’s visits'
                                  : session == null ||
                                        activeDay?.activeBreak != null
                                  ? 'Today’s plan'
                                  : 'Next visit',
                              style: const TextStyle(
                                color: FirstRunColors.ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (!off)
                            TextButton(
                              onPressed: complete
                                  ? () => openJourney(context, day!.date)
                                  : () => _showPlan(plan),
                              child: Text(
                                complete
                                    ? 'Journey'
                                    : session == null
                                    ? 'View plan'
                                    : 'All visits',
                              ),
                            ),
                        ],
                      ),
                      if (off)
                        _Panel(
                          child: Text(
                            day!.shift == null
                                ? 'No company shift configured.'
                                : 'Company shift · ${day.shift!.name}\n${day.shift!.start} – ${day.shift!.end}',
                          ),
                        )
                      else if (session != null &&
                          next != null &&
                          activeDay?.activeBreak == null)
                        _planCard([next])
                      else if (plan.isNotEmpty)
                        _planCard(plan.take(3))
                      else
                        const _Panel(
                          child: Text(
                            'No upcoming visits scheduled.',
                            style: TextStyle(color: FirstRunColors.secondary),
                          ),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _beforeCheckIn(
    AttendanceController controller,
    AttendanceDashboard data,
    DateTime now,
  ) {
    final site = data.worksite;
    return _Panel(
      gradient: const LinearGradient(
        colors: [_navy, Color(0xFF22315D)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  DateFormat('EEE, d MMM yyyy').format(now),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const _Badge(
                'Not checked in',
                foreground: Color(0xFF955025),
                background: Color(0xFFFFEDD9),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            DateFormat.jm().format(now),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 36,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                color: Color(0xFF92E5BE),
                size: 17,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  site?.name ?? 'No active worksite configured',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  final future = controller.service.remoteStatus(
                    controller.member,
                  );
                  showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('Remote work request'),
                      content: FutureBuilder<String?>(
                        future: future,
                        builder: (_, result) {
                          if (result.hasError) {
                            return const Text(
                              'Could not load request status. Check your connection and try again.',
                            );
                          }
                          if (result.connectionState != ConnectionState.done) {
                            return const LinearProgressIndicator();
                          }
                          return Text(switch (result.data) {
                            'pending' => 'Pending Approval',
                            'approved' => 'Approved',
                            'rejected' => 'Rejected',
                            _ => 'No requests yet.',
                          });
                        },
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Remote status'),
              ),
            ],
          ),
          if (data.remotePending) ...[
            const SizedBox(height: 8),
            const Text(
              'Remote check-in request pending',
              style: TextStyle(color: Colors.white70),
            ),
          ] else if (site == null) ...[
            const SizedBox(height: 10),
            const AuthNotice(
              'No active worksite is configured for this workspace yet. Ask your HR admin to add one in Supabase.',
            ),
          ] else ...[
            const SizedBox(height: 8),
            Text(
              'Ready to check in at ${site.name} to start your workday.',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
          const SizedBox(height: 14),
          FirstRunButton(
            label: 'Check in',
            showArrow: false,
            onPressed: site == null || controller.loading
                ? null
                : () => _checkIn(controller, data),
          ),
        ],
      ),
    );
  }

  Widget _onDuty(
    AttendanceController controller,
    AttendanceSession session,
    AttendanceDay? day,
  ) {
    final activeBreak = day?.activeBreak;
    final onBreak = activeBreak != null;
    final missed = day?.missedAt(controller.now) == true;
    final elapsed = controller.elapsedSeconds;
    final duration = onBreak && !missed
        ? controller.now.difference(activeBreak.startedAt)
        : day != null
        ? Duration(seconds: day.workSeconds + (onBreak ? 0 : elapsed))
        : controller.now.difference(session.checkedInAt);
    final busy = controller.updating || controller.loading;
    final shiftEnd = day?.shiftEnd;
    return _Panel(
      gradient: LinearGradient(
        colors: missed
            ? const [Color(0xFFB8191A), Color(0xFFF04438)]
            : onBreak
            ? const [Color(0xFFFF9020), Color(0xFFF6731D)]
            : const [Color(0xFF315AFF), Color(0xFF8052FF)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _Badge(
              missed
                  ? 'Missed check-out'
                  : onBreak
                  ? 'On break · ${activeBreak.kind.label}'
                  : 'On duty',
              foreground: _navy,
              background: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _elapsed(duration),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 38,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            missed
                ? 'An open session is still recorded for ${DateFormat.yMMMd().format(day!.date)}.'
                : onBreak
                ? '${attendanceDuration(day!.workSeconds)} worked before this break'
                : 'Checked in at ${day?.localIn ?? DateFormat.jm().format(session.checkedInAt.toLocal())} · ${session.worksiteName}',
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          const SizedBox(height: 15),
          if (missed) ...[
            if (shiftEnd != null)
              Text(
                'Your scheduled shift has ended.',
                style: const TextStyle(color: Colors.white),
              ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: FirstRunColors.error,
              ),
              onPressed: busy ? null : () => _checkOut(controller, session),
              child: const Text('Check out now'),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white70),
              ),
              onPressed: busy
                  ? null
                  : () => _openDay(controller, day!, missed: true),
              child: const Text('Request regularisation'),
            ),
          ] else if (onBreak)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: attendanceOrange,
              ),
              onPressed: busy
                  ? null
                  : () => _endBreak(controller, session, activeBreak),
              icon: const Icon(Icons.play_arrow_outlined),
              label: const Text('End break'),
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                    ),
                    onPressed: busy
                        ? null
                        : () => _takeBreak(controller, session),
                    child: const Text('Take break'),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: FirstRunColors.blue,
                    ),
                    onPressed: busy
                        ? null
                        : () => _checkOut(controller, session),
                    child: const Text('Check out'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _dayComplete(
    AttendanceController controller,
    AttendanceDay day,
    int visits,
  ) => _Panel(
    gradient: const LinearGradient(
      colors: [Color(0xFF078C57), attendanceSuccess],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Badge(
          'Day complete',
          foreground: attendanceSuccess,
          background: Colors.white,
        ),
        const SizedBox(height: 9),
        Text(
          attendanceDuration(day.workSeconds),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 34,
            fontWeight: FontWeight.w900,
          ),
        ),
        Text(
          '${day.localIn ?? '—'} in · ${day.localOut ?? '—'} out',
          style: const TextStyle(color: Colors.white),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: AttendanceMetric(
                Icons.coffee_outlined,
                'Breaks',
                attendanceDuration(day.breakSeconds),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AttendanceMetric(
                Icons.pin_drop_outlined,
                'Visits completed',
                '$visits',
              ),
            ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => _openDay(controller, day),
            child: const Text('View workday'),
          ),
        ),
      ],
    ),
  );

  Widget _dayOff(AttendanceDay day) {
    final holiday = day.holiday != null;
    return _Panel(
      gradient: LinearGradient(
        colors: holiday
            ? const [Color(0xFF0484BF), Color(0xFF0CB1E5)]
            : const [Color(0xFF5E3BD7), Color(0xFF845BFF)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _Badge(
              holiday ? 'Holiday' : 'On leave',
              foreground: _navy,
              background: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            day.holiday ?? day.leave!,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            DateFormat('EEEE, d MMMM').format(day.date),
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 12),
          AttendanceCard(
            child: Text(
              holiday
                  ? 'Your workspace is observing a holiday today.'
                  : 'You have approved leave for today.',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white70),
            ),
            onPressed: () => context.go(
              holiday ? EmployeeTab.attendance.path : EmployeeTab.requests.path,
            ),
            child: Text(holiday ? 'View attendance' : 'View requests'),
          ),
        ],
      ),
    );
  }

  Widget _metrics(
    AttendanceDashboard data,
    AttendanceSession session,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: _Metric(
            Icons.location_on_outlined,
            _formatDistance(session.distanceFromOffice),
            'From office',
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _Metric(
            Icons.location_on_outlined,
            '${data.plan.where((item) => item.completedAt != null).length}/${data.plan.length}',
            'Visits',
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _Metric(
            Icons.gps_fixed,
            _formatDistance(session.gpsAccuracy),
            'Check-in GPS',
          ),
        ),
      ],
    ),
  );

  Widget _planCard(Iterable<AttendancePlanItem> plan) => _Panel(
    child: Column(
      children: [
        for (final item in plan)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 17,
              backgroundColor: const Color(0xFFEEE9FD),
              child: Icon(
                item.completedAt == null ? Icons.place_outlined : Icons.check,
                color: const Color(0xFF6D4BD9),
                size: 17,
              ),
            ),
            title: Text(
              item.title,
              style: const TextStyle(
                color: FirstRunColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: item.address == null
                ? null
                : Text(
                    item.address!,
                    style: const TextStyle(color: FirstRunColors.secondary),
                  ),
            trailing: Text(
              DateFormat.jm().format(item.startsAt.toLocal()),
              style: const TextStyle(
                fontSize: 12,
                color: FirstRunColors.secondary,
              ),
            ),
          ),
      ],
    ),
  );

  Future<void> _showPlan(List<AttendancePlanItem> plan) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (context) => FractionallySizedBox(
          heightFactor: .66,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Today’s plan',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (plan.isNotEmpty)
                _planCard(plan)
              else
                const Text('No visits scheduled.'),
            ],
          ),
        ),
      );
}

final _headerButton = IconButton.styleFrom(
  backgroundColor: Colors.white,
  foregroundColor: FirstRunColors.ink,
);

String _formatDistance(double? metres) =>
    metres == null ? '—' : attendanceMetres(metres);

String _elapsed(Duration duration) {
  final seconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  return [
    seconds ~/ 3600,
    (seconds ~/ 60) % 60,
    seconds % 60,
  ].map((part) => part.toString().padLeft(2, '0')).join(':');
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.gradient});
  final Widget child;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: gradient == null ? Colors.white : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(19),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D172549),
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: child,
  );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.foreground, required this.background});
  final String text;
  final Color foreground;
  final Color background;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: foreground,
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();
  @override
  Widget build(BuildContext context) {
    const actions = [
      (
        label: 'Apply leave',
        icon: Icons.event_available_outlined,
        color: Color(0xFF7846EA),
        path: '/requests',
      ),
      (
        label: 'Add expense',
        icon: Icons.receipt_long_outlined,
        color: Color(0xFF0088B5),
        path: '/requests?tab=expenses',
      ),
      (
        label: 'New visit',
        icon: Icons.place_outlined,
        color: Color(0xFF179966),
        path: AppRoutes.customers,
      ),
      (
        label: 'Customers',
        icon: Icons.people_outline,
        color: Color(0xFFB96314),
        path: AppRoutes.customers,
      ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final action in actions)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => context.go(action.path),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 10,
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: action.color.withValues(alpha: .09),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            action.icon,
                            color: action.color,
                            size: 18,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          action.label,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: FirstRunColors.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.icon, this.value, this.label);
  final IconData icon;
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: FirstRunColors.blue, size: 18),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: FirstRunColors.ink,
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: FirstRunColors.secondary, fontSize: 11),
        ),
      ],
    ),
  );
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();
  Widget _block(double height, {double? width}) => Container(
    height: height,
    width: width,
    decoration: BoxDecoration(
      color: const Color(0xFFE3E7EF),
      borderRadius: BorderRadius.circular(14),
    ),
  );
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading attendance',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _block(42, width: 42),
            const SizedBox(width: 10),
            _block(25, width: 124),
          ],
        ),
        const SizedBox(height: 15),
        _block(218),
        const SizedBox(height: 12),
        Row(
          children: [
            for (var index = 0; index < 4; index++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _block(73),
                ),
              ),
          ],
        ),
        const SizedBox(height: 15),
        _Panel(
          child: Column(
            children: [
              for (var index = 0; index < 3; index++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: _block(38),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
