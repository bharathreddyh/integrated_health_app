// lib/services/model_3d_service.dart
// Downloads 3D models via a Cloud Function that verifies Firebase Auth
// and returns a short-lived signed URL. Direct Storage access is blocked.

import 'package:flutter/material.dart';
import 'firebase_ready.dart';

import 'dart:async';
import 'dart:convert' as json;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// Thrown internally when an HTTP download gets a 401/403 so the caller can
/// fall back to the authenticated SDK download path.
class _HttpAuthError {}

/// Metadata for a single downloadable asset.
class AssetInfo {
  final String id;
  final String name;
  final String systemId;
  final String url;
  final int sizeBytes; // approximate size in bytes
  final String fileExtension;

  const AssetInfo({
    required this.id,
    required this.name,
    required this.systemId,
    required this.url,
    required this.sizeBytes,
    this.fileExtension = 'glb',
  });

  /// Extract Firebase Storage path from the full URL.
  /// e.g. "https://...firebasestorage.app/o/models%2Ffile.glb?alt=media&token=..."
  ///   → "models/file.glb"
  String get storagePath {
    // Extract the encoded path between "/o/" and "?"
    final oIndex = url.indexOf('/o/');
    final qIndex = url.indexOf('?', oIndex);
    final encoded = url.substring(oIndex + 3, qIndex > 0 ? qIndex : url.length);
    return Uri.decodeComponent(encoded);
  }
}

/// Live status of an in-progress download, including speed and ETA.
class DownloadStatus {
  final double progress; // 0.0 .. 1.0
  final int receivedBytes;
  final int totalBytes;
  final double bytesPerSecond; // current download speed
  final Duration? eta; // estimated time remaining (null if unknown)

  const DownloadStatus({
    required this.progress,
    required this.receivedBytes,
    required this.totalBytes,
    required this.bytesPerSecond,
    this.eta,
  });

  /// "~12s", "~1m 20s", or "" when unknown.
  String get etaText {
    final e = eta;
    if (e == null) return '';
    final s = e.inSeconds;
    if (s < 1) return '<1s';
    if (s < 60) return '~${s}s';
    final m = s ~/ 60;
    final rem = s % 60;
    return rem == 0 ? '~${m}m' : '~${m}m ${rem}s';
  }

  /// "1.4 MB/s" or "" when unknown.
  String get speedText {
    if (bytesPerSecond <= 0) return '';
    final mbps = bytesPerSecond / (1024 * 1024);
    if (mbps >= 0.1) return '${mbps.toStringAsFixed(1)} MB/s';
    final kbps = bytesPerSecond / 1024;
    return '${kbps.toStringAsFixed(0)} KB/s';
  }
}

/// Thrown when the network drops mid-download. The partial (.part) file is
/// preserved so the next attempt resumes instead of restarting.
class DownloadNetworkException implements Exception {
  final String message;
  DownloadNetworkException([this.message =
      'Internet connection lost. Reconnect and tap retry to continue.']);
  @override
  String toString() => message;
}

/// A medical system with its downloadable assets.
class SystemAssetGroup {
  final String systemId;
  final String name;
  final String description;
  final int colorValue;
  final IconData icon;
  final List<AssetInfo> assets;

  const SystemAssetGroup({
    required this.systemId,
    required this.name,
    required this.description,
    required this.colorValue,
    required this.icon,
    required this.assets,
  });

  /// Total download size for this system in bytes.
  int get totalSizeBytes => assets.fold(0, (sum, a) => sum + a.sizeBytes);

  /// Human-readable size string.
  String get formattedSize {
    final mb = totalSizeBytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    final kb = totalSizeBytes / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }
}

class Model3DService {
  static final Model3DService instance = Model3DService._();
  Model3DService._();

  static const _prefKeySetupDone = 'asset_download_setup_done';

  // ─── Asset Registry ────────────────────────────────────────────────
  // Add new assets here. Sizes are approximate (used for UI display).
  // After uploading a file to Firebase Storage > models/ folder,
  // paste the download URL below.

