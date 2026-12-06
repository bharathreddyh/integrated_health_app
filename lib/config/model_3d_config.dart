// lib/config/model_3d_config.dart
// Configuration for 3D anatomical models - organized by medical system
// Inspired by anatomy apps like Complete Anatomy, Visible Body, 3D4Medical

import 'package:flutter/material.dart';
import '../services/model_catalog_service.dart';

/// Annotation/hotspot for 3D models
/// Position is in 3D space coordinates (x y z) relative to the model
/// Normal is the direction the annotation faces (for proper positioning)
class ModelAnnotation {
  final String id;
  final String label;
  final String? description;
  final String position; // "x y z" format, e.g., "0 0.5 0.2"
  final String normal; // "x y z" format, e.g., "0 1 0" (pointing up)

  const ModelAnnotation({
    required this.id,
    required this.label,
    this.description,
    required this.position,
    this.normal = '0 0 1', // Default facing camera
  });
}

class Model3DItem {
  final String id;
  final String name;
  final String description;
  final String modelFileName; // Firebase model filename (without extension)
  final List<String> tags;
  final bool isPremium;
  final List<ModelAnnotation> annotations; // Hotspots/labels on the model
  final String? subcategory; // Subcategory for grouping (e.g., "Fibroids", "Ovary")

  // Comparison model support (for before/after views)
  final bool isComparisonModel;
  final String? beforeModelFileName; // "Before" state model
  final String? afterModelFileName;  // "After" state model
  final String? beforeLabel;         // Label for before model (e.g., "Early Stage")
  final String? afterLabel;          // Label for after model (e.g., "Advanced")

  // Video support (shown alongside 3D model)
  final String? videoFileName;       // Video file name in Firebase Storage (without extension)

  const Model3DItem({
    required this.id,
    required this.name,
    required this.description,
    required this.modelFileName,
    this.tags = const [],
    this.isPremium = false,
    this.annotations = const [],
    this.subcategory,
    this.isComparisonModel = false,
    this.beforeModelFileName,
    this.afterModelFileName,
    this.beforeLabel,
    this.afterLabel,
    this.videoFileName,
  });

  /// Get the thumbnail asset path for this model
  /// Thumbnails should be placed in assets/images/model_thumbnails/{modelFileName}.png
  /// You can use PNG, WebP, or GIF (for animated thumbnails)
  String get thumbnailAssetPath => 'assets/images/model_thumbnails/$modelFileName.png';

  /// Animated thumbnail (GIF) path - optional, for rotating preview
  String get animatedThumbnailPath => 'assets/images/model_thumbnails/$modelFileName.gif';

  /// Check if model has annotations
  bool get hasAnnotations => annotations.isNotEmpty;
}

class Model3DCategory {
  final String id;
  final String name;
  final String description;
  final String icon;
  /// Optional Material vector icon. When set, UI renders this instead of the
  /// emoji [icon] so category tiles look like app icons, not emoji glyphs.
  final IconData? materialIcon;
  /// Optional path to an anatomical SVG asset (single-color, currentColor).
  /// Preferred over [materialIcon] and [icon] when set, and tinted with
  /// [color] so each category shows a realistic organ icon.
  final String? iconAsset;
  final Color color;
  final List<Model3DItem> models;

  const Model3DCategory({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    this.materialIcon,
    this.iconAsset,
    required this.color,
    required this.models,
  });

  int get modelCount => models.length;
}

class Model3DConfig {
  /// Merged categories (static + remote). Populated by [mergeRemoteModels].
  static List<Model3DCategory>? _mergedCategories;

