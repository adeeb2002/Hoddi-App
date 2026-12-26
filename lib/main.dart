import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/app_theme.dart';
import 'core/firebase_init.dart';
import 'core/image_storage.dart';
import 'providers/settings_provider.dart';
import 'providers/sync_provider.dart';
import 'screens/main_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalImageStorage.initCacheDir();
  await FirebaseInitializer.initializeSafely();
  runApp(const ProviderScope(child: HoodieShopApp()));
}

/// التطبيق الرئيسي لإدارة مخزون وطلبات متجر الهوديز والتطريز (واجهة عربية RTL بالكامل)
class HoodieShopApp extends ConsumerWidget {
  const HoodieShopApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    // تشغيل مراقبة الشبكة والمزامنة السحابية التلقائية فور فتح التطبيق
    ref.watch(syncStatusProvider);

    return MaterialApp(
      title: 'متجر الهوديز والتطريز',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      themeMode: settings.isDarkMode ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const MainShell(),
    );
  }
}
