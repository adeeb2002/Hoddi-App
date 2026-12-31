import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/firebase_sync_service.dart';
import '../providers/sync_provider.dart';

/// شارة مدمجة لعرض حالة المزامنة السحابية التلقائية في الشريط العلوي
class SyncStatusBadge extends ConsumerWidget {
  const SyncStatusBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncStatusProvider);

    final (IconData icon, Color color, String label) = switch (syncState.phase) {
      SyncPhase.synced => (
          Icons.cloud_done_outlined,
          Colors.green,
          'متزامن',
        ),
      SyncPhase.syncing => (
          Icons.sync,
          Theme.of(context).colorScheme.primary,
          'مزامنة...',
        ),
      SyncPhase.offline => (
          Icons.cloud_off_outlined,
          Colors.orange,
          syncState.pendingCount > 0
              ? 'أوفلاين (${syncState.pendingCount})'
              : 'أوفلاين',
        ),
      SyncPhase.notConfigured => (
          Icons.cloud_queue_outlined,
          Colors.grey,
          'محلي',
        ),
      SyncPhase.disabled => (
          Icons.sync_disabled_outlined,
          Colors.grey,
          'متوقف',
        ),
      SyncPhase.error => (
          Icons.cloud_off_outlined,
          Colors.red,
          'خطأ',
        ),
    };

    return Tooltip(
      message: _tooltipText(syncState),
      child: InkWell(
        onTap: () async {
          if (syncState.phase == SyncPhase.syncing) return;

          if (syncState.isFirebaseReady &&
              syncState.phase != SyncPhase.disabled) {
            await ref
                .read(syncStatusProvider.notifier)
                .syncNow(forceAttempt: true);
            if (!context.mounted) return;
            final after = ref.read(syncStatusProvider);
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(_tooltipText(after))),
              );
          } else {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(_tooltipText(syncState))),
              );
          }
        },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (syncState.phase == SyncPhase.syncing)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: color,
                  ),
                )
              else
                Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _tooltipText(SyncStatusState s) {
    switch (s.phase) {
      case SyncPhase.synced:
        return 'متصل ومتزامن تلقائياً مع Firebase وImgBB';
      case SyncPhase.syncing:
        return 'جاري ضغط ومزامنة البيانات والصور مع Firebase وImgBB...';
      case SyncPhase.offline:
        return s.pendingCount > 0
            ? 'لا يوجد إنترنت — محفوظ محلياً (${s.pendingCount} تعديلات ستُرفع تلقائياً عند الاتصال)'
            : 'لا يوجد إنترنت — التطبيق يعمل محلياً وسيتم المزامنة تلقائياً عند توفر الاتصال';
      case SyncPhase.notConfigured:
        return 'التطبيق يعمل محلياً (لم يتم تهيئة Firebase على هذا الجهاز)';
      case SyncPhase.disabled:
        return 'المزامنة السحابية معطلة من الإعدادات';
      case SyncPhase.error:
        return 'تعذرت المزامنة: ${s.errorMessage ?? 'خطأ غير معروف'}';
    }
  }
}
