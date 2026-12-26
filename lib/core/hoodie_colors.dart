import 'package:flutter/material.dart';

/// خيار لون هودي معرف مسبقاً
class HoodieColorOption {
  final String name;
  final Color color;

  const HoodieColorOption(this.name, this.color);
}

/// ألوان الهوديات الشائعة وأداة تحويل اسم اللون إلى لون مرئي
class HoodieColors {
  static const List<HoodieColorOption> presets = [
    HoodieColorOption('أسود', Color(0xFF1A1A1A)),
    HoodieColorOption('أبيض', Color(0xFFFFFFFF)),
    HoodieColorOption('سكري', Color(0xFFF5F1E6)),
    HoodieColorOption('بيج', Color(0xFFD6C2A3)),
    HoodieColorOption('جملي', Color(0xFFC19A6B)),
    HoodieColorOption('رمادي', Color(0xFF8E8E93)),
    HoodieColorOption('رمادي فاتح', Color(0xFFC7C7CC)),
    HoodieColorOption('فحمي', Color(0xFF3A3A3C)),
    HoodieColorOption('كحلي', Color(0xFF1B2A4A)),
    HoodieColorOption('أزرق', Color(0xFF2563EB)),
    HoodieColorOption('سماوي', Color(0xFF60A5FA)),
    HoodieColorOption('زيتي', Color(0xFF556B2F)),
    HoodieColorOption('أخضر', Color(0xFF16A34A)),
    HoodieColorOption('تركواز', Color(0xFF0D9488)),
    HoodieColorOption('عنابي', Color(0xFF7F1D1D)),
    HoodieColorOption('أحمر', Color(0xFFDC2626)),
    HoodieColorOption('وردي', Color(0xFFF472B6)),
    HoodieColorOption('خوخي', Color(0xFFFDBA74)),
    HoodieColorOption('بني', Color(0xFF6D4C41)),
    HoodieColorOption('بنفسجي', Color(0xFF7C3AED)),
    HoodieColorOption('أصفر', Color(0xFFEAB308)),
    HoodieColorOption('برتقالي', Color(0xFFEA580C)),
  ];

  static final Map<String, Color> _colorMap = {
    // عربي
    'اسود': const Color(0xFF1A1A1A),
    'سودا': const Color(0xFF1A1A1A),
    'ابيض': const Color(0xFFFFFFFF),
    'بيضه': const Color(0xFFFFFFFF),
    'سكري': const Color(0xFFF5F1E6),
    'اوف وايت': const Color(0xFFF5F1E6),
    'اوفوايت': const Color(0xFFF5F1E6),
    'كريمي': const Color(0xFFF5F1E6),
    'بيج': const Color(0xFFD6C2A3),
    'جملي': const Color(0xFFC19A6B),
    'كملي': const Color(0xFFC19A6B),
    'كاكي': const Color(0xFFBDB76B),
    'رمادي': const Color(0xFF8E8E93),
    'رصاصي': const Color(0xFF8E8E93),
    'سلفر': const Color(0xFFC7C7CC),
    'فضي': const Color(0xFFC7C7CC),
    'رمادي فاتح': const Color(0xFFC7C7CC),
    'رمادي غامق': const Color(0xFF3A3A3C),
    'فحمي': const Color(0xFF3A3A3C),
    'كحلي': const Color(0xFF1B2A4A),
    'نيلي': const Color(0xFF1B2A4A),
    'ازرق': const Color(0xFF2563EB),
    'سماوي': const Color(0xFF60A5FA),
    'تركواز': const Color(0xFF0D9488),
    'تيفاني': const Color(0xFF14B8A6),
    'زيتي': const Color(0xFF556B2F),
    'اخضر': const Color(0xFF16A34A),
    'اخضر غامق': const Color(0xFF14532D),
    'فستقي': const Color(0xFF84CC16),
    'نعناعي': const Color(0xFF6EE7B7),
    'عنابي': const Color(0xFF7F1D1D),
    'نبيتي': const Color(0xFF7F1D1D),
    'خمري': const Color(0xFF7F1D1D),
    'احمر': const Color(0xFFDC2626),
    'وردي': const Color(0xFFF472B6),
    'زهري': const Color(0xFFF472B6),
    'بينك': const Color(0xFFF472B6),
    'فوشي': const Color(0xFFDB2777),
    'خوخي': const Color(0xFFFDBA74),
    'مشمشي': const Color(0xFFFDBA74),
    'بني': const Color(0xFF6D4C41),
    'شوكولاته': const Color(0xFF4E342E),
    'كاكاو': const Color(0xFF5D4037),
    'بنفسجي': const Color(0xFF7C3AED),
    'موف': const Color(0xFF8B5CF6),
    'ليلكي': const Color(0xFFC4B5FD),
    'اصفر': const Color(0xFFEAB308),
    'كموني': const Color(0xFFCA8A04),
    'خردلي': const Color(0xFFCA8A04),
    'برتقالي': const Color(0xFFEA580C),
    // English
    'black': const Color(0xFF1A1A1A),
    'white': const Color(0xFFFFFFFF),
    'off white': const Color(0xFFF5F1E6),
    'off-white': const Color(0xFFF5F1E6),
    'cream': const Color(0xFFF5F1E6),
    'beige': const Color(0xFFD6C2A3),
    'camel': const Color(0xFFC19A6B),
    'khaki': const Color(0xFFBDB76B),
    'gray': const Color(0xFF8E8E93),
    'grey': const Color(0xFF8E8E93),
    'light gray': const Color(0xFFC7C7CC),
    'light grey': const Color(0xFFC7C7CC),
    'charcoal': const Color(0xFF3A3A3C),
    'dark gray': const Color(0xFF3A3A3C),
    'dark grey': const Color(0xFF3A3A3C),
    'navy': const Color(0xFF1B2A4A),
    'blue': const Color(0xFF2563EB),
    'sky': const Color(0xFF60A5FA),
    'sky blue': const Color(0xFF60A5FA),
    'turquoise': const Color(0xFF0D9488),
    'teal': const Color(0xFF0D9488),
    'olive': const Color(0xFF556B2F),
    'green': const Color(0xFF16A34A),
    'maroon': const Color(0xFF7F1D1D),
    'burgundy': const Color(0xFF7F1D1D),
    'red': const Color(0xFFDC2626),
    'pink': const Color(0xFFF472B6),
    'peach': const Color(0xFFFDBA74),
    'brown': const Color(0xFF6D4C41),
    'purple': const Color(0xFF7C3AED),
    'violet': const Color(0xFF7C3AED),
    'yellow': const Color(0xFFEAB308),
    'orange': const Color(0xFFEA580C),
  };