  static const List<Model3DCategory> _staticCategories = [
    // ==================== GYNAECOLOGY ====================
    Model3DCategory(
      id: 'gynaecology',
      name: 'Gynaecology',
      description: 'Female reproductive system anatomy and pathology',
      icon: '🌸',
      materialIcon: Icons.female,
      iconAsset: 'assets/icons/anatomy/gynaecology.svg',
      color: Color(0xFFEC4899),
      models: [
        // Fibroids
        Model3DItem(
          id: 'fibroid_normal',
          name: 'Normal Uterus',
          description: 'Normal uterine anatomy for comparison',
          modelFileName: 'fibroid_normal_uterus_front',
          tags: ['anatomy', 'normal', 'uterus'],
          subcategory: 'Fibroids',
        ),
        Model3DItem(
          id: 'fibroid_intramural',
          name: 'Intramural Fibroid',
          description: 'Fibroid within the myometrial wall — front and side views',
          modelFileName: 'fibroid_intramural_front',
          tags: ['pathology', 'fibroid'],
          subcategory: 'Fibroids',
          isComparisonModel: true,
          beforeModelFileName: 'fibroid_intramural_front',
          afterModelFileName: 'fibroid_intramural_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'fibroid_submucosal',
          name: 'Submucosal Fibroid',
          description: 'Fibroid bulging into the uterine cavity — front and side views',
          modelFileName: 'fibroid_submucosal_front',
          tags: ['pathology', 'fibroid'],
          subcategory: 'Fibroids',
          isComparisonModel: true,
          beforeModelFileName: 'fibroid_submucosal_front',
          afterModelFileName: 'fibroid_submucosal_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'fibroid_subserosal',
          name: 'Subserosal Fibroid',
          description: 'Fibroid projecting from the outer uterine surface — front and side views',
          modelFileName: 'fibroid_subserosal_front',
          tags: ['pathology', 'fibroid'],
          subcategory: 'Fibroids',
          isComparisonModel: true,
          beforeModelFileName: 'fibroid_subserosal_front',
          afterModelFileName: 'fibroid_subserosal_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'fibroid_cervical',
          name: 'Cervical Fibroid',
          description: 'Fibroid arising from the cervix — front and side views',
          modelFileName: 'fibroid_cervical_front',
          tags: ['pathology', 'fibroid'],
          subcategory: 'Fibroids',
          isComparisonModel: true,
          beforeModelFileName: 'fibroid_cervical_front',
          afterModelFileName: 'fibroid_cervical_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'fibroid_compression',
          name: 'Fibroid Compression',
          description: 'Effect of a fibroid compressing adjacent structures — before and after',
          modelFileName: 'fibroid_compression_before',
          tags: ['pathology', 'fibroid'],
          subcategory: 'Fibroids',
          isComparisonModel: true,
          beforeModelFileName: 'fibroid_compression_before',
          afterModelFileName: 'fibroid_compression_after',
          beforeLabel: 'Before',
          afterLabel: 'After',
        ),
        // Mullerian Anomaly
        Model3DItem(
          id: 'mullerian_normal',
          name: 'Normal Uterus',
          description: 'Normal uterus for comparison with mullerian anomalies',
          modelFileName: 'mullerian_normal',
          tags: ['anatomy', 'normal', 'mullerian'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_arcuate',
          name: 'Arcuate Uterus',
          description: 'Minor fundal indentation',
          modelFileName: 'mullerian_arcuate',
          tags: ['anomaly', 'mullerian'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_septate',
          name: 'Septate Uterus',
          description: 'Uterus divided by a septum',
          modelFileName: 'mullerian_septate',
          tags: ['anomaly', 'mullerian'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_subseptate',
          name: 'Subseptate Uterus',
          description: 'Partial septum extending less than halfway',
          modelFileName: 'mullerian_subseptate',
          tags: ['anomaly', 'mullerian'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_bicornuate_bicollis',
          name: 'Bicornuate Bicollis',
          description: 'Two horns and two cervices',
          modelFileName: 'mullerian_bicornuate_bicollis',
          tags: ['anomaly', 'mullerian'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_bicornuate_unicollis',
          name: 'Bicornuate Unicollis',
          description: 'Two horns and a single cervix',
          modelFileName: 'mullerian_bicornuate_unicollis',
          tags: ['anomaly', 'mullerian'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_unicornuate',
          name: 'Unicornuate Uterus',
          description: 'One-sided uterine development',
          modelFileName: 'mullerian_unicornuate',
          tags: ['anomaly', 'mullerian'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_didelphys',
          name: 'Uterus Didelphys',
          description: 'Complete duplication: two uterine cavities and two cervices, with a longitudinal vaginal septum',
          modelFileName: 'mullerian_didelphys',
          tags: ['anomaly', 'mullerian', 'didelphys'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_didelphys_no_septum',
          name: 'Uterus Didelphys (No Vaginal Septum)',
          description: 'Two uterine cavities and two cervices without a vaginal septum',
          modelFileName: 'mullerian_didelphys_no_septum',
          tags: ['anomaly', 'mullerian', 'didelphys'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_unicornuate_rudiment_comm',
          name: 'Unicornuate with Communicating Rudimentary Horn',
          description: 'Unicornuate uterus with a rudimentary horn whose cavity communicates with the main cavity',
          modelFileName: 'mullerian_unicornuate_rudiment_comm',
          tags: ['anomaly', 'mullerian', 'unicornuate', 'rudimentary horn'],
          subcategory: 'Mullerian Anomaly',
        ),
        Model3DItem(
          id: 'mullerian_unicornuate_rudiment_noncomm',
          name: 'Unicornuate with Non-communicating Rudimentary Horn',
          description: 'Unicornuate uterus with a cavitated rudimentary horn that does not communicate with the main cavity',
          modelFileName: 'mullerian_unicornuate_rudiment_noncomm',
          tags: ['anomaly', 'mullerian', 'unicornuate', 'rudimentary horn'],
          subcategory: 'Mullerian Anomaly',
        ),
        // Ovary
        Model3DItem(
          id: 'ovary_simple_cyst',
          name: 'Simple Ovarian Cyst',
          description: 'Fluid-filled simple cyst — two views',
          modelFileName: 'ovary_simple_cyst',
          tags: ['pathology', 'ovary', 'cyst'],
          subcategory: 'Ovary',
          isComparisonModel: true,
          beforeModelFileName: 'ovary_simple_cyst',
          afterModelFileName: 'ovary_simple_cyst_2',
          beforeLabel: 'View 1',
          afterLabel: 'View 2',
        ),
        Model3DItem(
          id: 'ovary_hemorrhagic',
          name: 'Hemorrhagic Cyst',
          description: 'Hemorrhagic cyst — fresh clot and retracted clot',
          modelFileName: 'ovary_hemorrhagic_cyst',
          tags: ['pathology', 'ovary', 'cyst'],
          subcategory: 'Ovary',
          isComparisonModel: true,
          beforeModelFileName: 'ovary_hemorrhagic_cyst',
          afterModelFileName: 'ovary_hemorrhagic_cyst_retracted',
          beforeLabel: 'Fresh',
          afterLabel: 'Retracted',
        ),
        Model3DItem(
          id: 'ovary_dermoid',
          name: 'Dermoid Cyst',
          description: 'Mature teratoma containing varied tissue',
          modelFileName: 'ovary_dermoid_cyst_1',
          tags: ['pathology', 'ovary', 'cyst'],
          subcategory: 'Ovary',
        ),
        Model3DItem(
          id: 'ovary_polycystic',
          name: 'Polycystic Ovary (PCOS)',
          description: 'Multiple peripheral follicles — two views',
          modelFileName: 'ovary_polycystic_1',
          tags: ['pathology', 'ovary', 'pcos'],
          subcategory: 'Ovary',
          isComparisonModel: true,
          beforeModelFileName: 'ovary_polycystic_1',
          afterModelFileName: 'ovary_polycystic_2',
          beforeLabel: 'View 1',
          afterLabel: 'View 2',
        ),
        Model3DItem(
          id: 'ovary_follicular',
          name: 'Follicular Cyst',
          description: 'Follicular cyst development sequence',
          modelFileName: 'ovary_follicular_cyst_sequence',
          tags: ['pathology', 'ovary', 'cyst'],
          subcategory: 'Ovary',
        ),
        // Ovulation
        Model3DItem(
          id: 'ovary_ovulation',
          name: 'Ovulation',
          description: 'Ovulation shown side-by-side — two views',
          modelFileName: 'ovary_ovulation_1',
          tags: ['anatomy', 'ovary', 'follicle'],
          subcategory: 'Ovulation',
          isComparisonModel: true,
          beforeModelFileName: 'ovary_ovulation_1',
          afterModelFileName: 'ovary_ovulation_2',
          beforeLabel: 'View 1',
          afterLabel: 'View 2',
        ),
        // Endometrium
        Model3DItem(
          id: 'endo_normal',
          name: 'Normal Endometrium',
          description: 'Normal endometrial lining — front and side views',
          modelFileName: 'uterus_endo_normal_front',
          tags: ['anatomy', 'normal', 'endometrium'],
          subcategory: 'Endometrium',
          isComparisonModel: true,
          beforeModelFileName: 'uterus_endo_normal_front',
          afterModelFileName: 'uterus_endo_normal_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'endo_polyp',
          name: 'Endometrial Polyp',
          description: 'Focal endometrial overgrowth — front and side views',
          modelFileName: 'uterus_endo_polyp_front',
          tags: ['pathology', 'endometrium', 'polyp'],
          subcategory: 'Endometrium',
          isComparisonModel: true,
          beforeModelFileName: 'uterus_endo_polyp_front',
          afterModelFileName: 'uterus_endo_polyp_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'endo_hyperplasia',
          name: 'Endometrial Hyperplasia',
          description: 'Thickened endometrium — front and side views',
          modelFileName: 'uterus_endo_hyperplasia_front',
          tags: ['pathology', 'endometrium', 'hyperplasia'],
          subcategory: 'Endometrium',
          isComparisonModel: true,
          beforeModelFileName: 'uterus_endo_hyperplasia_front',
          afterModelFileName: 'uterus_endo_hyperplasia_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'endo_cystic',
          name: 'Cystic Endometrial Hyperplasia',
          description: 'Cystic glandular changes — front and side views',
          modelFileName: 'uterus_endo_cystic_front',
          tags: ['pathology', 'endometrium', 'hyperplasia'],
          subcategory: 'Endometrium',
          isComparisonModel: true,
          beforeModelFileName: 'uterus_endo_cystic_front',
          afterModelFileName: 'uterus_endo_cystic_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'endo_ca',
          name: 'Endometrial Carcinoma',
          description: 'Endometrial malignancy — front and side views',
          modelFileName: 'uterus_endo_ca_front',
          tags: ['pathology', 'endometrium', 'carcinoma'],
          subcategory: 'Endometrium',
          isComparisonModel: true,
          beforeModelFileName: 'uterus_endo_ca_front',
          afterModelFileName: 'uterus_endo_ca_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'adenomyosis',
          name: 'Adenomyosis',
          description: 'Endometrial tissue within the myometrium — front and side views',
          modelFileName: 'uterus_adenomyosis_front',
          tags: ['pathology', 'endometrium', 'adenomyosis'],
          subcategory: 'Endometrium',
          isComparisonModel: true,
          beforeModelFileName: 'uterus_adenomyosis_front',
          afterModelFileName: 'uterus_adenomyosis_side',
          beforeLabel: 'Front View',
          afterLabel: 'Side View',
        ),
        Model3DItem(
          id: 'endometriosis',
          name: 'Endometriosis',
          description: 'Endometrial tissue outside the uterus',
          modelFileName: 'uterus_endometriosis_front',
          tags: ['pathology', 'endometriosis'],
          subcategory: 'Endometrium',
        ),
      ],
    ),

    // ==================== OBSTETRIC ====================
    Model3DCategory(
      id: 'obstetric',
      name: 'Obstetric',
      materialIcon: Icons.pregnant_woman,
      iconAsset: 'assets/icons/anatomy/obstetric.svg',
      description: 'Pregnancy and placental normal and abnormal models',
      icon: '🤰',
      color: Color(0xFF4FA3FF),
      models: [
        // Fetal Presentation
        Model3DItem(
          id: 'pres_cephalic',
          name: 'Cephalic Presentation',
          description: 'Head-down presentation',
          modelFileName: 'cephalic',
          tags: ['normal', 'fetus', 'presentation'],
          subcategory: 'Fetal Presentation',
        ),
        Model3DItem(
          id: 'pres_breech',
          name: 'Breech Presentation',
          description: 'Buttocks/feet-first presentation',
          modelFileName: 'breech',
          tags: ['pathology', 'fetus', 'presentation'],
          subcategory: 'Fetal Presentation',
        ),
        Model3DItem(
          id: 'pres_oblique',
          name: 'Oblique Lie',
          description: 'Fetal long axis oblique to the maternal axis',
          modelFileName: 'oblique',
          tags: ['pathology', 'fetus', 'lie'],
          subcategory: 'Fetal Presentation',
        ),
        Model3DItem(
          id: 'pres_transverse',
          name: 'Transverse Lie',
          description: 'Fetal long axis perpendicular to the maternal axis',
          modelFileName: 'transverse',
          tags: ['pathology', 'fetus', 'lie'],
          subcategory: 'Fetal Presentation',
          videoFileName: 'transverse_lie_animation',
        ),
        // Amniotic Fluid
        Model3DItem(
          id: 'polyhydramnios',
          name: 'Polyhydramnios',
          description: 'Excess amniotic fluid',
          modelFileName: 'polyhydramnios',
          tags: ['pathology', 'amniotic', 'fluid'],
          subcategory: 'Amniotic Fluid',
          videoFileName: 'polyhydramnios_animation',
        ),
        Model3DItem(
          id: 'oligohydramnios',
          name: 'Oligohydramnios',
          description: 'Reduced amniotic fluid',
          modelFileName: 'oligohydramnios',
          tags: ['pathology', 'amniotic', 'fluid'],
          subcategory: 'Amniotic Fluid',
          videoFileName: 'oligohydramnios_animation',
        ),
        // Placenta Previa
        Model3DItem(
          id: 'previa1',
          name: 'Placenta Previa Type I',
          description: 'Low-lying placenta',
          modelFileName: 'previa_stage1',
          tags: ['pathology', 'placenta', 'previa'],
          subcategory: 'Placenta Previa',
        ),
        Model3DItem(
          id: 'previa2',
          name: 'Placenta Previa Type II',
          description: 'Marginal previa',
          modelFileName: 'previa_stage2',
          tags: ['pathology', 'placenta', 'previa'],
          subcategory: 'Placenta Previa',
        ),
        Model3DItem(
          id: 'previa3',
          name: 'Placenta Previa Type III',
          description: 'Partial previa',
          modelFileName: 'previa_stage3',
          tags: ['pathology', 'placenta', 'previa'],
          subcategory: 'Placenta Previa',
        ),
        Model3DItem(
          id: 'previa4',
          name: 'Placenta Previa Type IV',
          description: 'Complete previa',
          modelFileName: 'previa_stage4',
          tags: ['pathology', 'placenta', 'previa'],
          subcategory: 'Placenta Previa',
        ),
        // Twin Pregnancy
        Model3DItem(
          id: 'twins_dcda',
          name: 'DCDA Twins',
          description: 'Dichorionic diamniotic twins',
          modelFileName: 'twins_dcda',
          tags: ['twins'],
          subcategory: 'Twin Pregnancy',
        ),
        Model3DItem(
          id: 'twins_mcda',
          name: 'MCDA Twins',
          description: 'Monochorionic diamniotic twins',
          modelFileName: 'twins_mcda',
          tags: ['twins'],
          subcategory: 'Twin Pregnancy',
        ),
        Model3DItem(
          id: 'twins_mcma',
          name: 'MCMA Twins',
          description: 'Monochorionic monoamniotic twins',
          modelFileName: 'twins_mcma',
          tags: ['twins'],
          subcategory: 'Twin Pregnancy',
        ),
        // Ectopic Pregnancy
        Model3DItem(
          id: 'ectopic_tubal',
          name: 'Tubal Ectopic',
          description: 'Ectopic pregnancy in the fallopian tube',
          modelFileName: 'ectopic_tubal',
          tags: ['pathology', 'ectopic'],
          subcategory: 'Ectopic Pregnancy',
        ),
        Model3DItem(
          id: 'ectopic_tubal_rupt',
          name: 'Ruptured Tubal Ectopic',
          description: 'Rupture of a tubal ectopic pregnancy',
          modelFileName: 'ectopic_tubal_ruptured',
          tags: ['pathology', 'ectopic', 'emergency'],
          subcategory: 'Ectopic Pregnancy',
        ),
        Model3DItem(
          id: 'ectopic_cervical',
          name: 'Cervical Ectopic',
          description: 'Ectopic pregnancy in the cervical canal',
          modelFileName: 'ectopic_cervical',
          tags: ['pathology', 'ectopic'],
          subcategory: 'Ectopic Pregnancy',
        ),
        Model3DItem(
          id: 'ectopic_interstitial',
          name: 'Interstitial Ectopic',
          description: 'Ectopic pregnancy in the interstitial tube',
          modelFileName: 'ectopic_interstitial',
          tags: ['pathology', 'ectopic'],
          subcategory: 'Ectopic Pregnancy',
        ),
        Model3DItem(
          id: 'ectopic_interstitial_rupt',
          name: 'Ruptured Interstitial Ectopic',
          description: 'Rupture of an interstitial ectopic pregnancy',
          modelFileName: 'ectopic_interstitial_ruptured',
          tags: ['pathology', 'ectopic', 'emergency'],
          subcategory: 'Ectopic Pregnancy',
          videoFileName: 'ectopic_interstitial_rupture_animation',
        ),
        // Early Pregnancy
        Model3DItem(
          id: 'early_normal',
          name: 'Normal Early Pregnancy',
          description: 'Normal intrauterine early pregnancy',
          modelFileName: 'normal_pregnancy',
          tags: ['normal', 'pregnancy'],
          subcategory: 'Early Pregnancy',
          videoFileName: 'early_pregnancy_normal_vs_anembryonic_v3',
        ),
        Model3DItem(
          id: 'early_anembryonic',
          name: 'Anembryonic Pregnancy',
          description: 'Gestational sac without an embryo (blighted ovum)',
          modelFileName: 'anembryonic_pregnancy',
          tags: ['pathology', 'pregnancy'],
          subcategory: 'Early Pregnancy',
        ),
        Model3DItem(
          id: 'early_rpoc',
          name: 'Retained Products (RPOC)',
          description: 'Retained products of conception with miscarriage sequence',
          modelFileName: 'rpoc',
          tags: ['pathology', 'pregnancy'],
          subcategory: 'Early Pregnancy',
          videoFileName: 'miscarriage_sequence_v4',
        ),
        Model3DItem(
          id: 'early_sch',
          name: 'Subchorionic Hematoma',
          description: 'Blood collection between the chorion and uterine wall',
          modelFileName: 'subchorionic_hematoma',
          tags: ['pathology', 'pregnancy'],
          subcategory: 'Early Pregnancy',
        ),
        // Nuchal Cord
        Model3DItem(
          id: 'nuchal_cord',
          name: 'Nuchal Cord',
          description: 'Umbilical cord looped around the fetal neck',
          modelFileName: 'cord_loop',
          tags: ['pathology', 'cord'],
          subcategory: 'Nuchal Cord',
          videoFileName: 'nuchal_cord_animation',
        ),
        // Pregnancy in Mullerian Anomaly
        Model3DItem(
          id: 'pregnancy_bicornuate',
          name: 'Pregnancy in Bicornuate Uterus',
          description: 'Pregnancy developing in one horn of a bicornuate uterus',
          modelFileName: 'pregnancy_bicornuate',
          tags: ['pathology', 'pregnancy', 'mullerian', 'bicornuate'],
          subcategory: 'Pregnancy in Mullerian Anomaly',
        ),
      ],
    ),

    // ==================== CARDIAC ====================
    Model3DCategory(
      id: 'cardiac',
      name: 'Cardiovascular',
      description: 'Heart and blood vessel anatomy',
      icon: '❤️',
      materialIcon: Icons.favorite,
      iconAsset: 'assets/icons/anatomy/cardiac.svg',
      color: Color(0xFFEF4444),
      models: [
        Model3DItem(
          id: 'heart_normal',
          name: 'Heart - Normal',
          description: 'Complete cardiac anatomy with chambers and valves',
          modelFileName: 'heart_normal',
          tags: ['anatomy', 'normal', 'heart'],
        ),
        Model3DItem(
          id: 'heart_coronary',
          name: 'Coronary Arteries',
          description: 'Heart with coronary artery system highlighted',
          modelFileName: 'heart_coronary',
          tags: ['anatomy', 'coronary', 'arteries'],
        ),
      ],
    ),

    // ==================== RENAL ====================
    Model3DCategory(
      id: 'renal',
      name: 'Renal System',
      description: 'Kidney and urinary tract anatomy',
      icon: '💎',
      materialIcon: Icons.water_drop,
      iconAsset: 'assets/icons/anatomy/renal.svg',
      color: Color(0xFFF59E0B),
      models: [
        Model3DItem(
          id: 'kidney_normal',
          name: 'Kidney - Normal',
          description: 'Normal kidney anatomy showing cortex, medulla, and pelvis',
          modelFileName: 'kidney_normal',
          tags: ['anatomy', 'normal', 'kidney'],
        ),
        Model3DItem(
          id: 'kidney_stones',
          name: 'Kidney Stones',
          description: 'Kidney with calculi in various locations',
          modelFileName: 'kidney_stones',
          tags: ['pathology', 'stones', 'kidney'],
        ),
      ],
    ),

    // ==================== RESPIRATORY ====================
    Model3DCategory(
      id: 'respiratory',
      name: 'Respiratory',
      description: 'Lungs and airway anatomy',
      icon: '💨',
      materialIcon: Icons.air,
      iconAsset: 'assets/icons/anatomy/respiratory.svg',
      color: Color(0xFF4FA3FF),
      models: [
        Model3DItem(
          id: 'lungs_normal',
          name: 'Lungs - Normal',
          description: 'Normal pulmonary anatomy with bronchial tree',
          modelFileName: 'lungs_normal',
          tags: ['anatomy', 'normal', 'lungs'],
        ),
      ],
    ),

    // ==================== NEUROLOGICAL ====================
    Model3DCategory(
      id: 'neuro',
      name: 'Neurological',
      description: 'Brain and nervous system anatomy',
      icon: '🧠',
      materialIcon: Icons.psychology,
      iconAsset: 'assets/icons/anatomy/neuro.svg',
      color: Color(0xFF8B5CF6),
      models: [
        Model3DItem(
          id: 'brain_normal',
          name: 'Brain - Normal',
          description: 'Complete brain anatomy with major structures',
          modelFileName: 'brain_normal',
          tags: ['anatomy', 'normal', 'brain'],
        ),
      ],
    ),

    // ==================== HEPATIC ====================
    Model3DCategory(
      id: 'hepatic',
      name: 'Hepatobiliary',
      description: 'Liver and biliary system anatomy',
      icon: '🔶',
      materialIcon: Icons.hexagon,
      iconAsset: 'assets/icons/anatomy/hepatic.svg',
      color: Color(0xFF10B981),
      models: [
        Model3DItem(
          id: 'liver_normal',
          name: 'Liver - Normal',
          description: 'Normal liver anatomy with segments',
          modelFileName: 'liver_normal',
          tags: ['anatomy', 'normal', 'liver'],
        ),
      ],
    ),

    // ==================== MUSCULOSKELETAL ====================
    Model3DCategory(
      id: 'musculoskeletal',
      name: 'Musculoskeletal',
      description: 'Bones, joints, and muscles',
      icon: '🦴',
      materialIcon: Icons.accessibility_new,
      iconAsset: 'assets/icons/anatomy/musculoskeletal.svg',
      color: Color(0xFF6366F1),
      models: [
        Model3DItem(
          id: 'spine_normal',
          name: 'Spine - Normal',
          description: 'Complete spinal column anatomy',
          modelFileName: 'spine_normal',
          tags: ['anatomy', 'normal', 'spine'],
        ),
      ],
    ),

    // ==================== ENDOCRINE ====================
    Model3DCategory(
      id: 'endocrine',
      name: 'Endocrine',
      description: 'Thyroid, adrenal, and other glands',
      icon: '🦋',
      materialIcon: Icons.local_hospital,
      iconAsset: 'assets/icons/anatomy/endocrine.svg',
      color: Color(0xFFF97316),
      models: [
        Model3DItem(
          id: 'thyroid_normal',
          name: 'Thyroid - Normal',
          description: 'Normal thyroid gland anatomy',
          modelFileName: 'thyroid_normal',
          tags: ['anatomy', 'normal', 'thyroid'],
        ),
      ],
    ),
  ];

  /// The static categories list (for backward compatibility).
  static List<Model3DCategory> get categories => _mergedCategories ?? _staticCategories;

  // Get all categories (static + remote merged)
  static List<Model3DCategory> getAllCategories() => categories;

  // Get category by ID
  static Model3DCategory? getCategoryById(String id) {
    try {
      return categories.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  // Get all models across all categories
  static List<Model3DItem> getAllModels() {
    return categories.expand((c) => c.models).toList();
  }

  // Search models by name or tag
  static List<Model3DItem> searchModels(String query) {
    final lowerQuery = query.toLowerCase();
    return getAllModels().where((model) {
      return model.name.toLowerCase().contains(lowerQuery) ||
          model.description.toLowerCase().contains(lowerQuery) ||
          model.tags.any((tag) => tag.toLowerCase().contains(lowerQuery));
    }).toList();
  }

  // Get total model count
  static int get totalModelCount => getAllModels().length;

  /// Merge remote Firestore models into the static config.
  /// Call this once after fetching the remote catalog.
  /// Remote models are appended to their matching category (by categoryId)
  /// or skip if a model with the same id already exists.
  static void mergeRemoteModels(List<RemoteModelEntry> remoteModels) {
    if (remoteModels.isEmpty) {
      _mergedCategories = null;
      return;
    }

    // Group remote models by categoryId
    final Map<String, List<RemoteModelEntry>> grouped = {};
    for (final remote in remoteModels) {
      grouped.putIfAbsent(remote.categoryId, () => []).add(remote);
    }

    // Build merged categories
    final merged = <Model3DCategory>[];
    for (final category in _staticCategories) {
      final remoteForCategory = grouped.remove(category.id);
      if (remoteForCategory == null || remoteForCategory.isEmpty) {
        merged.add(category);
        continue;
      }

      // Get existing model IDs/filenames to avoid duplicates
      final existingIds = category.models.map((m) => m.id).toSet();
      final existingFileNames = category.models.map((m) => m.modelFileName).toSet();
      // Only allow remote models with a subcategory that already exists in this
      // category (or no subcategory). Firestore auto-catalog can create entries
      // with wrong/orphan subcategories (e.g. "Hydramnios", "Test") from folder
      // names that don't match the static config's subcategory names.
      final knownSubcategories = category.models
          .map((m) => m.subcategory)
          .whereType<String>()
          .toSet();

      final newModels = <Model3DItem>[];
      for (final remote in remoteForCategory) {
        if (existingIds.contains(remote.id) ||
            existingIds.contains(remote.modelFileName) ||
            existingFileNames.contains(remote.modelFileName)) {
          continue; // Already in static config
        }
        // Skip remote models with an unknown subcategory
        if (remote.subcategory.isNotEmpty &&
            !knownSubcategories.contains(remote.subcategory)) {
          continue;
        }
        newModels.add(Model3DItem(
          id: remote.id,
          name: remote.name,
          description: remote.description,
          modelFileName: remote.modelFileName,
          tags: remote.tags,
          subcategory: remote.subcategory.isNotEmpty ? remote.subcategory : null,
        ));
      }

      merged.add(Model3DCategory(
        id: category.id,
        name: category.name,
        description: category.description,
        icon: category.icon,
        color: category.color,
        models: [...category.models, ...newModels],
      ));
    }

    _mergedCategories = merged;
  }
}
