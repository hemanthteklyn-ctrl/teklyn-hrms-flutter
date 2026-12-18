import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/clerk_config.dart';
import '../config/supabase_config.dart';
import '../models/workspace.dart';

class WorkspaceService {
  const WorkspaceService();

  static const _requestTimeout = Duration(seconds: 15);
  static final _codePattern = RegExp(r'^[A-Z0-9][A-Z0-9-]{2,63}$');

  static String? normalizeCode(String input) {
    final code = input.trim().toUpperCase();
    return _codePattern.hasMatch(code) ? code : null;
  }

  static String codeFromQr(String payload) {
    final value = payload.trim();
    final uri = Uri.tryParse(value);
    if (uri?.scheme == 'teklynhr' && uri?.host == 'join') {
      try {
        return uri!.queryParameters['code'] ?? '';
      } on FormatException {
        return '';
      } on ArgumentError {
        return '';
      }
    }
    return value;
  }

  Future<WorkspacePreview?> lookupCode(String code) async {
    final normalized = normalizeCode(code);
    if (normalized == null) return null;
    final client = await _client();
    final row = await client
        .rpc('lookup_workspace_by_code', params: {'p_code': normalized})
        .maybeSingle()
        .timeout(_requestTimeout);
    return row == null ? null : WorkspacePreview.fromJson(row);
  }

  Future<WorkspacePreview?> lookupSelection(String id) async {
    final client = await _client();
    final row = await client
        .rpc('lookup_workspace_selection', params: {'p_workspace_id': id})
        .maybeSingle()
        .timeout(_requestTimeout);
    return row == null ? null : WorkspacePreview.fromJson(row);
  }

  Future<WorkspaceMembership?> verifyMembership({
    required String workspaceId,
    required String clerkUserId,
  }) async {
    final client = await _client();
    await ClerkConfig.requireValidSupabaseAccessToken(
      expectedUserId: clerkUserId,
    ).timeout(_requestTimeout);
    final subject = await client
        .rpc<String?>(
          'verified_workspace_member',
          params: {'p_workspace_id': workspaceId},
        )
        .timeout(_requestTimeout);
    if (subject == null) return null;
    if (subject != clerkUserId) {
      throw StateError(
        'The Clerk session changed during membership validation.',
      );
    }
    return WorkspaceMembership(workspaceId: workspaceId, clerkUserId: subject);
  }

  Future<SupabaseClient> _client() async {
    await SupabaseConfig.ensureInitialized().timeout(_requestTimeout);
    return SupabaseConfig.clientOrNull ??
        (throw SupabaseConfigException(
          SupabaseConfig.initializationError ?? 'Supabase is not configured.',
        ));
  }
}
