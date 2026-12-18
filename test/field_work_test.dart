import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/attendance.dart';
import 'package:attendence_poc/models/attendance_history.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/models/field_work.dart';
import 'package:attendence_poc/models/journey.dart';
import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/attendance/attendance_components.dart';
import 'package:attendence_poc/screens/employee_shell.dart';
import 'package:attendence_poc/services/attendance_device.dart';
import 'package:attendence_poc/services/attendance_service.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:attendence_poc/services/field_service.dart';
import 'package:attendence_poc/services/journey_store.dart';
import 'package:flutter/material.dart';
import 'package:attendence_poc/services/journey_device.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/workspace_fixture.dart';

class _Auth extends AuthService {
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'user_fixture', firstName: 'Arjun');
}

class _JourneyDevice extends JourneyDevice {
  @override
  Stream<bool> get serviceChanges => const Stream.empty();
  @override
  Future<JourneyLocation> status({bool prompt = false}) async =>
      JourneyLocation.unavailable;
}

class _Device extends AttendanceDevice {
  @override
  Future<AttendanceFix> locate({required bool requestPermission}) async =>
      AttendanceFix(
        latitude: 23,
        longitude: 72,
        accuracy: 6,
        capturedAt: DateTime.now(),
      );
}

class _NoRouteCache implements JourneyStore {
  @override
  Future<JourneyContext?> readContext(WorkspaceMembership member) async => null;
  @override
  Future<void> saveContext(
    WorkspaceMembership member,
    JourneyContext context,
  ) async {}
  @override
  Future<JourneyDay?> readActiveDay(WorkspaceMembership member) async => null;
  @override
  Future<void> saveActiveDay(
    WorkspaceMembership member,
    JourneyDay day,
  ) async {}
  @override
  Future<List<QueuedJourneyPoint>> pending(WorkspaceMembership member) async =>
      [];
  @override
  Future<void> add(
    WorkspaceMembership member,
    QueuedJourneyPoint event,
  ) async {}
  @override
  Future<void> remove(WorkspaceMembership member, Iterable<String> ids) async {}
}

Map<String, dynamic> _customer(
  String id,
  String name,
  String category, {
  double longitude = 72,
}) => {
  'id': id,
  'name': name,
  'category': category,
  'phone': '+919876543210',
  'address': 'Old Market',
  'is_active': true,
  'latitude': 23,
  'longitude': longitude,
};

class _FieldFixture extends FieldService {
  final date = DateUtils.dateOnly(DateTime.now());
  final records = <String, Map<String, dynamic>>{
    'balaji': _customer('balaji', 'Shree Balaji Traders', 'wholesale'),
    'hardware': _customer(
      'hardware',
      'Swastik Hardware',
      'retail',
      longitude: 72.03,
    ),
  };
  final visits = <String, Map<String, dynamic>>{};
  final reasons = <String?>[];
  int saves = 0;
  int finishes = 0;

  @override
  Future<CustomerResults> customers(
    WorkspaceMembership member, {
    required String query,
    required CustomerCriteria criteria,
    AttendanceFix? location,
    int offset = 0,
  }) async => CustomerResults.fromJson({
    'items': records.values
        .where(
          (item) =>
              '${item['name']} ${item['address']} ${item['phone']}'
                  .toLowerCase()
                  .contains(query.toLowerCase()) &&
              (criteria.category == null ||
                  item['category'] == criteria.category!.code),
        )
        .toList(),
    'has_more': false,
  });

  @override
  Future<FieldCustomer> customer(WorkspaceMembership member, String id) async =>
      FieldCustomer.fromJson({
        ...records[id]!,
        'visits': visits.values
            .where((visit) => visit['customer_id'] == id)
            .toList(),
      });

  @override
  Future<FieldCustomer> createCustomer(
    WorkspaceMembership member,
    String requestId,
    Map<String, dynamic> fields,
  ) async {
    expect(fields['phone'], '+919876543210');
    expect(fields['latitude'], 23);
    saves++;
    records['created'] = {...fields, 'id': 'created', 'is_active': true};
    return customer(member, 'created');
  }

  @override
  Future<VisitProximity> proximity(
    WorkspaceMembership member,
    String customerId,
    AttendanceFix fix,
  ) async => VisitProximity.fromJson({
    'distance_m': customerId == 'balaji' ? 42 : 2400,
    'accuracy_m': 6,
    'radius_m': 200,
  });

