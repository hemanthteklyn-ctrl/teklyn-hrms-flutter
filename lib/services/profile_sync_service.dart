import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

import '../config/clerk_config.dart';
import '../config/env_config.dart';
import '../config/supabase_config.dart';
import '../models/auth_user.dart';

/// Persisted employee profile row inside Supabase `public.profiles`.
class UserProfileRecord {
  const UserProfileRecord({
    required this.clerkUserId,
    required this.fullName,
    this.email,
    this.department,
    required this.createdAt,
    required this.lastLoginAt,
  });

  final String clerkUserId;
  final String fullName;
  final String? email;
  final String? department;
  final DateTime createdAt;
  final DateTime lastLoginAt;
}

/// Synchronizes the authenticated Clerk user with `public.profiles` in Supabase
/// using only confirmed columns (`clerk_user_id`, `full_name`, `email`,
/// `department`, `created_at`, `last_login_at`).
class ProfileSyncService {
  ProfileSyncService({SupabaseClient? client}) : _overrideClient = client;

  static const String tableName = 'profiles';
  static const String _selectColumns =
      'clerk_user_id, full_name, email, department, created_at, last_login_at';

  final SupabaseClient? _overrideClient;

  bool get isConfigured =>
      _overrideClient != null || SupabaseConfig.isInitialized;

  String? get configurationError =>
      _overrideClient != null ? null : SupabaseConfig.initializationError;

  /// Ensures Supabase initialization triggered by `SupabaseClerkInitializer`
  /// has completed before checking readiness.
  Future<void> ensureReady() async {
    if (_overrideClient != null) return;
    await SupabaseConfig.ensureInitialized();
  }

