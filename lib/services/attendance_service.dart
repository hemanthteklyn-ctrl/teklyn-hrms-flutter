import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/clerk_config.dart';
import '../config/supabase_config.dart';
import '../models/attendance.dart';
import '../models/attendance_history.dart';
import '../models/journey.dart';
import '../models/workspace.dart';
import 'workspace_client.dart';

class AttendanceService {
  static String loadError(Object error, String feature) {
    if (error is PostgrestException) {
      if (const {
        'PGRST202',
        'PGRST205',
        '42883',
        '42P01',
        '42703',
      }.contains(error.code)) {
        return 'Workspace database setup is incomplete for $feature. Ask your admin to apply the attendance migrations (${error.code}).';
      }
      if (const {'42501', 'PGRST301'}.contains(error.code)) {
        return 'Workspace access or session could not be verified for $feature (${error.code}). Sign in again or contact your HR admin.';
      }
      return 'Couldn’t load $feature from Supabase (${error.code ?? "database error"}). Try again.';
    }
    if (error is ClerkJwtException) return error.message;
    if (error is SupabaseConfigException) return error.message;
    if (error is TimeoutException) {
      return 'Request timed out while loading $feature. Check your connection and try again.';
    }
    return 'Couldn’t load $feature. Check your connection and try again.';
  }

  const AttendanceService();
  static const _timeout = Duration(seconds: 18);

  Future<JourneyContext> journeyContext(WorkspaceMembership member) async {
    final client = await _client(member);
    final row = await client
        .rpc<Map<String, dynamic>>(
          'attendance_journey_context',
          params: {'p_workspace_id': member.workspaceId},
        )
        .timeout(_timeout);
    return JourneyContext.fromJson(row);
  }

  Future<JourneyDay> journey(WorkspaceMembership member, DateTime date) async {
    final client = await _client(member);
    final row = await client
        .rpc<Map<String, dynamic>>(
          'attendance_journey',
          params: {
            'p_workspace_id': member.workspaceId,
            'p_work_date': attendanceDate(date),
          },
        )
        .timeout(_timeout);
    return JourneyDay.fromJson(row);
  }

  Future<Set<String>> uploadJourney(
    WorkspaceMembership member,
    String sessionId,
    List<JourneyPoint> points,
  ) async {
    final client = await _client(member);
    final row = await client
        .rpc<Map<String, dynamic>>(
          'record_attendance_journey_points',
          params: {
            'p_workspace_id': member.workspaceId,
            'p_session_id': sessionId,
            'p_points': points.map((point) => point.toJson()).toList(),
          },
        )
        .timeout(_timeout);
    return (row['accepted_ids'] as List).cast<String>().toSet();
  }

  Future<Map<String, dynamic>> officeRoute(
    WorkspaceMembership member,
    AttendanceFix origin,
  ) async {
    if (!origin.latitude.isFinite ||
        !origin.longitude.isFinite ||
        origin.latitude.abs() > 90 ||
        origin.longitude.abs() > 180) {
      throw const OfficeRouteException(
        'Your current GPS coordinates are invalid. Refresh location and try again.',
      );
    }
    final client = await _client(member);
    try {
      final response = await client.functions
          .invoke(
            'office-route',
            body: {
              'workspace': member.workspaceId,
              'latitude': origin.latitude,
              'longitude': origin.longitude,
            },
          )
          .timeout(_timeout);
      if (response.data is! Map) {
        throw const OfficeRouteException(
          'Directions unavailable right now. You can open Google Maps navigation instead.',
        );
      }
      final payload = Map<String, dynamic>.from(response.data as Map);
      final coords = payload['coordinates'];
      if (coords is! List || coords.length < 2) {
        throw const OfficeRouteException(
          'No road route could be calculated. You can open Google Maps navigation instead.',
          statusCode: 404,
        );
      }
      return payload;
    } on OfficeRouteException {
      rethrow;
    } on FunctionException catch (error) {
      throw OfficeRouteException(switch (error.status) {
        503 => 'Google Routes API is not configured on the server. Use Open Google Maps navigation below.',
        404 => 'No road route found to the office. Use Open Google Maps navigation below.',
        401 || 403 => 'Session could not be verified for route directions. Return to Home and try again.',
        _ =>
          'Directions unavailable (${error.status}). Check your connection or open Google Maps.',
      }, statusCode: error.status);
    } on TimeoutException {
      throw const OfficeRouteException(
        'Route request timed out. Check your internet connection or open Google Maps.',
      );
    }
  }