  @override
  Future<FieldVisit> startVisit(
    WorkspaceMembership member,
    String customerId,
    String requestId,
    AttendanceFix fix,
    VisitPurpose purpose, {
    String? reason,
  }) async {
    reasons.add(reason);
    final customer = records[customerId]!;
    final key = 'visit-${visits.length + 1}';
    final row = <String, dynamic>{
      'id': key,
      'customer_id': customerId,
      'customer_name': customer['name'],
      'customer_address': customer['address'],
      'customer_phone': customer['phone'],
      'customer_latitude': customer['latitude'],
      'customer_longitude': customer['longitude'],
      'work_date': attendanceDate(date),
      'started_at': DateTime.now().toUtc().toIso8601String(),
      'utc_offset_seconds': 0,
      'latitude': fix.latitude,
      'longitude': fix.longitude,
      'distance_m': customerId == 'balaji' ? 42 : 2400,
      'accuracy_m': 6,
      'purpose': purpose.code,
      'exception_reason': reason,
    };
    visits[key] = row;
    return FieldVisit.fromJson(row);
  }

  @override
  Future<FieldVisit?> visit(WorkspaceMembership member, [String? id]) async {
    final row = id == null
        ? visits.values.where((row) => row['completed_at'] == null).firstOrNull
        : visits[id];
    return row == null ? null : FieldVisit.fromJson(row);
  }

  @override
  Future<FieldVisit> finishVisit(
    WorkspaceMembership member,
    String id,
    VisitPurpose purpose,
    VisitOutcome outcome,
    String notes,
  ) async {
    finishes++;
    final row = visits[id]!
      ..addAll({
        'completed_at': DateTime.now().toUtc().toIso8601String(),
        'purpose': purpose.code,
        'outcome': outcome.code,
        'notes': notes,
      });
    return FieldVisit.fromJson(row);
  }

  @override
  Future<VisitHistory> history(
    WorkspaceMembership member,
    String period, {
    String? customerId,
    int offset = 0,
  }) async {
    final rows = visits.values
        .where((row) => customerId == null || row['customer_id'] == customerId)
        .toList();
    return VisitHistory.fromJson({
      'items': rows,
      'has_more': false,
      'count': rows.length,
      'work_seconds': 0,
      'orders': rows.where((row) => row['outcome'] == 'order_placed').length,
    });
  }
}

class _AttendanceFixture extends AttendanceService {
  _AttendanceFixture(this.field);
  final _FieldFixture field;
  Map<String, dynamic> get _context => {
    'server_now': DateTime.now().toUtc().toIso8601String(),
    'today': attendanceDate(field.date),
    'time_zone': 'UTC',
  };
  @override
  Future<AttendanceDashboard> load(WorkspaceMembership member) async =>
      AttendanceDashboard(serverNow: DateTime.now(), plan: const []);
  @override
  Future<JourneyContext> journeyContext(WorkspaceMembership member) async =>
      JourneyContext.fromJson(_context);
  @override
  Future<JourneyDay> journey(WorkspaceMembership member, DateTime date) async =>
      JourneyDay.fromJson({
        ..._context,
        'date': attendanceDate(date),
        'points': [],
        'distance_m': 0,
        'moving_seconds': 0,
        'breaks': [],
        'visits': [
          for (final row in field.visits.values)
            {
              'id': row['id'],
              'customer_id': row['customer_id'],
              'title': row['customer_name'],
              'starts_at': row['started_at'],
              'completed_at': row['completed_at'],
              'local_time': '09:15',
              'outcome': row['outcome'],
            },
        ],
        'day': {
          'date': attendanceDate(date),
          'status': 'present',
          'local_in': '08:55',
          'open': false,
          'missed_checkout': false,
          'work_seconds': 0,
          'break_seconds': 0,
        },
      });
}

Future<void> _launch(WidgetTester tester, _FieldFixture field) async {
  tester.view.physicalSize = const Size(445, 925);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues(completedFirstRun);
  await tester.pumpWidget(
    AttendancePocApp(
      authService: _Auth(),
      workspaceService: const MemberWorkspaceFixture(),
      devicePermissionService: const GrantedDevicePermissionsFixture(),
      attendanceService: _AttendanceFixture(field),
      attendanceDevice: _Device(),
      journeyStore: _NoRouteCache(),
      journeyDevice: _JourneyDevice(),
      fieldService: field,
    ),
  );
  await tester.pump(FirstRunController.splashDuration);
  await tester.pumpAndSettle();
  await confirmAndroidSetup(tester);
  await tester.ensureVisible(find.text('Customers'));
  await tester.tap(find.text('Customers'));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);
