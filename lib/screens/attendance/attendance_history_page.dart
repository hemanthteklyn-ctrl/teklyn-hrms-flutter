import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../controllers/attendance_controller.dart';
import '../../controllers/first_run_controller.dart';
import '../../models/attendance.dart';
import '../../models/attendance_history.dart';
import '../../models/workspace.dart';
import '../../services/attendance_report.dart';
import '../../services/attendance_service.dart';
import '../../widgets/employee_auth_components.dart';
import '../../widgets/first_run_components.dart';
import 'attendance_components.dart';
import 'attendance_day_page.dart';

class AttendanceHistoryPage extends StatelessWidget {
  const AttendanceHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final member = context.select((FirstRunController flow) => flow.membership);
    if (member == null) return const SizedBox.shrink();
    return _History(
      key: ValueKey((member.workspaceId, member.clerkUserId)),
      member: member,
      service: context.read<AttendanceService>(),
    );
  }
}

class _History extends StatefulWidget {
  const _History({super.key, required this.member, required this.service});
  final WorkspaceMembership member;
  final AttendanceService service;

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  AttendanceMonth? _data;
  DateTime? _requested;
  bool _loading = true;
  String? _error;
  String? _lastSyncedSignature;
  String? _endingBreakId;
  String? _endRequest;

