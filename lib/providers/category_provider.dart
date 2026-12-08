import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../repositories/database_repository.dart';
import '../services/database_manager.dart';
import '../services/startup_cache_service.dart';
import '../models/category.dart';
import '../models/transaction.dart';

class CategoryProvider extends ChangeNotifier {
  final StartupCacheService _cacheService;
  Future<void> Function()? onLocalMutation;

  CategoryProvider({StartupCacheService? cacheService, this.onLocalMutation})
    : _cacheService = cacheService ?? StartupCacheService.instance;

  final _uuid = const Uuid();
  final DatabaseManager _dbManager = DatabaseManager();

  final List<Category> _categories = [];
  bool _isLoading = false;
  int _stateVersion = 0;
  DateTime? _cachedSyncedAt;
  String? _hydratedUserId;

  bool get isLoading => _isLoading;

  // ── Helper ────────────────────────────────────────────────────────────────

  DatabaseRepository get _db => _dbManager.repository;

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    _stateVersion++;
    super.notifyListeners();
  }

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> init() async {
    debugPrint('CategoryProvider: Initializing...');
    _setLoading(true);

    try {
      final loadVersion = _stateVersion;
      final categories = await _db.getCategories();
      if (_stateVersion != loadVersion) {
        throw StateError('Category state changed during refresh');
      }
      // Sort by sortOrder to ensure correct order
      categories.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      _categories.clear();
      _categories.addAll(categories.cast<Category>());
      _scheduleCachePersist();
      debugPrint('CategoryProvider: Loaded ${categories.length} categories');
    } catch (e) {
      debugPrint('CategoryProvider: Init error: $e');
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  Future<({bool hit, DateTime? syncedAt})> hydrateFromCache(
    String userId,
  ) async {
    final snapshot = await _cacheService.readCategories(userId);
    if (snapshot == null) return (hit: false, syncedAt: null);
    if (_isLoading) return (hit: false, syncedAt: null);
    final currentUserId = _dbManager.repositoryOrNull?.currentUserId;
    if (currentUserId != null && currentUserId != userId) {
      return (hit: false, syncedAt: null);
    }

    final categories = List<Category>.of(snapshot.categories)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _categories
      ..clear()
      ..addAll(categories);
    _cachedSyncedAt = snapshot.syncedAt;
    _hydratedUserId = userId;
    notifyListeners();
    return (hit: true, syncedAt: snapshot.syncedAt);
  }

  Future<void> persistCache({DateTime? syncedAt}) async {
    if (syncedAt != null) {
      _cachedSyncedAt = syncedAt;
    }
    final userId =
        _dbManager.repositoryOrNull?.currentUserId ?? _hydratedUserId;
    if (userId == null || userId.isEmpty) return;

    await _cacheService.writeCategories(
      userId: userId,
      categories: _categories,
      syncedAt: _cachedSyncedAt,
    );
  }

  void _scheduleCachePersist() {
    unawaited(persistCache());
  }

  void _notifyLocalMutation() {
    final callback = onLocalMutation;
    if (callback == null) return;
    unawaited(
      callback().catchError((Object e) {
        debugPrint('CategoryProvider: Error acknowledging mutation: $e');
      }),
    );
  }

  /// Reload categories from database (used after restore/mode switch)
  Future<void> reload() async {
    debugPrint('CategoryProvider: Reloading...');
    return init(); // Same logic
  }

  // ── Getters ───────────────────────────────────────────────────────────────

  List<Category> get categories => List.unmodifiable(_categories);

  List<Category> categoriesOfType(CategoryType type) =>
      _categories.where((c) => c.type == type).toList();

  List<Category> get expenseCategories =>
      categoriesOfType(CategoryType.expense);

  List<Category> get incomeCategories => categoriesOfType(CategoryType.income);

  List<Category> mainCategoriesOfType(CategoryType type) =>
      _categories.where((c) => c.type == type && c.parentId == null).toList();

  Category? findById(String id) {
    try {
      return _categories.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  double getTotalForCategory(
    String categoryId,
    List<AppTransaction> transactions,
  ) {
    return transactions
        .where((t) => t.categoryId == categoryId && !t.type.isTransferLike)
        .fold(0.0, (sum, t) => sum + t.amount);
  }

  // ── CRUD ──────────────────────────────────────────────────────────────────

  Future<void> addCategory(Category cat) async {
    // Get categories of the same type
    final typeCats = _categories.where((c) => c.type == cat.type).toList();

    // Calculate new sortOrder (max + 10) for this type
    final sortOrder = typeCats.isEmpty
        ? 0
        : (typeCats.map((c) => c.sortOrder).reduce((a, b) => a > b ? a : b) +
              10);
    final updated = cat.copyWith(sortOrder: sortOrder);

    _categories.add(updated);
    // Keep list sorted in memory
    _categories.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    try {
      await _db.insertCategory(updated);
      _scheduleCachePersist();
      _notifyLocalMutation();
    } catch (e) {
      debugPrint('CategoryProvider: Error adding category: $e');
      _categories.removeWhere((c) => c.id == updated.id);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateCategory(Category updated) async {
    final idx = _categories.indexWhere((c) => c.id == updated.id);
    if (idx == -1) return;

    final oldCat = _categories[idx];
    _categories[idx] = updated;
    // Keep list sorted in memory
    _categories.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    try {
      await _db.updateCategory(updated);
      _scheduleCachePersist();
      _notifyLocalMutation();
    } catch (e) {
      debugPrint('CategoryProvider: Error updating category: $e');
      _categories[idx] = oldCat;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteCategory(String id) async {
    final idx = _categories.indexWhere((c) => c.id == id);
    if (idx == -1) return;

    final oldCat = _categories[idx];
    _categories.removeAt(idx);
    notifyListeners();

    try {
      await _db.deleteCategory(id);
      _scheduleCachePersist();
      _notifyLocalMutation();
    } catch (e) {
      debugPrint('CategoryProvider: Error deleting category: $e');
      _categories.insert(idx, oldCat);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> reorderCategories(
    CategoryType type,
    int oldIndex,
    int newIndex,
  ) async {
    debugPrint(
      'CategoryProvider: Reordering - type=$type, oldIndex=$oldIndex, newIndex=$newIndex',
    );

    // Get categories of this type sorted by current order
    final typeCategories = _categories.where((c) => c.type == type).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    debugPrint(
      'CategoryProvider: Found ${typeCategories.length} categories of type $type',
    );

    if (oldIndex < 0 || oldIndex >= typeCategories.length) {
      debugPrint(
        'CategoryProvider: Invalid oldIndex=$oldIndex, length=${typeCategories.length}',
      );
      return;
    }
    if (newIndex < 0 || newIndex > typeCategories.length) {
      debugPrint(
        'CategoryProvider: Invalid newIndex=$newIndex, length=${typeCategories.length}',
      );
      return;
    }

    // Remove and re-insert
    final movedCategory = typeCategories.removeAt(oldIndex);
    typeCategories.insert(newIndex, movedCategory);
    debugPrint(
      'CategoryProvider: Moved ${movedCategory.name} from $oldIndex to $newIndex',
    );

    // Update sortOrder for all categories in this type
    for (var i = 0; i < typeCategories.length; i++) {
      typeCategories[i].sortOrder =
          i * 10; // Use multiples of 10 for flexibility
      debugPrint(
        'CategoryProvider: ${typeCategories[i].name} sortOrder = ${typeCategories[i].sortOrder}',
      );
    }

    // Sort _categories by sortOrder to ensure correct order for UI
    _categories.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    debugPrint('CategoryProvider: _categories sorted by sortOrder');

    notifyListeners();

    try {
      debugPrint('CategoryProvider: Saving to database...');
      await _db.updateCategorySortOrders(typeCategories);
      _scheduleCachePersist();
      _notifyLocalMutation();
      debugPrint('CategoryProvider: Reorder complete');
    } catch (e) {
      debugPrint('CategoryProvider: Error reordering categories: $e');
      await reload();
      rethrow;
    }
  }

  String generateId() => _uuid.v4();
}
