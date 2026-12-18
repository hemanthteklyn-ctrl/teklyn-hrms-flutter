import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:attendence_poc/models/workspace.dart';
import 'package:attendence_poc/screens/employee_inbox.dart';
import 'package:attendence_poc/services/employee_centre_service.dart';
// The package exposes its native dialog testing hook in these two files.
// ignore: implementation_imports
import 'package:file_saver/src/messages.g.dart';
// ignore: implementation_imports
import 'package:file_saver/src/platform_handler/platform_handler_all.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const member = WorkspaceMembership(
  workspaceId: 'fixture',
  clerkUserId: 'user_a',
);
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
CentreRow row(String name, {String? owner}) => {
  'id': name,
  'title': name,
  'workspace_id': 'fixture',
  'clerk_user_id': owner,
  'object_path': 'fixture/$name.png',
  'created_at': '2026-12-16T12:00:00Z',
};
final shared = row('Handbook');
final mine = row('Badge', owner: 'user_a');
http.Response rows(List<CentreRow> items) => http.Response(
  jsonEncode(items),
  200,
  headers: {'content-type': 'application/json'},
);

class _Service extends EmployeeCentreService {
  _Service(this.client);
  final SupabaseClient client;
  @override
  Future<SupabaseClient> workspaceClient(WorkspaceMembership member) async =>
      client;
}

class _SaveDialog extends FileSaverHostApi {
  final saved = <SaveRequest>[];
  @override
  Future<String?> saveAs(SaveRequest request) async {
    saved.add(request);
    return 'fixture';
  }
}

void main() {
  Future<void> open(WidgetTester t, MockClientHandler handler) async {
    final client = (await t.runAsync(
      () async => SupabaseClient(
        'https://fixture.invalid',
        'test',
        httpClient: MockClient((request) async {
          final reply = await handler(request);
          return http.Response.bytes(
            reply.bodyBytes,
            reply.statusCode,
            headers: reply.headers,
            request: request,
          );
        }),
        accessToken: () async => 'fixture-token',
      ),
    ))!;
    addTearDown(client.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Provider<EmployeeCentreService>.value(
          value: _Service(client),
          child: const EmployeeInbox(member: member, documents: true),
        ),
      ),
    );
    await t.pump();
    await t.pumpAndSettle();
  }

  testWidgets(
    'All, Company and Personal filter metadata and download protected bytes',
    (t) async {
      final dialog = _SaveDialog();
      PlatformHandlerAll.hostApiOverride = dialog;
      addTearDown(() => PlatformHandlerAll.hostApiOverride = null);
      final paths = <String>[];
      final requests = <http.Request>[];
      await open(t, (r) async {
        requests.add(r);
        if (r.url.path.startsWith('/storage/')) {
          paths.add(r.url.path);
          return http.Response.bytes(
            png,
            200,
            headers: {'content-type': 'image/png'},
          );
        }
        return switch (r.url.queryParameters['clerk_user_id']) {
          'eq.user_a' => rows([mine]),
          'is.null' => rows([shared]),
          null => rows([shared, mine]),
          _ => throw StateError('Unexpected employee'),
        };
      });
      expect(requests.single.url.path, '/rest/v1/employee_documents');
      expect(requests.single.url.queryParameters['workspace_id'], 'eq.fixture');
      expect(find.text('Handbook'), findsOneWidget);
      expect(find.text('Badge'), findsOneWidget);
      expect(paths, isEmpty);
      await t.tap(find.text('Company'));
      await t.pumpAndSettle();
      expect(find.text('Badge'), findsNothing);
      expect(find.text('Handbook'), findsOneWidget);
      await t.tap(find.byTooltip('Download'));
      await t.pumpAndSettle();
      await t.tap(find.text('Personal'));
      await t.pumpAndSettle();
      expect(find.text('Handbook'), findsNothing);
      await t.tap(find.text('Badge'));
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await t.tap(find.byTooltip('Download'));
      await t.pumpAndSettle();
      expect(paths, [
        '/storage/v1/object/employee-documents/fixture/Handbook.png',
        '/storage/v1/object/employee-documents/fixture/Badge.png',
      ]);
      expect(
        requests.map((r) => r.headers['authorization']),
        everyElement('Bearer fixture-token'),
      );
      expect(dialog.saved.map((s) => s.name), ['Handbook', 'Badge']);
      for (final file in dialog.saved) {
        expect(file.bytes, orderedEquals(png));
        expect(file.mimeType, 'image/png');
      }
    },
    skip: !Platform.isWindows && !Platform.isLinux && !Platform.isMacOS,
  );

  testWidgets(
    'failed Personal retry returns empty and older Company response is discarded',
    (t) async {
      final delayed = Completer<http.Response>();
      var calls = 0;
      await open(t, (r) async {
        switch (r.url.queryParameters['clerk_user_id']) {
          case 'is.null':
            return delayed.future;
          case 'eq.user_a':
            if (++calls == 1) {
              return http.Response(
                '{"code":"PGRST205","message":"missing"}',
                404,
                headers: {'content-type': 'application/json'},
              );
            }
            return rows([]);
          default:
            return rows([shared]);
        }
      });
      await t.tap(find.text('Company'));
      await t.pump();
      expect(find.text('Handbook'), findsNothing);
      await t.tap(find.text('Personal'));
      await t.pumpAndSettle();
      expect(find.text('No documents yet'), findsNothing);
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('No documents yet'), findsOneWidget);
      delayed.complete(rows([shared]));
      await t.pumpAndSettle();
      expect(find.text('Handbook'), findsNothing);
      expect(find.text('No documents yet'), findsOneWidget);
    },
  );
  testWidgets('unexpected owner fails closed without opening storage', (
    t,
  ) async {
    await open(t, (r) async => rows([row('Other', owner: 'user_b')]));
    expect(find.text('Other'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });
}
