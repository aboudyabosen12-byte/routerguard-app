import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';

class ReportExportService {
  static Future<File> generateCsvReport({
    required QuotaPlan quota,
    required List<NetworkDevice> devices,
    required List<AppLogEntry> logs,
  }) async {
    final buf = StringBuffer();
    // UTF-8 BOM so Microsoft Excel displays Arabic cleanly
    buf.write('\uFEFF');
    final nowStr = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
    buf.writeln('تقرير راوتر جارد الشهري,$nowStr');
    buf.writeln('إعداد المطور,عبده هانى - 01003454792');
    buf.writeln('الباقة,${quota.planName}');
    buf.writeln('إجمالي الباقة (GB),${quota.totalGb.toStringAsFixed(1)}');
    buf.writeln('المستهلك (GB),${quota.usedGb.toStringAsFixed(1)}');
    buf.writeln('المتبقي (GB),${quota.remainingGb.toStringAsFixed(1)}');
    buf.writeln('المسموح يومياً (GB),${quota.dailyAllowanceGb.toStringAsFixed(2)}');
    buf.writeln();
    buf.writeln('=== الأجهزة ===');
    buf.writeln('الاسم,الشركة,IP,MAC,الحالة,مهم,موثوق,استهلاك اليوم (GB),استهلاك الشهر (GB),حد السرعة (Mbps),الكوتا اليومية (GB)');
    for (final d in devices) {
      final status = d.isBlocked ? 'محظور' : (d.isOnline ? 'متصل' : 'غير متصل');
      String esc(String s) => '"${s.replaceAll('"', '""')}"';
      buf.writeln([
        esc(d.name),
        esc(d.vendor),
        d.ip,
        d.mac,
        status,
        d.isImportant ? 'نعم' : 'لا',
        d.isTrusted ? 'نعم' : 'لا',
        d.todayUsedGb.toStringAsFixed(2),
        d.monthUsedGb.toStringAsFixed(2),
        d.speedLimitMbps?.toStringAsFixed(1) ?? 'بلا حد',
        d.dailyLimitGb?.toStringAsFixed(1) ?? 'بلا حد',
      ].join(','));
    }
    buf.writeln();
    buf.writeln('=== سجل الأحداث ===');
    buf.writeln('الوقت,التصنيف,العنوان,التفاصيل');
    for (final log in logs.take(150)) {
      String esc(String s) => '"${s.replaceAll('"', '""')}"';
      buf.writeln([
        DateFormat('yyyy-MM-dd HH:mm:ss').format(log.timestamp),
        esc(log.category.labelAr),
        esc(log.title),
        esc(log.details),
      ].join(','));
    }

    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/routerguard_report_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.csv',
    );
    await file.writeAsString(buf.toString(), flush: true);
    return file;
  }

  static Future<File> generatePdfReport({
    required QuotaPlan quota,
    required List<NetworkDevice> devices,
    required List<AppLogEntry> logs,
    required LineStats lineStats,
  }) async {
    final regularData =
        await rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf');
    final boldData =
        await rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf');
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);

    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );
    final nowStr = DateFormat('yyyy/MM/dd - HH:mm').format(DateTime.now());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        header: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 12),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColors.teal700, width: 1.5),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'تقرير راوتر جارد - إدارة الشبكة',
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.teal800,
                    ),
                  ),
                  pw.Text(
                    'تاريخ الإصدار: $nowStr',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                  ),
                ],
              ),
              pw.Text(
                'المطور عبده هانى • 01003454792',
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.grey800,
                ),
              ),
            ],
          ),
        ),
        build: (ctx) => [
          pw.SizedBox(height: 12),
          pw.Text(
            'ملخص الباقة الشهرية',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: PdfColors.grey300),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _statBox('إجمالي الباقة', '${quota.totalGb.toStringAsFixed(0)} GB'),
                _statBox('المستهلك', '${quota.usedGb.toStringAsFixed(1)} GB'),
                _statBox('المتبقي', '${quota.remainingGb.toStringAsFixed(1)} GB'),
                _statBox('المسموح يومياً', '${quota.dailyAllowanceGb.toStringAsFixed(2)} GB'),
                _statBox('أيام متبقية', '${quota.daysUntilRenewal} يوم'),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'كفاءة خط التليفون',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.blueGrey50,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'SNR Down: ${lineStats.snrDownDb} dB (${lineStats.snrRatingAr})  |  '
                  'Attenuation: ${lineStats.attenuationDownDb} dB  |  '
                  'أقصى سرعة: ${lineStats.maxDownMbps} Mbps',
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  lineStats.overallDiagnosisAr,
                  style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey800),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'الأجهزة المسجلة واستهلاكها (${devices.length})',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['الشهر (GB)', 'اليوم (GB)', 'الحالة', 'IP / MAC', 'اسم الجهاز'],
            data: devices.map((d) {
              final st = d.isBlocked ? 'محظور' : (d.isOnline ? 'متصل' : 'غير متصل');
              return [
                d.monthUsedGb.toStringAsFixed(1),
                d.todayUsedGb.toStringAsFixed(2),
                st,
                '${d.ip}\n${d.mac}',
                d.name,
              ];
            }).toList(),
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9.5,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.center,
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'آخر الأحداث والسجلات',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          ...logs.take(25).map(
                (l) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          '• ${l.title} — ${l.details}',
                          style: const pw.TextStyle(fontSize: 8.5),
                        ),
                      ),
                      pw.SizedBox(width: 8),
                      pw.Text(
                        DateFormat('MM/dd HH:mm').format(l.timestamp),
                        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );

    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/routerguard_report_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf',
    );
    await file.writeAsBytes(await pdf.save(), flush: true);
    return file;
  }

  static pw.Widget _statBox(String label, String value) {
    return pw.Column(
      children: [
        pw.Text(value,
            style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.teal800)),
        pw.Text(label,
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
      ],
    );
  }

  static Future<void> shareFile(File file, {String? text}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: text ?? 'تقرير راوتر جارد - المطور عبده هانى 01003454792',
      ),
    );
  }
}