Finder _sheetButton(String label) => find.descendant(
  of: find.byType(AttendanceSheet),
  matching: find.widgetWithText(FilledButton, label),
);

void main() {
  testWidgets(
    'Home Customers opens the map and search, validates and saves a pinned customer',
    (tester) async {
      final field = _FieldFixture();
      await _launch(tester, field);
      expect(find.text('Shree Balaji Traders'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'balaji');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Shree Balaji Traders'), findsOneWidget);
      expect(find.text('Swastik Hardware'), findsNothing);
      await tester.enterText(find.byType(TextField), 'no matching customer');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('No customers found'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Wholesale'));
      await tester.tap(find.text('Show customers'));
      await tester.pumpAndSettle();
      expect(find.text('Shree Balaji Traders'), findsOneWidget);
      expect(find.text('Swastik Hardware'), findsNothing);
      await tester.tap(find.byTooltip('Show customer map'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Show customer list'), findsOneWidget);
      await tester.tap(find.byTooltip('Add new customer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save customer'));
      await tester.pumpAndSettle();
      expect(
        find.text('Fix the highlighted fields before saving.'),
        findsOneWidget,
      );
      expect(
        tester
            .state<FormFieldState<String>>(_field('Business name *'))
            .errorText,
        'Enter the business name.',
      );
      expect(
        tester.state<FormFieldState<String>>(_field('Phone *')).errorText,
        'Enter a valid phone number.',
      );
      await tester.enterText(_field('Business name *'), 'Sunrise Supplies');
      await tester.enterText(_field('Phone *'), '+91 98765 43210');
      await tester.enterText(
        _field('Street address or landmark *'),
        'Market Road',
      );
      await tester.ensureVisible(find.text('Pick location'));
      await tester.tap(find.text('Pick location'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Use current location'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm location'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save customer'));
      await tester.pumpAndSettle();
      expect(field.saves, 1);
      expect(find.text('Customer saved and synced.'), findsOneWidget);
      expect(find.text('Sunrise Supplies'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'near and far visit starts enforce outcome and reason, and completion reaches history and Journey',
    (tester) async {
      final field = _FieldFixture();
      await _launch(tester, field);
      await tester.tap(find.text('Shree Balaji Traders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start visit'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Location verified'), findsOneWidget);
      await tester.tap(_sheetButton('Start visit'));
      await tester.pumpAndSettle();
      expect(find.text('Visit in progress'), findsOneWidget);
      await tester.tap(find.text('End visit'));
      await tester.pumpAndSettle();
      expect(
        find.text('Select an outcome before ending the visit.'),
        findsOneWidget,
      );
      expect(field.finishes, 0);
      await tester.tap(find.text('Order placed'));
      await tester.tap(find.text('End visit'));
      await tester.pumpAndSettle();
      expect(find.text('Visit completed'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Customer detail'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Swastik Hardware'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start visit'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2.4 km away'), findsOneWidget);
      expect(find.text('Get directions'), findsOneWidget);
      await tester.tap(find.text('Start anyway — add reason'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(_sheetButton('Start visit'));
      await tester.tap(_sheetButton('Start visit'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a reason to start away from the customer.'),
        findsOneWidget,
      );
      expect(field.reasons, [null]);
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason *'),
        'Customer requested off-site meeting',
      );
      await tester.ensureVisible(_sheetButton('Start visit'));
      await tester.tap(_sheetButton('Start visit'));
      await tester.pumpAndSettle();
      expect(find.text('Started away from customer'), findsOneWidget);
      expect(field.reasons.last, 'Customer requested off-site meeting');
      await tester.tap(find.text('Follow up'));
      await tester.tap(find.text('End visit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey(EmployeeTab.visits)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Visits (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Shree Balaji Traders'), findsOneWidget);
      expect(find.text('Swastik Hardware'), findsOneWidget);
      await tester.tap(find.text('Visit history'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Order placed'), findsOneWidget);
      await tester.tap(find.text('Shree Balaji Traders'));
      await tester.pumpAndSettle();
      expect(find.text('Visit detail'), findsOneWidget);
      expect(find.text('Order placed'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
