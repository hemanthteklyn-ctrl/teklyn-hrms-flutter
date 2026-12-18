import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:attendence_poc/models/attendance_history.dart';
import 'package:attendence_poc/services/attendance_report.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'both report formats use the workday totals returned to history',
    () async {
      final sqlFixture = Platform.environment['ATTENDANCE_SQL_FIXTURE'];
      final input = sqlFixture == null
          ? null
          : jsonDecode(File(sqlFixture).readAsStringSync())
                as Map<String, dynamic>;
      final date = input?['date'] as String? ?? '2026-12-09';
      final month = AttendanceMonth.fromJson(
        input?['month'] as Map<String, dynamic>? ??
            {
              'month': '2026-12-01',
              'today': date,
              'time_zone': 'Asia/Kolkata',
              'days': [
                {
                  'date': date,
                  'status': 'present',
                  'open': false,
                  'missed_checkout': false,
                  'local_in': '09:00',
                  'local_out': '17:30',
                  'work_seconds': 27000,
                  'break_seconds': 3600,
                },
              ],
            },
      );
      final day = month.days.singleWhere(
        (day) => attendanceDate(day.date) == date,
      );
      const report = AttendanceReport();
      final excel = await report.generate(
        month,
        AttendanceReportFormat.excel,
        includeSummary: true,
      );
      final workbook = Excel.decodeBytes(excel);
      final worksheet = ZipDecoder()
          .decodeBytes(excel)
          .findFile('xl/worksheets/sheet1.xml')!;
      expect(
        utf8.decode(worksheet.content as List<int>),
        contains('<dimension ref="A1:H${month.days.length + 1}"/>'),
      );
      final row = workbook['Attendance'].rows.singleWhere(
        (each) => each.first?.value.toString() == date,
      );
      expect(row[2]?.value, TextCellValue(day.localIn!));
      expect(row[3]?.value, TextCellValue(day.localOut!));
      expect(row[4]?.value, TextCellValue('7 h 30 min'));
      expect(row[5]?.value, TextCellValue('1 h 0 min'));
      expect(row[6]?.value, IntCellValue(day.workSeconds));
      expect(row[7]?.value, IntCellValue(day.breakSeconds));
      expect(
        workbook['Summary'].rows[4][1]?.value,
        IntCellValue(month.workedSeconds),
      );
      final withoutSummary = await report.generate(
        month,
        AttendanceReportFormat.excel,
        includeSummary: false,
      );
      expect(Excel.decodeBytes(withoutSummary).tables.keys, ['Attendance']);

      final pdf = await report.generate(
        month,
        AttendanceReportFormat.pdf,
        includeSummary: true,
      );
      expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
      final output = Platform.environment['ATTENDANCE_REPORT_FIXTURES'];
      if (output != null) {
        final directory = Directory(output)..createSync(recursive: true);
        File('${directory.path}/attendance.pdf').writeAsBytesSync(pdf);
        File('${directory.path}/attendance.xlsx').writeAsBytesSync(excel);
        if (input?['completed'] case final Map<String, dynamic> completed?) {
          final finished = AttendanceMonth.fromJson(completed);
          for (final format in AttendanceReportFormat.values) {
            final bytes = await report.generate(
              finished,
              format,
              includeSummary: true,
            );
            File('${directory.path}/checkout.${format.extension}')
                .writeAsBytesSync(bytes);
          }
        }
      }
    },
  );
}
