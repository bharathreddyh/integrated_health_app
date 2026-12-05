// lib/screens/models_3d/models_3d_screen.dart
// Main 3D Models browser - Inspired by Complete Anatomy, Visible Body, 3D4Medical
// Features: System-based organization, search, visual cards

import 'package:flutter/material.dart';
import '../../config/model_3d_config.dart';
import 'model_category_screen.dart';

class Models3DScreen extends StatefulWidget {
  const Models3DScreen({super.key});

  @override
  State<Models3DScreen> createState() => _Models3DScreenState();
}

class _Models3DScreenState extends State<Models3DScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isSearching = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = Model3DConfig.getAllCategories();
    final searchResults = _searchQuery.isNotEmpty
        ? Model3DConfig.searchModels(_searchQuery)
        : <Model3DItem>[];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            // App Bar
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header Row
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFF141E38),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '3D Anatomy Models',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${Model3DConfig.totalModelCount} interactive models',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // 3D Icon
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.view_in_ar_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    // Search Bar
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF141E38),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: _isSearching
                              ? const Color(0xFF8B5CF6)
                              : const Color(0xFF22325C),
                        ),
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) {
                          setState(() {
                            _searchQuery = value;
                          });
                        },
                        onTap: () => setState(() => _isSearching = true),
                        onEditingComplete: () {
                          setState(() => _isSearching = false);
                          FocusScope.of(context).unfocus();
                        },
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Search models by name, system, or condition...',
                          hintStyle: TextStyle(color: Colors.grey.shade600),
                          prefixIcon: Icon(
                            Icons.search,
                            color: _isSearching
                                ? const Color(0xFF8B5CF6)
                                : Colors.grey.shade600,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, color: Colors.grey),
                                  onPressed: () {
                                    setState(() {
                                      _searchController.clear();
                                      _searchQuery = '';
                                    });
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Content: Search Results or Categories
            if (_searchQuery.isNotEmpty)
              _buildSearchResults(searchResults)
            else
              _buildCategoryGrid(categories),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResults(List<Model3DItem> results) {
    if (results.isEmpty) {
      return SliverFillRemaining(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 64,
                color: Colors.grey.shade700,
              ),
              const SizedBox(height: 16),
              Text(
                'No models found',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade500,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Try a different search term',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  '${results.length} result${results.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade500,
                  ),
                ),
              );
            }
            final model = results[index - 1];
            return _buildSearchResultItem(model);
          },
          childCount: results.length + 1,
        ),
      ),
    );
  }

  Widget _buildSearchResultItem(Model3DItem model) {
    // Find the category this model belongs to
    final category = Model3DConfig.categories.firstWhere(
      (c) => c.models.any((m) => m.id == model.id),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openModelViewer(model, category.id),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF141E38),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF22325C)),
            ),
            child: Row(
              children: [
                // 3D Icon
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: category.color.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.view_in_ar_rounded,
                      color: category.color,
                      size: 28,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                // Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        model.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        model.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: category.color.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          category.name,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: category.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios,
                  size: 16,
                  color: Colors.grey.shade600,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryGrid(List<Model3DCategory> categories) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.85,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final category = categories[index];
            return _buildCategoryCard(category);
          },
          childCount: categories.length,
        ),
      ),
    );
  }

  static const _activeCategories = {'gynaecology', 'obstetric'};

  Widget _buildCategoryCard(Model3DCategory category) {
    final isActive = _activeCategories.contains(category.id);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: isActive ? () => _openCategoryScreen(category) : null,
        borderRadius: BorderRadius.circular(20),
        child: Opacity(
          opacity: isActive ? 1.0 : 0.5,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF162138),
                  Color.alphaBlend(
                      category.color.withOpacity(0.08),
                      const Color(0xFF111A30)),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
                if (isActive)
                  BoxShadow(
                    color: category.color.withOpacity(0.14),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
              ],
            ),
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Icon
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        category.color.withOpacity(0.28),
                        category.color.withOpacity(0.12),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: category.materialIcon != null
                      ? Icon(
                          category.materialIcon,
                          size: 28,
                          color: category.color,
                        )
                      : Text(
                          category.icon,
                          style: const TextStyle(fontSize: 28),
                        ),
                ),
                const SizedBox(height: 10),
                // Title
                Text(
                  category.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                // Count or Coming Soon
                Text(
                  isActive ? '${category.modelCount} models' : 'Coming Soon',
                  style: TextStyle(
                    fontSize: 11,
                    color: isActive ? category.color : Colors.grey,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openCategoryScreen(Model3DCategory category) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ModelCategoryScreen(category: category),
      ),
    );
  }

  void _openModelViewer(Model3DItem model, String systemId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ModelCategoryScreen(
          category: Model3DConfig.getCategoryById(systemId)!,
          initialModelId: model.id,
        ),
      ),
    );
  }
}