  AttendanceController? _watchAttendance(BuildContext context) {
    try {
      return context.watch<AttendanceController>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _endBreak(
    AttendanceController attendance,
    AttendanceSession session,
    AttendanceBreak activeBreak,
  ) async {
    if (attendance.updating) return;
    if (_endingBreakId != activeBreak.id) {
      _endingBreakId = activeBreak.id;
      _endRequest = const Uuid().v4();
    }
    try {
      await attendance.mutate(
        session,
        _endRequest!,
        AttendanceAction.resume,
        breakId: activeBreak.id,
      );
      _endingBreakId = null;
      _endRequest = null;
      if (mounted) await _load(null, true);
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([DateTime? month, bool silent = false]) async {
    _requested = month ?? _requested;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await widget.service.month(
        widget.member,
        month: _requested,
      );
      if (mounted) setState(() => _data = result);
    } catch (cause) {
      if (mounted && !silent) {
        setState(
          () =>
              _error = AttendanceService.loadError(cause, 'attendance history'),
        );
      }
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _openDay(AttendanceDay day, AttendanceMonth data) async {
    await openAttendanceDay(
      context,
      widget.service,
      widget.member,
      day.date,
      initial: day,
      today: data.today,
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final attendance = _watchAttendance(context);
    final liveSession = attendance?.data?.session;
    final liveDay = attendance?.data?.activeDay ?? attendance?.data?.day;
    final signature =
        '${liveSession?.id}:${liveDay?.activeBreak?.id}:${attendance?.data?.day?.localOut}';
    if (attendance?.data != null &&
        _lastSyncedSignature != null &&
        _lastSyncedSignature != signature) {
      _lastSyncedSignature = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load(_requested, true));
      });
    } else if (_lastSyncedSignature == null && attendance?.data != null) {
      _lastSyncedSignature = signature;
    }
    final liveBreak =
        liveSession != null &&
            liveDay != null &&
            !liveDay.missedAt(attendance!.now)
        ? liveDay.activeBreak
        : null;
    final showLiveBanner =
        attendance != null &&
        liveSession != null &&
        liveDay != null &&
        !liveDay.missedAt(attendance.now);
    final data = _data;
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(
        backgroundColor: attendanceBackground,
        title: const Text('Attendance'),
        actions: [
          IconButton(
            tooltip: 'Shifts & holidays',
            onPressed: data == null
                ? null
                : () => Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ShiftsPage(data: data),
                    ),
                  ),
            icon: const Icon(Icons.event_note_outlined),
          ),
          IconButton(
            tooltip: 'Download report',
            onPressed: data == null || _loading
                ? null
                : () => showAttendanceSheet<void>(
                    context,
                    _ReportSheet(
                      data: data,
                      service: widget.service,
                      member: widget.member,
                    ),
                  ),
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 5, 16, 24),
                children: [
                  if (_loading) const LinearProgressIndicator(),
                  if (_error case final message?) ...[
                    AuthNotice(message),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ],
                  if (showLiveBanner) ...[
                    AttendanceCard(
                      color: liveBreak != null
                          ? const Color(0xFFFFF4E5)
                          : const Color(0xFFEEF3FF),
                      child: Row(
                        children: [
                          Icon(
                            liveBreak != null
                                ? Icons.coffee_outlined
                                : Icons.verified_user_outlined,
                            color: liveBreak != null
                                ? attendanceOrange
                                : FirstRunColors.blue,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  liveBreak != null
                                      ? 'On break · ${liveBreak.kind.label}'
                                      : 'On duty',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: liveBreak != null
                                        ? attendanceOrange
                                        : FirstRunColors.ink,
                                  ),
                                ),
                                Text(
                                  liveBreak != null
                                      ? 'Started at ${DateFormat.jm().format(liveBreak.startedAt.toLocal())}'
                                      : 'Checked in at ${liveDay.localIn ?? DateFormat.jm().format(liveSession.checkedInAt.toLocal())}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: FirstRunColors.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (liveBreak != null)
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: attendanceOrange,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: attendance.updating
                                  ? null
                                  : () => _endBreak(
                                      attendance,
                                      liveSession,
                                      liveBreak,
                                    ),
                              child: const Text('End break'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (data != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          tooltip: 'Previous month',
                          onPressed: _loading
                              ? null
                              : () => _load(
                                  DateTime(
                                    data.month.year,
                                    data.month.month - 1,
                                  ),
                                ),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text(
                          DateFormat.yMMMM().format(data.month),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        IconButton(
                          tooltip: 'Next month',
                          onPressed:
                              _loading ||
                                  !DateTime(
                                    data.month.year,
                                    data.month.month + 1,
                                  ).isBefore(
                                    DateTime(
                                      data.today.year,
                                      data.today.month + 1,
                                    ),
                                  )
                              ? null
                              : () => _load(
                                  DateTime(
                                    data.month.year,
                                    data.month.month + 1,
                                  ),
                                ),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    _MonthSummary(data: data),
                    const SizedBox(height: 12),
                    _MonthCalendar(
                      data: data,
                      onDay: (day) => _openDay(day, data),
                    ),
                    const SizedBox(height: 17),
                    Text(
                      'Recent days',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    AttendanceCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          if (!data.days.any(
                            (day) => !day.date.isAfter(data.today),
                          ))
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('No days recorded yet.'),
                            ),
                          for (final day
                              in data.days.reversed
                                  .where((day) => !day.date.isAfter(data.today))
                                  .take(7))
                            () {
                              final effectiveBreak =
                                  (day.date == liveDay?.date
                                      ? liveDay?.activeBreak
                                      : null) ??
                                  day.activeBreak;
                              final statusText = day.localIn == null
                                  ? day.status.label
                                  : day.localOut != null
                                  ? '${day.localIn} – ${day.localOut}'
                                  : effectiveBreak != null
                                  ? '${day.localIn} – On break (${effectiveBreak.kind.label})'
                                  : '${day.localIn} – On duty';
                              return ListTile(
                                onTap: () => _openDay(day, data),
                                leading: Text(
                                  DateFormat('dd\nEEE').format(day.date),
                                  textAlign: TextAlign.center,
                                ),
                                title: Text(statusText),
                                subtitle: day.localIn == null
                                    ? null
                                    : Text(attendanceDuration(day.workSeconds)),
                                trailing: _StatusDot(day.status),
                              );
                            }(),
                        ],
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

Color _statusColor(AttendanceStatus status) => switch (status) {
  AttendanceStatus.present => attendanceSuccess,
  AttendanceStatus.late => attendanceOrange,
  AttendanceStatus.leave => FirstRunColors.purple,
  AttendanceStatus.holiday => const Color(0xFF0897D1),
  AttendanceStatus.absent => FirstRunColors.error,
  _ => const Color(0xFFADB7CA),
};

class _StatusDot extends StatelessWidget {
  const _StatusDot(this.status);
  final AttendanceStatus status;

  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(
      color: _statusColor(status),
      shape: BoxShape.circle,
    ),
  );
}

class _MonthSummary extends StatelessWidget {
  const _MonthSummary({required this.data});
  final AttendanceMonth data;

  @override
  Widget build(BuildContext context) {
    final attended =
        data.count(AttendanceStatus.present) +
        data.count(AttendanceStatus.late);
    final expected = attended + data.count(AttendanceStatus.absent);
    final proportion = expected == 0 ? 0.0 : attended / expected;
    return AttendanceCard(
      child: Row(
        children: [
          SizedBox.square(
            dimension: 88,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: proportion,
                  strokeWidth: 7,
                  backgroundColor: FirstRunColors.border,
                  color: attendanceSuccess,
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        expected == 0 ? '—' : '${(proportion * 100).round()}%',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const Text('Attendance', style: TextStyle(fontSize: 10)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              children: [
                for (final status in [
                  AttendanceStatus.present,
                  AttendanceStatus.late,
                  AttendanceStatus.leave,
                  AttendanceStatus.absent,
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        _StatusDot(status),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            status.label,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Text(
                          '${data.count(status)}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({required this.data, required this.onDay});
  final AttendanceMonth data;
  final ValueChanged<AttendanceDay> onDay;

  @override
  Widget build(BuildContext context) {
    final leading = data.month.weekday - 1;
    final weeks = (leading + data.days.length + 6) ~/ 7;
    return AttendanceCard(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Row(
            children: [
              for (final day in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Center(
                    child: Text(
                      day,
                      style: const TextStyle(color: FirstRunColors.secondary),
                    ),
                  ),
                ),
            ],
          ),
          for (var week = 0; week < weeks; week++)
            Row(
              children: [
                for (var weekday = 0; weekday < 7; weekday++)
                  Expanded(child: _cell(week * 7 + weekday - leading)),
              ],
            ),
          const Divider(),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final status in [
                AttendanceStatus.present,
                AttendanceStatus.late,
                AttendanceStatus.leave,
                AttendanceStatus.holiday,
                AttendanceStatus.absent,
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _StatusDot(status),
                    const SizedBox(width: 4),
                    Text(status.label, style: const TextStyle(fontSize: 10)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(int index) {
    if (index < 0 || index >= data.days.length) {
      return const SizedBox(height: 40);
    }
    final day = data.days[index];
    final isToday = day.date == data.today;
    return Semantics(
      key: ValueKey(attendanceDate(day.date)),
      excludeSemantics: true,
      label: '${DateFormat.yMMMMd().format(day.date)}, ${day.status.label}',
      button: true,
      onTap: () => onDay(day),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => onDay(day),
        child: Container(
          height: 42,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: isToday ? FirstRunColors.blue : null,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${day.date.day}',
                style: TextStyle(color: isToday ? Colors.white : null),
              ),
              const SizedBox(height: 3),
              if (isToday)
                const Icon(Icons.circle, color: Colors.white, size: 5)
              else
                _StatusDot(day.status),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({
    required this.data,
    required this.service,
    required this.member,
  });
  final AttendanceMonth data;
  final AttendanceService service;
  final WorkspaceMembership member;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  AttendanceReportFormat _format = AttendanceReportFormat.pdf;
  late DateTime _period = widget.data.month;
  bool _summary = true;
  bool _busy = false;
  bool _failed = false;

  Future<void> _download() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final month = _period == widget.data.month
          ? widget.data
          : await widget.service.month(widget.member, month: _period);
      final saved = await const AttendanceReport().save(
        month,
        _format,
        includeSummary: _summary,
      );
      if (mounted && saved) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Attendance report saved.')),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AttendanceSheet(
    title: 'Download report',
    children: [
      const Text('Period'),
      const SizedBox(height: 5),
      AttendanceCard(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: 'Earlier report period',
              onPressed: _busy
                  ? null
                  : () => setState(
                      () => _period = DateTime(_period.year, _period.month - 1),
                    ),
              icon: const Icon(Icons.chevron_left),
            ),
            Text(DateFormat.yMMMM().format(_period)),
            IconButton(
              tooltip: 'Later report period',
              onPressed:
                  _busy ||
                      !_period.isBefore(
                        DateTime(
                          widget.data.today.year,
                          widget.data.today.month,
                        ),
                      )
                  ? null
                  : () => setState(
                      () => _period = DateTime(_period.year, _period.month + 1),
                    ),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const Text('Format'),
      RadioGroup<AttendanceReportFormat>(
        groupValue: _format,
        onChanged: (value) {
          if (!_busy && value != null) setState(() => _format = value);
        },
        child: Column(
          children: [
            for (final format in AttendanceReportFormat.values)
              RadioListTile(
                value: format,
                enabled: !_busy,
                title: Text(format.label),
                subtitle: Text(
                  format == AttendanceReportFormat.pdf
                      ? 'Ready to share or print'
                      : 'Daily records with exact durations',
                ),
                secondary: Icon(
                  format == AttendanceReportFormat.pdf
                      ? Icons.picture_as_pdf_outlined
                      : Icons.table_chart_outlined,
                ),
                controlAffinity: ListTileControlAffinity.trailing,
              ),
          ],
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Include summary'),
        value: _summary,
        onChanged: _busy ? null : (value) => setState(() => _summary = value),
      ),
      if (_failed) const AuthNotice('Couldn’t save the report. Try again.'),
      FirstRunButton(
        label: 'Download',
        onPressed: _busy ? null : _download,
        loading: _busy,
        showArrow: false,
      ),
    ],
  );
}

class ShiftsPage extends StatelessWidget {
  const ShiftsPage({super.key, required this.data});
  final AttendanceMonth data;

  @override
  Widget build(BuildContext context) {
    final shift = data.shift;
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(title: const Text('Shifts & holidays'), centerTitle: true),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (shift == null)
                const AttendanceCard(
                  child: Text('No company shift is configured.'),
                )
              else ...[
                AttendanceCard(
                  color: const Color(0xFF142143),
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(color: Colors.white),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Current shift'),
                        const SizedBox(height: 5),
                        Text(
                          shift.name,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 18,
                          runSpacing: 8,
                          children: [
                            Text('${shift.start} – ${shift.end}'),
                            Text('Grace ${shift.graceMinutes} min'),
                            Text('Break ${shift.breakMinutes} min'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Weekly schedule',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                AttendanceCard(
                  child: Row(
                    children: [
                      for (final (index, label) in [
                        'M',
                        'T',
                        'W',
                        'T',
                        'F',
                        'S',
                        'S',
                      ].indexed)
                        Expanded(
                          child: Column(
                            children: [
                              Text(label),
                              Icon(
                                shift.weekdays.contains(index + 1)
                                    ? Icons.check_circle_outline
                                    : Icons.remove,
                                size: 14,
                                color: shift.weekdays.contains(index + 1)
                                    ? attendanceSuccess
                                    : FirstRunColors.secondary,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'Upcoming holidays',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              AttendanceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    if (data.holidays.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No upcoming holidays.'),
                      ),
                    for (final holiday in data.holidays)
                      ListTile(
                        leading: Text(
                          DateFormat('dd\nMMM').format(holiday.date),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: FirstRunColors.blue,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        title: Text(holiday.name),
                        subtitle: Text(
                          holiday.description ??
                              DateFormat('EEEE').format(holiday.date),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
