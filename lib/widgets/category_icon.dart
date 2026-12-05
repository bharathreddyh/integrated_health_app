// lib/widgets/category_icon.dart
// Renders a medical category's icon, preferring a realistic anatomical SVG
// (tinted with the category color) over a Material icon, over the emoji string.

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../config/model_3d_config.dart';

class CategoryIcon extends StatelessWidget {
  final Model3DCategory category;
  final double size;

  /// When null, the SVG/Material icon is tinted with [category.color].
  /// Pass a color to override (e.g. white on a colored background).
  final Color? color;

  const CategoryIcon({
    super.key,
    required this.category,
    this.size = 28,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final tint = color ?? category.color;

    if (category.iconAsset != null) {
      return SvgPicture.asset(
        category.iconAsset!,
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
      );
    }
    if (category.materialIcon != null) {
      return Icon(category.materialIcon, size: size, color: tint);
    }
    return Text(category.icon, style: TextStyle(fontSize: size));
  }
}
