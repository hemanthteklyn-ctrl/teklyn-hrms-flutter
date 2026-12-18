import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../config/app_router.dart';
import '../../controllers/journey_controller.dart';
import '../../models/attendance.dart';
import '../../models/field_work.dart';
import '../../models/workspace.dart';
import '../../services/attendance_device.dart';
import '../../services/field_service.dart';
import '../../widgets/first_run_components.dart';
import '../attendance/attendance_components.dart';
import '../attendance/office_map.dart' show formatDistanceMetres;
import 'field_components.dart';

Future<void> beginFieldVisit(
  BuildContext context,
  WorkspaceMembership member,
  FieldCustomer customer,
) async {
  final visit = await showAttendanceSheet<FieldVisit>(
    context,
    _StartVisitSheet(member: member, customer: customer),
  );
  if (!context.mounted || visit == null) return;
  context.read<JourneyController?>()?.refreshVisits(visit.workDate);
  await context.push<void>(AppRoutes.visit(visit.id));
}

class _StartVisitSheet extends StatefulWidget {
  const _StartVisitSheet({required this.member, required this.customer});
  final WorkspaceMembership member;
  final FieldCustomer customer;

  @override
  State<_StartVisitSheet> createState() => _StartVisitSheetState();
}

class _StartVisitSheetState extends State<_StartVisitSheet> {
  final _reason = TextEditingController();
  final _requestId = const Uuid().v4();
  VisitPurpose _purpose = VisitPurpose.orderFollowUp;
  AttendanceFix? _fix;
  VisitProximity? _proximity;
  FieldVisit? _current;
  LocationProblem? _problem;
  bool _checking = true;
  bool _starting = false;
  bool _showReason = false;
  bool _reasonMissing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final service = context.read<FieldService>();
    final device = context.read<AttendanceDevice>();
    setState(() {
      _checking = true;
      _problem = null;
      _error = null;
      _proximity = null;
    });
    try {
      final current = await service.visit(widget.member);
      if (!mounted) return;
      if (current != null) {
        setState(() => _current = current);
        return;
      }
      final fix = await device.locate(requestPermission: true);
      final check = await service.proximity(
        widget.member,
        widget.customer.id,
        fix,
      );
      if (mounted) {
        setState(() {
          _fix = fix;
          _proximity = check;
        });
      }
    } on LocationProblem catch (problem) {
      if (mounted) {
        setState(() {
          _problem = problem;
          _error = 'Enable precise location to verify this visit.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = FieldService.message(error, 'visit location'));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _start() async {
    final fix = _fix;
    final check = _proximity;
    if (_starting || fix == null || check == null) return;
    final reason = _reason.text.trim();
    if (check.isFar && reason.length < 3) {
      setState(() => _reasonMissing = true);
      return;
    }
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final visit = await context.read<FieldService>().startVisit(
        widget.member,
        widget.customer.id,
        _requestId,
        fix,
        _purpose,
        reason: check.isFar ? reason : null,
      );
      if (mounted) Navigator.pop(context, visit);
    } catch (error) {
      if (mounted) {
        setState(() => _error = FieldService.message(error, 'visit start'));
        if (error is PostgrestException &&
            const {
              'visit_location_uncertain',
              'visit_reason_required',
              'visit_already_active',
            }.contains(error.message)) {
          await _refresh();
        }
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = widget.customer;
    final current = _current;
    final check = _proximity;
    return AttendanceSheet(
      title: 'Start visit',
      children: [
        AttendanceCard(
          padding: EdgeInsets.zero,
          child: FieldCustomerTile(
            name: customer.name,
            subtitle: customer.address,
          ),
        ),
        const SizedBox(height: 10),
        if (_checking) const LinearProgressIndicator(),
        if (current != null) ...[
          Text('Your visit with ${current.customerName} is in progress.'),
          const SizedBox(height: 10),
          FirstRunButton(
            label: 'Resume current visit',
            onPressed: () => Navigator.pop(context, current),
          ),
        ] else if (check != null) ...[
          AttendanceCard(
            color: check.isFar
                ? const Color(0xFFFFF1DF)
                : FirstRunColors.successSurface,
            child: Text(
              check.isFar
                  ? 'You’re ${formatDistanceMetres(check.distance)} away. '
                        'Visit radius is ${check.radius} m.'
                  : 'Location verified · ${formatDistanceMetres(check.distance)} from customer.',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 9),
          if (check.isFar) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: SizedBox(
                height: 110,
                child: FieldMap(
                  interactive: false,
                  pins: [
                    FieldMapPin(customer.location),
                    if (_fix case final fix?)
                      FieldMapPin(
                        LatLng(fix.latitude, fix.longitude),
                        color: attendanceOrange,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 7),
            OutlinedButton.icon(
              onPressed: () => customerDirections(context, customer.location),
              icon: const Icon(Icons.directions),
              label: const Text('Get directions'),
            ),
            if (!_showReason)
              TextButton(
                onPressed: () => setState(() => _showReason = true),
                child: const Text('Start anyway — add reason'),
              ),
            if (_showReason)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: TextField(
                  controller: _reason,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 3,
                  onChanged: (_) {
                    if (_reasonMissing) setState(() => _reasonMissing = false);
                  },
                  decoration: InputDecoration(
                    labelText: 'Reason *',
                    border: const OutlineInputBorder(),
                    errorText: _reasonMissing
                        ? 'Enter a reason to start away from the customer.'
                        : null,
                  ),
                ),
              ),
          ],
          if (!check.isFar || _showReason) ...[
            DropdownButtonFormField<VisitPurpose>(
              initialValue: _purpose,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Purpose of visit',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final purpose in VisitPurpose.values)
                  DropdownMenuItem(value: purpose, child: Text(purpose.label)),
              ],
              onChanged: _starting
                  ? null
                  : (value) {
                      if (value != null) setState(() => _purpose = value);
                    },
            ),
            const SizedBox(height: 9),
            FirstRunButton(
              label: 'Start visit',
              loading: _starting,
              onPressed: _start,
              showArrow: false,
            ),
          ],
        ],
        if (_error case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FieldError(
              message,
              retry: check == null && !_checking ? _refresh : null,
            ),
          ),
        if (_problem case final problem?)
          TextButton(
            onPressed: () =>
                context.read<AttendanceDevice>().openLocationSettings(problem),
            child: const Text('Open location settings'),
          ),
        if (check != null)
          TextButton(
            onPressed: _starting ? null : _refresh,
            child: const Text('Refresh location'),
          ),
      ],
    );
  }
}
