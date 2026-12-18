import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/clerk_config.dart';
import '../models/attendance_history.dart';
import '../models/workspace.dart';
import 'workspace_client.dart';

typedef RequestData = Map<String, dynamic>;

class RequestFile {
  const RequestFile(this.name, this.extension, this.bytes);
  final String name;
  final String extension;
  final Uint8List bytes;
  static const types = {
    'jpg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'pdf': 'application/pdf',
  };

  static Future<RequestFile?> choose({bool imagesOnly = false}) async {
    final selected = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: imagesOnly ? 'Images' : 'Documents and images',
          extensions: ['jpg', 'jpeg', 'png', 'webp', if (!imagesOnly) 'pdf'],
          mimeTypes: [
            for (final entry in types.entries)
              if (!imagesOnly || entry.key != 'pdf') entry.value,
          ],
          uniformTypeIdentifiers: [
            'public.jpeg',
            'public.png',
            'org.webmproject.webp',
            if (!imagesOnly) 'com.adobe.pdf',
          ],
        ),
      ],
    );
    return selected == null ? null : fromFile(selected);
  }

  static Future<RequestFile> fromFile(XFile file) async {
    final suffix = file.name.split('.').last.toLowerCase();
    final extension = suffix == 'jpeg' ? 'jpg' : suffix;
    final length = await file.length();
    if (!types.containsKey(extension) ||
        length <= 0 ||
        length > 5 * 1024 * 1024) {
      throw const FormatException(
        'Choose a JPEG, PNG, WebP or PDF up to 5 MB.',
      );
    }
    return RequestFile(file.name, extension, await file.readAsBytes());
  }
}

class RequestService {
  const RequestService();
  static const _timeout = Duration(seconds: 20);
  static const _bucket = 'employee-request-files';

  Future<SupabaseClient> _client(WorkspaceMembership member) =>
      authenticatedWorkspaceClient(member, _timeout, feature: 'Requests');

  Future<RequestData> _rpc(
    WorkspaceMembership member,
    String name,
    RequestData params,
  ) async {
    final client = await _client(member);
    try {
      return await client
          .rpc<RequestData>(
            name,
            params: {'p_workspace_id': member.workspaceId, ...params},
          )
          .timeout(_timeout);
    } on PostgrestException catch (error) {
      // Only log the fixed RPC name and a structured error code.
      final code = error.code ?? '';
      final safe = RegExp(r'^(PGRST[0-9]{3}|[A-Z0-9]{5})$').hasMatch(code);
      debugPrint('[Requests] $name ${safe ? code : "unknown"}');
      rethrow;
    }
  }

  Future<RequestData> overview(WorkspaceMembership member) =>
      _rpc(member, 'employee_requests_overview', {});

  Future<RequestData> leaveQuote(
    WorkspaceMembership member,
    String code,
    DateTime start,
    DateTime end,
    String? half,
  ) => _rpc(member, 'employee_leave_quote', {
    'p_code': code,
    'p_start': attendanceDate(start),
    'p_end': attendanceDate(end),
    'p_half': half,
  });

  Future<RequestData> mileageQuote(
    WorkspaceMembership member,
    DateTime date,
    String vehicle,
  ) => _rpc(member, 'employee_mileage_quote', {
    'p_date': attendanceDate(date),
    'p_vehicle': vehicle,
  });

  Future<RequestData> submit(
    WorkspaceMembership member,
    String operation,
    RequestData fields, {
    String? existing,
    RequestFile? file,
  }) async {
    if (file != null) {
      final client = await _client(member);
      final path = [
        member.workspaceId,
        member.clerkUserId,
        '$operation.${file.extension}',
      ].join('/');
      try {
        await client.storage
            .from(_bucket)
            .uploadBinary(
              path,
              file.bytes,
              fileOptions: FileOptions(
                contentType: RequestFile.types[file.extension],
              ),
            )
            .timeout(_timeout);
      } on StorageException catch (error) {
        if (error.statusCode != '409' && error.error != 'Duplicate') rethrow;
      }
    }
    return _rpc(member, 'submit_employee_request', {
      'p_operation': operation,
      'p_fields': {...fields, if (file != null) 'extension': file.extension},
      'p_existing': existing,
    });
  }

  Future<RequestData> withdraw(WorkspaceMembership member, String id) => _rpc(
    member,
    'change_employee_request',
    {'p_id': id, 'p_status': 'withdrawn'},
  );

