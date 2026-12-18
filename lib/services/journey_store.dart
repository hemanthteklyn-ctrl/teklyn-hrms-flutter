import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../models/attendance_history.dart';
import '../models/journey.dart';
import '../models/workspace.dart';

class QueuedJourneyPoint {
  const QueuedJourneyPoint(this.date, this.point);

  QueuedJourneyPoint.fromJson(Map<String, dynamic> row)
    : date = DateTime.parse(row['date'] as String),
      point = JourneyPoint.fromJson(row['point'] as Map<String, dynamic>);

  final DateTime date;
  final JourneyPoint point;

  Map<String, dynamic> toJson() => {
    'date': attendanceDate(date),
    'point': point.toJson(),
  };
}

abstract class JourneyStore {
  Future<JourneyContext?> readContext(WorkspaceMembership member);
  Future<void> saveContext(WorkspaceMembership member, JourneyContext context);
  Future<JourneyDay?> readActiveDay(WorkspaceMembership member);
  Future<void> saveActiveDay(WorkspaceMembership member, JourneyDay day);
  Future<List<QueuedJourneyPoint>> pending(WorkspaceMembership member);
  Future<void> add(WorkspaceMembership member, QueuedJourneyPoint event);
  Future<void> remove(WorkspaceMembership member, Iterable<String> ids);
}

class SecureJourneyStore implements JourneyStore {
  static const _keyName = 'teklyn.journey.key';
  static const _boxName = 'teklyn_journey_v1';
  static const _security = FlutterSecureStorage(
    aOptions: AndroidOptions(
      storageNamespace: 'teklyn_journey',
      resetOnError: false,
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
      usesDataProtectionKeychain: false,
    ),
  );
  static Future<Box<String>>? _opening;

  Future<Box<String>> _box() async {
    try {
      return await (_opening ??= _open());
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<Box<String>> _open() async {
    if (!kIsWeb) {
      final support = await getApplicationSupportDirectory();
      Hive.init('${support.path}/teklyn_journey');
    }
    var key = await _security.read(key: _keyName);
    if (key == null) {
      key = base64UrlEncode(Hive.generateSecureKey());
      await _security.write(key: _keyName, value: key);
    }
    return Hive.openBox<String>(
      _boxName,
      encryptionCipher: HiveAesCipher(base64Url.decode(key)),
    );
  }

  String _prefix(WorkspaceMembership member) =>
      '${member.workspaceId}|${member.clerkUserId}|';

  @override
  Future<JourneyContext?> readContext(WorkspaceMembership member) async {
    final value = (await _box()).get('${_prefix(member)}context');
    return value == null
        ? null
        : JourneyContext.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }

  @override
  Future<void> saveContext(
    WorkspaceMembership member,
    JourneyContext context,
  ) async {
    final box = await _box();
    final key = '${_prefix(member)}context';
    if (context.session == null) {
      await box.deleteAll([key, '${_prefix(member)}active_day']);
    } else {
      await box.put(key, jsonEncode(context.json));
    }
    await box.flush();
  }

  @override
  Future<JourneyDay?> readActiveDay(WorkspaceMembership member) async {
    final value = (await _box()).get('${_prefix(member)}active_day');
    return value == null
        ? null
        : JourneyDay.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }

  @override
  Future<void> saveActiveDay(WorkspaceMembership member, JourneyDay day) async {
    final box = await _box();
    await box.put('${_prefix(member)}active_day', jsonEncode(day.json));
    await box.flush();
  }

  @override
  Future<List<QueuedJourneyPoint>> pending(WorkspaceMembership member) async {
    final box = await _box();
    final prefix = '${_prefix(member)}point|';
    return [
      for (final key in box.keys.whereType<String>().where(
        (key) => key.startsWith(prefix),
      ))
        QueuedJourneyPoint.fromJson(
          jsonDecode(box.get(key)!) as Map<String, dynamic>,
        ),
    ];
  }

  @override
  Future<void> add(WorkspaceMembership member, QueuedJourneyPoint event) async {
    final box = await _box();
    await box.put(
      '${_prefix(member)}point|${event.point.id}',
      jsonEncode(event.toJson()),
    );
    await box.flush();
  }

  @override
  Future<void> remove(WorkspaceMembership member, Iterable<String> ids) async {
    final box = await _box();
    await box.deleteAll(ids.map((id) => '${_prefix(member)}point|$id'));
    await box.flush();
  }
}