  Future<String?> remoteStatus(WorkspaceMembership member) async {
    final detail = await _fetchRemoteStatusDetail(member);
    return detail?.status;
  }

  /// Fetches the latest remote work request status and timestamp for [member].
  ///
  /// Subclasses overriding [remoteStatus] without overriding this method fall
  /// back to [remoteStatus] cleanly.
  Future<RemoteWorkStatusInfo?> remoteRequestDetail(
    WorkspaceMembership member,
  ) async {
    if (runtimeType != AttendanceService) {
      final status = await remoteStatus(member);
      final normalized = status?.trim().toLowerCase();
      if (normalized == null || normalized.isEmpty) return null;
      return RemoteWorkStatusInfo(status: normalized);
    }
    return _fetchRemoteStatusDetail(member);
  }

  Future<RemoteWorkStatusInfo?> _fetchRemoteStatusDetail(
    WorkspaceMembership member,
  ) async {
    final client = await _client(member);
    final result = await client.functions
        .invoke(
          'remote-request-status',
          body: {'workspace': member.workspaceId},
        )
        .timeout(_timeout);
    final data = result.data;
    if (data is! Map) return null;
    final latest = data['latest'];
    if (latest is! Map) return null;
    final rawStatus = latest['status']?.toString().trim().toLowerCase();
    if (rawStatus == null || rawStatus.isEmpty) return null;
    final rawRequestedAt = latest['requested_at']?.toString();
    return RemoteWorkStatusInfo(
      status: rawStatus,
      requestedAt: rawRequestedAt == null
          ? null
          : DateTime.tryParse(rawRequestedAt),
    );
  }

  Future<AttendanceDashboard> load(WorkspaceMembership member) async {
    final client = await _client(member);
    final data = await client
        .rpc<Map<String, dynamic>>(
          'attendance_dashboard',
          params: {'p_workspace_id': member.workspaceId},
        )
        .timeout(_timeout);
    return AttendanceDashboard.fromJson(data);
  }

  Future<AttendanceSession> checkIn(
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix, {
    required String requestId,
    String? note,
    Uint8List? selfie,
  }) async {
    if (selfie == null || selfie.isEmpty || selfie.length > 5 * 1024 * 1024) {
      throw const PostgrestException(message: 'selfie_required');
    }
    final client = await _client(member);
    final path = [
      member.workspaceId,
      member.clerkUserId,
      '$requestId.jpg',
    ].join('/');
    try {
      await client.storage
          .from('attendance-selfies')
          .uploadBinary(
            path,
            selfie,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          )
          .timeout(_timeout);
    } on StorageException catch (error) {
      // A previous attempt may have uploaded this same immutable capture.
      if (error.statusCode != '409' && error.error != 'Duplicate') rethrow;
    }
    final row = await _submit(client, member, site, fix, requestId, note: note);
    return AttendanceSession.fromJson(
      row['session'] as Map<String, dynamic>,
      row['site_name'] as String,
    );
  }

  Future<void> requestRemote(
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix, {
    required String requestId,
    required String reason,
  }) async {
    await _submit(
      await _client(member),
      member,
      site,
      fix,
      requestId,
      note: reason,
      remote: true,
    );
  }

  Future<void> updateSession(
    WorkspaceMembership member,
    String sessionId,
    AttendanceAction action,
  ) async {
    final client = await _client(member);
    await client
        .rpc<void>(
          'update_attendance_session',
          params: {
            'p_workspace_id': member.workspaceId,
            'p_session_id': sessionId,
            'p_action': action == AttendanceAction.breakStart
                ? 'break'
                : action.name,
          },
        )
        .timeout(_timeout);
  }