  static const List<SystemAssetGroup> systemAssets = [
    SystemAssetGroup(
      systemId: 'gynaecology',
      name: 'Gynaecology',
      description: '3D models: Uterus, Fibroids, Ovarian cysts, PCOS',
      colorValue: 0xFFEC4899,
      icon: Icons.favorite,
      assets: [
        AssetInfo(
          id: 'uterus_endo_ca_front',
          name: 'Uterus Endo Ca Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_ca_front.glb?alt=media&token=c601aaf1-a471-4560-a897-35277121b7d6',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_ca_side',
          name: 'Uterus Endo Ca Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_ca_side.glb?alt=media&token=8f7cc85d-3610-4105-bd1b-92d665209ff1',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_cystic_front',
          name: 'Uterus Endo Cystic Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_cystic_front.glb?alt=media&token=4bb10088-838c-4a15-9453-cfde36e466e9',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_cystic_side',
          name: 'Uterus Endo Cystic Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_cystic_side.glb?alt=media&token=2f9059f9-dac9-41f2-9990-7acf13e9ee42',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_hyperplasia_front',
          name: 'Uterus Endo Hyperplasia Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_hyperplasia_front.glb?alt=media&token=16fb43ad-fa4f-425a-ba3a-9419fb200973',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_hyperplasia_side',
          name: 'Uterus Endo Hyperplasia Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_hyperplasia_side.glb?alt=media&token=270ca4ab-2a44-4ed1-9e4d-62951f640605',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_normal_front',
          name: 'Uterus Endo Normal Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_normal_front.glb?alt=media&token=22d97b43-734b-4a07-9652-f2402c16ceec',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_normal_side',
          name: 'Uterus Endo Normal Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_normal_side.glb?alt=media&token=7f8a4545-c205-4ec6-b3ea-286d9a7af208',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_polyp_front',
          name: 'Uterus Endo Polyp Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_polyp_front.glb?alt=media&token=383f21e6-83e1-404c-aaeb-44708f81116f',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endo_polyp_side',
          name: 'Uterus Endo Polyp Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fendometrium%2Futerus_endo_polyp_side.glb?alt=media&token=1d8eea0d-5eab-415a-9bf2-2da9a72399b9',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_dermoid_cyst_1',
          name: 'Ovary Dermoid Cyst 1',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_dermoid_cyst_1.glb?alt=media&token=a6f3e16f-0412-4e34-b1d6-5272065a1916',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_follicular_cyst_sequence',
          name: 'Ovary Follicular Cyst Sequence',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_follicular_cyst_sequence.glb?alt=media&token=da3c400e-1fa0-4a7e-9c14-0c555039883f',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_hemorrhagic_cyst',
          name: 'Ovary Hemorrhagic Cyst',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_hemorrhagic_cyst.glb?alt=media&token=e2bfd1cc-0674-4347-b0dc-996e73764c02',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_hemorrhagic_cyst_retracted',
          name: 'Ovary Hemorrhagic Cyst Retracted',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_hemorrhagic_cyst_retracted.glb?alt=media&token=024c9b5d-a936-48bf-b21c-06fc2b0a1511',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_ovulation_1',
          name: 'Ovary Ovulation 1',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_ovulation_1.glb?alt=media&token=5763c14d-e187-4685-81af-efb691047d73',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_ovulation_2',
          name: 'Ovary Ovulation 2',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_ovulation_2.glb?alt=media&token=5488c53f-73f8-475c-a2c2-807e313b4162',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_polycystic_1',
          name: 'Ovary Polycystic 1',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_polycystic_1.glb?alt=media&token=0344ed6e-11ef-43b6-8d9e-d593260dc46c',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_polycystic_2',
          name: 'Ovary Polycystic 2',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_polycystic_2.glb?alt=media&token=7c30f0bf-516e-426b-96f8-792b907cfc12',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_simple_cyst',
          name: 'Ovary Simple Cyst',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_simple_cyst.glb?alt=media&token=b91bc3f5-c105-462a-af0e-feb75c1d823f',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ovary_simple_cyst_2',
          name: 'Ovary Simple Cyst 2',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fovary%2Fovary_simple_cyst_2.glb?alt=media&token=c32bc930-82d6-45e5-82a7-bb41daffe143',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_cervical_front',
          name: 'Fibroid Cervical Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_cervical_front.glb?alt=media&token=862bcd29-b45b-4f29-839b-527458210bd9',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_cervical_side',
          name: 'Fibroid Cervical Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_cervical_side.glb?alt=media&token=1930d5e3-10e5-4165-91da-0e657522bf9f',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_compression_after',
          name: 'Fibroid Compression After',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_compression_after.glb?alt=media&token=eb464f8b-ad0f-4178-9796-a29b9c8a6bce',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_compression_before',
          name: 'Fibroid Compression Before',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_compression_before.glb?alt=media&token=4197b1c0-95bc-42a8-b78a-a5695915618d',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_intramural_front',
          name: 'Fibroid Intramural Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_intramural_front.glb?alt=media&token=566d6fd6-950e-4891-b6b2-3ad8de9eba9c',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_intramural_side',
          name: 'Fibroid Intramural Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_intramural_side.glb?alt=media&token=ca1e1fb4-608a-4427-9539-d1317cb3fd9c',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_normal_uterus_front',
          name: 'Fibroid Normal Uterus Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_normal_uterus_front.glb?alt=media&token=f2951025-a28b-4a8e-942a-20dab239529c',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_submucosal_front',
          name: 'Fibroid Submucosal Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_submucosal_front.glb?alt=media&token=10c714ca-8379-4ac0-9d78-2e17cbe5d51f',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_submucosal_side',
          name: 'Fibroid Submucosal Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_submucosal_side.glb?alt=media&token=377a401b-4f74-4eb7-b8d7-6ab2ed8da988',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_subserosal_front',
          name: 'Fibroid Subserosal Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_subserosal_front.glb?alt=media&token=aa102a9f-15d0-4fb8-92f9-f221860fb871',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'fibroid_subserosal_side',
          name: 'Fibroid Subserosal Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Ffibroid_subserosal_side.glb?alt=media&token=77f9386d-f2b9-44c9-ac32-a2f057494e60',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_adenomyosis_front',
          name: 'Uterus Adenomyosis Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Futerus_adenomyosis_front.glb?alt=media&token=e59fe966-a986-4d0c-841a-b1651d05bf6e',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_adenomyosis_side',
          name: 'Uterus Adenomyosis Side',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Futerus_adenomyosis_side.glb?alt=media&token=d0713ecc-7588-4993-81bc-a059f30aae53',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus_endometriosis_front',
          name: 'Uterus Endometriosis Front',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Futerus%2Futerus_endometriosis_front.glb?alt=media&token=e3b61d0f-ce66-4951-9059-65096d165f3e',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_arcuate',
          name: 'Mullerian Arcuate',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_arcuate.glb?alt=media&token=f530e4f0-2bc1-4b35-b387-7dbfe7782de4',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_bicornuate_bicollis',
          name: 'Mullerian Bicornuate Bicollis',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_bicornuate_bicollis.glb?alt=media&token=b90127ee-360e-48cc-afe1-35b8b2af3ff6',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_bicornuate_unicollis',
          name: 'Mullerian Bicornuate Unicollis',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_bicornuate_unicollis.glb?alt=media&token=664d6118-9026-4af1-b411-314affc17d09',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_normal',
          name: 'Mullerian Normal',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_normal.glb?alt=media&token=96f8706c-d84c-4fba-ba34-c92d68b8f63a',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_septate',
          name: 'Mullerian Septate',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_septate.glb?alt=media&token=54e12b40-142d-409b-ac63-16df2104cc15',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_subseptate',
          name: 'Mullerian Subseptate',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_subseptate.glb?alt=media&token=13351406-a619-4d5f-a340-11b11bade677',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_unicornuate',
          name: 'Mullerian Unicornuate',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_unicornuate.glb?alt=media&token=8c9e9254-2e62-4264-9960-3e9206a714ff',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_didelphys',
          name: 'Mullerian Didelphys',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_didelphys.glb?alt=media&token=b18311da-03e3-4aeb-901a-4e6b6210eda9',
          sizeBytes: 7 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_didelphys_no_septum',
          name: 'Mullerian Didelphys No Septum',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_didelphys_no_septum.glb?alt=media&token=d8a7c003-22e6-4074-8390-058dc00488a4',
          sizeBytes: 7 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_unicornuate_rudiment_comm',
          name: 'Mullerian Unicornuate Rudiment Comm',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_unicornuate_rudiment_comm.glb?alt=media&token=3c639e18-fec8-42e8-9805-8068cc0bbe76',
          sizeBytes: 7 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'mullerian_unicornuate_rudiment_noncomm',
          name: 'Mullerian Unicornuate Rudiment Noncomm',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_unicornuate_rudiment_noncomm.glb?alt=media&token=ec999a2f-d240-4ed4-b763-a651753a01e6',
          sizeBytes: 7 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'uterus',
          name: 'Normal Uterus',
          systemId: 'gynaecology',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Futerus_mullerian%2Fmullerian_normal.glb?alt=media&token=96f8706c-d84c-4fba-ba34-c92d68b8f63a',
          sizeBytes: 20 * 1024 * 1024,
        ),
      ],
    ),
    SystemAssetGroup(
      systemId: 'obstetric',
      name: 'Obstetric',
      description: '3D models: Fetal Presentation, Fetal Lie, Placenta',
      colorValue: 0xFFE879F9,
      icon: Icons.pregnant_woman,
      assets: [
        AssetInfo(
          id: 'pregnancy_bicornuate',
          name: 'Pregnancy in Bicornuate Uterus',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fgynaec%2Fpregnancy_mullerian%2Fpregnancy_bicornuate.glb?alt=media&token=c33905f2-a16e-4c8b-a425-6ae8550b8e87',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'cord_loop',
          name: 'Cord Loop',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2FFetus_cord_loop%2Fcord_loop.glb?alt=media&token=1f74db83-3943-496e-8cc0-30602561c994',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'nuchal_cord_animation',
          name: 'Nuchal Cord Animation',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2FFetus_cord_loop%2Fnuchal_cord_animation.mp4?alt=media&token=544f8605-e552-41b1-9957-a4f3fdf53149',
          sizeBytes: 20 * 1024 * 1024,
          fileExtension: 'mp4',
        ),
        AssetInfo(
          id: 'anembryonic_pregnancy',
          name: 'Anembryonic Pregnancy',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fearly_pregnancy%2Fanembryonic_pregnancy.glb?alt=media&token=66380663-1fab-48b1-bee8-31f84d4d2f2d',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'early_pregnancy_normal_vs_anembryonic_v3',
          name: 'Early Pregnancy Normal Vs Anembryonic V3',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fearly_pregnancy%2Fearly_pregnancy_normal_vs_anembryonic_v3.mp4?alt=media&token=0a9f84a2-66b2-4775-82c6-8f57b9bed213',
          sizeBytes: 20 * 1024 * 1024,
          fileExtension: 'mp4',
        ),
        AssetInfo(
          id: 'miscarriage_sequence_v4',
          name: 'Miscarriage Sequence V4',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fearly_pregnancy%2Fmiscarriage_sequence_v4.mp4?alt=media&token=7177633f-a207-4fe8-862a-e32c4ce8efb6',
          sizeBytes: 20 * 1024 * 1024,
          fileExtension: 'mp4',
        ),
        AssetInfo(
          id: 'normal_pregnancy',
          name: 'Normal Pregnancy',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fearly_pregnancy%2Fnormal_pregnancy.glb?alt=media&token=26eae19c-3fcc-41f5-9c3a-b2042cec62a8',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'rpoc',
          name: 'Rpoc',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fearly_pregnancy%2Frpoc.glb?alt=media&token=0f0552b9-286f-4d8c-a887-1c6506803086',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'subchorionic_hematoma',
          name: 'Subchorionic Hematoma',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fearly_pregnancy%2Fsubchorionic_hematoma.glb?alt=media&token=1edee7b1-891f-402b-9da7-56abfdbd4561',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ectopic_cervical',
          name: 'Ectopic Cervical',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fectopic%2Fectopic_cervical.glb?alt=media&token=df1247a6-8ac0-474d-91a5-451ed1850631',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ectopic_interstitial',
          name: 'Ectopic Interstitial',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fectopic%2Fectopic_interstitial.glb?alt=media&token=c5417f22-f3b2-4827-acdf-012f37979731',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ectopic_interstitial_rupture_animation',
          name: 'Ectopic Interstitial Rupture Animation',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fectopic%2Fectopic_interstitial_rupture_animation.mp4?alt=media&token=13097c68-902b-4dae-aa81-71074ae1848f',
          sizeBytes: 20 * 1024 * 1024,
          fileExtension: 'mp4',
        ),
        AssetInfo(
          id: 'ectopic_interstitial_ruptured',
          name: 'Ectopic Interstitial Ruptured',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fectopic%2Fectopic_interstitial_ruptured.glb?alt=media&token=68b59fa7-bc38-401f-a761-6b41a677eb9b',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ectopic_tubal',
          name: 'Ectopic Tubal',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fectopic%2Fectopic_tubal.glb?alt=media&token=dd7a7614-3214-4747-8818-2986af748c2c',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'ectopic_tubal_ruptured',
          name: 'Ectopic Tubal Ruptured',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fectopic%2Fectopic_tubal_ruptured.glb?alt=media&token=22258ac1-47f8-4321-81e4-915999663f3f',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'breech',
          name: 'Breech',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ffetus_presentation%2Fbreech.glb?alt=media&token=c490f9c7-1e8f-4910-b2cf-7de12520bba1',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'cephalic',
          name: 'Cephalic',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ffetus_presentation%2Fcephalic.glb?alt=media&token=38e80f31-e93e-44d0-9b20-6dbd32239822',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'oblique',
          name: 'Oblique',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ffetus_presentation%2Foblique.glb?alt=media&token=23f8f74e-0266-42af-95ae-b60780a96d4f',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'transverse',
          name: 'Transverse',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ffetus_presentation%2Ftransverse.glb?alt=media&token=c9fda964-eca9-4d98-8282-4aa1b1ed12f5',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'transverse_lie_animation',
          name: 'Transverse Lie Animation',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ffetus_presentation%2Ftransverse_lie_animation.mp4?alt=media&token=f5c72ba2-d018-4bc1-8fd9-cff78b484e3d',
          sizeBytes: 20 * 1024 * 1024,
          fileExtension: 'mp4',
        ),
        AssetInfo(
          id: 'oligohydramnios',
          name: 'Oligohydramnios',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fhydramnios%2Foligohydramnios.glb?alt=media&token=d9989cb1-c4dc-4778-9476-0ab57d0f9c75',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'oligohydramnios_animation',
          name: 'Oligohydramnios Animation',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fhydramnios%2Foligohydramnios_animation.mp4?alt=media&token=0f073969-c965-4b68-9a78-08b3b1a1cb91',
          sizeBytes: 20 * 1024 * 1024,
          fileExtension: 'mp4',
        ),
        AssetInfo(
          id: 'polyhydramnios',
          name: 'Polyhydramnios',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fhydramnios%2Fpolyhydramnios.glb?alt=media&token=102f3511-36a3-4b98-9162-a54d3d7aa16b',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'polyhydramnios_animation',
          name: 'Polyhydramnios Animation',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fhydramnios%2Fpolyhydramnios_animation.mp4?alt=media&token=7ce8d351-c007-4a3c-a247-6431bfa81518',
          sizeBytes: 20 * 1024 * 1024,
          fileExtension: 'mp4',
        ),
        AssetInfo(
          id: 'previa_stage1',
          name: 'Previa Stage1',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fplacenta_previa%2Fprevia_stage1.glb?alt=media&token=982b11eb-b542-4fae-97f1-8535afb944ce',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'previa_stage2',
          name: 'Previa Stage2',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fplacenta_previa%2Fprevia_stage2.glb?alt=media&token=9f2e22c3-e0bc-4b65-b22a-64d9cb7ca253',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'previa_stage3',
          name: 'Previa Stage3',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fplacenta_previa%2Fprevia_stage3.glb?alt=media&token=b1bcd8af-a29c-464b-87a1-7d59b7efadf3',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'previa_stage4',
          name: 'Previa Stage4',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Fplacenta_previa%2Fprevia_stage4.glb?alt=media&token=1d3e2329-807d-4a4c-aebc-a99d431f2d27',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'twins_dcda',
          name: 'Twins Dcda',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ftwins%2Ftwins_dcda.glb?alt=media&token=af756900-8f30-4aad-a633-9019ce07a071',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'twins_mcda',
          name: 'Twins Mcda',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ftwins%2Ftwins_mcda.glb?alt=media&token=da5cba80-843b-404e-ac46-089c6e81ff61',
          sizeBytes: 20 * 1024 * 1024,
        ),
        AssetInfo(
          id: 'twins_mcma',
          name: 'Twins Mcma',
          systemId: 'obstetric',
          url:
              'https://firebasestorage.googleapis.com/v0/b/integrated-health-app-285e9.firebasestorage.app/o/models%2Fobs%2Ftwins%2Ftwins_mcma.glb?alt=media&token=635c2144-0d10-4ccf-96ea-67c33f699fd3',
          sizeBytes: 20 * 1024 * 1024,
        ),
      ],
    ),
    SystemAssetGroup(
      systemId: 'endocrine',
      name: 'Endocrine System',
      description: '3D models: Thyroid, Pituitary, Adrenal',
      colorValue: 0xFFEC4899,
      icon: Icons.science,
      assets: [
        // Add assets here when available
        // AssetInfo(id: 'thyroid', name: '3D Thyroid', ...),
      ],
    ),
    SystemAssetGroup(
      systemId: 'renal',
      name: 'Renal System',
      description: '3D models: Kidney, Nephron',
      colorValue: 0xFF4FA3FF,
      icon: Icons.water_drop,
      assets: [
        // Add assets here when available
      ],
    ),
    SystemAssetGroup(
      systemId: 'cardiovascular',
      name: 'Cardiovascular System',
      description: '3D models: Heart, Vessels',
      colorValue: 0xFFEF4444,
      icon: Icons.favorite,
      assets: [
        // Add assets here when available
      ],
    ),
    SystemAssetGroup(
      systemId: 'respiratory',
      name: 'Respiratory System',
      description: '3D models: Lungs, Airways',
      colorValue: 0xFF10B981,
      icon: Icons.air,
      assets: [
        // Add assets here when available
      ],
    ),
    SystemAssetGroup(
      systemId: 'hepatobiliary',
      name: 'Hepatobiliary System',
      description: '3D models: Liver, Gallbladder',
      colorValue: 0xFFF59E0B,
      icon: Icons.local_hospital,
      assets: [
        // Add assets here when available
      ],
    ),
    SystemAssetGroup(
      systemId: 'neurological',
      name: 'Neurological System',
      description: '3D models: Brain, Nerves',
      colorValue: 0xFF6366F1,
      icon: Icons.psychology,
      assets: [
        // Add assets here when available
      ],
    ),
    SystemAssetGroup(
      systemId: 'musculoskeletal',
      name: 'Musculoskeletal System',
      description: '3D models: Bones, Joints',
      colorValue: 0xFFA855F7,
      icon: Icons.accessibility_new,
      assets: [
        // Add assets here when available
      ],
    ),
  ];

