import 'package:postgrest/postgrest.dart';
import '../../models/category.dart';
import '../database_repository.dart';
import '../neon_repository.dart';

/// Adapter สำหรับจัดการข้อมูลหมวดหมู่ (Category) บน Neon
class NeonCategoryAdapter implements CategoryRepositoryInterface {
  final NeonRepository repo;

  NeonCategoryAdapter(this.repo);

  PostgrestClient get client => repo.client;
  String? get currentUserId => repo.currentUserId;

  void _requireAuth() {
    if (currentUserId == null) {
      throw StateError('User not authenticated. Please login first.');
    }
  }

  Map<String, dynamic> _categoryToNeon(Category category) {
    return {
      'id': category.id,
      'user_id': currentUserId,
      'name': category.name,
      'type': category.type.name,
      'icon': category.icon.codePoint,
      'color': NeonRepository.colorToNeon(category.color.toARGB32()),
      'parent_id': category.parentId,
      'note': category.note ?? '',
      'sort_order': category.sortOrder,
    };
  }

  Category _categoryFromNeon(Map<String, dynamic> row) {
    final normalized = Map<String, dynamic>.from(row);
    if (normalized['color'] is int) {
      normalized['color'] = NeonRepository.colorFromNeon(
        normalized['color'] as int,
      );
    }
    return Category.fromMap(normalized);
  }

  @override
  Future<List<Category>> getCategories() async {
    _requireAuth();
    repo.log('Fetching categories for user: $currentUserId');
    final response = await client
        .from('categories')
        .select()
        .eq('user_id', currentUserId!)
        .order('sort_order');
    return (response as List).map((row) => _categoryFromNeon(row)).toList();
  }

  @override
  Future<void> insertCategory(Category category) async {
    _requireAuth();
    repo.log('Inserting category: ${category.id} for user: $currentUserId');
    await client.from('categories').insert(_categoryToNeon(category));
  }

  @override
  Future<void> updateCategory(Category category) async {
    _requireAuth();
    repo.log('Updating category: ${category.id} for user: $currentUserId');
    await client
        .from('categories')
        .update(_categoryToNeon(category))
        .eq('id', category.id)
        .eq('user_id', currentUserId!);
  }

  @override
  Future<void> updateCategorySortOrder(String id, int sortOrder) async {
    _requireAuth();
    repo.log('Updating category sort order: $id -> $sortOrder');
    try {
      final response = await client
          .from('categories')
          .update({'sort_order': sortOrder})
          .eq('id', id)
          .eq('user_id', currentUserId!)
          .select();

      if ((response as List).isEmpty) {
        throw Exception(
          'Failed to update category sort order: No rows affected',
        );
      }
      repo.log('Updated category sort order successfully: $id');
    } catch (e) {
      repo.logError('Error updating category sort order', e);
      rethrow;
    }
  }

  @override
  Future<void> updateCategorySortOrders(List<Category> categories) async {
    if (categories.isEmpty) return;
    _requireAuth();
    await client
        .from('categories')
        .upsert(categories.map(_categoryToNeon).toList(), onConflict: 'id');
  }

  @override
  Future<void> deleteCategory(String id) async {
    _requireAuth();
    repo.log('Deleting category: $id for user: $currentUserId');
    await client
        .from('categories')
        .delete()
        .eq('id', id)
        .eq('user_id', currentUserId!);
  }

  @override
  Future<Set<String>> getExistingCategoryIds() async {
    _requireAuth();
    final response = await client
        .from('categories')
        .select('id')
        .eq('user_id', currentUserId!);
    return (response as List).map((r) => r['id'] as String).toSet();
  }

  @override
  Future<void> bulkInsertCategories(List<Category> categories) async {
    _requireAuth();
    repo.log(
      'Bulk inserting ${categories.length} categories for user: $currentUserId',
    );
    await repo.batchInsert(
      'categories',
      categories.map((c) => _categoryToNeon(c)).toList(),
    );
  }
}
