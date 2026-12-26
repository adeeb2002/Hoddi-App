import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/formatters.dart';
import '../core/hoodie_colors.dart';
import '../core/image_storage.dart';
import '../models/product.dart';
import '../providers/inventory_provider.dart';
import '../widgets/app_image.dart';

/// شاشة إضافة أو تعديل منتج (هودي)
class ProductFormScreen extends ConsumerStatefulWidget {
  final Product? product;

  const ProductFormScreen({super.key, this.product});

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _colorCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _sellCtrl;
  late final TextEditingController _sCtrl;
  late final TextEditingController _mCtrl;
  late final TextEditingController _lCtrl;
  late final TextEditingController _xlCtrl;
  late final TextEditingController _xxlCtrl;
  late final TextEditingController _xxxlCtrl;

  String? _imagePath;
  String? _imageUrl;
  bool _saving = false;

  bool get _isEditing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _colorCtrl = TextEditingController(text: p?.color ?? '');
    _costCtrl = TextEditingController(
      text: p != null ? p.costPrice.toString() : '',
    );
    _sellCtrl = TextEditingController(
      text: p != null ? p.sellingPrice.toString() : '',
    );
    _sCtrl = TextEditingController(text: '${p?.qtyS ?? 0}');
    _mCtrl = TextEditingController(text: '${p?.qtyM ?? 0}');
    _lCtrl = TextEditingController(text: '${p?.qtyL ?? 0}');
    _xlCtrl = TextEditingController(text: '${p?.qtyXL ?? 0}');
    _xxlCtrl = TextEditingController(text: '${p?.qtyXXL ?? 0}');
    _xxxlCtrl = TextEditingController(text: '${p?.qtyXXXL ?? 0}');
    _imagePath = p?.imagePath;
    _imageUrl = p?.imageUrl;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _colorCtrl.dispose();
    _costCtrl.dispose();
    _sellCtrl.dispose();
    _sCtrl.dispose();
    _mCtrl.dispose();
    _lCtrl.dispose();
    _xlCtrl.dispose();
    _xxlCtrl.dispose();
    _xxxlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    final saved = await LocalImageStorage.pickAndSaveImage(
      source: source,
      folder: 'products',
    );
    if (saved != null) {
      setState(() {
        _imagePath = saved;
        _imageUrl = null;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final now = DateTime.now();
      final cost = AppFormatters.tryParseDouble(_costCtrl.text) ?? 0.0;
      final sell = AppFormatters.tryParseDouble(_sellCtrl.text) ?? 0.0;
      final product = Product(
        id: widget.product?.id,
        syncId: widget.product?.syncId,
        name: _nameCtrl.text.trim(),
        color: _colorCtrl.text.trim(),
        imagePath: _imagePath,
        imageUrl: _imageUrl,
        costPrice: cost,
        sellingPrice: sell,
        qtyS: AppFormatters.tryParseInt(_sCtrl.text) ?? 0,
        qtyM: AppFormatters.tryParseInt(_mCtrl.text) ?? 0,
        qtyL: AppFormatters.tryParseInt(_lCtrl.text) ?? 0,
        qtyXL: AppFormatters.tryParseInt(_xlCtrl.text) ?? 0,
        qtyXXL: AppFormatters.tryParseInt(_xxlCtrl.text) ?? 0,
        qtyXXXL: AppFormatters.tryParseInt(_xxxlCtrl.text) ?? 0,
        createdAt: widget.product?.createdAt ?? now,
        updatedAt: now,
      );

      if (_isEditing) {
        await ref.read(productsProvider.notifier).updateProduct(product);
      } else {
        await ref.read(productsProvider.notifier).addProduct(product);
      }

      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEditing ? 'تم تحديث بيانات المنتج' : 'تمت إضافة المنتج للمخزون',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ المنتج: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = LocalImageStorage.exists(_imagePath) ||
        (_imageUrl != null && _imageUrl!.trim().isNotEmpty);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'تعديل المنتج' : 'إضافة منتج جديد'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // صورة اختيارية محفوظة محلياً وتُرفع تلقائياً عند الاتصال
            Center(
              child: Column(
                children: [
                  AppImage(
                    localPath: _imagePath,
                    remoteUrl: _imageUrl,
                    width: 120,
                    height: 120,
                    borderRadius: BorderRadius.circular(16),
                    fallbackIcon: Icons.checkroom_rounded,
                    fallbackIconSize: 48,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _pickImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('من المعرض'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _pickImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('الكاميرا'),
                      ),
                      if (hasImage)
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _imagePath = null;
                            _imageUrl = null;
                          }),
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          label: const Text(
                            'إزالة',
                            style: TextStyle(color: Colors.red),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'اسم الموديل / النوع *',
                hintText: 'مثال: هودي قطن ثقيل أوفرسايز',
                counterText: '',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'يرجى إدخال اسم الموديل' : null,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                HoodieColorSwatch(
                  colorName: _colorCtrl.text,
                  size: 56,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _colorCtrl,
                    maxLength: 100,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'اللون *',
                      hintText: 'مثال: أسود، بيج، كحلي',
                      counterText: '',
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'يرجى إدخال اللون' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: HoodieColors.presets.map((preset) {
                final selected = _colorCtrl.text.trim() == preset.name;
                return ChoiceChip(
                  avatar: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: preset.color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                  label: Text(preset.name),
                  selected: selected,
                  onSelected: (_) {
                    setState(() {
                      _colorCtrl.text = preset.name;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _costCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'سعر التكلفة *'),
                    validator: (v) {
                      final d = AppFormatters.tryParseDouble(v);
                      if (d == null || d < 0) return 'سعر غير صالح';
                      if (d > 10000000) return 'السعر كبير جداً';
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _sellCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'سعر البيع *'),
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
            const SizedBox(height: 20),
            const Text(
              'الكميات المتوفرة لكل مقاس',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _qtyField('S', _sCtrl)),
                const SizedBox(width: 8),
                Expanded(child: _qtyField('M', _mCtrl)),
                const SizedBox(width: 8),
                Expanded(child: _qtyField('L', _lCtrl)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _qtyField('XL', _xlCtrl)),
                const SizedBox(width: 8),
                Expanded(child: _qtyField('XXL', _xxlCtrl)),
                const SizedBox(width: 8),
                Expanded(child: _qtyField('XXXL', _xxxlCtrl)),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(_isEditing ? 'حفظ التعديلات' : 'إضافة المنتج'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _qtyField(String label, TextEditingController ctrl) {
    return TextFormField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      decoration: InputDecoration(labelText: 'مقاس $label'),
      validator: (v) {
        final n = AppFormatters.tryParseInt(v);
        if (n == null || n < 0) return 'رقم غير صالح';
        if (n > 1000000) return 'الكمية كبيرة جداً';
        return null;
      },
    );
  }
}
