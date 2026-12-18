import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/requests/requests_page.dart';
import 'package:attendence_poc/services/request_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

const member = WorkspaceMembership(
  workspaceId: 'fixture',
  clerkUserId: 'user_fixture',
);

class _Requests extends RequestService {
  RequestData? row;
  @override
  Future<RequestData> overview(WorkspaceMembership member) async => {
    'today': '2026-12-10',
    'currency': 'INR',
    'requires_receipt': true,
    'requests': [if (row != null) row],
    'types': [
      {
        'code': 'casual',
        'label': 'Casual leave',
        'allocated': 1,
        'used': 0,
        'pending': row?['status'] == 'pending' ? 1 : 0,
        'requires_balance': true,
        'allows_half_day': true,
      },
    ],
  };
  @override
  Future<RequestData> leaveQuote(
    WorkspaceMembership member,
    String code,
    DateTime start,
    DateTime end,
    String? half,
  ) async => {
    'allocated': 1,
    'used': 0,
    'pending': 0,
    'half_units': half == null ? 2 : 1,
    'sufficient': half != null,
  };
  @override
  Future<RequestData> submit(
    WorkspaceMembership member,
    String operation,
    RequestData fields, {
    String? existing,
    RequestFile? file,
  }) async {
    row = {
      ...fields,
      'id': 'fixture-request',
      'label': 'Casual leave',
      'half_units': 1,
      'status': 'pending',
      'events': [],
    };
    return row!;
  }

  @override
  Future<RequestData> withdraw(WorkspaceMembership member, String id) async {
    row = {...row!, 'status': 'withdrawn'};
    return row!;
  }
}

class _RetryRequests extends RequestService {
  int calls = 0;
  @override
  Future<RequestData> overview(WorkspaceMembership member) async {
    if (++calls == 1) {
      throw const PostgrestException(message: 'schema cache', code: 'PGRST202');
    }
    return {
      'today': '2026-12-16',
      'currency': 'INR',
      'types': [],
      'requests': [],
    };
  }
}

void main() {
  test('access and API errors do not assert a pending migration', () {
    String describe(String code, String message) =>
        RequestService.error(PostgrestException(message: message, code: code));
    expect(describe('PGRST202', 'schema cache'), contains('PGRST202'));
    expect(describe('PGRST202', 'schema cache'), isNot(contains('migration')));
    expect(describe('42501', 'workspace_access_denied'), contains('workspace'));
    expect(describe('42501', 'permission denied'), contains('permission'));
    expect(describe('PGRST301', 'invalid token'), contains('session'));
  });

  for (final expenses in [false, true]) {
    testWidgets(
      'Retry reloads selected ${expenses ? "Expenses" : "Leave"} tab',
      (tester) async {
        final service = _RetryRequests();
        await tester.pumpWidget(
          Provider<RequestService>.value(
            value: service,
            child: const MaterialApp(home: RequestsPage(member: member)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('PGRST202'), findsOneWidget);
        expect(find.text('No leave requests yet.'), findsNothing);
        if (expenses) {
          await tester.tap(find.text('Expenses'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(service.calls, 2);
        expect(find.text('Retry'), findsNothing);
        expect(
          find.text(
            expenses ? 'No claims this month' : 'No leave requests yet.',
          ),
          findsOneWidget,
        );
      },
    );
  }
  test(
    'receipt suggestions use total and preserve exact currency minor units',
    () {
      final values = receiptSuggestions(
        'Hotel Fixture\nDate 07/12/2026\nSubtotal 1,100.00\nTOTAL ₹1,240.05',
      );
      expect(values['merchant'], 'Hotel Fixture');
      expect(values['amount_minor'], 124005);
      expect(values['date'], DateTime(2026, 12, 7));
      expect(expenseMinor('0.001'), isNull);
      expect(expenseMinor('0.05'), 5);
    },
  );

  testWidgets(
    'insufficient leave blocks submission, half-day succeeds, and pending leave can be withdrawn',
    (tester) async {
      final fixture = _Requests();
      tester.view.physicalSize = const Size(435, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        Provider<RequestService>.value(
          value: fixture,
          child: const MaterialApp(home: RequestsPage(member: member)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply for leave'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Insufficient leave balance'), findsOneWidget);
      expect(find.textContaining('1 working day'), findsOneWidget);
      expect(find.textContaining('1 working days'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Submit request'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Half day'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason'),
        'Family appointment',
      );
      await tester.tap(find.text('Submit request'));
      await tester.pumpAndSettle();
      expect(find.text('Request sent!'), findsOneWidget);
      await tester.tap(find.text('View request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Withdraw'));
      await tester.pumpAndSettle();
      expect(find.text('Withdraw this request?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Withdraw'));
      await tester.pumpAndSettle();
      expect(find.text('Withdrawn'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Withdrawn'), findsOneWidget);
    },
  );
}
