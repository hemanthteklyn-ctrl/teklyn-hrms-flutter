import 'package:intl/intl.dart';

enum BreakKind {
  lunch('Lunch break', 'Company break allowance'),
  tea('Tea break', 'A short rest during your shift'),
  personal('Personal', 'Logged separately'),
  unspecified('Break', '');

  const BreakKind(this.label, this.description);
  final String label;
  final String description;
}

enum CorrectionKind {
  wrongTime('wrong_check_in', 'Wrong check-in time'),
  missedOut('missed_checkout', 'Missed check-out'),
  remotely('remote_work', 'Worked remotely'),
  noCheckIn('missing_check_in', 'Forgot to check in');

  const CorrectionKind(this.code, this.label);
  final String code;
  final String label;
}

enum AttendanceStatus {
  present('Present'),
  late('Late'),
  leave('On leave'),
  holiday('Holiday'),
  off('Day off'),
  scheduled('Scheduled'),
  absent('Absent');

  const AttendanceStatus(this.label);
  final String label;
}

class AttendanceShift {
  AttendanceShift.fromJson(Map<String, dynamic> row)
    : name = row['name'] as String,
      start = (row['starts_at'] as String).substring(0, 5),
      end = (row['ends_at'] as String).substring(0, 5),
      weekdays = (row['weekdays'] as List).cast<int>(),
      breakMinutes = row['break_minutes'] as int,
      graceMinutes = row['grace_minutes'] as int;

  final String name;
  final String start;
  final String end;
  final List<int> weekdays;
  final int breakMinutes;
  final int graceMinutes;
}

class AttendanceHoliday {
  AttendanceHoliday.fromJson(Map<String, dynamic> row)
    : date = DateTime.parse(row['holiday_on'] as String),
      name = row['name'] as String,
      description = row['description'] as String?;

  final DateTime date;
  final String name;
  final String? description;
}

class AttendanceBreak {
  AttendanceBreak.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      kind = BreakKind.values.byName(row['kind'] as String),
      startedAt = DateTime.parse(row['started_at'] as String);

  final String id;
  final BreakKind kind;
  final DateTime startedAt;
}

class AttendancePunch {
  AttendancePunch.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String?,
      site = row['site'] as String?,
      localIn = row['local_in'] as String,
      localOut = row['local_out'] as String?,
      overnight = row['overnight'] == true;

  final String? id;
  final String? site;
  final String localIn;
  final String? localOut;
  final bool overnight;
}

class AttendanceEvent {
  AttendanceEvent.fromJson(Map<String, dynamic> row)
    : label = row['label'] as String,
      localTime = row['local_time'] as String,
      at = DateTime.tryParse(row['at'] as String? ?? '');

  final String label;
  final String localTime;
  final DateTime? at;
}

class AttendanceCorrection {
  AttendanceCorrection.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      status = row['status'] as String,
      decisionNote = row['decision_note'] as String?;

  final String id;
  final String status;
  final String? decisionNote;
  bool get pending => status == 'pending';
}

class AttendanceDay {
  AttendanceDay.fromJson(Map<String, dynamic> row)
    : date = DateTime.parse(row['date'] as String),
      status = AttendanceStatus.values.byName(row['status'] as String),
      localIn = row['local_in'] as String?,
      localOut = row['local_out'] as String?,
      open = row['open'] as bool,
      missedCheckout = row['missed_checkout'] as bool,
      workSeconds = (row['work_seconds'] as num).toInt(),
      breakSeconds = (row['break_seconds'] as num).toInt(),
      shiftEnd = DateTime.tryParse(row['shift_end'] as String? ?? ''),
      checkoutDue = DateTime.tryParse(row['checkout_due'] as String? ?? ''),
      shift = _object(row['shift'], AttendanceShift.fromJson),
      holiday = row['holiday'] as String?,
      leave = row['leave'] as String?,
      leaveHalf = row['leave_half'] as String?,
      activeBreak = _object(row['active_break'], AttendanceBreak.fromJson),
      punches = _list(row['sessions'], AttendancePunch.fromJson),
      timeline = _list(row['timeline'], AttendanceEvent.fromJson),
      correction = _object(row['correction'], AttendanceCorrection.fromJson);

  final DateTime date;
  final AttendanceStatus status;
  final String? localIn;
  final String? localOut;
  final bool open;
  final bool missedCheckout;
  final int workSeconds;
  final int breakSeconds;
  final DateTime? shiftEnd;
  final DateTime? checkoutDue;
  final AttendanceShift? shift;
  final String? holiday;
  final String? leave;
  final String? leaveHalf;
  final AttendanceBreak? activeBreak;
  final List<AttendancePunch> punches;
  final List<AttendanceEvent> timeline;
  final AttendanceCorrection? correction;

  bool missedAt(DateTime now) =>
      missedCheckout ||
      (open && checkoutDue != null && !now.isBefore(checkoutDue!));
}

class AttendanceMonth {
  AttendanceMonth.fromJson(Map<String, dynamic> row)
    : month = DateTime.parse(row['month'] as String),
      today = DateTime.parse(row['today'] as String),
      timeZone = row['time_zone'] as String,
      days = _list(row['days'], AttendanceDay.fromJson),
      shift = _object(row['shift'], AttendanceShift.fromJson),
      holidays = _list(row['holidays'], AttendanceHoliday.fromJson);

  final DateTime month;
  final DateTime today;
  final String timeZone;
  final List<AttendanceDay> days;
  final AttendanceShift? shift;
  final List<AttendanceHoliday> holidays;

  int count(AttendanceStatus status) =>
      days.where((day) => day.status == status).length;

  int get workedSeconds => days.fold(0, (sum, day) => sum + day.workSeconds);
  int get breakSeconds => days.fold(0, (sum, day) => sum + day.breakSeconds);
}

T? _object<T>(Object? value, T Function(Map<String, dynamic>) parse) =>
    value is Map<String, dynamic> ? parse(value) : null;

List<T> _list<T>(Object? value, T Function(Map<String, dynamic>) parse) =>
    (value as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(parse)
        .toList();

String attendanceDate(DateTime date) =>
    DateFormat('yyyy-MM-dd', 'en_US').format(date);

String attendanceDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  return hours == 0 ? '$minutes min' : '$hours h $minutes min';
}
