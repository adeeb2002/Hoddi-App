import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// خدمة حفظ وضغط الصور محلياً لضمان سرعة العرض والرفع حتى على الإنترنت الضعيف
class LocalImageStorage {
  static final ImagePicker _picker = ImagePicker();
  static Directory? _cacheDir;
  static final Set<String> _downloadingUrls = {};

  /// تهيئة مجلد الكاش المحلي للصور المحملة من الإنترنت
  static Future<void> initCacheDir() async {
    if (_cacheDir != null) return;
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docsDir.path, 'cached_images'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
    } catch (_) {}
  }

  /// إرجاع مسار الكاش المحلي للرابط إذا سبق تنزيله
  static File? getCachedFileSync(String? url) {
    if (_cacheDir == null || url == null || url.trim().isEmpty) return null;
    final key = base64Url.encode(utf8.encode(url.trim())).replaceAll('=', '');
    final safeName = key.length > 80 ? key.substring(0, 80) : key;
    final file = File(p.join(_cacheDir!.path, '$safeName.jpg'));
    return file.existsSync() ? file : null;
  }

  /// تنزيل وحفظ الصورة من الرابط في الخلفية لتعمل لاحقاً بدون إنترنت
  static Future<File?> cacheRemoteImage(String url) async {
    await initCacheDir();
    if (_cacheDir == null) return null;
    final trimmed = url.trim();
    if (!trimmed.startsWith('http')) return null;

    final existing = getCachedFileSync(trimmed);
    if (existing != null) return existing;
    if (_downloadingUrls.contains(trimmed)) return null;

    _downloadingUrls.add(trimmed);
    try {
      final res = await http
          .get(Uri.parse(trimmed))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final key = base64Url.encode(utf8.encode(trimmed)).replaceAll('=', '');
        final safeName = key.length > 80 ? key.substring(0, 80) : key;
        final file = File(p.join(_cacheDir!.path, '$safeName.jpg'));
        await file.writeAsBytes(res.bodyBytes, flush: true);
        return file;
      }
    } catch (_) {
    } finally {
      _downloadingUrls.remove(trimmed);
    }
    return null;
  }

  /// اختيار صورة من المعرض أو الكاميرا وضغطها وحفظها في مجلد التطبيق المحلي
  static Future<String?> pickAndSaveImage({
    required ImageSource source,
    String folder = 'hoodie_images',
  }) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 75,
        maxWidth: 1200,
      );
      if (picked == null) return null;

      final rawBytes = await File(picked.path).readAsBytes();
      final compressed = await compressImageBytes(rawBytes);

      final docsDir = await getApplicationDocumentsDirectory();
      final targetDir = Directory(p.join(docsDir.path, folder));
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }

      final fileName = 'img_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final destPath = p.join(targetDir.path, fileName);

      await File(destPath).writeAsBytes(compressed, flush: true);
      return destPath;
    } catch (_) {
      return null;
    }
  }

  /// ضغط بايتات الصورة في Isolate منفصل لتصغير الحجم وتسريع الفتح والرفع على الشبكات الضعيفة
  static Future<Uint8List> compressImageBytes(
    Uint8List rawBytes, {
    int maxDimension = 900,
    int quality = 62,
    int targetMaxBytes = 160 * 1024,
  }) async {
    try {
      return await Isolate.run(
        () => _compressInIsolate(
          rawBytes,
          maxDimension: maxDimension,
          quality: quality,
          targetMaxBytes: targetMaxBytes,
        ),
      );
    } catch (_) {
      return rawBytes;
    }
  }

  static Uint8List _compressInIsolate(
    Uint8List rawBytes, {
    required int maxDimension,
    required int quality,
    required int targetMaxBytes,
  }) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return rawBytes;

    var processed = img.bakeOrientation(decoded);
    if (processed.width > maxDimension || processed.height > maxDimension) {
      if (processed.width >= processed.height) {
        processed = img.copyResize(processed, width: maxDimension);
      } else {
        processed = img.copyResize(processed, height: maxDimension);
      }
    }

    var encoded = Uint8List.fromList(img.encodeJpg(processed, quality: quality));

    // إذا كان الحجم لا يزال كبيراً نضغط أكثر ليعمل بسلاسة على الإنترنت الضعيف
    if (encoded.length > targetMaxBytes) {
      final smallerDim = (maxDimension * 0.78).round();
      if (processed.width > smallerDim || processed.height > smallerDim) {
        processed = processed.width >= processed.height
            ? img.copyResize(processed, width: smallerDim)
            : img.copyResize(processed, height: smallerDim);
      }
      encoded = Uint8List.fromList(img.encodeJpg(processed, quality: 45));
    }

    return encoded.length < rawBytes.length ? encoded : rawBytes;
  }

  /// التحقق من وجود ملف الصورة محلياً
  static bool exists(String? path) {
    if (path == null || path.trim().isEmpty) return false;
    return File(path).existsSync();
  }
}
