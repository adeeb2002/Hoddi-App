import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// مُهيئ Firebase الآمن: يربط التطبيق تلقائياً عبر DefaultFirebaseOptions
/// ويعمل بسلاسة في الوضع المحلي إذا لم يكن النظام مدعوماً (مثل بيئات الاختبار).
class FirebaseInitializer {
  static bool _initialized = false;
  static String? _lastError;

  static bool get isInitialized => _initialized;
  static String? get lastError => _lastError;

  static Future<bool> initializeSafely() async {
    if (_initialized) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      _initialized = true;
      _lastError = null;
      return true;
    } catch (e) {
      _initialized = false;
      _lastError = e.toString();
      debugPrint('Firebase initialization skipped or failed: $e');
      return false;
    }
  }
}
