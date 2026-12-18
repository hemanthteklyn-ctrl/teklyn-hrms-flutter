import 'package:attendence_poc/screens/attendance_home_page.dart';

import 'dart:async';

import 'package:attendence_poc/config/app_router.dart';
import 'package:attendence_poc/controllers/first_run_controller.dart';
import 'package:attendence_poc/main.dart';
import 'package:attendence_poc/models/auth_user.dart';
import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/employee_shell.dart';
import 'package:attendence_poc/screens/first_run/workspace_access_page.dart';
import 'package:attendence_poc/screens/first_run/workspace_scanner_page.dart';
import 'package:attendence_poc/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/workspace_fixture.dart';

class _LookupFixture extends MemberWorkspaceFixture {
  final codes = <String>[];
  Completer<WorkspacePreview?>? pending;

  @override
  Future<WorkspacePreview?> lookupCode(String code) {
    codes.add(code);
    return pending?.future ?? super.lookupCode(code);
  }
}

class _MembershipFixture extends MemberWorkspaceFixture {
  final targetUsers = <String>[];
  final firstCheck = Completer<WorkspaceMembership?>();
  bool allow = false;

  @override
  Future<WorkspaceMembership?> verifyMembership({
    required String workspaceId,
    required String clerkUserId,
  }) {
    targetUsers.add(clerkUserId);
    if (targetUsers.length == 1) return firstCheck.future;
    return allow
        ? super.verifyMembership(
            workspaceId: workspaceId,
            clerkUserId: clerkUserId,
          )
        : Future.value();
  }
}

class _SessionFixture extends AuthService {
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'user_fixture', firstName: 'Aarav');
}

