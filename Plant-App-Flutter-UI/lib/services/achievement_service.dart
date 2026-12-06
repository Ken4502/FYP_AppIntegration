import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:urbangreen/models/achievement_model.dart';
import 'package:urbangreen/models/plant_model.dart';
import 'package:urbangreen/services/care_log_service.dart';
import 'package:urbangreen/services/plant_service.dart';
import 'package:urbangreen/services/platform/web_hardware_bridge.dart';

class AchievementService {
  static final AchievementService _instance = AchievementService._internal();
  factory AchievementService() => _instance;
  AchievementService._internal();

  static const String _diagKey = 'urbangreen_diag_scans_count';
  static const String _storeKey = 'urbangreen_store_actions_count';
  static const String _unlockedAchKey = 'urbangreen_unlocked_achievements_set';

  /// In-memory cache of permanently unlocked achievement IDs
  Set<String>? _cachedUnlockedIds;

  /// Loads the set of achievements that have EVER been unlocked.
  /// Rule: Once an achievement is unlocked, it CANNOT be locked back.
  Set<String> _getPermanentlyUnlockedIds() {
    if (_cachedUnlockedIds != null) return _cachedUnlockedIds!;
    try {
      final raw = WebHardwareBridge.loadStorage(_unlockedAchKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final List list = jsonDecode(raw) as List;
        _cachedUnlockedIds = list.map((e) => e.toString()).toSet();
        return _cachedUnlockedIds!;
      }
    } catch (_) {}
    _cachedUnlockedIds = {};
    return _cachedUnlockedIds!;
  }

  /// Permanently commits an unlocked achievement ID to storage so it cannot be locked back.
  void _markPermanentlyUnlocked(String id) {
    try {
      final set = _getPermanentlyUnlockedIds();
      if (!set.contains(id)) {
        set.add(id);
        _cachedUnlockedIds = set;
        WebHardwareBridge.saveStorage(_unlockedAchKey, jsonEncode(set.toList()));
      }
    } catch (_) {}
  }

  /// Records a successful AI plant diagnostic scan
  void recordDiagnosticScan() {
    try {
      final current = getDiagnosticScanCount();
      WebHardwareBridge.saveStorage(_diagKey, (current + 1).toString());
    } catch (_) {}
  }

  int getDiagnosticScanCount() {
    try {
      final val = WebHardwareBridge.loadStorage(_diagKey);
      if (val != null) return int.tryParse(val) ?? 0;
    } catch (_) {}
    return 0;
  }

  /// Records an e-commerce cart or order activity
  void recordStoreAction() {
    try {
      final current = getStoreActionCount();
      WebHardwareBridge.saveStorage(_storeKey, (current + 1).toString());
    } catch (_) {}
  }

  int getStoreActionCount() {
    try {
      final val = WebHardwareBridge.loadStorage(_storeKey);
      if (val != null) return int.tryParse(val) ?? 0;
    } catch (_) {}
    return 0;
  }

