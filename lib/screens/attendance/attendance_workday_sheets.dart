import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../controllers/attendance_controller.dart';
import '../../models/attendance.dart';
import '../../models/attendance_history.dart';
import '../../widgets/employee_auth_components.dart';
import '../../widgets/first_run_components.dart';
import 'attendance_components.dart';
import '../journey/journey_page.dart';

class BreakTypeSheet extends StatefulWidget {
  const BreakTypeSheet({
    super.key,
    required this.controller,
    required this.session,
  });
  final AttendanceController controller;
  final AttendanceSession session;

  @override
  State<BreakTypeSheet> createState() => _BreakTypeSheetState();
}

class _BreakTypeSheetState extends State<BreakTypeSheet> {
  final _request = const Uuid().v4();
  BreakKind _kind = BreakKind.lunch;
  bool _busy = false;
  bool _failed = false;

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.controller.mutate(
        widget.session,
        _request,
        AttendanceAction.breakStart,
        kind: _kind,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AttendanceSheet(
    title: 'Start a break',
    children: [
      const Text(
        'Break time is recorded separately from work time. Choose the type of break.',
      ),
      const SizedBox(height: 12),
      RadioGroup<BreakKind>(
        groupValue: _kind,
        onChanged: (kind) {
          if (kind != null && !_busy && !_failed) setState(() => _kind = kind);
        },
        child: Column(
          children: [
            for (final kind in [
              BreakKind.lunch,
              BreakKind.tea,
              BreakKind.personal,
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AttendanceCard(
                  padding: EdgeInsets.zero,
                  color: kind == _kind ? const Color(0xFFFFF2E3) : Colors.white,
                  child: RadioListTile(
                    enabled: !_busy && !_failed,
                    value: kind,
                    controlAffinity: ListTileControlAffinity.trailing,
                    secondary: Icon(switch (kind) {
                      BreakKind.lunch => Icons.restaurant_outlined,
                      BreakKind.tea => Icons.local_cafe_outlined,
                      _ => Icons.person_outline,
                    }, color: attendanceOrange),
                    title: Text(kind.label),
                    subtitle: Text(
                      kind == BreakKind.lunch &&
                              (widget
                                          .controller
                                          .data
                                          ?.activeDay
                                          ?.shift
                                          ?.breakMinutes ??
                                      0) >
                                  0
                          ? '${widget.controller.data!.activeDay!.shift!.breakMinutes} min shift break allowance'
                          : kind.description,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      if (_failed) const AuthNotice('Couldn’t start the break. Try again.'),
      const SizedBox(height: 6),
      FirstRunButton(
        label: 'Start break',
        onPressed: _busy ? null : _start,
        loading: _busy,
        showArrow: false,
      ),
    ],
  );
}

class CheckoutSummarySheet extends StatefulWidget {
  const CheckoutSummarySheet({
    super.key,
    required this.controller,
    required this.session,
    required this.day,
    required this.visits,
  });
  final AttendanceController controller;
  final AttendanceSession session;
  final AttendanceDay? day;
  final int? visits;

  @override
  State<CheckoutSummarySheet> createState() => _CheckoutSummarySheetState();
}

class _CheckoutSummarySheetState extends State<CheckoutSummarySheet> {
  final _request = const Uuid().v4();
  final _note = TextEditingController();
  bool _busy = false;
  bool _failed = false;
  String? _failure;

  Future<void> _checkout() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
      _failure = null;
    });
    try {
      final day = await widget.controller.mutate(
        widget.session,
        _request,
        AttendanceAction.checkout,
        note: _note.text.trim(),
      );
      if (mounted) Navigator.pop(context, day);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
          _failure =
              error is PostgrestException &&
                  error.message == 'finish_customer_visit_first'
              ? 'Finish your active customer visit from the Visits tab before checking out.'
              : 'Couldn’t check out. Try again.';
        });
      }
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final elapsed = widget.controller.elapsedSeconds;
    final onBreak = day?.activeBreak != null;
    final work = day == null ? null : day.workSeconds + (onBreak ? 0 : elapsed);
    final breaks = day == null
        ? null
        : day.breakSeconds + (onBreak ? elapsed : 0);
    final shiftEnd = day?.shiftEnd;
    final now = widget.controller.now;
    final missed = day?.missedAt(now) == true;
    return AttendanceSheet(
      title: missed ? 'Resolve missed check-out' : 'Check out for today?',
      children: [
        Text(
          missed
              ? 'This will record a check-out now for ${DateFormat.yMMMd().format(day!.date)}. Use regularisation if you left earlier.'
              : 'Review your workday before ending your attendance session.',
        ),
        const SizedBox(height: 14),
        _Totals(work: work, breaks: breaks, visits: widget.visits),
        const SizedBox(height: 10),
        if (shiftEnd != null && now.isBefore(shiftEnd)) ...[
          AttendanceCard(
            color: const Color(0xFFFFF2DC),
            child: Text(
              'You’re checking out ${attendanceDuration(shiftEnd.difference(now).inSeconds)} before your shift ends.',
              style: const TextStyle(color: attendanceOrange),
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _note,
          maxLength: 500,
          enabled: !_busy && !_failed,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.edit_note),
            hintText: 'Add an end-of-day note (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        if (_failure case final message?) AuthNotice(message),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FirstRunButton(
                label: 'Check out',
                onPressed: _busy ? null : _checkout,
                loading: _busy,
                showArrow: false,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class CheckoutSuccessPage extends StatelessWidget {
  const CheckoutSuccessPage({
    super.key,
    required this.day,
    required this.name,
    required this.visits,
  });

  final AttendanceDay day;
  final String? name;
  final int? visits;

  @override
  Widget build(BuildContext context) => FirstRunScaffold(
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FirstRunButton(
          label: 'Done',
          onPressed: () => Navigator.pop(context),
          showArrow: false,
        ),
        TextButton(
          onPressed: () => openJourney(context, day.date),
          child: const Text('View today’s journey'),
        ),
      ],
    ),
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 65, 20, 16),
      children: [
        const CircleAvatar(
          radius: 45,
          backgroundColor: FirstRunColors.successSurface,
          child: CircleAvatar(
            radius: 33,
            backgroundColor: attendanceSuccess,
            child: Icon(Icons.check, color: Colors.white, size: 30),
          ),
        ),
        const SizedBox(height: 25),
        Text(
          name == null ? 'You’re checked out!' : 'Great work today, $name!',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(
          day.localOut == null
              ? 'Your session has ended.'
              : 'Checked out at ${day.localOut}. Your session has ended.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: FirstRunColors.secondary),
        ),
        const SizedBox(height: 18),
        _Totals(
          work: day.workSeconds,
          breaks: day.breakSeconds,
          visits: visits,
        ),
      ],
    ),
  );
}

class _Totals extends StatelessWidget {
  const _Totals({
    required this.work,
    required this.breaks,
    required this.visits,
  });
  final int? work;
  final int? breaks;
  final int? visits;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: AttendanceMetric(
              Icons.schedule,
              'Worked',
              work == null ? '—' : attendanceDuration(work!),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AttendanceMetric(
              Icons.coffee_outlined,
              'Breaks',
              breaks == null ? '—' : attendanceDuration(breaks!),
            ),
          ),
        ],
      ),
      if (visits case final value?) ...[
        const SizedBox(height: 8),
        AttendanceMetric(
          Icons.location_on_outlined,
          'Visits completed',
          '$value',
        ),
      ],
    ],
  );
}