void main() {
  final codeField = find.byKey(const ValueKey('company_code'));
  final continueButton = find.widgetWithText(FilledButton, 'Continue');

  void mobileSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> afterSplash(WidgetTester tester) async {
    await tester.pump(FirstRunController.splashDuration);
    await tester.pump();
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'shows branded splash, searches languages, skips and remembers first run',
    (tester) async {
      mobileSize(tester);
      await tester.pumpWidget(const AttendancePocApp());
      expect(find.text('Teklyn HR'), findsOneWidget);
      await afterSplash(tester);
      await tester.pumpAndSettle();
      expect(find.text('Choose your language'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'not a language');
      await tester.pumpAndSettle();
      expect(find.text('No languages found.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Español');
      await tester.pumpAndSettle();
      expect(find.text('Spanish'), findsOneWidget);
      await tester.tap(find.text('Spanish'));
      await tester.tap(continueButton);
      await tester.pumpAndSettle();

      final context = tester.element(
        find.text('Attendance that knows where work happens'),
      );
      expect(Localizations.localeOf(context).languageCode, 'es');
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text('Join your workspace'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const AttendancePocApp());
      await afterSplash(tester);
      await tester.pumpAndSettle();
      expect(find.text('Join your workspace'), findsOneWidget);
      expect(
        Localizations.localeOf(tester.element(codeField)).languageCode,
        'es',
      );
    },
  );

  testWidgets('onboarding accepts a swipe, next, and get started', (
    tester,
  ) async {
    mobileSize(tester);
    SharedPreferences.setMockInitialValues({'first_run_language': 'en'});
    await tester.pumpWidget(const AttendancePocApp());
    await afterSplash(tester);
    await tester.pumpAndSettle();
    final pages = find.byKey(const ValueKey('onboarding_pages'));
    await tester.drag(pages, const Offset(-350, 0));
    await tester.pumpAndSettle();
    expect(
      find.text('Leave, expenses & approvals in your pocket'),
      findsOneWidget,
    );
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Works even without network'), findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Join your workspace'), findsOneWidget);
  });

  testWidgets(
    'checks company codes, ignores stale results, and restores selection at login',
    (tester) async {
      mobileSize(tester);
      SharedPreferences.setMockInitialValues({
        'first_run_language': 'en',
        'first_run_onboarding_complete': true,
      });
      final fixture = _LookupFixture();
      await tester.pumpWidget(AttendancePocApp(workspaceService: fixture));
      await afterSplash(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);

      final valid = Completer<WorkspacePreview?>();
      fixture.pending = valid;
      await tester.enterText(codeField, 'TEKLYN');
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Checking company code…'), findsOneWidget);
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);

      fixture.pending = null;
      await tester.enterText(codeField, 'TEKLYNN');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.textContaining('We couldn’t find this code'), findsOneWidget);
      valid.complete(testWorkspace);
      await tester.pumpAndSettle();
      expect(find.text(testWorkspace.name), findsNothing);
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);

      await tester.enterText(codeField, ' teklyn ');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.text(testWorkspace.name), findsOneWidget);
      expect(fixture.codes, ['TEKLYN', 'TEKLYNN', 'TEKLYN']);
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('login_identifier_input')),
        findsOneWidget,
      );
      expect(find.byType(EmployeeShell), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(AttendancePocApp(workspaceService: fixture));
      await afterSplash(tester);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('login_identifier_input')),
        findsOneWidget,
      );
      expect(fixture.codes, hasLength(3));
    },
  );

  testWidgets(
    'cancels QR without validating and validates a QR result through the same lookup',
    (tester) async {
      mobileSize(tester);
      SharedPreferences.setMockInitialValues({
        'first_run_language': 'en',
        'first_run_onboarding_complete': true,
      });
      final fixture = _LookupFixture();
      await tester.pumpWidget(AttendancePocApp(workspaceService: fixture));
      await afterSplash(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan QR code'));
      await tester.pumpAndSettle();
      expect(find.byType(WorkspaceScannerPage), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fixture.codes, isEmpty);
      expect(find.text('Join your workspace'), findsOneWidget);

      await tester.tap(find.text('Scan QR code'));
      await tester.pumpAndSettle();
      final scanner = tester.element(find.byType(WorkspaceScannerPage));
      GoRouter.of(scanner).pop('teklynhr://join?code=teklyn');
      await tester.pumpAndSettle();
      expect(fixture.codes, ['TEKLYN']);
      expect(find.text(testWorkspace.name), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'blocks employee routes until the restored Clerk user has verified membership',
    (tester) async {
      mobileSize(tester);
      SharedPreferences.setMockInitialValues(completedFirstRun);
      final fixture = _MembershipFixture();
      await tester.pumpWidget(
        AttendancePocApp(
          workspaceService: fixture,
          authService: _SessionFixture(),
          devicePermissionService: const GrantedDevicePermissionsFixture(),
        ),
      );
      await afterSplash(tester);
      expect(find.text('Checking your workspace access…'), findsOneWidget);
      final router = GoRouter.of(
        tester.element(find.byType(WorkspaceAccessPage)),
      );
      router.go(EmployeeTab.requests.path);
      await tester.pump();
      expect(find.byType(EmployeeShell), findsNothing);

      fixture.firstCheck.complete(null);
      await tester.pumpAndSettle();
      expect(find.textContaining('doesn’t have access'), findsOneWidget);
      expect(find.byType(EmployeeShell), findsNothing);
      fixture.allow = true;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(fixture.targetUsers, ['user_fixture', 'user_fixture']);
      await confirmAndroidSetup(tester);
      expect(find.byType(AttendanceHomePage), findsOneWidget);
      expect(router.state.matchedLocation, AppRoutes.home);
      expect(find.byType(NavigationDestination), findsNWidgets(5));
      await tester.tap(find.byKey(const ValueKey(EmployeeTab.requests)));
      await tester.pumpAndSettle();
      expect(router.state.matchedLocation, EmployeeTab.requests.path);
      expect(find.text('Leave'), findsOneWidget);
      expect(find.text('Expenses'), findsOneWidget);
    },
  );
}
