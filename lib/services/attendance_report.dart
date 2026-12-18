import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:file_saver/file_saver.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/attendance_history.dart';

enum AttendanceReportFormat {
  pdf('PDF summary', 'pdf', 'application/pdf'),
  excel(
    'Excel (.xlsx)',
    'xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );

  const AttendanceReportFormat(this.label, this.extension, this.mimeType);
  final String label;
  final String extension;
  final String mimeType;
}

class AttendanceReport {
  const AttendanceReport();

  static const _headings = [
    'Date',
    'Status',
    'Check-in',
    'Check-out',
    'Worked',
    'Breaks',
  ];

  List<String> _row(AttendanceDay day) => [
    attendanceDate(day.date),
    day.status.label,
    day.localIn ?? '',
    day.localOut ?? '',
    attendanceDuration(day.workSeconds),
    attendanceDuration(day.breakSeconds),
  ];

  Future<Uint8List> generate(
    AttendanceMonth month,
    AttendanceReportFormat format, {
    required bool includeSummary,
  }) async {
    final period = DateFormat.yMMMM('en_US').format(month.month);
    if (format == AttendanceReportFormat.pdf) {
      final pdf = pw.Document(title: 'Attendance - $period');
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(34),
          build: (_) => [
            pw.Text(
              'Attendance report',
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 5),
            pw.Text('$period  |  ${month.timeZone}'),
            if (includeSummary) ...[
              pw.SizedBox(height: 12),
              pw.Text(
                'Worked: ${attendanceDuration(month.workedSeconds)}'
                '    Breaks: ${attendanceDuration(month.breakSeconds)}'
                '    Days present: ${month.count(AttendanceStatus.present) + month.count(AttendanceStatus.late)}',
              ),
            ],
            pw.SizedBox(height: 18),
            pw.TableHelper.fromTextArray(
              headers: _headings,
              data: month.days.map(_row).toList(),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.blueGrey100,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 7,
                vertical: 3.5,
              ),
            ),
          ],
        ),
      );
      return pdf.save();
    }

    final workbook = Excel.createExcel();
    workbook.rename('Sheet1', 'Attendance');
    final sheet = workbook['Attendance'];
    final headers = [..._headings, 'Worked seconds', 'Break seconds'];
    sheet.appendRow(headers.map(TextCellValue.new).toList());
    for (var index = 0; index < headers.length; index++) {
      sheet.setColumnWidth(index, index < 6 ? 15 : 19);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: index, rowIndex: 0))
          .cellStyle = CellStyle(
        bold: true,
      );
    }
    for (final day in month.days) {
      sheet.appendRow([
        ..._row(day).map(TextCellValue.new),
        IntCellValue(day.workSeconds),
        IntCellValue(day.breakSeconds),
      ]);
    }
    if (includeSummary) {
      final summary = workbook['Summary'];
      summary.setColumnWidth(0, 24);
      summary.setColumnWidth(1, 24);
      summary.appendRow([TextCellValue('Period'), TextCellValue(period)]);
      summary.appendRow([
        TextCellValue('Time zone'),
        TextCellValue(month.timeZone),
      ]);
      summary.appendRow([
        TextCellValue('Worked'),
        TextCellValue(attendanceDuration(month.workedSeconds)),
      ]);
      summary.appendRow([
        TextCellValue('Breaks'),
        TextCellValue(attendanceDuration(month.breakSeconds)),
      ]);
      summary.appendRow([
        TextCellValue('Worked seconds'),
        IntCellValue(month.workedSeconds),
      ]);
      summary.appendRow([
        TextCellValue('Break seconds'),
        IntCellValue(month.breakSeconds),
      ]);
      summary.appendRow([
        TextCellValue('Days present'),
        IntCellValue(
          month.count(AttendanceStatus.present) +
              month.count(AttendanceStatus.late),
        ),
      ]);
    }
    final bytes = workbook.encode();
    if (bytes == null) throw StateError('Could not encode attendance report');
    final archive = ZipDecoder().decodeBytes(bytes);
    // The Excel package preserves the template's A1 dimension when it writes
    // cells. Streaming readers use this metadata to determine the used range.
    _setSheetRange(archive, 'sheet1', 'A1:H${month.days.length + 1}');
    if (includeSummary) _setSheetRange(archive, 'sheet2', 'A1:B7');
    final zipped = ZipEncoder().encode(archive);
    if (zipped == null) throw StateError('Could not package attendance report');
    return Uint8List.fromList(zipped);
  }

  void _setSheetRange(Archive archive, String sheet, String range) {
    final path = 'xl/worksheets/$sheet.xml';
    final file = archive.findFile(path)!;
    final xml = utf8
        .decode(file.content as List<int>)
        .replaceFirst(
          RegExp(r'<dimension ref="[^"]*"\s*/>'),
          '<dimension ref="$range"/>',
        );
    final bytes = utf8.encode(xml);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  Future<bool> save(
    AttendanceMonth month,
    AttendanceReportFormat format, {
    required bool includeSummary,
  }) async {
    final bytes = await generate(month, format, includeSummary: includeSummary);
    final location = await FileSaver.instance.saveAs(
      name: 'Attendance-${attendanceDate(month.month).substring(0, 7)}',
      bytes: bytes,
      fileExtension: format.extension,
      mimeType: MimeType.custom,
      customMimeType: format.mimeType,
    );
    return location != null && location.isNotEmpty;
  }
}
