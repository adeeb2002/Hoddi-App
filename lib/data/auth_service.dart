import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../core/firebase_init.dart';

/// خدمة المصادقة التلقائية الصامتة عبر Firebase Auth
/// تتيح للتطبيق المزامنة على أي هاتف تلقائياً بدون الحاجة لتسجيل دخول يدوي أو وجود إيميل على الجهاز
class AuthService {
  Stream<User?> authStateChanges() {
    if (!FirebaseInitializer.isInitialized) {
      return Stream.value(null);
    }
    return FirebaseAuth.instance.authStateChanges();
  }

  User? get currentUser {
    if (!FirebaseInitializer.isInitialized) return null;
    return FirebaseAuth.instance.currentUser;
  }

  /// تسجيل دخول تلقائي صامت (Anonymous Auth) إذا لم تكن هناك جلسة نشطة
  Future<User?> ensureSignedInSilently() async {
    if (!FirebaseInitializer.isInitialized) return null;
    final existing = FirebaseAuth.instance.currentUser;
    if (existing != null) return existing;
    try {
      final cred = await FirebaseAuth.instance.signInAnonymously();
      return cred.user;
    } catch (e) {
      debugPrint('Silent Firebase auth failed: $e');
      return null;
    }
  }
}