  static String _normalize(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// إرجاع اللون المقابل لاسم اللون أو كود Hex، أو null إذا لم يُعرف
  static Color? resolve(String colorName) {
    final trimmed = colorName.trim();
    if (trimmed.isEmpty) return null;

    // دعم كود Hex مثل #1A1A1A أو 1A1A1A
    final hexMatch = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(trimmed);
    if (hexMatch != null) {
      final value = int.parse(hexMatch.group(1)!, radix: 16);
      return Color(0xFF000000 | value);
    }

    final normalized = _normalize(trimmed);
    final direct = _colorMap[normalized];
    if (direct != null) return direct;

    // مطابقة جزئية للأسماء المركبة مثل "أزرق غامق" أو "بيج فاتح"
    for (final entry in _colorMap.entries) {
      if (normalized.contains(entry.key)) {
        return entry.value;
      }
    }
    return null;
  }

  /// اختيار لون متباين للأيقونة أو النص فوق لون الخلفية
  static Color contrastingForeground(Color background) {
    return ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : const Color(0xFF1F2937);
  }
}

/// مربع/أيقونة إظهار لون الهودي بشكل واضح في بطاقة المخزون أو النموذج
class HoodieColorSwatch extends StatelessWidget {
  final String colorName;
  final double size;
  final double borderRadius;
  final IconData icon;

  const HoodieColorSwatch({
    super.key,
    required this.colorName,
    this.size = 64,
    this.borderRadius = 12,
    this.icon = Icons.checkroom_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = HoodieColors.resolve(colorName);
    final theme = Theme.of(context);
    final bgColor = resolved ?? theme.colorScheme.surfaceContainerHighest;
    final fgColor = resolved != null
        ? HoodieColors.contrastingForeground(resolved)
        : theme.colorScheme.onSurfaceVariant;
    final borderColor = resolved != null
        ? (ThemeData.estimateBrightnessForColor(resolved) == Brightness.light
              ? Colors.black.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.16))
        : theme.colorScheme.outlineVariant;

    return Tooltip(
      message: colorName.trim().isEmpty ? 'لون الهودي' : 'اللون: $colorName',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: borderColor, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          resolved != null ? icon : Icons.palette_outlined,
          size: size * 0.5,
          color: fgColor,
        ),
      ),
    );
  }
}