  /// Systems that actually have assets to download.
  static List<SystemAssetGroup> get availableSystems =>
      systemAssets.where((s) => s.assets.isNotEmpty).toList();

  /// All downloadable assets across all systems.
  static List<AssetInfo> get allAssets =>
      systemAssets.expand((s) => s.assets).toList();

  // ─── First-launch check ────────────────────────────────────────────

  /// Returns true if the user has already been through the download setup.
  static Future<bool> isSetupDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefKeySetupDone) ?? false;
  }

  /// Mark the download setup as completed (user can skip or finish).
  static Future<void> markSetupDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKeySetupDone, true);
  }

  // ─── Cache directory (app-scoped, deleted on uninstall) ────────────

  Future<String> getCacheDirectory() async {
    final dir = await _cacheDir;
    return dir.path;
  }

  Future<Directory> get _cacheDir async {
    // getApplicationSupportDirectory is app-scoped on both Android & iOS
    // and is automatically deleted when the app is uninstalled.
    final appDir = await getApplicationSupportDirectory();
    final dir = Directory('${appDir.path}/models_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _localFile(String assetId, String extension) async {
    final dir = await _cacheDir;
    return File('${dir.path}/$assetId.$extension');
  }

  // ─── Cache queries ─────────────────────────────────────────────────

  /// Pinned model-viewer version. Bumping this (and the cache filename below)
  /// forces the app to download the new library instead of reusing an old
  /// cached copy — fixing models that a current viewer renders but an old
  /// cached model-viewer chokes on (e.g. "Cannot read properties of undefined
  /// (reading 'scene')" on a glTF without an explicit default scene).
  static const modelViewerVersion = '4.1.0';

  /// URL for the model-viewer web component JS library (version-pinned).
  /// Only used as a last resort — the library ships inside the app as an asset.
  static const modelViewerJsUrl =
      'https://ajax.googleapis.com/ajax/libs/model-viewer/$modelViewerVersion/model-viewer.min.js';

  static const _modelViewerJsFallbackUrls = [
    modelViewerJsUrl,
    'https://unpkg.com/@google/model-viewer@$modelViewerVersion/dist/model-viewer.min.js',
  ];

  /// Bundled copy of the library (byte-identical to the CDN v4.1.0 build).
  static const _modelViewerJsAsset = 'assets/model-viewer/model-viewer.min.js';

  static const _modelViewerJsFileName =
      'model-viewer-$modelViewerVersion.min.js';

  /// Smallest plausible size for the library; guards against a truncated or
  /// error-page file left in the cache by an earlier failed download.
  static const _modelViewerJsMinBytes = 500 * 1024;

  /// Get a local file path for model-viewer.min.js (served to the WebView by
  /// the local HTTP server). Uses the copy bundled in the app, so models
  /// render on a fresh install with no internet; the network is only tried if
  /// the bundled asset is somehow unavailable.
  Future<String> getModelViewerJsPath() async {
    final dir = await _cacheDir;
    final file = File('${dir.path}/$_modelViewerJsFileName');
    if (await file.exists() && await file.length() >= _modelViewerJsMinBytes) {
      return file.path;
    }

    // Step 1: bundled asset (no network needed).
    try {
      final data = await rootBundle.load(_modelViewerJsAsset);
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return file.path;
    } catch (e) {
      debugPrint('Bundled model-viewer.js unavailable, trying network: $e');
    }

    // Step 2: network fallbacks.
    for (final url in _modelViewerJsFallbackUrls) {
      try {
        final response =
            await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
        if (response.statusCode == 200 &&
            response.bodyBytes.length >= _modelViewerJsMinBytes) {
          await file.writeAsBytes(response.bodyBytes, flush: true);
          return file.path;
        }
      } catch (_) {}
    }
    throw Exception('model-viewer.js unavailable (bundled asset and network both failed)');
  }

  /// Check if the model-viewer JS is already cached locally.
  Future<bool> isModelViewerJsCached() async {
    final dir = await _cacheDir;
    final file = File('${dir.path}/$_modelViewerJsFileName');
    return file.exists();
  }

  Future<bool> isCached(String assetId, {String ext = 'glb'}) async {
    final file = await _localFile(assetId, ext);
    return file.exists();
  }

  Future<String?> getCachedPath(String assetId, {String ext = 'glb'}) async {
    final file = await _localFile(assetId, ext);
    if (await file.exists()) return file.path;
    return null;
  }

  /// Check which assets in a system are already downloaded.
  Future<Map<String, bool>> getSystemCacheStatus(String systemId) async {
    final group = systemAssets.firstWhere((s) => s.systemId == systemId);
    final result = <String, bool>{};
    for (final asset in group.assets) {
      result[asset.id] = await isCached(asset.id, ext: asset.fileExtension);
    }
    return result;
  }

  /// Total cached size on disk (in bytes).
  Future<int> getCachedSizeBytes() async {
    final dir = await _cacheDir;
    if (!await dir.exists()) return 0;
    int total = 0;
    await for (final entity in dir.list()) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  // ─── Download ──────────────────────────────────────────────────────

  /// Download a single asset with progress reporting.
  /// Downloads a model asset. Tries the token URL directly first (fast, no auth
  /// needed for non-revoked tokens). Falls back to authenticated SDK download
  /// if the token URL returns 401/403 (e.g. token revoked or auth-gated rules).
  Future<String> downloadAsset(
    AssetInfo asset, {
    ValueChanged<double>? onProgress,
    ValueChanged<DownloadStatus>? onStatus,
  }) async {
    // Check cache first
    final cached = await getCachedPath(asset.id, ext: asset.fileExtension);
    if (cached != null) {
      onProgress?.call(1.0);
      return cached;
    }

    // Try direct HTTP with the embedded token URL first (fastest, no auth round-trip)
    try {
      return await _downloadViaHttp(asset, onProgress: onProgress, onStatus: onStatus);
    } on _HttpAuthError {
      // Token was revoked or storage rules require SDK auth — fall through to SDK
    }

    // Fall back: authenticated Firebase Storage SDK download
    await _ensureAuth();
    return await _downloadViaSdk(asset, onProgress: onProgress);
  }

  /// True if a partially-downloaded (.part) file exists for this asset — i.e.
  /// a previous download was interrupted and can be resumed.
  Future<bool> hasPartialDownload(AssetInfo asset) async {
    final file = await _localFile(asset.id, asset.fileExtension);
    return File('${file.path}.part').exists();
  }

  /// True if any asset in the system has a resumable partial download.
  Future<bool> systemHasPartialDownload(String systemId) async {
    final group = systemAssets.firstWhere((s) => s.systemId == systemId);
    for (final a in group.assets) {
      if (await hasPartialDownload(a)) return true;
    }
    return false;
  }

  /// Delete partial (.part) files so a download starts over from zero.
  Future<void> clearPartialDownloads(String systemId) async {
    final group = systemAssets.firstWhere((s) => s.systemId == systemId);
    for (final a in group.assets) {
      final file = await _localFile(a.id, a.fileExtension);
      final part = File('${file.path}.part');
      if (await part.exists()) {
        await part.delete().catchError((_) => part);
      }
    }
  }

  /// Best-effort anonymous Firebase sign-in. Models are publicly readable
  /// (see storage.rules), so downloads do NOT require auth — this never throws.
  /// It simply attempts a sign-in if one happens to be useful, and gives up
  /// silently on failure so a flaky network can never block a download.
  Future<void> _ensureAuth() async {
    // Wait briefly for Firebase.initializeApp() (runs in background on launch).
    await firebaseReady.future
        .timeout(const Duration(seconds: 15), onTimeout: () {});

    if (FirebaseAuth.instance.currentUser != null) return;
    try {
      await FirebaseAuth.instance.signInAnonymously()
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      // Ignored — public storage rules mean downloads work without auth.
    }
  }

  Future<String> _downloadViaHttp(
    AssetInfo asset, {
    ValueChanged<double>? onProgress,
    ValueChanged<DownloadStatus>? onStatus,
  }) async {
    final file = await _localFile(asset.id, asset.fileExtension);
    final partFile = File('${file.path}.part');

    // Resume from an existing partial download if present.
    final existingBytes = await partFile.exists() ? await partFile.length() : 0;

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(asset.url));
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }
      // Attach an App Check token so this raw HTTP request satisfies the
      // Storage rule if App Check is ever enforced. Best-effort only: it is
      // wrapped in a short timeout because getToken() can hang indefinitely on
      // a device where Play Integrity isn't registered — which would leave the
      // download stuck at 0% forever. Public storage rules mean the token is
      // not required, so a null/timed-out token is fine.
      try {
        final appCheckToken = await FirebaseAppCheck.instance
            .getToken()
            .timeout(const Duration(seconds: 5));
        if (appCheckToken != null && appCheckToken.isNotEmpty) {
          request.headers['X-Firebase-AppCheck'] = appCheckToken;
        }
      } catch (_) {
        // No token (or timed out) — public rules let the request through anyway.
      }
      final response = await client.send(request)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 401 || response.statusCode == 403) {
        await response.stream.drain<void>();
        throw _HttpAuthError();
      }
      if (response.statusCode == 404) {
        await response.stream.drain<void>();
        throw FirebaseException(
          plugin: 'firebase_storage',
          code: 'object-not-found',
          message: 'No object exists at the desired reference.',
        );
      }
      // 200 = full download, 206 = server accepted Range and sends partial content.
      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.stream.drain<void>();
        throw Exception('Download failed: HTTP ${response.statusCode}');
      }

      // 206: append to existing partial file. 200: server ignored Range, restart.
      final resuming = response.statusCode == 206;
      final startBytes = resuming ? existingBytes : 0;

      // Content-Length in a 206 response is the remaining bytes, not the full size.
      // Add startBytes to recover the true total for progress reporting.
      final contentLen = response.contentLength;
      final total = (contentLen != null && contentLen > 0)
          ? contentLen + startBytes
          : asset.sizeBytes;

      final sink = resuming
          ? partFile.openWrite(mode: FileMode.append)
          : partFile.openWrite();

      int received = startBytes;
      final stopwatch = Stopwatch()..start();
      final attemptStartBytes = startBytes;
      DateTime lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
      try {
        // Stall watchdog: 90s without bytes → give up (gentler than 45s for
        // tablet Wi-Fi which can pause briefly without dying). On a true stall
        // we preserve the .part file so the next attempt resumes rather than
        // restarting from zero.
        await for (final chunk
            in response.stream.timeout(const Duration(seconds: 90))) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress?.call((received / total).clamp(0.0, 1.0));
          }
          // Emit detailed status (speed + ETA) at most ~4x/sec.
          final now = DateTime.now();
          if (onStatus != null &&
              now.difference(lastEmit).inMilliseconds >= 250) {
            lastEmit = now;
            final secs = stopwatch.elapsedMilliseconds / 1000.0;
            final bps = secs > 0 ? (received - attemptStartBytes) / secs : 0.0;
            final remaining = (total - received).clamp(0, total);
            final eta = (bps > 0)
                ? Duration(seconds: (remaining / bps).round())
                : null;
            onStatus(DownloadStatus(
              progress: total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0,
              receivedBytes: received,
              totalBytes: total,
              bytesPerSecond: bps,
              eta: eta,
            ));
          }
        }
        await sink.close();
      } on TimeoutException {
        await sink.close();
        // Preserve the .part file — it will be resumed on the next attempt.
        throw DownloadNetworkException(
            'Download stalled (no data). Reconnect and tap retry to continue.');
      } on SocketException {
        await sink.close();
        // Network dropped mid-download — keep the .part file for resume.
        throw DownloadNetworkException();
      } on http.ClientException {
        await sink.close();
        // Connection reset/closed — treat as a network drop, keep .part.
        throw DownloadNetworkException();
      } catch (e) {
        await sink.close();
        if (await partFile.exists()) await partFile.delete().catchError((_) => partFile);
        rethrow;
      }
      await partFile.rename(file.path);
      onProgress?.call(1.0);
      return file.path;
    } on DownloadNetworkException {
      rethrow;
    } on SocketException {
      // Connection failed before/at the request — keep any .part for resume.
      throw DownloadNetworkException();
    } on TimeoutException {
      throw DownloadNetworkException(
          'Could not reach the server. Check your connection and tap retry.');
    } on http.ClientException {
      throw DownloadNetworkException();
    } finally {
      client.close();
    }
  }

  Future<String> _downloadViaSdk(
    AssetInfo asset, {
    ValueChanged<double>? onProgress,
  }) async {
    final file = await _localFile(asset.id, asset.fileExtension);
    final partFile = File('${file.path}.part');
    final ref = FirebaseStorage.instance.ref(asset.storagePath);
    final task = ref.writeToFile(partFile);
    task.snapshotEvents.listen((snapshot) {
      final total = snapshot.totalBytes;
      if (total > 0) onProgress?.call(snapshot.bytesTransferred / total);
    }, onError: (_) {});
    try {
      await task.timeout(const Duration(seconds: 120));
    } on FirebaseException catch (e) {
      try { await task.cancel(); } catch (_) {}
      if (await partFile.exists()) await partFile.delete().catchError((_) => partFile);
      if (e.code == 'object-not-found') rethrow;
      throw Exception('Download failed: ${e.message ?? e.code}');
    } catch (e) {
      // Timeout or other error — cancel the task and clean up the partial file
      try { await task.cancel(); } catch (_) {}
      if (await partFile.exists()) await partFile.delete().catchError((_) => partFile);
      throw Exception('Download timed out. Check network connection.');
    }
    await partFile.rename(file.path);
    onProgress?.call(1.0);
    return file.path;
  }

  /// Download all assets for a given system.
  /// Missing assets (not yet uploaded) are skipped — they won't block others.
  /// [onProgress] receives overall progress 0.0 to 1.0.
  Future<void> downloadSystem(
    String systemId, {
    ValueChanged<double>? onProgress,
    ValueChanged<DownloadStatus>? onStatus,
  }) async {
    final group = systemAssets.firstWhere((s) => s.systemId == systemId);
    if (group.assets.isEmpty) return;

    for (int i = 0; i < group.assets.length; i++) {
      try {
        await downloadAsset(
          group.assets[i],
          onProgress: (p) {
            final overall = (i + p) / group.assets.length;
            onProgress?.call(overall);
          },
          onStatus: onStatus,
        );
      } on FirebaseException catch (e) {
        if (e.code == 'object-not-found') {
          debugPrint('Skipping missing asset ${group.assets[i].id}: ${e.message}');
        } else {
          rethrow;
        }
      } catch (e) {
        if (e.toString().contains('404') || e.toString().contains('object-not-found') || e.toString().contains('not-found')) {
          debugPrint('Skipping missing asset ${group.assets[i].id}');
        } else {
          rethrow;
        }
      }
    }
    onProgress?.call(1.0);
  }

  // ─── Legacy helper (for ModelViewerScreen compatibility) ───────────

  /// Download a model by name. Falls back to 'uterus' if model not found.
  /// Also checks the remote catalog for dynamically added models.
  Future<String> downloadModel(
    String modelName, {
    ValueChanged<double>? onProgress,
  }) async {
    // First try the static asset list by id
    AssetInfo? asset;
    try {
      asset = allAssets.firstWhere((a) => a.id == modelName);
    } catch (_) {
      asset = null;
    }

    // Also try matching by modelFileName (URL contains the file name)
    if (asset == null) {
      try {
        asset = allAssets.firstWhere(
          (a) => a.url.contains('$modelName.glb') || a.url.contains('$modelName.mp4') || a.url.contains('$modelName%2F') || a.url.contains('%2F$modelName.'),
        );
      } catch (_) {
        // Not found by file name either
      }
    }

    // If not found in static list, check the remote catalog cache
    if (asset == null) {
      try {
        final catalog = await _getRemoteCatalogAssets();
        asset = catalog.firstWhere((a) => a.id == modelName);
      } catch (_) {
        // Not in remote catalog either
      }
    }

    // Last resort: fallback to uterus
    if (asset == null) {
      try {
        asset = allAssets.firstWhere((a) => a.id == 'uterus');
      } catch (_) {
        throw Exception('No fallback model available');
      }
    }

    return downloadAsset(asset, onProgress: onProgress);
  }

  /// Get AssetInfo entries from the cached remote catalog.
  Future<List<AssetInfo>> _getRemoteCatalogAssets() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = prefs.getStringList('remote_catalog_cache') ?? [];
    final assets = <AssetInfo>[];
    for (final s in jsonList) {
      try {
        final map = Map<String, dynamic>.from(
          json.jsonDecode(s) as Map,
        );
        assets.add(AssetInfo(
          id: map['modelFileName'] ?? '',
          name: map['name'] ?? '',
          systemId: map['categoryId'] ?? '',
          url: map['downloadUrl'] ?? '',
          sizeBytes: map['sizeBytes'] ?? 0,
        ));
      } catch (_) {}
    }
    return assets;
  }

  // ─── Cache management ──────────────────────────────────────────────

  Future<void> clearAssetCache(String assetId, {String ext = 'glb'}) async {
    final file = await _localFile(assetId, ext);
    if (await file.exists()) await file.delete();
  }

  Future<void> clearSystemCache(String systemId) async {
    final group = systemAssets.firstWhere((s) => s.systemId == systemId);
    for (final asset in group.assets) {
      await clearAssetCache(asset.id, ext: asset.fileExtension);
    }
  }

  Future<void> clearAllCache() async {
    final dir = await _cacheDir;
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}
