import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/formatters.dart';
import '../core/image_storage.dart';
import '../models/enums.dart';
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/payment.dart';
import '../models/product.dart';
import '../providers/database_provider.dart';
import '../providers/inventory_provider.dart';
import '../providers/orders_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/app_image.dart';
import '../widgets/confirm_dialog.dart';

/// شاشة إنشاء طلب جديد أو تعديل طلب قائم مع فحص المخزون والتحذير عند النقص
class OrderFormScreen extends ConsumerStatefulWidget {
  final OrderDetails? existingDetails;

  const OrderFormScreen({super.key, this.existingDetails});

  @override
  ConsumerState<OrderFormScreen> createState() => _OrderFormScreenState();
}

class _EditableOrderItem {
  String? syncId;
  Product? product;
  int? originalProductId;
  String fallbackProductName;
  String fallbackProductColor;
  HoodieSize size;
  int quantity;
  double unitPrice;
  double unitCost;
  String embroideryDescription;
  String? designImagePath;
  String? designImageUrl;
  String? productImagePath;
  String? productImageUrl;

  _EditableOrderItem({
    this.syncId,
    required this.product,
    this.originalProductId,
    this.fallbackProductName = '',
    this.fallbackProductColor = '',
    this.size = HoodieSize.m,
    this.quantity = 1,
    required this.unitPrice,
    double? unitCost,
    this.embroideryDescription = '',
    this.designImagePath,
    this.designImageUrl,
    this.productImagePath,
    this.productImageUrl,
  }) : unitCost = unitCost ?? product?.costPrice ?? 0;

  String get displayName => product?.name ?? fallbackProductName;
  String get displayColor => product?.color ?? fallbackProductColor;
  String? get effectiveLocalImage => designImagePath ?? product?.imagePath ?? productImagePath;
  String? get effectiveRemoteImage => designImageUrl ?? product?.imageUrl ?? productImageUrl;
}

