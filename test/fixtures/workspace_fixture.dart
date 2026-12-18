import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/attendance_home_page.dart';
import 'package:attendence_poc/services/device_permission_service.dart';
import 'package:attendence_poc/services/workspace_service.dart';
import 'package:flutter_test/flutter_test.dart';

const testWorkspace = WorkspacePreview(
  id: 'ad3a7920-88cf-4519-a100-4eed681dc94f',
  name: 'Teklyn Solutions',
  location: 'Ahmedabad',
);

const completedFirstRun = <String, Object>{
  'first_run_language': 'en',
  'first_run_onboarding_complete': true,
  'first_run_workspace_id': 'ad3a7920-88cf-4519-a100-4eed681dc94f',
  'field_setup_complete:ad3a7920-88cf-4519-a100-4eed681dc94f:user_1042': true,
  'field_setup_complete:ad3a7920-88cf-4519-a100-4eed681dc94f:user_otp_1': true,
  'field_setup_complete:ad3a7920-88cf-4519-a100-4eed681dc94f:user_2fa_1': true,
  'field_setup_complete:ad3a7920-88cf-4519-a100-4eed681dc94f:user_google_1':
      true,
  'field_setup_complete:ad3a7920-88cf-4519-a100-4eed681dc94f:user_signup_2050':
      true,
  'field_setup_complete:ad3a7920-88cf-4519-a100-4eed681dc94f:user_fixture':
      true,
};

class MemberWorkspaceFixture extends WorkspaceService {
  const MemberWorkspaceFixture();

  @override
  Future<WorkspacePreview?> lookupCode(String code) async =>
      code == 'TEKLYN' ? testWorkspace : null;

  @override
  Future<WorkspacePreview?> lookupSelection(String id) async =>
      id == testWorkspace.id ? testWorkspace : null;

  @override
  Future<WorkspaceMembership?> verifyMembership({
    required String workspaceId,
    required String clerkUserId,
  }) async => workspaceId == testWorkspace.id
      ? WorkspaceMembership(workspaceId: workspaceId, clerkUserId: clerkUserId)
      : null;
}

class GrantedDevicePermissionsFixture extends DevicePermissionService {
  const GrantedDevicePermissionsFixture();

  @override
  bool get isAndroid => true;

  @override
  Future<Map<SetupPermission, SetupPermissionStatus>> readStatuses() async => {
    for (final permission in SetupPermission.values)
      permission: SetupPermissionStatus.allowed,
  };
}

Future<void> confirmAndroidSetup(WidgetTester tester) async {
  if (find.text('Account verified and signed in.').evaluate().isNotEmpty) {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }
  if (find.text('Set up field tracking').evaluate().isEmpty) {
    expect(find.byType(AttendanceHomePage), findsOneWidget);
    return;
  }
  expect(find.text('Set up field tracking'), findsOneWidget);
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Go to home'));
  await tester.pumpAndSettle();
}
