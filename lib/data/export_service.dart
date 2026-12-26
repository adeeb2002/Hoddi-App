import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/formatters.dart';
import '../models/order.dart';

/// خدمة تصدير تقارير الطلبات إلى CSV و PDF بالكامل بدون إنترنت
class ExportService {
  /// تصدير قائمة الطلبات إلى ملف CSV بترميز UTF-8 BOM ليعمل بالعربية في Excel
  Future<File> exportOrdersCsv({
    required List<ShopOrder> orders,
    required String currencySymbol,
  }) async {
    final buffer = StringBuffer();
    // إضافة BOM لضمان عرض الأحرف العربية بشكل سليم في Excel
    buffer.write('\uFEFF');
    buffer.writeln(
      'رقم الطلب,اسم الزبون,رقم الهاتف,مكان التوصيل,تاريخ الطلب,موعد التسليم,عدد القطع,الحالة,الإجمالي ($currencySymbol),المدفوع ($currencySymbol),المتبقي ($currencySymbol),ملاحظات',
    );

    for (final o in orders) {
      buffer.writeln([
        o.id ?? '',
        _csvEscape(o.customerName),
        _csvEscape(o.customerPhone),
        _csvEscape(o.customerAddress),
        AppFormatters.date(o.orderDate),
        AppFormatters.date(o.expectedDeliveryDate),
        o.totalPieces,
        _csvEscape(o.status.arabicLabel),
        o.totalPrice.toStringAsFixed(2),
        o.paidAmount.toStringAsFixed(2),
        o.remainingBalance.toStringAsFixed(2),
        _csvEscape(o.notes),
      ].join(','));
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final reportsDir = Directory(p.join(docsDir.path, 'reports'));
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }

    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final file = File(p.join(reportsDir.path, 'orders_report_$stamp.csv'));
    await file.writeAsBytes(utf8.encode(buffer.toString()), flush: true);
    return file;
  }

  String _csvEscape(String value) {
    final sanitized = value.replaceAll('"', '""').replaceAll('\n', ' ');
    return '"$sanitized"';
  }

  /// تصدير تقرير الطلبات إلى PDF عربي RTL باستخدام خط Cairo المدمج محلياً
  Future<File> exportOrdersPdf({
    required List<ShopOrder> orders,
    required String currencySymbol,
    String title = 'تقرير الطلبات - متجر الهوديز والتطريز',
  }) async {
    final regularData = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Cairo-Bold.ttf');
    final regularFont = pw.Font.ttf(regularData);
    final boldFont = pw.Font.ttf(boldData);

    // استبدال رمز الشيكل بكلمة "شيكل" في PDF لضمان عدم ظهور مربع مفقود في الخط
    final pdfCurrency = currencySymbol == '₪' ? 'شيكل' : currencySymbol;

    final pdf = pw.Document();

    final double totalSum = orders
        .where((o) => o.status.dbValue != 'cancelled')
        .fold(0.0, (s, o) => s + o.totalPrice);
    final double paidSum = orders
        .where((o) => o.status.dbValue != 'cancelled')
        .fold(0.0, (s, o) => s + o.paidAmount);
    final double remSum = totalSum - paidSum;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(
          base: regularFont,
          bold: boldFont,
        ),
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(
              title,
              style: pw.TextStyle(
                font: boldFont,
                fontSize: 16,
                color: PdfColors.indigo800,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'تاريخ التقرير: ${AppFormatters.dateTime(DateTime.now())}  |  عدد الطلبات: ${orders.length}',
              style: pw.TextStyle(font: regularFont, fontSize: 10),
            ),
            pw.Divider(),
          ],
        ),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'الإجمالي (بدون الملغي): ${totalSum.toStringAsFixed(0)} $pdfCurrency',
                  style: pw.TextStyle(font: boldFont, fontSize: 10),
                ),
                pw.Text(
                  'المدفوع: ${paidSum.toStringAsFixed(0)} $pdfCurrency',
                  style: pw.TextStyle(font: boldFont, fontSize: 10),
                ),
                pw.Text(
                  'المتبقي: ${remSum.toStringAsFixed(0)} $pdfCurrency',
                  style: pw.TextStyle(
                    font: boldFont,
                    fontSize: 10,
                    color: PdfColors.red700,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            context: context,
            headerDirection: pw.TextDirection.rtl,
            tableDirection: pw.TextDirection.rtl,
            headers: [
              'المتبقي',
              'الإجمالي',
              'الحالة',
              'التسليم',
              'القطع',
              'العنوان',
              'الهاتف',
              'الزبون',
              '#',
            ],
            headerStyle: pw.TextStyle(
              font: boldFont,
              fontSize: 9,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.indigo700),
            cellStyle: pw.TextStyle(font: regularFont, fontSize: 9),
            cellAlignment: pw.Alignment.center,
            data: orders.map((o) {
              return [
                '${o.remainingBalance.toStringAsFixed(0)} $pdfCurrency',
                '${o.totalPrice.toStringAsFixed(0)} $pdfCurrency',
                o.status.arabicLabel,
                AppFormatters.date(o.expectedDeliveryDate),
                '${o.totalPieces}',
                o.customerAddress.isEmpty ? '-' : o.customerAddress,
                o.customerPhone,
                o.customerName,
                '${o.id ?? ''}',
              ];
            }).toList(),
          ),
        ],
      ),
    );

    final docsDir = await getApplicationDocumentsDirectory();
    final reportsDir = Directory(p.join(docsDir.path, 'reports'));
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }

    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final file = File(p.join(reportsDir.path, 'orders_report_$stamp.pdf'));
    await file.writeAsBytes(await pdf.save(), flush: true);
    return file;
  }
}
