import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../core/firebase_init.dart';
import 'database_helper.dart';
import 'imgbb_service.dart';

/// حالة المزامنة السحابية للعرض في الواجهة
enum SyncPhase {
  notConfigured,
  disabled,
  offline,
  syncing,
  synced,
  error,
}

class SyncStatusState {
  final SyncPhase phase;
  final bool isOnline;
  final bool isFirebaseReady;
  final int pendingCount;
  final DateTime? lastSyncAt;
  final String? errorMessage;

  const SyncStatusState({
    this.phase = SyncPhase.offline,
    this.isOnline = false,
    this.isFirebaseReady = false,
    this.pendingCount = 0,
    this.lastSyncAt,
    this.errorMessage,
  });

  SyncStatusState copyWith({
    SyncPhase? phase,
    bool? isOnline,
    bool? isFirebaseReady,
    int? pendingCount,
    DateTime? lastSyncAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SyncStatusState(
      phase: phase ?? this.phase,
      isOnline: isOnline ?? this.isOnline,
      isFirebaseReady: isFirebaseReady ?? this.isFirebaseReady,
      pendingCount: pendingCount ?? this.pendingCount,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// محرك المزامنة التلقائية (Offline-First):
/// - يحفظ كل التعديلات في SQLite محلياً فوراً حتى بدون إنترنت.
/// - يراقب حالة الشبكة ويبدأ المزامنة تلقائياً فور توفر الإنترنت.
/// - يرفع الصور إلى Firebase Storage والبيانات إلى Cloud Firestore.
/// - يستقبل التحديثات السحابية لحظياً ويدمجها في SQLite بأحدث وقت تعديل.
class FirebaseSyncService {
  final DatabaseHelper _dbHelper;
  final ImgbbService _imgbbService;
  final void Function()? onRemoteDataApplied;
  final void Function(SyncStatusState state)? onStatusChanged;

  String _shopId;
  bool _enabled;
  bool _started = false;
  bool _syncInProgress = false;
  bool _pendingAnotherRun = false;
  bool _isOnline = false;

  SyncStatusState _state = const SyncStatusState();

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _productsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ordersSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _movementsSub;
  Timer? _debounceTimer;

  FirebaseSyncService(
    this._dbHelper, {
    ImgbbService? imgbbService,
    this._shopId = 'hoodie_shop_main',
    this._enabled = true,
    this.onRemoteDataApplied,
    this.onStatusChanged,
  }) : _imgbbService = imgbbService ?? ImgbbService();

  SyncStatusState get currentState => _state;

  void _emitState(SyncStatusState next) {
    _state = next;
    onStatusChanged?.call(next);
  }

  Future<int> _safePendingCount() async {
    try {
      return await _dbHelper.getPendingSyncCount();
    } catch (_) {
      return 0;
    }
  }

  /// بدء مراقبة الإنترنت والتغييرات المحلية وتشغيل المزامنة التلقائية
  Future<void> start() async {
    if (_started) return;
    _started = true;

    _dbHelper.onLocalDataMutated = _onLocalMutation;

    final pending = await _safePendingCount();
    final firebaseReady = FirebaseInitializer.isInitialized;

    try {
      final initialResults = await Connectivity().checkConnectivity();
      _isOnline = _hasConnection(initialResults);
    } catch (_) {
      _isOnline = false;
    }

    _emitState(
      _state.copyWith(
        isOnline: _isOnline,
        isFirebaseReady: firebaseReady,
        pendingCount: pending,
        phase: _resolveIdlePhase(
          firebaseReady: firebaseReady,
          enabled: _enabled,
          online: _isOnline,
        ),
      ),
    );

    try {
      _connectivitySub =
          Connectivity().onConnectivityChanged.listen((results) async {
        final nowOnline = _hasConnection(results);
        final becameOnline = !_isOnline && nowOnline;
        _isOnline = nowOnline;

        final currentPending = await _dbHelper.getPendingSyncCount();
        _emitState(
          _state.copyWith(
            isOnline: _isOnline,
            pendingCount: currentPending,
            phase: _resolveIdlePhase(
              firebaseReady: FirebaseInitializer.isInitialized,
              enabled: _enabled,
              online: _isOnline,
            ),
          ),
        );

        if (becameOnline && _enabled) {
          await syncNow();
        }
      });
    } catch (_) {
      // في بيئات الاختبار التي لا تدعم قناة الشبكة
    }

    if (firebaseReady && _enabled && _isOnline) {
      await syncNow();
    }
  }

  Future<({bool ok, String? error, bool isNetworkError})>
      _ensureAuthenticated() async {
    if (!FirebaseInitializer.isInitialized) {
      return (ok: false, error: 'لم يتم تهيئة Firebase على هذا الجهاز', isNetworkError: false);
    }
    if (FirebaseAuth.instance.currentUser != null) {
      return (ok: true, error: null, isNetworkError: false);
    }
    try {
      await FirebaseAuth.instance
          .signInAnonymously()
          .timeout(const Duration(seconds: 12));
      if (FirebaseAuth.instance.currentUser != null) {
        return (ok: true, error: null, isNetworkError: false);
      }
      return (
        ok: false,
        error: 'تعذرت المصادقة التلقائية مع Firebase',
        isNetworkError: false,
      );
    } catch (e) {
      debugPrint('Anonymous auth failed: $e');
      final isNet = _isNetworkOrTimeoutError(e);
      String msg = e.toString();
      if (e is FirebaseAuthException && e.code == 'operation-not-allowed') {
        msg =
            'المصادقة المجهولة (Anonymous Auth) غير مفعلة في إعدادات Firebase Authentication';
      }
      return (ok: false, error: msg, isNetworkError: isNet);
    }
  }

  bool _isNetworkOrTimeoutError(Object error) {
    if (error is TimeoutException || error is SocketException) return true;
    final msg = error.toString().toLowerCase();
    return msg.contains('network') ||
        msg.contains('unavailable') ||
        msg.contains('timeout') ||
        msg.contains('socket') ||
        msg.contains('failed host lookup');
  }

  Future<void> updateConfig({
    required String shopId,
    required bool enabled,
  }) async {
    final cleanedShop =
        (shopId.trim().isEmpty || shopId.trim() == 'main_shop')
            ? 'hoodie_shop_main'
            : shopId.trim();
    final changed = cleanedShop != _shopId || enabled != _enabled;
    _shopId = cleanedShop;
    _enabled = enabled;
    if (!changed) return;

    await _detachRealtimeListeners();
    if (_enabled && FirebaseInitializer.isInitialized && _isOnline) {
      await syncNow();
    } else {
      final pending = await _safePendingCount();
      _emitState(
        _state.copyWith(
          pendingCount: pending,
          phase: _resolveIdlePhase(
            firebaseReady: FirebaseInitializer.isInitialized,
            enabled: _enabled,
            online: _isOnline,
          ),
        ),
      );
    }
  }

  void _onLocalMutation() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 450), () async {
      final pending = await _safePendingCount();
      _emitState(_state.copyWith(pendingCount: pending));
      if (_enabled && FirebaseInitializer.isInitialized && _isOnline) {
        await syncNow();
      }
    });
  }

  bool _hasConnection(List<ConnectivityResult> results) {
    return results.any((r) => r != ConnectivityResult.none);
  }

  SyncPhase _resolveIdlePhase({
    required bool firebaseReady,
    required bool enabled,
    required bool online,
  }) {
    if (!firebaseReady) return SyncPhase.notConfigured;
    if (!enabled) return SyncPhase.disabled;
    if (!online) return SyncPhase.offline;
    return SyncPhase.synced;
  }

  CollectionReference<Map<String, dynamic>> _collection(String name) {
    return FirebaseFirestore.instance
        .collection('shops')
        .doc(_shopId)
        .collection(name);
  }

  /// تنفيذ دورة مزامنة كاملة: المصادقة الصامتة، رفع التعديلات والصور، ثم سحب التحديثات من Firestore
  Future<void> syncNow({bool forceAttempt = false}) async {
    try {
      final latestConn = await Connectivity().checkConnectivity();
      _isOnline = _hasConnection(latestConn);
    } catch (_) {}

    if (!_enabled || !FirebaseInitializer.isInitialized) {
      final pending = await _safePendingCount();
      _emitState(
        _state.copyWith(
          isFirebaseReady: FirebaseInitializer.isInitialized,
          pendingCount: pending,
          phase: _resolveIdlePhase(
            firebaseReady: FirebaseInitializer.isInitialized,
            enabled: _enabled,
            online: _isOnline,
          ),
        ),
      );
      return;
    }

    if (!_isOnline && !forceAttempt) {
      final pending = await _safePendingCount();
      _emitState(
        _state.copyWith(
          isOnline: false,
          pendingCount: pending,
          phase: SyncPhase.offline,
        ),
      );
      return;
    }

    if (_syncInProgress) {
      _pendingAnotherRun = true;
      return;
    }

    _syncInProgress = true;
    _emitState(_state.copyWith(phase: SyncPhase.syncing, clearError: true));

    Object? firstNonNetworkError;
    bool sawNetworkError = false;
    bool didPull = false;

    try {
      // 0. مصادقة تلقائية صامتة مع Firebase بدون طلب أي تسجيل دخول من المستخدم
      final authResult = await _ensureAuthenticated();
      if (!authResult.ok) {
        final pendingAfterAuth = await _safePendingCount();
        if (authResult.isNetworkError) {
          _emitState(
            _state.copyWith(
              pendingCount: pendingAfterAuth,
              phase: SyncPhase.offline,
              clearError: true,
            ),
          );
        } else {
          _emitState(
            _state.copyWith(
              pendingCount: pendingAfterAuth,
              phase: SyncPhase.error,
              errorMessage: authResult.error,
            ),
          );
        }
        return;
      }

      // 1. سحب ودمج البيانات السحابية أولاً أو حتى لو تعثر رفع عنصر محلي
      //    حتى يحصل الهاتف الجديد دائماً على بيانات المتجر من قاعدة البيانات.
      try {
        didPull =
            await _pullAllFromCloud().timeout(const Duration(seconds: 25));
      } catch (e) {
        debugPrint('Cloud pull error: $e');
        if (_isNetworkOrTimeoutError(e)) {
          sawNetworkError = true;
        } else {
          firstNonNetworkError ??= e;
        }
      }

      // 2. رفع جميع التعديلات والعمليات المؤجلة من الطابور المحلي (كل عنصر بشكل مستقل)
      try {
        final pushErrors =
            await _pushPendingOutbox().timeout(const Duration(seconds: 30));
        for (final err in pushErrors) {
          if (_isNetworkOrTimeoutError(err)) {
            sawNetworkError = true;
          } else {
            firstNonNetworkError ??= err;
          }
        }
      } catch (e) {
        debugPrint('Outbox push error: $e');
        if (_isNetworkOrTimeoutError(e)) {
          sawNetworkError = true;
        } else {
          firstNonNetworkError ??= e;
        }
      }

      // 3. التأكد من رفع أي صور محلية لم تُرفع بعد إلى ImgBB وتحديث رابطها في Firestore
      try {
        await _retryPendingImageUploads().timeout(const Duration(seconds: 30));
      } catch (e) {
        debugPrint('Image upload retry error: $e');
        // لا نمنع إتمام المزامنة السحابية للبيانات بسبب تعثر رفع صورة
      }

      // 4. التأكد من تفعيل المستمعات اللحظية لتلقي التعديلات فوراً
      _attachRealtimeListeners();

      final pendingAfter = await _safePendingCount();
      if (firstNonNetworkError != null) {
        _emitState(
          _state.copyWith(
            isOnline: true,
            isFirebaseReady: true,
            pendingCount: pendingAfter,
            phase: SyncPhase.error,
            errorMessage: firstNonNetworkError.toString(),
          ),
        );
      } else if (sawNetworkError) {
        _emitState(
          _state.copyWith(
            isOnline: _isOnline,
            isFirebaseReady: true,
            pendingCount: pendingAfter,
            phase: SyncPhase.offline,
            clearError: true,
          ),
        );
      } else {
        _emitState(
          _state.copyWith(
            isOnline: true,
            isFirebaseReady: true,
            pendingCount: pendingAfter,
            lastSyncAt: DateTime.now(),
            phase: SyncPhase.synced,
            clearError: true,
          ),
        );
      }

      if (didPull) {
        onRemoteDataApplied?.call();
      }
    } catch (e) {
      debugPrint('Firebase sync error: $e');
      final pendingAfter = await _safePendingCount();
      if (_isNetworkOrTimeoutError(e)) {
        _emitState(
          _state.copyWith(
            pendingCount: pendingAfter,
            phase: SyncPhase.offline,
            clearError: true,
          ),
        );
      } else {
        _emitState(
          _state.copyWith(
            pendingCount: pendingAfter,
            phase: SyncPhase.error,
            errorMessage: e.toString(),
          ),
        );
      }
    } finally {
      _syncInProgress = false;
      if (_pendingAnotherRun) {
        _pendingAnotherRun = false;
        unawaited(syncNow());
      }
    }
  }

  void _attachRealtimeListeners() {
    if (!FirebaseInitializer.isInitialized ||
        !_enabled ||
        FirebaseAuth.instance.currentUser == null) {
      return;
    }

    _productsSub ??= _collection('products').snapshots().listen(
      (snap) => _handleRemoteSnapshot(snap, 'product'),
      onError: (e) {
        debugPrint('Products snapshot error: $e');
        _productsSub?.cancel();
        _productsSub = null;
      },
    );
    _ordersSub ??= _collection('orders').snapshots().listen(
      (snap) => _handleRemoteSnapshot(snap, 'order'),
      onError: (e) {
        debugPrint('Orders snapshot error: $e');
        _ordersSub?.cancel();
        _ordersSub = null;
      },
    );
    _movementsSub ??= _collection('stock_movements').snapshots().listen(
      (snap) => _handleRemoteSnapshot(snap, 'stock_movement'),
      onError: (e) {
        debugPrint('Movements snapshot error: $e');
        _movementsSub?.cancel();
        _movementsSub = null;
      },
    );
  }

  Future<void> _detachRealtimeListeners() async {
    await _productsSub?.cancel();
    await _ordersSub?.cancel();
    await _movementsSub?.cancel();
    _productsSub = null;
    _ordersSub = null;
    _movementsSub = null;
  }

  Future<void> _handleRemoteSnapshot(
    QuerySnapshot<Map<String, dynamic>> snap,
    String entityType,
  ) async {
    if (!_enabled || _syncInProgress) return;
    if (snap.metadata.hasPendingWrites) return;

    final db = await _dbHelper.database;
    bool changed = false;
    for (final docChange in snap.docChanges) {
      final data = docChange.doc.data();
      if (data == null) continue;
      final syncId = (data['sync_id'] as String?) ?? docChange.doc.id;
      if (await _hasPendingOutbox(db, entityType, syncId)) continue;

      if (entityType == 'product') {
        if (await _mergeRemoteProduct(db, syncId, data)) changed = true;
      } else if (entityType == 'order') {
        if (await _mergeRemoteOrder(db, syncId, data)) changed = true;
      } else if (entityType == 'stock_movement') {
        if (await _mergeRemoteMovement(db, syncId, data)) changed = true;
      }
    }

    if (changed) {
      _emitState(_state.copyWith(lastSyncAt: DateTime.now()));
      onRemoteDataApplied?.call();
    }
  }

  Future<bool> _hasPendingOutbox(
    Database db,
    String entityType,
    String syncId,
  ) async {
    final rows = await db.query(
      'sync_outbox',
      columns: ['id'],
      where: 'entity_type = ? AND entity_sync_id = ?',
      whereArgs: [entityType, syncId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<List<Object>> _pushPendingOutbox() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_outbox',
      orderBy: '''
        CASE entity_type
          WHEN 'product' THEN 1
          WHEN 'order' THEN 2
          ELSE 3
        END ASC, id ASC
      ''',
    );

    final errors = <Object>[];
    for (final entry in rows) {
      final outboxId = entry['id'] as int;
      final entityType = entry['entity_type'] as String;
      final syncId = entry['entity_sync_id'] as String;
      final action = entry['action'] as String;
      final updatedAt = entry['updated_at'] as String;

      try {
        if (action == 'delete') {
          final colName = _collectionNameForType(entityType);
          await _collection(colName).doc(syncId).set({
            'sync_id': syncId,
            'is_deleted': true,
            'updated_at': updatedAt,
          }, SetOptions(merge: true));
          await db.delete('sync_outbox', where: 'id = ?', whereArgs: [outboxId]);
          continue;
        }

        if (entityType == 'product') {
          await _pushProduct(db, syncId);
        } else if (entityType == 'order') {
          await _pushOrder(db, syncId);
        } else if (entityType == 'stock_movement') {
          await _pushStockMovement(db, syncId);
        }

        await db.delete('sync_outbox', where: 'id = ?', whereArgs: [outboxId]);
      } catch (e) {
        debugPrint('Outbox item failed ($entityType/$syncId): $e');
        errors.add(e);
      }
    }
    return errors;
  }

  String _collectionNameForType(String type) {
    switch (type) {
      case 'product':
        return 'products';
      case 'order':
        return 'orders';
      default:
        return 'stock_movements';
    }
  }

  Future<void> _retryPendingImageUploads() async {
    final db = await _dbHelper.database;

    final prodRows = await db.query(
      'products',
      where:
          "image_path IS NOT NULL AND image_path != '' AND (image_url IS NULL OR image_url = '')",
    );
    for (final row in prodRows) {
      final sid = row['sync_id'] as String?;
      if (sid != null && sid.isNotEmpty) {
        await _pushProduct(db, sid);
      }
    }

    final itemOrderRows = await db.rawQuery('''
      SELECT DISTINCT o.sync_id AS order_sync_id
      FROM order_items oi
      INNER JOIN orders o ON o.id = oi.order_id
      WHERE oi.design_image_path IS NOT NULL
        AND oi.design_image_path != ''
        AND (oi.design_image_url IS NULL OR oi.design_image_url = '')
    ''');
    for (final row in itemOrderRows) {
      final sid = row['order_sync_id'] as String?;
      if (sid != null && sid.isNotEmpty) {
        await _pushOrder(db, sid);
      }
    }
  }

  Future<String?> _uploadImageIfNeeded({
    required String? localPath,
    required String? existingUrl,
    required String storageFolder,
    required String fileKey,
  }) async {
    if (existingUrl != null && existingUrl.trim().isNotEmpty) {
      return existingUrl;
    }
    if (localPath == null || localPath.trim().isEmpty) return null;
    final file = File(localPath);
    if (!await file.exists()) return null;

    // ضغط الصورة ورفعها إلى موقع ImgBB ثم إرجاع الرابط لحفظه في Firebase
    return _imgbbService.uploadImageFile(
      file,
      name: '${storageFolder}_$fileKey',
    );
  }

  Future<void> _pushProduct(Database db, String syncId) async {
    final rows = await db.query(
      'products',
      where: 'sync_id = ?',
      whereArgs: [syncId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final row = Map<String, dynamic>.from(rows.first);

    final uploadedUrl = await _uploadImageIfNeeded(
      localPath: row['image_path'] as String?,
      existingUrl: row['image_url'] as String?,
      storageFolder: 'products',
      fileKey: syncId,
    );
    if (uploadedUrl != null && uploadedUrl != row['image_url']) {
      row['image_url'] = uploadedUrl;
      await db.update(
        'products',
        {'image_url': uploadedUrl},
        where: 'sync_id = ?',
        whereArgs: [syncId],
      );
    }

    await _collection('products').doc(syncId).set({
      'sync_id': syncId,
      'name': row['name'],
      'color': row['color'],
      'image_url': row['image_url'],
      'cost_price': (row['cost_price'] as num).toDouble(),
      'selling_price': (row['selling_price'] as num).toDouble(),
      'qty_s': (row['qty_s'] as num).toInt(),
      'qty_m': (row['qty_m'] as num).toInt(),
      'qty_l': (row['qty_l'] as num).toInt(),
      'qty_xl': (row['qty_xl'] as num).toInt(),
      'qty_xxl': (row['qty_xxl'] as num).toInt(),
      'qty_xxxl': (row['qty_xxxl'] as num?)?.toInt() ?? 0,
      'created_at': row['created_at'],
      'updated_at': row['updated_at'],
      'is_deleted': false,
    }, SetOptions(merge: true));
  }

  Future<void> _pushOrder(Database db, String syncId) async {
    final orderRows = await db.query(
      'orders',
      where: 'sync_id = ?',
      whereArgs: [syncId],
      limit: 1,
    );
    if (orderRows.isEmpty) return;
    final order = orderRows.first;
    final orderId = order['id'] as int;

    final itemRows = await db.query(
      'order_items',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'id ASC',
    );
    final itemsPayload = <Map<String, dynamic>>[];
    for (final rawItem in itemRows) {
      final item = Map<String, dynamic>.from(rawItem);
      final itemId = item['id'] as int;
      final itemSyncId = (item['sync_id'] as String?)?.isNotEmpty == true
          ? item['sync_id'] as String
          : await _dbHelper.ensureSyncId(db, 'order_items', itemId);

      String? productSyncId;
      final productId = item['product_id'] as int?;
      if (productId != null) {
        final pRows = await db.query(
          'products',
          columns: ['sync_id'],
          where: 'id = ?',
          whereArgs: [productId],
          limit: 1,
        );
        if (pRows.isNotEmpty) {
          productSyncId = pRows.first['sync_id'] as String?;
        }
      }

      final uploadedDesignUrl = await _uploadImageIfNeeded(
        localPath: item['design_image_path'] as String?,
        existingUrl: item['design_image_url'] as String?,
        storageFolder: 'designs',
        fileKey: itemSyncId,
      );
      if (uploadedDesignUrl != null &&
          uploadedDesignUrl != item['design_image_url']) {
        item['design_image_url'] = uploadedDesignUrl;
        await db.update(
          'order_items',
          {'design_image_url': uploadedDesignUrl},
          where: 'id = ?',
          whereArgs: [itemId],
        );
      }

      itemsPayload.add({
        'sync_id': itemSyncId,
        'product_sync_id': productSyncId,
        'product_name': item['product_name'],
        'product_color': item['product_color'],
        'size': item['size'],
        'quantity': (item['quantity'] as num).toInt(),
        'embroidery_description': item['embroidery_description'] ?? '',
        'design_image_url': item['design_image_url'],
        'unit_price': (item['unit_price'] as num).toDouble(),
        'unit_cost': (item['unit_cost'] as num?)?.toDouble() ?? 0.0,
      });
    }

    final extrasRows = await db.query(
      'order_extras',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'id ASC',
    );
    final extrasPayload = <Map<String, dynamic>>[];
    for (final e in extrasRows) {
      final sid = (e['sync_id'] as String?)?.isNotEmpty == true
          ? e['sync_id'] as String
          : await _dbHelper.ensureSyncId(db, 'order_extras', e['id'] as int);
      extrasPayload.add({
        'sync_id': sid,
        'amount': (e['amount'] as num).toDouble(),
        'reason': e['reason'],
        'created_at': e['created_at'],
      });
    }

    final paymentsRows = await db.query(
      'payments',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'id ASC',
    );
    final paymentsPayload = <Map<String, dynamic>>[];
    for (final pRow in paymentsRows) {
      final sid = (pRow['sync_id'] as String?)?.isNotEmpty == true
          ? pRow['sync_id'] as String
          : await _dbHelper.ensureSyncId(db, 'payments', pRow['id'] as int);
      paymentsPayload.add({
        'sync_id': sid,
        'amount': (pRow['amount'] as num).toDouble(),
        'payment_date': pRow['payment_date'],
        'note': pRow['note'] ?? '',
      });
    }

    final historyRows = await db.query(
      'order_history',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'id ASC',
    );
    final historyPayload = <Map<String, dynamic>>[];
    for (final h in historyRows) {
      final sid = (h['sync_id'] as String?)?.isNotEmpty == true
          ? h['sync_id'] as String
          : await _dbHelper.ensureSyncId(db, 'order_history', h['id'] as int);
      historyPayload.add({
        'sync_id': sid,
        'action_type': h['action_type'],
        'description': h['description'],
        'created_at': h['created_at'],
      });
    }

    await _collection('orders').doc(syncId).set({
      'sync_id': syncId,
      'customer_name': order['customer_name'],
      'customer_phone': order['customer_phone'],
      'customer_address': order['customer_address'] ?? '',
      'order_date': order['order_date'],
      'expected_delivery_date': order['expected_delivery_date'],
      'total_price': (order['total_price'] as num).toDouble(),
      'paid_amount': (order['paid_amount'] as num).toDouble(),
      'notes': order['notes'] ?? '',
      'status': order['status'],
      'created_at': order['created_at'],
      'updated_at': order['updated_at'],
      'is_deleted': false,
      'items': itemsPayload,
      'extras': extrasPayload,
      'payments': paymentsPayload,
      'history': historyPayload,
    }, SetOptions(merge: true));
  }

  Future<void> _pushStockMovement(Database db, String syncId) async {
    final rows = await db.query(
      'stock_movements',
      where: 'sync_id = ?',
      whereArgs: [syncId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final row = rows.first;

    String? productSyncId;
    final pRows = await db.query(
      'products',
      columns: ['sync_id'],
      where: 'id = ?',
      whereArgs: [row['product_id']],
      limit: 1,
    );
    if (pRows.isNotEmpty) {
      productSyncId = pRows.first['sync_id'] as String?;
    }

    String? orderSyncId;
    if (row['order_id'] != null) {
      final oRows = await db.query(
        'orders',
        columns: ['sync_id'],
        where: 'id = ?',
        whereArgs: [row['order_id']],
        limit: 1,
      );
      if (oRows.isNotEmpty) {
        orderSyncId = oRows.first['sync_id'] as String?;
      }
    }

    await _collection('stock_movements').doc(syncId).set({
      'sync_id': syncId,
      'product_sync_id': productSyncId,
      'order_sync_id': orderSyncId,
      'product_name': row['product_name'],
      'product_color': row['product_color'],
      'size': row['size'],
      'quantity_change': (row['quantity_change'] as num).toInt(),
      'type': row['type'],
      'note': row['note'] ?? '',
      'created_at': row['created_at'],
      'updated_at': row['created_at'],
      'is_deleted': false,
    }, SetOptions(merge: true));
  }

  Future<bool> _pullAllFromCloud() async {
    final db = await _dbHelper.database;
    bool changed = false;
    const options = GetOptions(source: Source.serverAndCache);

    final prodSnap = await _collection('products').get(options);
    for (final doc in prodSnap.docs) {
      final data = doc.data();
      final syncId = (data['sync_id'] as String?) ?? doc.id;
      if (await _hasPendingOutbox(db, 'product', syncId)) continue;
      if (await _mergeRemoteProduct(db, syncId, data)) changed = true;
    }

    final ordersSnap = await _collection('orders').get(options);
    for (final doc in ordersSnap.docs) {
      final data = doc.data();
      final syncId = (data['sync_id'] as String?) ?? doc.id;
      if (await _hasPendingOutbox(db, 'order', syncId)) continue;
      if (await _mergeRemoteOrder(db, syncId, data)) changed = true;
    }

    final movSnap = await _collection('stock_movements').get(options);
    for (final doc in movSnap.docs) {
      final data = doc.data();
      final syncId = (data['sync_id'] as String?) ?? doc.id;
      if (await _hasPendingOutbox(db, 'stock_movement', syncId)) continue;
      if (await _mergeRemoteMovement(db, syncId, data)) changed = true;
    }

    return changed;
  }

  DateTime _parseIso(dynamic value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  Future<bool> _mergeRemoteProduct(
    Database db,
    String syncId,
    Map<String, dynamic> data,
  ) async {
    final isDeleted = (data['is_deleted'] as bool?) ?? false;
    final remoteUpdated = _parseIso(data['updated_at']);

    final localRows = await db.query(
      'products',
      where: 'sync_id = ?',
      whereArgs: [syncId],
      limit: 1,
    );

    if (isDeleted) {
      if (localRows.isNotEmpty) {
        final localUpdated = _parseIso(localRows.first['updated_at']);
        if (!localUpdated.isAfter(remoteUpdated)) {
          await db.delete('products', where: 'sync_id = ?', whereArgs: [syncId]);
          return true;
        }
      }
      return false;
    }

    final values = <String, dynamic>{
      'sync_id': syncId,
      'name': (data['name'] as String?) ?? '',
      'color': (data['color'] as String?) ?? '',
      'image_url': data['image_url'] as String?,
      'cost_price': (data['cost_price'] as num?)?.toDouble() ?? 0.0,
      'selling_price': (data['selling_price'] as num?)?.toDouble() ?? 0.0,
      'qty_s': (data['qty_s'] as num?)?.toInt() ?? 0,
      'qty_m': (data['qty_m'] as num?)?.toInt() ?? 0,
      'qty_l': (data['qty_l'] as num?)?.toInt() ?? 0,
      'qty_xl': (data['qty_xl'] as num?)?.toInt() ?? 0,
      'qty_xxl': (data['qty_xxl'] as num?)?.toInt() ?? 0,
      'qty_xxxl': (data['qty_xxxl'] as num?)?.toInt() ?? 0,
      'created_at':
          (data['created_at'] as String?) ?? DateTime.now().toIso8601String(),
      'updated_at':
          (data['updated_at'] as String?) ?? DateTime.now().toIso8601String(),
    };

    if (localRows.isEmpty) {
      await db.insert('products', values);
      return true;
    }

    final localUpdated = _parseIso(localRows.first['updated_at']);
    if (remoteUpdated.isAfter(localUpdated)) {
      // الحفاظ على مسار الصورة المحلية إذا لم تتغير الصورة السحابية
      if ((localRows.first['image_url'] as String?) ==
          (data['image_url'] as String?)) {
        values['image_path'] = localRows.first['image_path'];
      }
      await db.update(
        'products',
        values,
        where: 'sync_id = ?',
        whereArgs: [syncId],
      );
      return true;
    }
    return false;
  }

  Future<bool> _mergeRemoteOrder(
    Database db,
    String syncId,
    Map<String, dynamic> data,
  ) async {
    final isDeleted = (data['is_deleted'] as bool?) ?? false;
    final remoteUpdated = _parseIso(data['updated_at']);

    final localRows = await db.query(
      'orders',
      where: 'sync_id = ?',
      whereArgs: [syncId],
      limit: 1,
    );

    if (isDeleted) {
      if (localRows.isNotEmpty) {
        final localUpdated = _parseIso(localRows.first['updated_at']);
        if (!localUpdated.isAfter(remoteUpdated)) {
          await db.delete('orders', where: 'sync_id = ?', whereArgs: [syncId]);
          return true;
        }
      }
      return false;
    }

    if (localRows.isNotEmpty) {
      final localUpdated = _parseIso(localRows.first['updated_at']);
      if (!remoteUpdated.isAfter(localUpdated)) {
        return false;
      }
    }

    return db.transaction((txn) async {
      // خريطة لربط product_sync_id بالمعرف المحلي
      final prodRows = await txn.query('products', columns: ['id', 'sync_id']);
      final prodMap = <String, int>{};
      for (final pRow in prodRows) {
        final psid = pRow['sync_id'] as String?;
        if (psid != null) {
          prodMap[psid] = pRow['id'] as int;
        }
      }

      final orderValues = <String, dynamic>{
        'sync_id': syncId,
        'customer_name': (data['customer_name'] as String?) ?? '',
        'customer_phone': (data['customer_phone'] as String?) ?? '',
        'customer_address': (data['customer_address'] as String?) ?? '',
        'order_date':
            (data['order_date'] as String?) ?? DateTime.now().toIso8601String(),
        'expected_delivery_date': (data['expected_delivery_date'] as String?) ??
            DateTime.now().toIso8601String(),
        'total_price': (data['total_price'] as num?)?.toDouble() ?? 0.0,
        'paid_amount': (data['paid_amount'] as num?)?.toDouble() ?? 0.0,
        'notes': (data['notes'] as String?) ?? '',
        'status': (data['status'] as String?) ?? 'new',
        'created_at':
            (data['created_at'] as String?) ?? DateTime.now().toIso8601String(),
        'updated_at':
            (data['updated_at'] as String?) ?? DateTime.now().toIso8601String(),
      };

      final int orderId;
      final existingDesignPaths = <String, ({String? path, String? url})>{};
      if (localRows.isEmpty) {
        orderId = await txn.insert('orders', orderValues);
      } else {
        orderId = localRows.first['id'] as int;
        final oldItems = await txn.query(
          'order_items',
          columns: ['sync_id', 'design_image_path', 'design_image_url'],
          where: 'order_id = ?',
          whereArgs: [orderId],
        );
        for (final oi in oldItems) {
          final isid = oi['sync_id'] as String?;
          if (isid != null) {
            existingDesignPaths[isid] = (
              path: oi['design_image_path'] as String?,
              url: oi['design_image_url'] as String?,
            );
          }
        }
        await txn.update(
          'orders',
          orderValues,
          where: 'id = ?',
          whereArgs: [orderId],
        );
        await txn.delete('order_items', where: 'order_id = ?', whereArgs: [orderId]);
        await txn.delete('order_extras', where: 'order_id = ?', whereArgs: [orderId]);
        await txn.delete('payments', where: 'order_id = ?', whereArgs: [orderId]);
        await txn.delete('order_history', where: 'order_id = ?', whereArgs: [orderId]);
      }

      final items = (data['items'] as List?) ?? [];
      for (final raw in items) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final itemSyncId =
            (item['sync_id'] as String?) ?? DatabaseHelper.newSyncId();
        final prodSyncId = item['product_sync_id'] as String?;
        final remoteUrl = item['design_image_url'] as String?;
        final prevDesign = existingDesignPaths[itemSyncId];
        final preservedPath =
            (prevDesign != null && prevDesign.url == remoteUrl)
                ? prevDesign.path
                : null;
        await txn.insert('order_items', {
          'sync_id': itemSyncId,
          'order_id': orderId,
          'product_id': prodSyncId != null ? prodMap[prodSyncId] : null,
          'product_name': (item['product_name'] as String?) ?? '',
          'product_color': (item['product_color'] as String?) ?? '',
          'size': (item['size'] as String?) ?? 'M',
          'quantity': (item['quantity'] as num?)?.toInt() ?? 1,
          'embroidery_description':
              (item['embroidery_description'] as String?) ?? '',
          'design_image_path': preservedPath,
          'design_image_url': remoteUrl,
          'unit_price': (item['unit_price'] as num?)?.toDouble() ?? 0.0,
          'unit_cost': (item['unit_cost'] as num?)?.toDouble() ?? 0.0,
        });
      }

      final extras = (data['extras'] as List?) ?? [];
      for (final raw in extras) {
        if (raw is! Map) continue;
        final e = Map<String, dynamic>.from(raw);
        await txn.insert('order_extras', {
          'sync_id': (e['sync_id'] as String?) ?? DatabaseHelper.newSyncId(),
          'order_id': orderId,
          'amount': (e['amount'] as num?)?.toDouble() ?? 0.0,
          'reason': (e['reason'] as String?) ?? '',
          'created_at':
              (e['created_at'] as String?) ?? DateTime.now().toIso8601String(),
        });
      }

      final payments = (data['payments'] as List?) ?? [];
      for (final raw in payments) {
        if (raw is! Map) continue;
        final pRow = Map<String, dynamic>.from(raw);
        await txn.insert('payments', {
          'sync_id': (pRow['sync_id'] as String?) ?? DatabaseHelper.newSyncId(),
          'order_id': orderId,
          'amount': (pRow['amount'] as num?)?.toDouble() ?? 0.0,
          'payment_date': (pRow['payment_date'] as String?) ??
              DateTime.now().toIso8601String(),
          'note': (pRow['note'] as String?) ?? '',
        });
      }

      final history = (data['history'] as List?) ?? [];
      for (final raw in history) {
        if (raw is! Map) continue;
        final h = Map<String, dynamic>.from(raw);
        await txn.insert('order_history', {
          'sync_id': (h['sync_id'] as String?) ?? DatabaseHelper.newSyncId(),
          'order_id': orderId,
          'action_type': (h['action_type'] as String?) ?? 'created',
          'description': (h['description'] as String?) ?? '',
          'created_at':
              (h['created_at'] as String?) ?? DateTime.now().toIso8601String(),
        });
      }

      return true;
    });
  }

  Future<bool> _mergeRemoteMovement(
    Database db,
    String syncId,
    Map<String, dynamic> data,
  ) async {
    final isDeleted = (data['is_deleted'] as bool?) ?? false;
    final existing = await db.query(
      'stock_movements',
      columns: ['id'],
      where: 'sync_id = ?',
      whereArgs: [syncId],
      limit: 1,
    );

    if (isDeleted) {
      if (existing.isNotEmpty) {
        await db.delete(
          'stock_movements',
          where: 'sync_id = ?',
          whereArgs: [syncId],
        );
        return true;
      }
      return false;
    }

    if (existing.isNotEmpty) return false;

    final prodSyncId = data['product_sync_id'] as String?;
    if (prodSyncId == null) return false;
    final pRows = await db.query(
      'products',
      columns: ['id'],
      where: 'sync_id = ?',
      whereArgs: [prodSyncId],
      limit: 1,
    );
    if (pRows.isEmpty) return false;
    final productId = pRows.first['id'] as int;

    int? orderId;
    final orderSyncId = data['order_sync_id'] as String?;
    if (orderSyncId != null) {
      final oRows = await db.query(
        'orders',
        columns: ['id'],
        where: 'sync_id = ?',
        whereArgs: [orderSyncId],
        limit: 1,
      );
      if (oRows.isNotEmpty) {
        orderId = oRows.first['id'] as int;
      }
    }

    await db.insert('stock_movements', {
      'sync_id': syncId,
      'product_id': productId,
      'product_name': (data['product_name'] as String?) ?? '',
      'product_color': (data['product_color'] as String?) ?? '',
      'size': (data['size'] as String?) ?? 'M',
      'quantity_change': (data['quantity_change'] as num?)?.toInt() ?? 0,
      'type': (data['type'] as String?) ?? 'addition',
      'note': (data['note'] as String?) ?? '',
      'order_id': orderId,
      'created_at':
          (data['created_at'] as String?) ?? DateTime.now().toIso8601String(),
    });
    return true;
  }

  Future<void> dispose() async {
    _debounceTimer?.cancel();
    await _connectivitySub?.cancel();
    await _detachRealtimeListeners();
  }
}