class _OrderFormScreenState extends ConsumerState<OrderFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _notesCtrl;
  late final TextEditingController _depositCtrl;
  late final TextEditingController _totalPriceCtrl;
  late final TextEditingController _remainingCtrl;

  late DateTime _orderDate;
  late DateTime _deliveryDate;
  final List<_EditableOrderItem> _items = [];
  final List<Payment> _payments = [];
  bool _initializedItems = false;
  bool _hasCustomTotalPrice = false;
  bool _remainingEditedManually = false;
  bool _saving = false;

  bool get _isEditing => widget.existingDetails != null;
  double get _existingExtrasTotal => widget.existingDetails?.extrasTotal ?? 0.0;
  double get _paymentsTotal => _payments.fold(0.0, (s, p) => s + p.amount);

  String _formatNum(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    final existing = widget.existingDetails?.order;
    _nameCtrl = TextEditingController(text: existing?.customerName ?? '');
    _phoneCtrl = TextEditingController(text: existing?.customerPhone ?? '');
    _addressCtrl =
        TextEditingController(text: existing?.customerAddress ?? '');
    _notesCtrl = TextEditingController(text: existing?.notes ?? '');
    _depositCtrl = TextEditingController(text: '0');

    if (_isEditing) {
      final details = widget.existingDetails!;
      _payments.addAll(details.payments);
      final expectedAuto = details.itemsTotal + details.extrasTotal;
      _hasCustomTotalPrice = (existing!.totalPrice - expectedAuto).abs() > 0.009;
      _totalPriceCtrl =
          TextEditingController(text: _formatNum(existing.totalPrice));
      _remainingCtrl =
          TextEditingController(text: _formatNum(existing.remainingBalance));
    } else {
      _totalPriceCtrl = TextEditingController(text: '0');
      _remainingCtrl = TextEditingController(text: '0');
    }

    final now = DateTime.now();
    _orderDate = existing?.orderDate ?? now;
    _deliveryDate =
        existing?.expectedDeliveryDate ?? now.add(const Duration(days: 4));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _notesCtrl.dispose();
    _depositCtrl.dispose();
    _totalPriceCtrl.dispose();
    _remainingCtrl.dispose();
    super.dispose();
  }

  void _initItemsIfNeeded(List<Product> products) {
    if (_initializedItems) return;
    _initializedItems = true;

    if (_isEditing) {
      for (final item in widget.existingDetails!.items) {
        final matched = products.cast<Product?>().firstWhere(
              (p) => p?.id == item.productId,
              orElse: () => null,
            );
        _items.add(
          _EditableOrderItem(
            syncId: item.syncId,
            product: matched,
            originalProductId: item.productId,
            fallbackProductName: item.productName,
            fallbackProductColor: item.productColor,
            size: item.size,
            quantity: item.quantity,
            unitPrice: item.unitPrice,
            unitCost: item.unitCost,
            embroideryDescription: item.embroideryDescription,
            designImagePath: item.designImagePath,
            designImageUrl: item.designImageUrl,
            productImagePath: item.productImagePath,
            productImageUrl: item.productImageUrl,
          ),
        );
      }
    } else if (products.isNotEmpty) {
      _items.add(
        _EditableOrderItem(
          product: products.first,
          unitPrice: products.first.sellingPrice,
        ),
      );
    }
  }

  double get _computedItemsTotal =>
      _items.fold(0.0, (sum, i) => sum + (i.unitPrice * i.quantity));

  void _syncFinanceAfterItemsOrPaymentsChange() {
    if (!_isEditing) return;
    if (!_hasCustomTotalPrice) {
      final autoTotal = _computedItemsTotal + _existingExtrasTotal;
      _totalPriceCtrl.text = _formatNum(autoTotal);
    }
    if (!_remainingEditedManually) {
      final total = double.tryParse(_totalPriceCtrl.text.trim()) ??
          (_computedItemsTotal + _existingExtrasTotal);
      _remainingCtrl.text = _formatNum(total - _paymentsTotal);
    }
  }

  /// مواءمة قائمة الدفعات إذا عدّل صاحب المتجر "المتبقي على الزبون" مباشرة
  List<Payment> _reconcilePayments(
    List<Payment> source,
    double targetPaid,
    int orderId,
  ) {
    final currentSum = source.fold<double>(0, (s, p) => s + p.amount);
    final diff = targetPaid - currentSum;
    if (diff.abs() <= 0.009) return source;

    if (diff > 0) {
      return [
        Payment(
          orderId: orderId,
          amount: diff,
          paymentDate: DateTime.now(),
          note: 'تعديل الرصيد المتبقي',
        ),
        ...source,
      ];
    }

    double toReduce = -diff;
    final adjusted = <Payment>[];
    for (final p in source) {
      if (toReduce <= 0.009) {
        adjusted.add(p);
        continue;
      }
      if (p.amount <= toReduce + 0.009) {
        toReduce -= p.amount;
      } else {
        adjusted.add(
          Payment(
            id: p.id,
            orderId: p.orderId,
            amount: p.amount - toReduce,
            paymentDate: p.paymentDate,
            note: p.note,
          ),
        );
        toReduce = 0;
      }
    }
    return adjusted;
  }

  Future<void> _openPaymentDialog({int? editIndex}) async {
    final existing = editIndex != null ? _payments[editIndex] : null;
    final amountCtrl = TextEditingController(
      text: existing != null ? _formatNum(existing.amount) : '',
    );
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    DateTime paymentDate = existing?.paymentDate ?? DateTime.now();
    final dlgKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(editIndex == null ? 'إضافة دفعة مالية' : 'تعديل الدفعة'),
          content: Form(
            key: dlgKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'قيمة الدفعة *'),
                  validator: (v) {
                    final d = AppFormatters.tryParseDouble(v);
                    if (d == null || d <= 0) return 'أدخل مبلغاً أكبر من صفر';
                    if (d > 10000000) return 'المبلغ يتجاوز الحد المسموح';
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: paymentDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                      locale: const Locale('ar'),
                    );
                    if (picked != null) {
                      setDlgState(() => paymentDate = picked);
                    }
                  },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('التاريخ: ${AppFormatters.date(paymentDate)}'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: noteCtrl,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظة (اختياري)',
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (!dlgKey.currentState!.validate()) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('حفظ الدفعة'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      final parsedAmount = AppFormatters.tryParseDouble(amountCtrl.text);
      if (parsedAmount != null) {
        final newPayment = Payment(
          id: existing?.id,
          orderId: widget.existingDetails!.order.id!,
          amount: parsedAmount,
          paymentDate: paymentDate,
          note: noteCtrl.text.trim(),
        );
        setState(() {
          _remainingEditedManually = false;
          if (editIndex == null) {
            _payments.insert(0, newPayment);
          } else {
            _payments[editIndex] = newPayment;
          }
          _syncFinanceAfterItemsOrPaymentsChange();
        });
      }
    }

    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _pickDate({required bool isDelivery}) async {
    final initial = isDelivery ? _deliveryDate : _orderDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      locale: const Locale('ar'),
    );
    if (picked == null) return;
    setState(() {
      if (isDelivery) {
        _deliveryDate = picked;
      } else {
        _orderDate = picked;
      }
    });
  }

  Future<void> _openItemDialog({
    required List<Product> products,
    int? editIndex,
  }) async {
    if (products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إضافة منتجات في المخزون أولاً قبل إنشاء طلب.'),
        ),
      );
      return;
    }

    final existing = editIndex != null ? _items[editIndex] : null;
    Product selectedProduct = existing?.product ?? products.first;
    HoodieSize selectedSize = existing?.size ?? HoodieSize.m;
    final qtyCtrl = TextEditingController(text: '${existing?.quantity ?? 1}');
    final priceCtrl = TextEditingController(
      text: '${existing?.unitPrice ?? selectedProduct.sellingPrice}',
    );
    final embCtrl = TextEditingController(
      text: existing?.embroideryDescription ?? '',
    );
    String? designImg = existing?.designImagePath;
    String? designUrl = existing?.designImageUrl;
    final dialogFormKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final avail = selectedProduct.qtyForSize(selectedSize);
          return AlertDialog(
            title: Text(editIndex == null ? 'إضافة قطعة للطلب' : 'تعديل القطعة'),
            content: SingleChildScrollView(
              child: Form(
                key: dialogFormKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: selectedProduct.id,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الهودي *'),
                      items: products
                          .map(
                            (p) => DropdownMenuItem<int>(
                              value: p.id,
                              child: Text(
                                '${p.name} (${p.color})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (id) {
                        final found = products.firstWhere((p) => p.id == id);
                        setDlgState(() {
                          selectedProduct = found;
                          priceCtrl.text = found.sellingPrice.toString();
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<HoodieSize>(
                      initialValue: selectedSize,
                      decoration: InputDecoration(
                        labelText: 'المقاس * (المتوفر: $avail)',
                      ),
                      items: HoodieSize.values
                          .map(
                            (s) => DropdownMenuItem(
                              value: s,
                              child: Text(
                                '${s.label} (متوفر: ${selectedProduct.qtyForSize(s)})',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (s) {
                        if (s != null) setDlgState(() => selectedSize = s);
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration:
                                const InputDecoration(labelText: 'الكمية *'),
                            validator: (v) {
                              final n = AppFormatters.tryParseInt(v);
                              if (n == null || n <= 0) return 'أدخل عدداً صحيحاً';
                              if (n > 100000) return 'الكمية كبيرة جداً';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration:
                                const InputDecoration(labelText: 'سعر القطعة *'),
                            validator: (v) {
                              final d = AppFormatters.tryParseDouble(v);
                              if (d == null || d < 0) return 'سعر غير صالح';
                              if (d > 10000000) return 'السعر كبير جداً';
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: embCtrl,
                      maxLines: 2,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        labelText: 'وصف التطريز',
                        hintText: 'مثل: الاسم على الصدر + شعار على الكم',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                    if ((designImg != null && designImg!.isNotEmpty) ||
                        (designUrl != null && designUrl!.isNotEmpty)) ...[
                      Center(
                        child: Stack(
                          alignment: AlignmentDirectional.topEnd,
                          children: [
                            AppImage(
                              localPath: designImg,
                              remoteUrl: designUrl,
                              width: 110,
                              height: 110,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            IconButton(
                              onPressed: () => setDlgState(() {
                                designImg = null;
                                designUrl = null;
                              }),
                              icon: const Icon(
                                Icons.cancel,
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const Text(
                      'صورة الهودي / التصميم المرفق (اختياري)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final saved =
                                  await LocalImageStorage.pickAndSaveImage(
                                source: ImageSource.gallery,
                                folder: 'designs',
                              );
                              if (saved != null) {
                                setDlgState(() {
                                  designImg = saved;
                                  designUrl = null;
                                });
                              }
                            },
                            icon: const Icon(Icons.photo_library_outlined),
                            label: const Text('المعرض'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final saved =
                                  await LocalImageStorage.pickAndSaveImage(
                                source: ImageSource.camera,
                                folder: 'designs',
                              );
                              if (saved != null) {
                                setDlgState(() {
                                  designImg = saved;
                                  designUrl = null;
                                });
                              }
                            },
                            icon: const Icon(Icons.camera_alt_outlined),
                            label: const Text('الكاميرا'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  if (!dialogFormKey.currentState!.validate()) return;
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('حفظ القطعة'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true) {
      final parsedQty = AppFormatters.tryParseInt(qtyCtrl.text) ?? 1;
      final parsedPrice =
          AppFormatters.tryParseDouble(priceCtrl.text) ?? selectedProduct.sellingPrice;
      final newItem = _EditableOrderItem(
        syncId: existing?.syncId,
        product: selectedProduct,
        originalProductId: selectedProduct.id,
        fallbackProductName: selectedProduct.name,
        fallbackProductColor: selectedProduct.color,
        size: selectedSize,
        quantity: parsedQty,
        unitPrice: parsedPrice,
        unitCost: selectedProduct.costPrice,
        embroideryDescription: embCtrl.text.trim(),
        designImagePath: designImg,
        designImageUrl: designUrl,
        productImagePath: selectedProduct.imagePath,
        productImageUrl: selectedProduct.imageUrl,
      );
      setState(() {
        if (editIndex == null) {
          _items.add(newItem);
        } else {
          _items[editIndex] = newItem;
        }
        _syncFinanceAfterItemsOrPaymentsChange();
      });
    }

    qtyCtrl.dispose();
    priceCtrl.dispose();
    embCtrl.dispose();
  }

  Future<void> _saveOrder() async {
    if (!_formKey.currentState!.validate()) return;
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب إضافة قطعة واحدة على الأقل للطلب.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final orderItems = _items.map((item) {
        return OrderItem(
          syncId: item.syncId,
          productId: item.product?.id ?? item.originalProductId,
          productName:
              item.displayName.isNotEmpty ? item.displayName : 'منتج محذوف',
          productColor: item.displayColor,
          size: item.size,
          quantity: item.quantity,
          embroideryDescription: item.embroideryDescription,
          designImagePath: item.designImagePath,
          designImageUrl: item.designImageUrl,
          unitPrice: item.unitPrice,
          unitCost: item.unitCost,
        );
      }).toList();

      // فحص توفر المخزون قبل الحفظ (باستثناء الطلب الحالي عند التعديل)
      final existingOrder = widget.existingDetails?.order;
      final isCancelledOrder =
          existingOrder?.status == OrderStatus.cancelled;

      if (!isCancelledOrder) {
        final shortages =
            await ref.read(orderRepositoryProvider).checkStockAvailability(
                  orderItems,
                  existingOrderId: existingOrder?.id,
                );
        if (shortages.isNotEmpty && mounted) {
          final proceed = await showStockShortageWarningDialog(
            context,
            shortages,
          );
          if (!proceed) {
            setState(() => _saving = false);
            return;
          }
        }
      }

      if (_isEditing) {
        final finalTotal =
            AppFormatters.tryParseDouble(_totalPriceCtrl.text) ??
                (_computedItemsTotal + _existingExtrasTotal);
        final finalRemaining =
            AppFormatters.tryParseDouble(_remainingCtrl.text) ??
                (finalTotal - _paymentsTotal);
        final targetPaid = (finalTotal - finalRemaining).clamp(0.0, finalTotal);
        final reconciledPayments = _reconcilePayments(
          List<Payment>.from(_payments),
          targetPaid,
          existingOrder!.id!,
        );

        await ref.read(ordersProvider.notifier).updateOrder(
              orderId: existingOrder.id!,
              customerName: _nameCtrl.text.trim(),
              customerPhone: _phoneCtrl.text.trim(),
              customerAddress: _addressCtrl.text.trim(),
              orderDate: _orderDate,
              expectedDeliveryDate: _deliveryDate,
              newItems: orderItems,
              notes: _notesCtrl.text.trim(),
              customTotalPrice: finalTotal,
              updatedPayments: reconciledPayments,
            );
      } else {
        final deposit = AppFormatters.tryParseDouble(_depositCtrl.text) ?? 0.0;
        await ref.read(ordersProvider.notifier).createOrder(
              customerName: _nameCtrl.text.trim(),
              customerPhone: _phoneCtrl.text.trim(),
              customerAddress: _addressCtrl.text.trim(),
              orderDate: _orderDate,
              expectedDeliveryDate: _deliveryDate,
              items: orderItems,
              initialDeposit: deposit,
              notes: _notesCtrl.text.trim(),
            );
      }

      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEditing
                ? 'تم تعديل الطلب وإعادة احتساب المخزون'
                : 'تم حفظ الطلب وخصم الكميات من المخزون',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ الطلب: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(productsProvider);
    final currency = ref.watch(settingsProvider).currencySymbol;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'تعديل الطلب #${widget.existingDetails!.order.id}' : 'إضافة طلب جديد'),
      ),
      body: productsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (products) {
          _initItemsIfNeeded(products);

          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'اسم الزبون *',
                    prefixIcon: Icon(Icons.person_outline),
                    counterText: '',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'يرجى إدخال اسم الزبون'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phoneCtrl,
                  maxLength: 50,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف *',
                    prefixIcon: Icon(Icons.phone_outlined),
                    hintText: '0599123456',
                    counterText: '',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'يرجى إدخال رقم الهاتف'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _addressCtrl,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'عنوان الزبون / مكان التوصيل',
                    prefixIcon: Icon(Icons.location_on_outlined),
                    hintText: 'مثال: غزة - الرمال - شارع عمر المختار',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDate(isDelivery: false),
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text(
                          'تاريخ الطلب:\n${AppFormatters.date(_orderDate)}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDate(isDelivery: true),
                        icon: const Icon(Icons.event_available_outlined),
                        label: Text(
                          'موعد التسليم:\n${AppFormatters.date(_deliveryDate)}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // قسم القطع المطلوبة
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'القطع المطلوبة',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => _openItemDialog(products: products),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة قطعة'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_items.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'لم تتم إضافة أي قطعة بعد.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ...List.generate(_items.length, (i) {
                  final item = _items[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: (item.effectiveLocalImage != null ||
                              item.effectiveRemoteImage != null)
                          ? AppImage(
                              localPath: item.effectiveLocalImage,
                              remoteUrl: item.effectiveRemoteImage,
                              width: 44,
                              height: 44,
                              borderRadius: BorderRadius.circular(8),
                            )
                          : CircleAvatar(child: Text(item.size.label)),
                      title: Text(
                        '${item.displayName.isNotEmpty ? item.displayName : 'منتج'} (${item.displayColor}) × ${item.quantity}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'السعر: ${AppFormatters.money(item.unitPrice * item.quantity, currency)} (${AppFormatters.money(item.unitPrice, currency)} للقطعة)',
                          ),
                          if (item.embroideryDescription.isNotEmpty)
                            Text('التطريز: ${item.embroideryDescription}'),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _openItemDialog(
                              products: products,
                              editIndex: i,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.red,
                            ),
                            onPressed: () => setState(() {
                              _items.removeAt(i);
                              _syncFinanceAfterItemsOrPaymentsChange();
                            }),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 12),

                if (!_isEditing) ...[
                  TextFormField(
                    controller: _depositCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'العربون / المبلغ المدفوع مقدماً ($currency)',
                      prefixIcon: const Icon(Icons.payments_outlined),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final d = AppFormatters.tryParseDouble(v);
                      if (d == null || d < 0) return 'أدخل مبلغاً صحيحاً';
                      if (d > 10000000) return 'المبلغ يتجاوز الحد المسموح';
                      if (_items.isNotEmpty && d > _computedItemsTotal + 0.009) {
                        return 'العربون لا يمكن أن يتجاوز مجموع سعر القطع';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                ] else ...[
                  _buildEditFinanceSection(currency),
                  const SizedBox(height: 12),
                ],

                TextFormField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات عامة على الطلب',
                    prefixIcon: Icon(Icons.note_outlined),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),

                Card(
                  color: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.4),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'مجموع سعر القطع:',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          AppFormatters.money(_computedItemsTotal, currency),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                FilledButton.icon(
                  onPressed: _saving ? null : _saveOrder,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: Text(
                    _isEditing ? 'حفظ التعديلات' : 'حفظ الطلب وخصم المخزون',
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// قسم تعديل السعر والدفعات المالية والمبلغ المتبقي على الزبون في شاشة التعديل
  Widget _buildEditFinanceSection(String currency) {
    final total = AppFormatters.tryParseDouble(_totalPriceCtrl.text) ?? 0.0;
    final rem = AppFormatters.tryParseDouble(_remainingCtrl.text) ??
        (total - _paymentsTotal);
    final effectivePaid = total - rem;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'تعديل السعر والدفعات المالية',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _hasCustomTotalPrice = false;
                      _remainingEditedManually = false;
                      _syncFinanceAfterItemsOrPaymentsChange();
                    });
                  },
                  icon: const Icon(Icons.calculate_outlined, size: 18),
                  label: const Text('حساب تلقائي'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _totalPriceCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'سعر الطلبية الإجمالي ($currency) *',
                prefixIcon: const Icon(Icons.sell_outlined),
                helperText: _existingExtrasTotal > 0
                    ? 'مجموع القطع (${_formatNum(_computedItemsTotal)}) + إضافات (${_formatNum(_existingExtrasTotal)})'
                    : 'مجموع القطع: ${_formatNum(_computedItemsTotal)} $currency',
              ),
              onChanged: (v) {
                _hasCustomTotalPrice = true;
                final parsed = AppFormatters.tryParseDouble(v);
                if (parsed != null && !_remainingEditedManually) {
                  _remainingCtrl.text = _formatNum(parsed - _paymentsTotal);
                }
                setState(() {});
              },
              validator: (v) {
                final d = AppFormatters.tryParseDouble(v);
                if (d == null || d < 0) return 'أدخل سعراً صحيحاً';
                if (d > 10000000) return 'السعر يتجاوز الحد المسموح';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _remainingCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'كم ضايل على الزبون (المتبقي) ($currency) *',
                prefixIcon: const Icon(Icons.account_balance_wallet_outlined),
                helperText:
                    'المدفوع بعد الحفظ: ${AppFormatters.money(effectivePaid < 0 ? 0 : effectivePaid, currency)}',
              ),
              onChanged: (_) {
                _remainingEditedManually = true;
                setState(() {});
              },
              validator: (v) {
                final d = AppFormatters.tryParseDouble(v);
                if (d == null || d < 0) return 'أدخل مبلغاً صحيحاً';
                final currentTotal =
                    AppFormatters.tryParseDouble(_totalPriceCtrl.text) ?? 0.0;
                if (d > currentTotal + 0.009) {
                  return 'المتبقي لا يمكن أن يتجاوز سعر الطلبية الإجمالي';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'الدفعات المالية (${_payments.length})',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () => _openPaymentDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('إضافة دفعة'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_payments.isEmpty)
              Text(
                'لا توجد دفعات مسجلة. (المدفوع المسجل: ${AppFormatters.money(_paymentsTotal, currency)})',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              )
            else
              ...List.generate(_payments.length, (idx) {
                final p = _payments[idx];
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Theme.of(context)
                          .dividerColor
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: ListTile(
                    dense: true,
                    title: Text(
                      AppFormatters.money(p.amount, currency),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      p.note.isEmpty
                          ? AppFormatters.date(p.paymentDate)
                          : '${AppFormatters.date(p.paymentDate)} • ${p.note}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 19),
                          tooltip: 'تعديل الدفعة',
                          onPressed: () => _openPaymentDialog(editIndex: idx),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 19,
                            color: Colors.red,
                          ),
                          tooltip: 'حذف الدفعة',
                          onPressed: () {
                            setState(() {
                              _remainingEditedManually = false;
                              _payments.removeAt(idx);
                              _syncFinanceAfterItemsOrPaymentsChange();
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
