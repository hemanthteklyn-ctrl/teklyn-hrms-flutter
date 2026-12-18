import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/clerk_config.dart';
import '../config/supabase_config.dart';
import '../models/workspace.dart';

Future<SupabaseClient> authenticatedWorkspaceClient(
  WorkspaceMembership member,
  Duration timeout, {
  required String feature,
}) async {
  await SupabaseConfig.ensureInitialized().timeout(timeout);
  final client =
      SupabaseConfig.clientOrNull ??
      (throw SupabaseConfigException(
        '$feature is unavailable. Supabase connection is required.',
      ));
  await ClerkConfig.requireValidSupabaseAccessToken(
    expectedUserId: member.clerkUserId,
  ).timeout(timeout);
  return client;
}
