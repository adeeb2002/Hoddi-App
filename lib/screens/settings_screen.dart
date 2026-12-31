import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../core/formatters.dart';
import '../data/firebase_sync_service.dart';
import '../providers/dashboard_provider.dart';
import '../providers/database_provider.dart';
import '../providers/inventory_provider.dart';
import '../providers/orders_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/sync_provider.dart';
import '../widgets/confirm_dialog.dart';

/// شاشة الإعدادات والنسخ الاحتياطي المحلي وتصدير التقارير (بدون إنترنت)
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final syncState = ref.watch(syncStatusProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات والنسخ الاحتياطي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // قسم المزامنة السحابية التلقائية (Firebase + ImgBB)
          const Text(
            'المزامنة السحابية التلقائية (Firebase + ImgBB)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.cloud_sync_outlined),
                  title: const Text('تفعيل المزامنة السحابية التلقائية'),
                  subtitle: Text(_syncStatusText(syncState)),
                  value: settings.cloudSyncEnabled,
                  onChanged: (v) =>
                      ref.read(settingsProvider.notifier).setCloudSyncEnabled(v),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.storefront_outlined),
                  title: const Text('معرف المتجر للمزامنة (Shop ID)'),
                  subtitle: Text(
                    'المتجر الحالي: ${settings.shopId} (استخدم نفس المعرف على الأجهزة المرتبطة)',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _editShopId(settings.shopId),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    syncState.phase == SyncPhase.syncing
                        ? Icons.sync
                        : Icons.cloud_upload_outlined,
                  ),
                  title: const Text('حالة المزامنة'),
                  subtitle: Text(
                    syncState.lastSyncAt != null
                        ? 'آخر مزامنة: ${AppFormatters.dateTime(syncState.lastSyncAt!)}'
                        : (syncState.pendingCount > 0
                            ? 'تعديلات بانتظار الإنترنت: ${syncState.pendingCount}'
                            : 'تتم المزامنة تلقائياً فور توفر الإنترنت'),
                  ),
                  trailing: syncState.isFirebaseReady &&
                          settings.cloudSyncEnabled
                      ? TextButton(
                          onPressed: syncState.phase == SyncPhase.syncing
                              ? null
                              : () async {
                                  await ref
                                      .read(syncStatusProvider.notifier)
                                      .syncNow(forceAttempt: true);
                                  if (!context.mounted) return;
                                  final after = ref.read(syncStatusProvider);
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: Text(_syncStatusText(after)),
                                      ),
                                    );
                                },
                          child: const Text('مزامنة الآن'),
                        )
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // قسم المظهر والمخزون والعملة
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: const Text('الوضع الداكن'),
                  subtitle: const Text('تبديل المظهر بين الفاتح والداكن'),
                  value: settings.isDarkMode,
                  onChanged: (v) =>
                      ref.read(settingsProvider.notifier).setDarkMode(v),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.currency_exchange_rounded),
                  title: const Text('رمز العملة'),
                  subtitle: Text('العملة الحالية: ${settings.currencySymbol}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _editCurrency(settings.currencySymbol),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text('الحد الأدنى لتنبيه المخزون'),
                  subtitle: Text(
                    'يظهر باللون البرتقالي عند وصول الكمية إلى ${settings.lowStockThreshold} أو أقل',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _editThreshold(settings.lowStockThreshold),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // قسم النسخ الاحتياطي المحلي JSON
          const Text(
            'النسخ الاحتياطي المحلي (JSON)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('تصدير نسخة احتياطية كاملة'),
                  subtitle: const Text(
                    'حفظ جميع البيانات محلياً في ملف JSON مع إمكانية مشاركته يدوياً',
                  ),
                  onTap: _busy ? null : _exportBackup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.restore_page_outlined,
                    color: Colors.orange,
                  ),
                  title: const Text('استيراد نسخة احتياطية'),
                  subtitle: const Text(
                    'استعادة البيانات من ملف JSON سابق (يستبدل البيانات الحالية)',
                  ),
                  onTap: _busy ? null : _importBackup,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // قسم تصدير تقارير الطلبات (PDF و CSV بدون إنترنت)
          const Text(
            'تصدير تقارير الطلبات (يعمل بدون إنترنت)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.picture_as_pdf_outlined,
                    color: Colors.red,
                  ),
                  title: const Text('تصدير تقرير الطلبات إلى PDF'),
                  subtitle: const Text('ملف PDF عربي منسق جاهز للحفظ أو المشاركة'),
                  onTap: _busy ? null : _exportPdf,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.table_chart_outlined,
                    color: Colors.green,
                  ),
                  title: const Text('تصدير تقرير الطلبات إلى CSV'),
                  subtitle: const Text('ملف جدول بيانات متوافق مع Excel'),
                  onTap: _busy ? null : _exportCsv,
                ),
              ],
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
          ],
          const SizedBox(height: 20),
          Text(
            'يعمل هذا التطبيق محلياً بشكل كامل بدون إنترنت (تعديل وإضافة وحذف الطلبات والمخزون)، ويقوم بالمزامنة السحابية تلقائياً مع Firebase فور توفر الإنترنت.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  String _syncStatusText(SyncStatusState s) {
    switch (s.phase) {
      case SyncPhase.notConfigured:
        return 'ملفات Firebase غير مهيأة على هذا الجهاز — يعمل التطبيق محلياً بأمان';
      case SyncPhase.disabled:
        return 'المزامنة السحابية متوقفة حالياً';
      case SyncPhase.offline:
        return s.pendingCount > 0
            ? 'أوفلاين — ${s.pendingCount} تعديلات ستُرفع تلقائياً عند الاتصال'
            : 'لا يوجد إنترنت حالياً — ستتم المزامنة تلقائياً عند الاتصال';
      case SyncPhase.syncing:
        return 'جاري ضغط ومزامنة البيانات والصور مع Firebase وImgBB...';
      case SyncPhase.synced:
        return 'مربوط تلقائياً بمشروع Firebase وImgBB بدون الحاجة لإيميل على الجهاز';
      case SyncPhase.error:
        return 'تعذرت المزامنة: ${s.errorMessage ?? ''}';
    }
  }

  Future<void> _editShopId(String current) async {
    final ctrl = TextEditingController(text: current);
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('معرف المتجر للمزامنة'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: ctrl,
            maxLength: 128,
            decoration: const InputDecoration(
              labelText: 'Shop ID',
              hintText: 'مثال: hoodie_shop_main',
              helperText:
                  'استخدم أحرفاً إنجليزية أو أرقاماً أو (- و _) فقط (4 أحرف فأكثر)',
              counterText: '',
            ),
            validator: (v) {
              final s = v?.trim() ?? '';
              if (s.length < 4) return 'يجب أن لا يقل المعرف عن 4 أحرف';
              if (s == 'main_shop') return 'هذا الاسم محجوز، اختر معرفاً آخر';
              if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(s)) {
                return 'يُسمح فقط بالأحرف الإنجليزية والأرقام و - و _';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(ctx).pop(ctrl.text.trim());
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && result.isNotEmpty) {
      await ref.read(settingsProvider.notifier).setShopId(result);
    }
  }

  Future<void> _editCurrency(String current) async {
    final ctrl = TextEditingController(text: current);
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تغيير رمز العملة'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: ctrl,
                maxLength: 10,
                decoration: const InputDecoration(
                  labelText: 'رمز العملة',
                  hintText: 'مثال: ₪ أو \$ أو د.أ',
                  counterText: '',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'يرجى إدخال رمز العملة' : null,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: ['₪', '\$', 'د.أ', 'ر.س', 'ج.م']
                    .map(
                      (sym) => ActionChip(
                        label: Text(sym),
                        onPressed: () => ctrl.text = sym,
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(ctx).pop(ctrl.text.trim());
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && result.isNotEmpty) {
      await ref.read(settingsProvider.notifier).setCurrencySymbol(result);
    }
  }

  Future<void> _editThreshold(int current) async {
    final ctrl = TextEditingController(text: '$current');
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الحد الأدنى لتنبيه المخزون'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'عدد القطع',
              hintText: 'مثال: 3',
            ),
            validator: (v) {
              final parsed = AppFormatters.tryParseInt(v);
              if (parsed == null || parsed < 0) {
                return 'أدخل عدداً صحيحاً موجباً أو صفراً';
              }
              if (parsed > 100000) return 'العدد كبير جداً';
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(ctx).pop(AppFormatters.tryParseInt(ctrl.text)!);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null) {
      await ref.read(settingsProvider.notifier).setLowStockThreshold(result);
      ref.invalidate(lowStockSizesProvider);
      ref.invalidate(dashboardStatsProvider);
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _busy = true);
    try {
      final settings = ref.read(settingsProvider);
      final file =
          await ref.read(backupServiceProvider).exportToJsonFile(settings);
      if (!mounted) return;
      await _showFileReadyDialog(
        title: 'تم إنشاء النسخة الاحتياطية',
        file: file,
        shareText: 'نسخة احتياطية - متجر الهوديز والتطريز',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل التصدير: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'تحذير قبل الاستيراد',
      message:
          'استيراد نسخة احتياطية سيقوم بحذف واستبدال جميع المنتجات والطلبات والسجلات الحالية بالبيانات الموجودة في الملف.\nهل تريد المتابعة؟',
      confirmText: 'اختيار الملف والمتابعة',
    );
    if (!confirmed) return;

    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final filePath = picked?.path;
    if (filePath == null) return;

    setState(() => _busy = true);
    try {
      final importedSettings = await ref
          .read(backupServiceProvider)
          .importFromJsonFile(File(filePath));
      if (importedSettings != null) {
        await ref
            .read(settingsProvider.notifier)
            .applyImportedSettings(importedSettings);
      }

      // تحديث جميع المزودات بعد الاستعادة
      ref.invalidate(productsProvider);
      ref.invalidate(ordersProvider);
      ref.invalidate(stockMovementsProvider);
      ref.invalidate(soldOutSizesProvider);
      ref.invalidate(lowStockSizesProvider);
      ref.invalidate(dashboardStatsProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم استيراد النسخة الاحتياطية بنجاح')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل استيراد النسخة الاحتياطية: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPdf() async {
    setState(() => _busy = true);
    try {
      final orders = await ref.read(orderRepositoryProvider).getAllOrders();
      final currency = ref.read(settingsProvider).currencySymbol;
      final file = await ref.read(exportServiceProvider).exportOrdersPdf(
            orders: orders,
            currencySymbol: currency,
          );
      if (!mounted) return;
      await _showFileReadyDialog(
        title: 'تم إنشاء تقرير PDF',
        file: file,
        shareText: 'تقرير الطلبات PDF - متجر الهوديز والتطريز',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل تصدير PDF: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    setState(() => _busy = true);
    try {
      final orders = await ref.read(orderRepositoryProvider).getAllOrders();
      final currency = ref.read(settingsProvider).currencySymbol;
      final file = await ref.read(exportServiceProvider).exportOrdersCsv(
            orders: orders,
            currencySymbol: currency,
          );
      if (!mounted) return;
      await _showFileReadyDialog(
        title: 'تم إنشاء ملف CSV',
        file: file,
        shareText: 'تقرير الطلبات CSV - متجر الهوديز والتطريز',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل تصدير CSV: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showFileReadyDialog({
    required String title,
    required File file,
    required String shareText,
  }) async {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text('تم حفظ الملف محلياً في:\n${file.path}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إغلاق'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await SharePlus.instance.share(
                ShareParams(files: [XFile(file.path)], text: shareText),
              );
            },
            icon: const Icon(Icons.share_outlined),
            label: const Text('مشاركة الملف'),
          ),
        ],
      ),
    );
  }
}
