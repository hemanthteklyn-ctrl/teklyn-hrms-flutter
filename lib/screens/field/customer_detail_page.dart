import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_router.dart';
import '../../models/field_work.dart';
import '../../models/workspace.dart';
import '../../services/field_service.dart';
import '../../widgets/first_run_components.dart';
import '../attendance/attendance_components.dart';
import 'field_components.dart';
import 'visit_start_sheet.dart';

class CustomerDetailPage extends StatefulWidget {
  const CustomerDetailPage({
    super.key,
    required this.member,
    required this.customerId,
    this.saved = false,
  });
  final WorkspaceMembership member;
  final String customerId;
  final bool saved;

  @override
  State<CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends State<CustomerDetailPage> {
  FieldCustomer? _customer;
  String? _error;
  bool _loading = true;
  bool _openingVisit = false;

  Future<void> _start(FieldCustomer customer) async {
    if (_openingVisit) return;
    _openingVisit = true;
    try {
      await beginFieldVisit(context, widget.member, customer);
      if (mounted) await _load();
    } finally {
      _openingVisit = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.saved) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Customer saved and synced.')),
          );
        }
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await context.read<FieldService>().customer(
        widget.member,
        widget.customerId,
      );
      if (mounted) setState(() => _customer = data);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = FieldService.message(error, 'customer details'),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _customer;
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(title: const Text('Customer detail')),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_loading) const LinearProgressIndicator(),
                  if (_error case final error?) FieldError(error, retry: _load),
                  if (data != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        height: 158,
                        child: FieldMap(
                          pins: [FieldMapPin(data.location)],
                          interactive: false,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    AttendanceCard(
                      padding: const EdgeInsets.fromLTRB(5, 5, 5, 11),
                      child: Column(
                        children: [
                          FieldCustomerTile(
                            name: data.name,
                            subtitle:
                                '${data.category.label} · ${data.active ? 'Active' : 'Inactive'}\n${data.address}',
                          ),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 6,
                            children: [
                              _action(
                                'Call',
                                Icons.call_outlined,
                                () => launchFieldAction(
                                  context,
                                  Uri(scheme: 'tel', path: data.phone),
                                ),
                              ),
                              _action(
                                'Directions',
                                Icons.directions_outlined,
                                () =>
                                    customerDirections(context, data.location),
                              ),
                              _action(
                                'Message',
                                Icons.sms_outlined,
                                () => launchFieldAction(
                                  context,
                                  Uri(scheme: 'sms', path: data.phone),
                                ),
                              ),
                              if (data.email case final email?)
                                _action(
                                  'Email',
                                  Icons.mail_outline,
                                  () => launchFieldAction(
                                    context,
                                    Uri(scheme: 'mailto', path: email),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    AttendanceCard(
                      child: Column(
                        children: [
                          if (data.contact case final contact?)
                            _line('Contact person', contact),
                          _line('Phone', data.phone),
                          if (data.email case final email?)
                            _line('Email', email),
                          if (data.notes case final notes?)
                            _line('Notes', notes),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Visit history',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              context.push(AppRoutes.visitHistoryFor(data.id)),
                          child: const Text('View all'),
                        ),
                      ],
                    ),
                    if (data.visits.isEmpty)
                      const AttendanceCard(
                        child: Text('No visits logged for this customer.'),
                      ),
                    for (final visit in data.visits)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: AttendanceCard(
                          padding: EdgeInsets.zero,
                          child: FieldCustomerTile(
                            name: DateFormat.MMMd().format(visit.workDate),
                            subtitle: visit.outcome?.label ?? 'In progress',
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () async {
                              await context.push<void>(
                                AppRoutes.visit(visit.id),
                              );
                              if (mounted) await _load();
                            },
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
      bottomNavigationBar: data == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: FirstRunButton(
                  label: 'Start visit',
                  onPressed: data.active ? () => _start(data) : null,
                  showArrow: false,
                ),
              ),
            ),
    );
  }

  Widget _action(String text, IconData icon, VoidCallback onTap) => TextButton(
    onPressed: onTap,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(height: 4),
        Text(text, style: const TextStyle(fontSize: 11)),
      ],
    ),
  );

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: FirstRunColors.secondary),
          ),
        ),
        Expanded(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
