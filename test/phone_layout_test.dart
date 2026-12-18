import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/attendance/attendance_components.dart';
import 'package:attendence_poc/screens/field/customer_form_page.dart';
import 'package:attendence_poc/screens/requests/requests_page.dart';
import 'package:attendence_poc/services/request_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const _member = WorkspaceMembership(
  workspaceId: 'fixture',
  clerkUserId: 'user_fixture',
);

class _Claims extends RequestService {
  RequestData? submitted;
  @override
  Future<RequestData> overview(WorkspaceMembership member) async => {
    'today': '2026-12-10',
    'currency': 'INR',
    'requires_receipt': false,
    'requests': [],
    'types': [],
  };
  @override
  Future<RequestData> mileageQuote(
    WorkspaceMembership member,
    DateTime date,
    String vehicle,
  ) async => {'distance_m': 42600, 'rate_minor': 900, 'amount_minor': 38340};
  @override
  Future<RequestData> submit(
    WorkspaceMembership member,
    String operation,
    RequestData fields, {
    String? existing,
    RequestFile? file,
  }) async {
    submitted = fields;
    return {
      ...fields,
      if (fields['kind'] == 'mileage')
        ...await mileageQuote(
          member,
          DateTime(2026, 12, 10),
          fields['category'],
        ),
      'id': 'claim',
      'currency': 'INR',
      'label': fields['category'],
      'status': 'pending',
      'events': [],
    };
  }
}

void main() {
  for (final size in [const Size(390, 844), const Size(320, 640)]) {
    group('Phone ${size.width.toInt()}', () {
      Future<void> launch(
        WidgetTester t,
        Widget child, {
        RequestService? service,
      }) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        t.view.viewPadding = const FakeViewPadding(top: 36, bottom: 24);
        t.view.padding = t.view.viewPadding;
        addTearDown(t.view.reset);
        final app = MaterialApp(home: child);
        await t.pumpWidget(
          service == null
              ? app
              : Provider<RequestService>.value(value: service, child: app),
        );
        await t.pumpAndSettle();
      }

      Future<void> keyboard(WidgetTester t, Finder field) async {
        await t.ensureVisible(field);
        await t.showKeyboard(field);
        t.view.padding = const FakeViewPadding(top: 36);
        t.view.viewInsets = const FakeViewPadding(bottom: 280);
        await t.pumpAndSettle();
      }

      void aboveKeyboard(WidgetTester t, String button) {
        expect(
          t.getBottomRight(find.text(button)).dy,
          lessThanOrEqualTo(size.height - 280),
        );
      }

      testWidgets('customer notes and Save stay reachable with keyboard', (
        t,
      ) async {
        await launch(t, const CustomerFormPage(member: _member));
        final notes = find.widgetWithText(TextFormField, 'Notes');
        await keyboard(t, notes);
        aboveKeyboard(t, 'Save customer');
        await t.ensureVisible(notes);
        await t.pumpAndSettle();
        expect(t.getCenter(notes).dy, lessThan(size.height - 280));
      });
      testWidgets(
        'long sheet respects cutout, scrolls above keyboard and closes',
        (t) async {
          await launch(
            t,
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showAttendanceSheet<void>(
                  context,
                  AttendanceSheet(
                    title: 'Visit reason',
                    children: [
                      const SizedBox(height: 560),
                      const TextField(),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Continue'),
                      ),
                    ],
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          );
          await t.tap(find.text('Open'));
          await t.pumpAndSettle();
          expect(
            t.getTopLeft(find.byType(BottomSheet)).dy,
            greaterThanOrEqualTo(36),
          );
          await keyboard(t, find.byType(TextField));
          await t.drag(
            find.byType(SingleChildScrollView),
            const Offset(0, -800),
          );
          await t.pumpAndSettle();
          aboveKeyboard(t, 'Continue');
          await t.tap(find.text('Continue'));
          await t.pumpAndSettle();
          expect(find.byType(BottomSheet), findsNothing);
        },
      );
      for (final mileage in [false, true]) {
        testWidgets(
          mileage ? 'mileage quote and confirmation' : 'manual receipt validation, category, keyboard and confirmation',
          (t) async {
            final service = _Claims();
            await launch(
              t,
              const RequestsPage(member: _member, expenses: true),
              service: service,
            );
            expect(find.text('No claims this month'), findsOneWidget);
            final action = find.text(mileage ? 'Mileage' : 'Enter manually');
            await t.ensureVisible(action);
            await t.tap(action);
            await t.pumpAndSettle();
            if (!mileage) {
              await t.tap(find.text('Submit claim'));
              await t.pumpAndSettle();
              expect(
                find.text('Review the highlighted fields.'),
                findsOneWidget,
              );
              await t.enterText(
                find.widgetWithText(TextFormField, 'Amount (INR)'),
                '1240.05',
              );
              await t.enterText(
                find.widgetWithText(TextFormField, 'Merchant'),
                'Café',
              );
              final category = find.text('Category · Food');
              await t.ensureVisible(category);
              await t.tap(category);
              await t.pumpAndSettle();
              await t.tap(find.text('Fuel'));
              await t.pumpAndSettle();
            } else {
              expect(find.textContaining('42.600 km'), findsOneWidget);
            }
            final description = find.widgetWithText(
              TextFormField,
              'Description',
            );
            await keyboard(t, description);
            await t.enterText(description, 'Client visit');
            aboveKeyboard(t, 'Submit claim');
            await t.tap(find.text('Submit claim'));
            await t.pumpAndSettle();
            expect(find.text('Claim submitted'), findsOneWidget);
            expect(
              service.submitted!['category'],
              mileage ? 'two_wheeler' : 'fuel',
            );
            if (!mileage) expect(service.submitted!['amount_minor'], 124005);
          },
        );
      }
    });
  }
}
