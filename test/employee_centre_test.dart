import 'dart:convert';
import 'dart:typed_data';

import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/models/attendance_history.dart';
import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/employee_shell.dart';
import 'package:attendence_poc/screens/field/visit_page.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:attendence_poc/services/attendance_service.dart';
import 'package:attendence_poc/services/employee_centre_service.dart';
import 'package:attendence_poc/services/request_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/workspace_fixture.dart';

class _Auth extends AuthService {
  @override
  AuthUser get currentUser =>
      const AuthUser(id: 'user_fixture', firstName: 'Ari');
  @override
  bool get isSignedIn => true;
}

class _Centre extends EmployeeCentreService {
  Map<String, String?> contact = {'mobile': '1234567890'};
  final reads = <String?>[];
  String? path;
  @override
  Future<CentreRow> overview(WorkspaceMembership member) async => {
    'details': {...contact, 'employee_number': 'E-99'},
    'documents': 1,
    'unread': 4,
    'visits': 2,
  };
  @override
  Future<CentreRow> save(
    WorkspaceMembership member,
    Map<String, String?> fields, {
    Uint8List? photo,
    String? extension,
  }) async {
    contact = fields;
    return fields;
  }

  @override
  Future<List<CentreRow>> documents(
    WorkspaceMembership member, {
    DocumentFilter filter = DocumentFilter.all,
  }) async => filter == DocumentFilter.personal
      ? []
      : [
          {
            'object_path': '${member.workspaceId}/offer.pdf',
            'title': 'Offer letter',
            'created_at': '2026-12-10',
          },
          {
            'object_path': '${member.workspaceId}/identity.png',
            'title': 'Employee card',
            'created_at': '2026-12-10',
          },
        ];
  @override
  Future<Uint8List> download(
    WorkspaceMembership member,
    String path, {
    bool avatar = false,
  }) async {
    this.path = path;
    if (path.endsWith('.png')) {
      return base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
    }
    throw StateError('Access revoked');
  }

  @override
  Future<List<CentreRow>> notifications(WorkspaceMembership member) async => [
    for (final target in ['leave', 'expense', 'attendance', 'visit'])
      {
        'title': 'Open $target',
        'id': target,
        'target': target,
        'target_id': '$target-id',
        'work_date': '2026-12-04',
        'created_at': '2026-12-10',
        'body': 'Update',
        'category': target == 'visit' ? 'reminders' : 'approvals',
      },
  ];
  @override
  Future<void> markRead(WorkspaceMembership member, [String? id]) async {
    reads.add(id);
  }
}

class _Days extends AttendanceService {
  @override
  Future<AttendanceMonth> month(
    WorkspaceMembership member, {
    DateTime? month,
  }) async => AttendanceMonth.fromJson({
    'month': '2026-12-01',
    'today': '2026-12-10',
    'time_zone': 'UTC',
    'days': [
      {
        'date': '2026-12-04',
        'status': 'absent',
        'open': false,
        'missed_checkout': false,
        'work_seconds': 0,
        'break_seconds': 0,
      },
    ],
  });
}

class _Requests extends RequestService {
  @override
  Future<RequestData> overview(WorkspaceMembership member) async => {
    'requests': [
      for (final target in ['leave', 'expense'])
        {
          'id': '$target-id',
          'kind': target == 'leave' ? 'leave' : 'receipt',
          'status': 'approved',
          'label': 'Sample',
          'half_units': 2,
          'currency': 'INR',
          'amount_minor': 1000,
          'starts_on': '2026-12-04',
          'ends_on': '2026-12-04',
          'description': 'Exact $target record',
          'events': [],
        },
    ],
  };
}

void main() {
  late _Centre centre;
  Future<void> launch(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(completedFirstRun);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    centre = _Centre();
    await tester.pumpWidget(
      AttendancePocApp(
        authService: _Auth(),
        workspaceService: const MemberWorkspaceFixture(),
        devicePermissionService: const GrantedDevicePermissionsFixture(),
        employeeCentreService: centre,
        attendanceService: _Days(),
        requestService: _Requests(),
      ),
    );
    await tester.pump(FirstRunController.splashDuration);
    await tester.pumpAndSettle();
    if (find.text('Set up field tracking').evaluate().isNotEmpty) {
      await confirmAndroidSetup(tester);
    }
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Profile saves contact only and protected document failure stays in list',
    (t) async {
      await launch(t);
      await tap(t, find.byKey(const ValueKey(EmployeeTab.profile)));
      await tap(t, find.text('Personal details'));
      await tap(t, find.byTooltip('Edit details'));
      await t.enterText(
        find.widgetWithText(TextFormField, 'Mobile'),
        '+919999999999',
      );
      await tap(t, find.text('Save changes'));
      expect(centre.contact['mobile'], '+919999999999');
      expect(centre.contact.keys, unorderedEquals(contactLabels.keys));
      expect(find.text('+919999999999'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, find.text('Documents'));
      await tap(t, find.text('Personal'));
      expect(find.text('No documents yet'), findsOneWidget);
      await tap(t, find.text('Company'));
      await tap(t, find.text('Employee card'));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byTooltip('Download'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, find.text('Offer letter'));
      expect(centre.path, '${testWorkspace.id}/offer.pdf');
      expect(find.textContaining('Unable to access'), findsOneWidget);
    },
  );
  testWidgets(
    'Home inbox filters, mark-all and exact day, leave, expense and visit links',
    (t) async {
      await launch(t);
      await tap(t, find.byTooltip('Notifications'));
      await tap(t, find.text('Approvals'));
      expect(find.text('Open visit'), findsNothing);
      await tap(t, find.text('All'));
      for (final target in ['leave', 'expense', 'attendance']) {
        await tap(t, find.text('Open $target'));
        expect(
          find.text(
            target == 'attendance' ? 'Fri, 4 Dec 2026' : 'Exact $target record',
          ),
          findsOneWidget,
        );
        await t.pageBack();
        await t.pumpAndSettle();
      }
      await tap(t, find.text('Read all'));
      expect(centre.reads, ['leave', 'expense', 'attendance', null]);
      await tap(t, find.text('Open visit'));
      expect(t.widget<VisitPage>(find.byType(VisitPage)).visitId, 'visit-id');
    },
  );
  test('only configured support actions are allowed', () {
    expect(supportUri('chat_url', 'javascript:alert(1)'), isNull);
    expect(supportUri('phone', '+919999999999')?.scheme, 'tel');
    expect(supportUri('email', 'support@example.com')?.scheme, 'mailto');
    expect(supportUri('chat_url', null), isNull);
  });
}