  /// Inserts a new employee profile on first login/registration or updates the
  /// existing row by `clerk_user_id` while preserving `created_at` and any
  /// existing non-empty `department`.
  Future<UserProfileRecord?> syncProfileOnLogin(
    AuthUser user, {
    String? department,
  }) async {
    await ensureReady();

    final clerkUserId = user.id.trim();
    if (clerkUserId.isEmpty) {
      throw const ClerkJwtException(
        ClerkJwtFailureReason.invalidJwt,
        'Clerk user ID is missing; cannot synchronize employee profile.',
      );
    }

    final SupabaseClient client;
    if (_overrideClient != null) {
      client = _overrideClient;
    } else {
      final configError = SupabaseConfig.initializationError;
      if (configError != null) {
        throw SupabaseConfigException(configError);
      }

      final liveClient = SupabaseConfig.clientOrNull;
      if (liveClient == null) {
        if (!ClerkConfig.isInitialized || !EnvConfig.isSupabaseConfigured) {
          return null;
        }
        throw const SupabaseConfigException(
          'Supabase client failed to initialize cleanly. Please restart and try again.',
        );
      }

      // Verify a fresh, valid Clerk JWT before executing PostgREST calls so
      // signed-in employee requests never downgrade silently to `anon`.
      await ClerkConfig.requireValidSupabaseAccessToken(
        expectedUserId: clerkUserId,
      );
      client = liveClient;
    }

    final fullName = user.displayName.trim();
    final rawEmail = user.email?.trim().toLowerCase();
    final email = (rawEmail != null && rawEmail.isNotEmpty) ? rawEmail : null;
    final rawDepartment = (department ?? user.department)?.trim();
    final validDepartment = (rawDepartment != null && rawDepartment.isNotEmpty)
        ? rawDepartment
        : null;

    final nowUtc = DateTime.now().toUtc();
    final createdAtUtc = (user.createdAt ?? nowUtc).toUtc();

    final existingRows = await client
        .from(tableName)
        .select(_selectColumns)
        .eq('clerk_user_id', clerkUserId)
        .limit(1);

    if (existingRows.isNotEmpty) {
      return _updateExistingProfile(
        client: client,
        clerkUserId: clerkUserId,
        fullName: fullName,
        email: email,
        validDepartment: validDepartment,
        existingRow: existingRows.first,
        fallbackCreatedAt: createdAtUtc,
        lastLoginAt: nowUtc,
      );
    }

    final insertPayload = <String, dynamic>{
      'clerk_user_id': clerkUserId,
      'full_name': fullName,
      'email': ?email,
      'department': ?validDepartment,
      'created_at': createdAtUtc.toIso8601String(),
      'last_login_at': nowUtc.toIso8601String(),
    };

    try {
      // Use ignoreDuplicates (`ON CONFLICT (clerk_user_id) DO NOTHING`) so
      // duplicate inserts are prevented without requiring UPDATE privileges on
      // immutable `clerk_user_id` or `created_at` columns.
      final upsertedRows = await client
          .from(tableName)
          .upsert(
            insertPayload,
            onConflict: 'clerk_user_id',
            ignoreDuplicates: true,
          )
          .select(_selectColumns)
          .limit(1);

      if (upsertedRows.isNotEmpty) {
        return _recordFromRow(
          upsertedRows.first,
          fallbackClerkUserId: clerkUserId,
          fallbackFullName: fullName,
          fallbackEmail: email,
          fallbackDepartment: validDepartment,
          fallbackCreatedAt: createdAtUtc,
          fallbackLastLoginAt: nowUtc,
        );
      }

      final racedRows = await client
          .from(tableName)
          .select(_selectColumns)
          .eq('clerk_user_id', clerkUserId)
          .limit(1);

      if (racedRows.isNotEmpty) {
        return await _updateExistingProfile(
          client: client,
          clerkUserId: clerkUserId,
          fullName: fullName,
          email: email,
          validDepartment: validDepartment,
          existingRow: racedRows.first,
          fallbackCreatedAt: createdAtUtc,
          lastLoginAt: nowUtc,
        );
      }

      return UserProfileRecord(
        clerkUserId: clerkUserId,
        fullName: fullName,
        email: email,
        department: validDepartment,
        createdAt: createdAtUtc,
        lastLoginAt: nowUtc,
      );
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        final racedRows = await client
            .from(tableName)
            .select(_selectColumns)
            .eq('clerk_user_id', clerkUserId)
            .limit(1);

        if (racedRows.isNotEmpty) {
          return _updateExistingProfile(
            client: client,
            clerkUserId: clerkUserId,
            fullName: fullName,
            email: email,
            validDepartment: validDepartment,
            existingRow: racedRows.first,
            fallbackCreatedAt: createdAtUtc,
            lastLoginAt: nowUtc,
          );
        }
      }
      rethrow;
    }
  }

  Future<UserProfileRecord> _updateExistingProfile({
    required SupabaseClient client,
    required String clerkUserId,
    required String fullName,
    required String? email,
    required String? validDepartment,
    required Map<String, dynamic> existingRow,
    required DateTime fallbackCreatedAt,
    required DateTime lastLoginAt,
  }) async {
    // Only send permitted UPDATE columns (`full_name`, `email`, `department`,
    // `last_login_at`). Never modify `clerk_user_id` or `created_at`, and
    // never overwrite an existing department with null/empty.
    final updatePayload = <String, dynamic>{
      'full_name': fullName,
      'email': ?email,
      'department': ?validDepartment,
      'last_login_at': lastLoginAt.toIso8601String(),
    };

    final updatedRows = await client
        .from(tableName)
        .update(updatePayload)
        .eq('clerk_user_id', clerkUserId)
        .select(_selectColumns)
        .limit(1);

    final resolvedCreatedAt =
        _parseDateTime(existingRow['created_at']) ?? fallbackCreatedAt;
    final existingDeptRaw = existingRow['department'] as String?;
    final existingDept =
        (existingDeptRaw != null && existingDeptRaw.trim().isNotEmpty)
        ? existingDeptRaw.trim()
        : null;
    final resolvedDept = validDepartment ?? existingDept;

    if (updatedRows.isNotEmpty) {
      return _recordFromRow(
        updatedRows.first,
        fallbackClerkUserId: clerkUserId,
        fallbackFullName: fullName,
        fallbackEmail: email,
        fallbackDepartment: resolvedDept,
        fallbackCreatedAt: resolvedCreatedAt,
        fallbackLastLoginAt: lastLoginAt,
      );
    }

    return UserProfileRecord(
      clerkUserId: clerkUserId,
      fullName: fullName,
      email: email,
      department: resolvedDept,
      createdAt: resolvedCreatedAt,
      lastLoginAt: lastLoginAt,
    );
  }

  UserProfileRecord _recordFromRow(
    Map<String, dynamic> row, {
    required String fallbackClerkUserId,
    required String fallbackFullName,
    required String? fallbackEmail,
    required String? fallbackDepartment,
    required DateTime fallbackCreatedAt,
    required DateTime fallbackLastLoginAt,
  }) {
    final rowClerkId = row['clerk_user_id'] as String?;
    final rowName = row['full_name'] as String?;
    final rowEmail = row['email'] as String?;
    final rowDept = row['department'] as String?;
    return UserProfileRecord(
      clerkUserId: (rowClerkId != null && rowClerkId.trim().isNotEmpty)
          ? rowClerkId.trim()
          : fallbackClerkUserId,
      fullName: (rowName != null && rowName.trim().isNotEmpty)
          ? rowName.trim()
          : fallbackFullName,
      email: (rowEmail != null && rowEmail.trim().isNotEmpty)
          ? rowEmail.trim().toLowerCase()
          : fallbackEmail,
      department: (rowDept != null && rowDept.trim().isNotEmpty)
          ? rowDept.trim()
          : fallbackDepartment,
      createdAt: _parseDateTime(row['created_at']) ?? fallbackCreatedAt,
      lastLoginAt: _parseDateTime(row['last_login_at']) ?? fallbackLastLoginAt,
    );
  }

  DateTime? _parseDateTime(dynamic raw) {
    if (raw is DateTime) return raw.toUtc();
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim())?.toUtc();
    }
    return null;
  }
}
