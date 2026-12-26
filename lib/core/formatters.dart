import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

/// دوال مساعدة لتنسيق العملة والتواريخ وفتح الاتصال والواتساب
class AppFormatters {
  /// تحويل الأرقام العربية/الفارسية والفاصلة العربية إلى أرقام إنجليزية قياسية قبل التحليل
  static String normalizeNumberInput(String input) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';
    final buffer = StringBuffer();
    for (final ch in input.trim().runes) {
      final s = String.fromCharCode(ch);
      final arIdx = arabicDigits.indexOf(s);
      if (arIdx != -1) {
        buffer.write(arIdx);
        continue;
      }
      final faIdx = persianDigits.indexOf(s);
      if (faIdx != -1) {
        buffer.write(faIdx);
        continue;
      }
      if (s == '،' || s == '٫' || s == ',') {
        buffer.write('.');
        continue;
      }
      buffer.write(s);
    }
    return buffer.toString();
  }

  /// تحليل رقم عشري بأمان مع دعم الأرقام العربية
  static double? tryParseDouble(String? input) {
    if (input == null) return null;
    final normalized = normalizeNumberInput(input);
    if (normalized.isEmpty) return null;
    return double.tryParse(normalized);
  }

  /// تحليل رقم صحيح بأمان مع دعم الأرقام العربية
  static int? tryParseInt(String? input) {
    if (input == null) return null;
    final normalized = normalizeNumberInput(input);
    if (normalized.isEmpty) return null;
    return int.tryParse(normalized);
  }

  /// تنسيق المبلغ المالي مع رمز العملة
  static String money(double amount, String currencySymbol) {
    final bool isWhole = amount == amount.roundToDouble();
    final formatter = isWhole
        ? NumberFormat('#,##0', 'en_US')
        : NumberFormat('#,##0.##', 'en_US');
    return '${formatter.format(amount)} $currencySymbol';
  }

  /// تنسيق التاريخ بصيغة واضحة (يوم/شهر/سنة)
  static String date(DateTime dt) {
    return DateFormat('yyyy/MM/dd', 'en_US').format(dt);
  }

  /// تنسيق التاريخ والوقت للسجل الزمني
  static String dateTime(DateTime dt) {
    return DateFormat('yyyy/MM/dd - HH:mm', 'en_US').format(dt);
  }

  /// تنسيق اسم الشهر بالعربية للرسم البياني
  static String monthLabel(int year, int month) {
    const months = [
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    if (month < 1 || month > 12) return '$month/$year';
    return '${months[month - 1]} $year';
  }

  /// فتح تطبيق الاتصال الهاتفي
  static Future<bool> callPhone(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleaned.isEmpty) return false;
    final uri = Uri(scheme: 'tel', path: cleaned);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// فتح محادثة واتساب مع الزبون
  static Future<bool> openWhatsApp(String phone, {String? message}) async {
    var digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return false;

    // تحويل الرقم المحلي (مثل 059... أو 050...) إلى صيغة دولية تلقائياً إذا بدأ بـ 0
    if (digits.startsWith('00')) {
      digits = digits.substring(2);
    } else if (digits.startsWith('0') && digits.length == 10) {
      // أرقام فلسطين 059/056 أو الداخل 050/052/053/054/058
      if (digits.startsWith('059') || digits.startsWith('056')) {
        digits = '970${digits.substring(1)}';
      } else {
        digits = '972${digits.substring(1)}';
      }
    }

    final encodedMsg = message != null && message.isNotEmpty
        ? '?text=${Uri.encodeComponent(message)}'
        : '';
    final uri = Uri.parse('https://wa.me/$digits$encodedMsg');
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
