import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/enums.dart';
import '../providers/dashboard_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/monthly_sales_chart.dart';
import '../widgets/sync_status_badge.dart';
import 'low_and_sold_out_screen.dart';
import 'orders_due_out_screen.dart';

/// الشاشة الرئيسية (لوحة التحكم والملخصات المالية والمخزنية)
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(dashboardStatsProvider);
    final settings = ref.watch(settingsProvider);
    final cur = settings.currencySymbol;

    return Scaffold(
      appBar: AppBar(
        title: const Text('متجر الهوديز والتطريز'),
        actions: [
          const SyncStatusBadge(),
          IconButton(
            tooltip: 'تحديث الإحصائيات',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(dashboardStatsProvider),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(dashboardStatsProvider),
        child: statsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => ListView(
            children: [
              const SizedBox(height: 80),
              Center(child: Text('حدث خطأ في تحميل البيانات: $err')),
            ],
          ),
          data: (stats) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // بطاقة إجمالي المخزون وتوزيعه حسب المقاس
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Row(
                                children: [
                                  Icon(Icons.checkroom_rounded, size: 22),
                                  SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'إجمالي الهوديز بالمخزون',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primaryContainer,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '${stats.totalStockPieces} قطعة',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: HoodieSize.values.map((size) {
                            final q = stats.stockBySize[size] ?? 0;
                            return Chip(
                              label: Text(
                                '${size.label}: $q',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // شبكة البطاقات الإحصائية
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.15,
                  children: [
                    _SummaryCard(
                      title: 'مقاسات نافدة (0)',
                      value: '${stats.soldOutSizesCount}',
                      subtitle: 'قريب النفاد: ${stats.lowStockSizesCount}',
                      icon: Icons.warning_amber_rounded,
                      color: AppTheme.dangerColor,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const LowAndSoldOutScreen(
                            initialShowSoldOut: true,
                          ),
                        ),
                      ),
                    ),
                    _SummaryCard(
                      title: 'الطلبات النشطة',
                      value: '${stats.activeOrdersCount}',
                      subtitle: AppFormatters.money(
                        stats.activeOrdersTotal,
                        cur,
                      ),
                      icon: Icons.pending_actions_rounded,
                      color: Colors.blue,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const OrdersDueOutScreen(),
                        ),
                      ),
                    ),
                    _SummaryCard(
                      title: 'بانتظار التسليم / متأخر',
                      value: '${stats.awaitingDeliveryCount}',
                      subtitle:
                          'متأخر: ${stats.overdueOrdersCount} • مؤجل: ${stats.postponedOrdersCount}',
                      icon: Icons.local_shipping_outlined,
                      color: stats.overdueOrdersCount > 0
                          ? AppTheme.dangerColor
                          : Colors.teal,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const OrdersDueOutScreen(),
                        ),
                      ),
                    ),
                    _SummaryCard(
                      title: 'الطلبات المسلمة',
                      value: '${stats.deliveredOrdersCount}',
                      subtitle: AppFormatters.money(
                        stats.deliveredOrdersTotal,
                        cur,
                      ),
                      icon: Icons.check_circle_outline_rounded,
                      color: AppTheme.successColor,
                    ),
                    _SummaryCard(
                      title: 'إجمالي المبيعات',
                      value: AppFormatters.money(
                        stats.allNonCancelledTotal,
                        cur,
                      ),
                      subtitle: 'بدون الطلبات الملغاة',
                      icon: Icons.point_of_sale_rounded,
                      color: AppTheme.primaryColor,
                    ),
                    _SummaryCard(
                      title: 'ديون عند الزبائن',
                      value: AppFormatters.money(
                        stats.outstandingBalances,
                        cur,
                      ),
                      subtitle: 'المبالغ المتبقية للتحصيل',
                      icon: Icons.account_balance_wallet_outlined,
                      color: AppTheme.warningColor,
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // بطاقة الربح التقريبي للطلبات المسلمة
                Card(
                  color: AppTheme.successColor.withValues(alpha: 0.1),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: AppTheme.successColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: AppTheme.successColor,
                      child: Icon(Icons.trending_up, color: Colors.white),
                    ),
                    title: const Text(
                      'الربح التقريبي للطلبات المسلمة',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'سعر البيع والإضافات مطروحاً منه تكلفة الهوديز',
                    ),
                    trailing: Text(
                      AppFormatters.money(
                        stats.deliveredApproximateProfit,
                        cur,
                      ),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.successColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // الرسم البياني للمبيعات الشهرية
                MonthlySalesChart(
                  points: stats.monthlySales,
                  currencySymbol: cur,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const _SummaryCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 18, color: color),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
