import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/attendance.dart';
import '../models/field_work.dart';
import '../models/workspace.dart';
import 'attendance_service.dart';
import 'workspace_client.dart';

class FieldService {
  const FieldService();
  static const _timeout = Duration(seconds: 18);
  static const _bucket = 'customer-visit-photos';

  static String message(Object error, String feature) {
    if (error is PostgrestException) {
      final known = switch (error.message) {
        'visit_check_in_required' =>
          'Check in for work before starting a visit.',
        'visit_end_break_required' => 'End your break before starting a visit.',
        'visit_already_active' =>
          'Finish your current visit before starting another.',
        'visit_location_uncertain' =>
          'Your GPS fix is weak or stale. Refresh your location and try again.',
        'visit_reason_required' =>
          'Enter why you’re starting away from the customer.',
        'visit_photo_location_uncertain' => 'The photo needs an accurate location recorded at capture. Retake the photo.',
        'visit_closed' => 'This visit has already ended.',
        'visit_outcome_required' =>
          'Select an outcome before ending the visit.',
        'visit_photo_limit' => 'This visit has reached its 10-photo limit.',
        'customer_unavailable' =>
          'This customer is unavailable in your workspace.',
        'visit_unavailable' => 'This visit is unavailable in your workspace.',
        _ => null,
      };
      if (known != null) return known;
      if (error.code == '23514' || error.code == '23502') {
        return 'Check the required fields and try again.';
      }
    }
    return AttendanceService.loadError(error, feature);
  }

  Future<Map<String, dynamic>> _rpc(
    WorkspaceMembership member,
    String name,
    Map<String, dynamic> params,
  ) async {
    final client = await authenticatedWorkspaceClient(
      member,
      _timeout,
      feature: 'Field work',
    );
    return client
        .rpc<Map<String, dynamic>>(
          name,
          params: {'p_workspace_id': member.workspaceId, ...params},
        )
        .timeout(_timeout);
  }

  static Map<String, dynamic> _fix(AttendanceFix fix) => {
    'latitude': fix.latitude,
    'longitude': fix.longitude,
    'accuracy_m': fix.accuracy,
    'captured_at': fix.capturedAt.toUtc().toIso8601String(),
  };

  Future<CustomerResults> customers(
    WorkspaceMembership member, {
    required String query,
    required CustomerCriteria criteria,
    AttendanceFix? location,
    int offset = 0,
  }) async => CustomerResults.fromJson(
    await _rpc(member, 'customer_catalog', {
      'p_query': query,
      'p_category': criteria.category?.code,
      'p_visit_state': criteria.status,
      'p_sort': criteria.sort,
      'p_lat': location?.latitude,
      'p_lng': location?.longitude,
      'p_max_distance': criteria.maxDistance,
      'p_offset': offset,
    }),
  );

  Future<FieldCustomer> customer(WorkspaceMembership member, String id) async =>
      FieldCustomer.fromJson(
        await _rpc(member, 'customer_detail', {'p_customer_id': id}),
      );

  Future<FieldCustomer> createCustomer(
    WorkspaceMembership member,
    String requestId,
    Map<String, dynamic> fields,
  ) async => FieldCustomer.fromJson(
    await _rpc(member, 'create_customer', {
      'p_request_id': requestId,
      'p_customer': fields,
    }),
  );

  Future<VisitProximity> proximity(
    WorkspaceMembership member,
    String customerId,
    AttendanceFix fix,
  ) async => VisitProximity.fromJson(
    await _rpc(member, 'customer_visit_check', {
      'p_customer_id': customerId,
      'p_fix': _fix(fix),
    }),
  );

  Future<FieldVisit> startVisit(
    WorkspaceMembership member,
    String customerId,
    String requestId,
    AttendanceFix fix,
    VisitPurpose purpose, {
    String? reason,
  }) async => FieldVisit.fromJson(
    await _rpc(member, 'start_customer_visit', {
      'p_customer_id': customerId,
      'p_request_id': requestId,
      'p_fix': _fix(fix),
      'p_purpose': purpose.code,
      'p_reason': reason,
    }),
  );

  Future<FieldVisit?> visit(WorkspaceMembership member, [String? id]) async {
    final row = await _rpc(member, 'customer_visit_detail', {'p_visit_id': id});
    final value = row['visit'] as Map<String, dynamic>?;
    return value == null ? null : FieldVisit.fromJson(value);
  }

  Future<VisitHistory> history(
    WorkspaceMembership member,
    String period, {
    String? customerId,
    int offset = 0,
  }) async => VisitHistory.fromJson(
    await _rpc(member, 'customer_visit_history', {
      'p_period': period,
      'p_customer_id': customerId,
      'p_offset': offset,
    }),
  );

  Future<FieldVisit> finishVisit(
    WorkspaceMembership member,
    String id,
    VisitPurpose purpose,
    VisitOutcome outcome,
    String notes,
  ) async => FieldVisit.fromJson(
    await _rpc(member, 'complete_customer_visit', {
      'p_visit_id': id,
      'p_purpose': purpose.code,
      'p_outcome': outcome.code,
      'p_notes': notes,
    }),
  );

  Future<FieldVisit> uploadPhoto(
    WorkspaceMembership member,
    String visitId,
    CapturedVisitPhoto photo,
  ) async {
    final client = await authenticatedWorkspaceClient(
      member,
      _timeout,
      feature: 'Visit photos',
    );
    final path = await client
        .rpc<String>(
          'reserve_customer_visit_photo',
          params: {
            'p_workspace_id': member.workspaceId,
            'p_visit_id': visitId,
            'p_photo_id': photo.id,
            'p_captured_at': photo.capturedAt.toUtc().toIso8601String(),
            'p_fix': _fix(photo.fix),
            'p_caption': photo.caption,
          },
        )
        .timeout(_timeout);
    try {
      await client.storage
          .from(_bucket)
          .uploadBinary(
            path,
            photo.bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          )
          .timeout(_timeout);
    } on StorageException catch (error) {
      if (error.statusCode != '409' && error.error != 'Duplicate') rethrow;
    }
    final current = await visit(member, visitId);
    if (current == null || !current.photos.any((item) => item.id == photo.id)) {
      throw StateError('Photo upload could not be confirmed');
    }
    return current;
  }

  Future<Uint8List> photo(WorkspaceMembership member, String path) async {
    final client = await authenticatedWorkspaceClient(
      member,
      _timeout,
      feature: 'Visit photos',
    );
    return client.storage.from(_bucket).download(path).timeout(_timeout);
  }
}
