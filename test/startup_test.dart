import 'dart:async';
import 'dart:convert';

import 'package:attendence_poc/config/clerk_config.dart';
import 'package:attendence_poc/main.dart';
import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:clerk_flutter/clerk_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _SavedClient implements clerk.Persistor {
  @override
  Future<void> initialize() async {}
  @override
  void terminate() {}
  @override
  T? read<T>(String key) =>
      key.startsWith('_clerkClient_Token_') ? 'fixture' as T : null;
  @override
  void write<T>(String key, T value) {}
  @override
  void delete(String key) {}
}

class _SlowService extends clerk.DefaultHttpService {
  int requests = 0;
  bool restored = false;
  @override
  Future<http.Response> send(
    clerk.HttpMethod method,
    Uri uri, {
    Map<String, String>? headers,
    Map<String, dynamic>? params,
    String? body,
  }) async {
    requests++;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (!uri.path.endsWith('/client')) {
      return http.Response('{"maintenance_mode":true}', 200);
    }
    restored = method.isGet && headers?['authorization'] == 'fixture';
    final now = DateTime.now().millisecondsSinceEpoch;
    return http.Response(
      jsonEncode({
        'response': {
          'id': 'fixture',
          'last_active_session_id': 'saved',
          'sessions': [
            {
              'id': 'saved',
              'status': 'active',
              'last_active_at': now,
              'expire_at': now + 3600000,
              'abandon_at': now + 3600000,
              'public_user_data': {},
              'user': {
                'id': 'employee',
                'create_organization_enabled': false,
                'last_sign_in_at': now,
                'updated_at': now,
                'created_at': now,
                'last_active_at': now,
              },
            },
          ],
        },
      }),
      200,
    );
  }
}

class _Session extends Fake implements clerk.Session {
  _Session(this.id);
  @override
  final String id;
}

class _User extends Fake implements clerk.User {
  @override
  String get id => 'fixture';
}

class _State extends Fake implements ClerkAuthState {
  @override
  bool get isSignedIn => true;
  @override
  clerk.Session session = _Session('first');
  @override
  final user = _User();
  int calls = 0;
  final pending = Completer<clerk.SessionToken>();
  @override
  Future<clerk.SessionToken> sessionToken({
    clerk.Organization? organization,
    String? templateName,
  }) {
    calls++;
    return pending.future;
  }
}

clerk.SessionToken _token() {
  final claims = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'sub': 'fixture',
        'role': 'authenticated',
        'nbf': 0,
        'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
      }),
    ),
  );
  return clerk.SessionToken(jwt: 'fixture.$claims.signature');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Clerk restores a saved session over a slow connection', (
    tester,
  ) async {
    final service = _SlowService();
    final auth = clerk.Auth(
      config: clerk.AuthConfig(
        publishableKey:
            'pk_test_${base64Encode(utf8.encode('example.invalid\$'))}',
        persistor: _SavedClient(),
        httpService: service,
        sessionTokenPolling: false,
      ),
    );
    final ready = auth.initialize();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 1200));
    await ready;
    auth.terminate();
    expect(service.requests, 2);
    expect(service.restored, isTrue);
    expect(auth.user?.id, 'employee');
    expect(auth.client.id, 'fixture');
    expect(auth.env.isEmpty, isFalse);
  });

  for (final retry in [true, false]) {
    testWidgets('late success after UI timeout, retry tapped = $retry', (
      tester,
    ) async {
      final pending = Completer<String?>();
      var calls = 0;
      await tester.pumpWidget(
        SignInStartup(
          initialize: () {
            calls++;
            return pending.future;
          },
        ),
      );
      await tester.pump(const Duration(seconds: 12));
      expect(find.text(ClerkConfig.connectionMessage), findsOneWidget);
      if (retry) {
        await tester.tap(find.text('Retry'));
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      }
      pending.complete(null);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(AttendancePocApp), findsOneWidget);
    });
  }

  testWidgets('Retry queues only one new attempt if pending SDK fails', (
    tester,
  ) async {
    final pending = Completer<String?>();
    var calls = 0;
    await tester.pumpWidget(
      SignInStartup(
        initialize: () {
          calls++;
          return calls == 1 ? pending.future : Future.value(null);
        },
      ),
    );
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(seconds: 12));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(calls, 1);
    }
    pending.complete(ClerkConfig.connectionMessage);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(AttendancePocApp), findsOneWidget);
  });

  testWidgets('offline failure then reconnect and double tap Retry', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      SignInStartup(
        initialize: () async {
          if (++calls == 1) throw http.ClientException('Failed host lookup');
          return null;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(AttendancePocApp), findsOneWidget);
  });

  test(
    'membership and provider share refresh only for the same user',
    () async {
      final state = _State();
      final member = ClerkConfig.requireValidSupabaseAccessToken(
        overrideState: state,
        expectedUserId: 'fixture',
      );
      final provider = ClerkConfig.getSupabaseAccessToken(overrideState: state);
      await expectLater(
        ClerkConfig.getSupabaseAccessToken(
          overrideState: state,
          expectedUserId: 'other',
        ),
        throwsA(isA<ClerkJwtException>()),
      );
      final token = _token();
      state.pending.complete(token);
      expect(await member, token.jwt);
      expect(await provider, token.jwt);
      expect(state.calls, 1);
    },
  );

  test(
    'token from previous session cannot be used after session change',
    () async {
      final state = _State();
      final future = ClerkConfig.getSupabaseAccessToken(overrideState: state);
      state.session = _Session('next');
      state.pending.complete(_token());
      await expectLater(
        future,
        throwsA(
          isA<ClerkJwtException>().having(
            (e) => e.reason,
            'reason',
            ClerkJwtFailureReason.subjectMismatch,
          ),
        ),
      );
    },
  );
}