  Future<Uint8List> download(WorkspaceMembership member, String path) async =>
      (await _client(member)).storage
          .from(_bucket)
          .download(path)
          .timeout(_timeout);

  static String error(Object error) => switch (error) {
    TimeoutException() =>
      'Requests timed out. Check your connection and retry.',
    ClerkJwtException() =>
      'Couldn’t verify your session. Retry or sign in again.',
    FormatException(:final message) => message,
    PostgrestException(:final code, :final message) => switch (message) {
      'insufficient_leave_balance' =>
        'Insufficient leave balance. Choose fewer days or another leave type.',
      'no_working_days' => 'Choose dates that include a scheduled working day.',
      'invalid_leave_dates' => 'Choose a valid date range of up to 366 days. Half-day leave requires a single working day.',
      'leave_overlap' =>
        'This range overlaps leave already requested or approved.',
      'attachment_required' => 'Attach the required document or receipt.',
      'mileage_rate_unavailable' =>
        'Your workspace has no mileage rate for that vehicle and date.',
      'no_eligible_mileage' => 'There is no claimable distance for this date. Check out and sync your journey first.',
      'mileage_already_claimed' =>
        'A mileage claim already exists for this workday.',
      'request_not_editable' || 'request_status_conflict' =>
        'The request status changed. Refresh it and try again.',
      'workspace_access_denied' =>
        'Your account does not have access to this workspace.',
      _ when code == '42501' =>
        'Your account does not have permission for this request.',
      _ when code == 'PGRST301' || code == 'PGRST303' =>
        'Your session could not be verified. Please sign in again.',
      _
          when code == 'PGRST202' ||
              code == 'PGRST203' ||
              code == 'PGRST205' ||
              code == '42883' ||
              code == '42P01' =>
        'Requests is unavailable for this workspace. Retry or contact your administrator ($code).',
      _ => 'Couldn’t save or load this request. Try again.',
    },
    _ => 'Couldn’t save or load this request. Check your connection and try again.',
  };
}

List<RequestData> requestRows(Object? rows) =>
    (rows as List? ?? []).cast<RequestData>();
int requestInt(Object? value) => (value as num?)?.toInt() ?? 0;
String requestDays(int halves) => NumberFormat('0.#').format(halves / 2);
String requestMoney(Object? minor, Object? currency) =>
    NumberFormat.simpleCurrency(
      name: currency as String? ?? 'INR',
      decimalDigits: 2,
    ).format(requestInt(minor) / 100);

int? expenseMinor(String text) {
  final value = text.trim().replaceAll(',', '');
  if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(value)) return null;
  final parts = value.split('.');
  final minor =
      int.parse(parts[0]) * 100 +
      (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
  return minor > 0 && minor <= 1000000000 ? minor : null;
}

RequestData receiptSuggestions(String text) {
  final lines = text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final totals = RegExp(
    r'\b(?:grand\s+total|amount\s+due|total|net\s+payable)\s*[:₹$A-Z\s]*([\d,]+\.\d{2})\b',
    caseSensitive: false,
  );
  int? amount;
  for (final line in lines.reversed) {
    if (RegExp(
      r'\b(sub\s*total|tax total|total items)\b',
      caseSensitive: false,
    ).hasMatch(line)) {
      continue;
    }
    final match = totals.firstMatch(line);
    if (match != null && (amount = expenseMinor(match[1]!)) != null) break;
  }
  final date = RegExp(
    r'\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}[/.-]\d{1,2}[/.-]\d{4}\b',
  ).firstMatch(text)?.group(0);
  DateTime? parsed;
  if (date != null) {
    try {
      parsed = date.indexOf('-') == 4
          ? DateFormat('yyyy-MM-dd', 'en_US').parseStrict(date)
          : DateFormat(
              'd/M/yyyy',
              'en_US',
            ).parseStrict(date.replaceAll(RegExp(r'[.-]'), '/'));
    } on FormatException {
      // An unreadable date remains editable.
    }
  }
  final merchant = lines
      .where(
        (s) =>
            s.length >= 3 &&
            s.length <= 160 &&
            RegExp('[a-zA-Z]').hasMatch(s) &&
            !RegExp(
              r'^(receipt|invoice|tax invoice|date)\b',
              caseSensitive: false,
            ).hasMatch(s),
      )
      .firstOrNull;
  return {'amount_minor': amount, 'merchant': merchant, 'date': parsed};
}