  Future<AttendanceMonth> month(
    WorkspaceMembership member, {
    DateTime? month,
  }) async {
    final client = await _client(member);
    final row = await client
        .rpc<Map<String, dynamic>>(
          'attendance_month',
          params: {
            'p_workspace_id': member.workspaceId,
            if (month != null) 'p_month': attendanceDate(month),
          },
        )
        .timeout(_timeout);
    return AttendanceMonth.fromJson(row);
  }

  Future<AttendanceDay> mutate(
    WorkspaceMembership member,
    String sessionId,
    String requestId,
    AttendanceAction action, {
    BreakKind? kind,
    String? breakId,
    String? note,
  }) async {
    final client = await _client(member);
    final row = await client
        .rpc<Map<String, dynamic>>(
          'mutate_attendance_workday',
          params: {
            'p_workspace_id': member.workspaceId,
            'p_session_id': sessionId,
            'p_request_id': requestId,
            'p_action': switch (action) {
              AttendanceAction.breakStart => 'start_break',
              AttendanceAction.resume => 'end_break',
              AttendanceAction.checkout => 'checkout',
            },
            'p_break_kind': kind?.name,
            'p_break_id': breakId,
            'p_note': note,
          },
        )
        .timeout(_timeout);
    return AttendanceDay.fromJson(row);
  }

  Future<void> submitCorrection(
    WorkspaceMembership member, {
    required String requestId,
    required DateTime date,
    required String? sessionId,
    required CorrectionKind kind,
    required String localIn,
    required String localOut,
    required bool nextDay,
    required String reason,
    AttendanceProof? proof,
  }) async {
    final client = await _client(member);
    if (proof != null) {
      final path = [
        member.workspaceId,
        member.clerkUserId,
        '$requestId.${proof.extension}',
      ].join('/');
      try {
        await client.storage
            .from('attendance-correction-proofs')
            .uploadBinary(
              path,
              proof.bytes,
              fileOptions: FileOptions(contentType: proof.mimeType),
            )
            .timeout(_timeout);
      } on StorageException catch (error) {
        if (error.statusCode != '409' && error.error != 'Duplicate') rethrow;
      }
    }
    await client
        .rpc<Map<String, dynamic>>(
          'submit_attendance_correction',
          params: {
            'p_workspace_id': member.workspaceId,
            'p_request_key': requestId,
            'p_work_date': attendanceDate(date),
            'p_session_id': sessionId,
            'p_kind': kind.code,
            'p_in': localIn,
            'p_out': localOut,
            'p_out_next_day': nextDay,
            'p_reason': reason,
            'p_proof_extension': proof?.extension,
          },
        )
        .timeout(_timeout);
  }

  Future<Map<String, dynamic>> _submit(
    SupabaseClient client,
    WorkspaceMembership member,
    AttendanceWorksite site,
    AttendanceFix fix,
    String requestId, {
    String? note,
    bool remote = false,
  }) => client
      .rpc<Map<String, dynamic>>(
        'submit_attendance_check_in',
        params: {
          'p_workspace_id': member.workspaceId,
          'p_worksite_id': site.id,
          'p_request_id': requestId,
          'p_latitude': fix.latitude,
          'p_longitude': fix.longitude,
          'p_accuracy_m': fix.accuracy,
          'p_fix_at': fix.capturedAt.toUtc().toIso8601String(),
          'p_remote': remote,
          'p_note': note,
        },
      )
      .timeout(_timeout);

  Future<SupabaseClient> _client(WorkspaceMembership member) =>
      authenticatedWorkspaceClient(member, _timeout, feature: 'Attendance');
}

class OfficeRouteException implements Exception {
  const OfficeRouteException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class RemoteWorkStatusInfo {
  const RemoteWorkStatusInfo({this.status, this.requestedAt});

  final String? status;
  final DateTime? requestedAt;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';

  String get label => switch (status) {
    'pending' => 'Pending Approval',
    'approved' => 'Approved',
    'rejected' => 'Rejected',
    _ => 'Not Submitted',
  };
}

class AttendanceProof {
  const AttendanceProof(this.name, this.extension, this.bytes);

  static const maxBytes = 5 * 1024 * 1024;
  static const mimeTypes = {
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
  };

  final String name;
  final String extension;
  final Uint8List bytes;
  String get mimeType => mimeTypes[extension]!;
}
