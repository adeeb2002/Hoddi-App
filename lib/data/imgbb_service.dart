import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/image_storage.dart';

/// خدمة رفع الصور المضغوطة إلى ImgBB وإرجاع الرابط المباشر لحفظه في Firebase
class ImgbbService {
  static const String defaultApiKey = 'af33820276aaa4314c6169f1bb387d7b';
  static const String _uploadEndpoint = 'https://api.imgbb.com/1/upload';

  final String apiKey;
  final http.Client _client;

  ImgbbService({
    this.apiKey = defaultApiKey,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// ضغط الصورة ورفعها إلى ImgBB ثم إرجاع رابطها السحابي المباشر
  Future<String?> uploadImageFile(File file, {String? name}) async {
    if (!await file.exists()) return null;

    try {
      final rawBytes = await file.readAsBytes();
      final compressedBytes = await LocalImageStorage.compressImageBytes(
        rawBytes,
      );
      final b64 = base64Encode(compressedBytes);

      final response = await _client
          .post(
            Uri.parse(_uploadEndpoint),
            body: {
              'key': apiKey,
              'image': b64,
              if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
            },
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        debugPrint('ImgBB upload HTTP ${response.statusCode}: ${response.body}');
        return null;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['success'] != true) return null;

      final data = decoded['data'];
      if (data is! Map<String, dynamic>) return null;

      final url = (data['display_url'] as String?) ?? (data['url'] as String?);
      if (url == null || url.trim().isEmpty) return null;
      return url.trim();
    } catch (e) {
      debugPrint('ImgBB upload failed: $e');
      return null;
    }
  }
}
