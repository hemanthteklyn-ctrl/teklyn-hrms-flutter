import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/workspace.dart';
import 'workspace_client.dart';

typedef CentreRow = Map<String, dynamic>;

enum DocumentFilter { all, company, personal }

class EmployeeCentreService {
  const EmployeeCentreService();
  static const timeout = Duration(seconds: 20);
  @protected
  Future<SupabaseClient> workspaceClient(WorkspaceMembership member) =>
      authenticatedWorkspaceClient(
        member,
        timeout,
        feature: 'Employee profile',
      );

  Future<CentreRow> overview(WorkspaceMembership member) async =>
      await (await workspaceClient(member))
              .rpc(
                'employee_centre',
                params: {'p_workspace_id': member.workspaceId},
              )
              .timeout(timeout)
          as CentreRow;

  Future<List<CentreRow>> _list(
    WorkspaceMembership member,
    String table, {
    DocumentFilter? filter,
  }) async {
    final client = await workspaceClient(member);
    final rows = <CentreRow>[];
    for (int start = 0; ; start += 100) {
      final query = client
          .from(table)
          .select(
            filter == null ? '*' : 'id,workspace_id,clerk_user_id,title,object_path,status,created_at',
          )
          .eq('workspace_id', member.workspaceId);
      final scoped = switch (filter) {
        DocumentFilter.company => query.isFilter('clerk_user_id', null),
        DocumentFilter.personal => query.eq(
          'clerk_user_id',
          member.clerkUserId,
        ),
        // RLS returns only company and own rows for All.
        _ => query,
      };
      final page = await scoped
          .order('created_at')
          .order('id')
          .range(start, start + 99)
          .timeout(timeout);
      rows.addAll(page);
      if (page.length < 100) return rows;
    }
  }

  Future<List<CentreRow>> documents(
    WorkspaceMembership member, {
    DocumentFilter filter = DocumentFilter.all,
  }) async {
    try {
      final rows = await _list(member, 'employee_documents', filter: filter);
      for (final row in rows) {
        final path = row['object_path'];
        if (row['workspace_id'] != member.workspaceId ||
            !row.containsKey('clerk_user_id') ||
            (row['clerk_user_id'] != null &&
                row['clerk_user_id'] != member.clerkUserId) ||
            row['title'] is! String ||
            path is! String ||
            !_validDocumentPath(member, path) ||
            DateTime.tryParse(row['created_at'] as String? ?? '') == null) {
          throw const FormatException('Invalid document metadata');
        }
      }
      return rows;
    } on PostgrestException catch (e) {
      final code = e.code ?? '';
      debugPrint(
        '[Documents] metadata ${filter.name} ${RegExp(r'^(PGRST\d{3}|[A-Z0-9]{5})$').hasMatch(code) ? code : 'unknown'}',
      );
      rethrow;
    }
  }

  bool _validDocumentPath(WorkspaceMembership member, String path) =>
      path.startsWith('${member.workspaceId}/') &&
      RegExp(r'^[a-zA-Z0-9_-]+\.(pdf|jpg|jpeg|png|webp)$')
          .hasMatch(path.substring(member.workspaceId.length + 1));
  Future<List<CentreRow>> notifications(WorkspaceMembership member) =>
      _list(member, 'employee_notifications');
  Future<void> markRead(WorkspaceMembership member, [String? id]) async {
    await (await workspaceClient(member))
        .rpc(
          'read_employee_notifications',
          params: {'p_workspace_id': member.workspaceId, 'p_id': id},
        )
        .timeout(timeout);
  }

  Future<Uint8List> download(
    WorkspaceMembership member,
    String path, {
    bool avatar = false,
  }) async {
    if (!path.startsWith('${member.workspaceId}/') ||
        (!avatar && !_validDocumentPath(member, path))) {
      throw const FormatException();
    }
    try {
      return await (await workspaceClient(member)).storage
          .from(avatar ? 'employee-avatars' : 'employee-documents')
          .download(path)
          .timeout(timeout);
    } on StorageException catch (e) {
      if (!avatar) {
        debugPrint(
          '[Documents] download HTTP ${int.tryParse(e.statusCode ?? '') ?? 'unknown'}',
        );
      }
      rethrow;
    }
  }

  Future<CentreRow> save(
    WorkspaceMembership member,
    Map<String, String?> fields, {
    Uint8List? photo,
    String? extension,
  }) async {
    final client = await workspaceClient(member);
    final contact = <String, String?>{
      for (final field in contactLabels.keys) field: fields[field],
    };
    if (photo != null) {
      final ext = extension == 'jpeg' ? 'jpg' : extension;
      if (!['jpg', 'png', 'webp'].contains(ext)) throw const FormatException();
      final path =
          '${member.workspaceId}/${member.clerkUserId}/${const Uuid().v4()}.$ext';
      await client.storage
          .from('employee-avatars')
          .uploadBinary(
            path,
            photo,
            fileOptions: FileOptions(
              contentType: ext == 'jpg' ? 'image/jpeg' : 'image/$ext',
            ),
          )
          .timeout(timeout);
      contact['avatar'] = path;
    }
    return await client
            .rpc(
              'save_employee_contact',
              params: {
                'p_workspace_id': member.workspaceId,
                'p_contact': contact,
              },
            )
            .timeout(timeout)
        as CentreRow;
  }
}

const contactLabels = {
  'mobile': 'Mobile',
  'personal_email': 'Personal email',
  'address': 'Address',
  'emergency_name': 'Emergency contact',
  'emergency_phone': 'Emergency phone',
};
Uri? supportUri(String key, String? value) {
  final v = value?.trim() ?? '';
  if (key == 'phone' && RegExp(r'^\+?[0-9]{7,15}$').hasMatch(v)) {
    return Uri(scheme: 'tel', path: v);
  }
  if (key == 'email' && RegExp(r'^[\w.+-]+@[\w.-]+\.[a-zA-Z]+$').hasMatch(v)) {
    return Uri(scheme: 'mailto', path: v, query: 'subject=HR%20support');
  }
  final uri = Uri.tryParse(v);
  if (key == 'chat_url' &&
      uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty) {
    return uri;
  }
  return null;
}