  /// Evaluates and returns all botanical achievement badges.
  /// Any milestone that has EVER been unlocked remains unlocked permanently.
  List<Achievement> getAchievements({
    List<Plant>? customPlants,
    int? customWateringCount,
  }) {
    final plants = customPlants ?? PlantService().myPlants;
    final plantCount = plants.length;
    final hasIot = plants.any((p) => p.hasIot);

    final waterCount = customWateringCount ??
        CareLogService().wateringLogs.length;

    final scanCount = getDiagnosticScanCount();
    final storeCount = getStoreActionCount();

    final permanentlyUnlocked = _getPermanentlyUnlockedIds();

    Achievement createAchievement({
      required String id,
      required String title,
      required String description,
      required IconData icon,
      required Color color,
      required int rawProgress,
      required int maxProgress,
      required bool conditionMet,
      required String category,
    }) {
      final bool isAlreadyUnlocked = permanentlyUnlocked.contains(id);
      final bool isUnlockedNow = isAlreadyUnlocked || conditionMet;

      if (isUnlockedNow && !isAlreadyUnlocked) {
        _markPermanentlyUnlocked(id);
      }

      // If unlocked, progress stays pinned at maxProgress and cannot drop
      final int effectiveProgress = isUnlockedNow
          ? maxProgress
          : rawProgress.clamp(0, maxProgress);

      return Achievement(
        id: id,
        title: title,
        description: description,
        icon: icon,
        color: color,
        currentProgress: effectiveProgress,
        maxProgress: maxProgress,
        isUnlocked: isUnlockedNow,
        category: category,
      );
    }

    return [
      // 1. First Sprout
      createAchievement(
        id: 'first_sprout',
        title: 'First Sprout',
        description: 'Add your first plant specimen to the garden sanctuary',
        icon: Icons.eco_outlined,
        color: const Color(0xFF2E7D32),
        rawProgress: plantCount,
        maxProgress: 1,
        conditionMet: plantCount >= 1,
        category: 'Gardening',
      ),

      // 2. Green Thumb
      createAchievement(
        id: 'green_thumb',
        title: 'Green Thumb',
        description: 'Cultivate 3 or more healthy plants in your sanctuary',
        icon: Icons.yard_outlined,
        color: const Color(0xFF1B5E20),
        rawProgress: plantCount,
        maxProgress: 3,
        conditionMet: plantCount >= 3,
        category: 'Gardening',
      ),

      // 3. Urban Botanist
      createAchievement(
        id: 'urban_botanist',
        title: 'Urban Botanist',
        description: 'Cultivate 5 or more botanical specimens across your home',
        icon: Icons.park_outlined,
        color: const Color(0xFF004D40),
        rawProgress: plantCount,
        maxProgress: 5,
        conditionMet: plantCount >= 5,
        category: 'Mastery',
      ),

      // 4. Hydration Hero
      createAchievement(
        id: 'hydration_hero',
        title: 'Hydration Hero',
        description: 'Log 5 hydration and watering events for your specimens',
        icon: Icons.water_drop_outlined,
        color: const Color(0xFF0288D1),
        rawProgress: waterCount,
        maxProgress: 5,
        conditionMet: waterCount >= 5,
        category: 'Care',
      ),

      // 5. Cyber-Botanist
      createAchievement(
        id: 'cyber_botanist',
        title: 'Cyber-Botanist',
        description: 'Connect an automated IoT telemetry probe or sensor',
        icon: Icons.sensors,
        color: const Color(0xFF5E35B1),
        rawProgress: hasIot ? 1 : 0,
        maxProgress: 1,
        conditionMet: hasIot,
        category: 'IoT Tech',
      ),

      // 6. Foliage Diagnostician
      createAchievement(
        id: 'foliage_diagnostician',
        title: 'Foliage Scout',
        description: 'Perform an AI computer vision plant health diagnosis',
        icon: Icons.document_scanner_outlined,
        color: const Color(0xFFE65100),
        rawProgress: scanCount,
        maxProgress: 1,
        conditionMet: scanCount >= 1,
        category: 'AI Vision',
      ),

      // 7. Botanical Marketplace Supporter
      createAchievement(
        id: 'marketplace_patron',
        title: 'Market Supporter',
        description: 'Explore and interact with UrbanGreen botanical supplies',
        icon: Icons.shopping_bag_outlined,
        color: const Color(0xFFC2185B),
        rawProgress: storeCount,
        maxProgress: 1,
        conditionMet: storeCount >= 1,
        category: 'Community',
      ),
    ];
  }

  int get unlockedCount =>
      getAchievements().where((a) => a.isUnlocked).length;

  int get totalCount => getAchievements().length;

  double get overallProgress {
    final list = getAchievements();
    if (list.isEmpty) return 0.0;
    return list.where((a) => a.isUnlocked).length / list.length;
  }

  /// Reset internal state and unlocked cache (used for testing)
  @visibleForTesting
  void resetForTesting() {
    _cachedUnlockedIds = null;
    try {
      WebHardwareBridge.saveStorage(_unlockedAchKey, '');
      WebHardwareBridge.saveStorage(_diagKey, '0');
      WebHardwareBridge.saveStorage(_storeKey, '0');
    } catch (_) {}
  }
}
