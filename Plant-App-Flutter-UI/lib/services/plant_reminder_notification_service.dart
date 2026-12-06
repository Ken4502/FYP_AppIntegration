import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:urbangreen/models/plant_model.dart';
import 'package:urbangreen/services/plant_service.dart';
import 'package:urbangreen/services/platform/web_hardware_bridge.dart';

/// Periodic and event-driven watering reminder notification service for plants without IoT.
/// Ensures reminders trigger on schedule and dispatch native heads-up system notifications.
class PlantReminderNotificationService {
  static final PlantReminderNotificationService _instance = PlantReminderNotificationService._internal();
  factory PlantReminderNotificationService() => _instance;
  PlantReminderNotificationService._internal();

  Timer? _checkTimer;
  final Map<String, String> _lastNotifiedDate = {}; // plantId -> 'YYYY-MM-DD'
  bool _isInitialized = false;

  /// Starts the plant reminder notification watchdog
  void init() {
    if (_isInitialized) return;
    _isInitialized = true;

    debugPrint('[Reminder Watchdog] ⏰ Initialized plant reminder notification service.');

    // Check immediately on startup
    checkReminders();

    // Re-check periodically every 30 seconds
    _checkTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      checkReminders();
    });
  }

  /// Evaluates all plants in the user's garden that have manual schedule reminders enabled (no IoT)
  void checkReminders() {
    final plantService = PlantService();
    final plants = plantService.myPlants;
    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    for (final plant in plants) {
      // Must NOT be an IoT-monitored plant (IoT plants use live capacitive telemetry)
      // and MUST have reminders explicitly enabled
      if (plant.hasIot || !plant.reminderEnabled) continue;

      // Avoid notifying multiple times on the same calendar day for the same plant
      if (_lastNotifiedDate[plant.id] == todayStr) continue;

      // Check if plant is due for hydration based on its interval and lastWatered
      if (!plant.isWateringDue) continue;

      // Check if the current time of day has reached or passed the plant's reminderTime
      if (isTimeForReminder(plant.reminderTime, now)) {
        _lastNotifiedDate[plant.id] = todayStr;
        _fireReminderNotification(plant);
      }
    }
  }

  /// Parses reminder time (e.g., '09:00 AM', '02:30 PM', '14:00', '9:00')
  /// and checks if current time has reached or passed it today.
  static bool isTimeForReminder(String timeStr, DateTime now) {
    try {
      final clean = timeStr.trim().toUpperCase();
      final isPm = clean.contains('PM');
      final isAm = clean.contains('AM');
      final digitsOnly = clean.replaceAll('AM', '').replaceAll('PM', '').trim();
      final parts = digitsOnly.split(':');
      if (parts.isEmpty) return true;

      int hour = int.parse(parts[0].trim());
      int minute = parts.length > 1 ? int.parse(parts[1].trim()) : 0;

      if (isPm && hour < 12) hour += 12;
      if (isAm && hour == 12) hour = 0;

      final reminderToday = DateTime(now.year, now.month, now.day, hour, minute);
      return now.isAfter(reminderToday) || now.isAtSameMomentAs(reminderToday);
    } catch (_) {
      // If parsing fails for any reason, default to true so due plants are never missed
      return true;
    }
  }

  Future<void> _fireReminderNotification(Plant plant) async {
    debugPrint('[Reminder Watchdog] 🔔 Firing watering reminder for: "${plant.name}" (${plant.species})');
    await WebHardwareBridge.showNativeNotification(
      title: '⏰ Watering Reminder: ${plant.name}',
      body: 'It’s time to hydrate your ${plant.species}! Scheduled for ${plant.reminderTime} (every ${plant.wateringIntervalDays} days). Tap to view regimen.',
      plantId: plant.id,
      action: 'plant_reminder',
    );
  }

  /// Manually force-check or test a plant's reminder
  Future<void> triggerImmediateReminder(Plant plant) async {
    await _fireReminderNotification(plant);
  }

  void resetAlertDate(String plantId) {
    _lastNotifiedDate.remove(plantId);
  }

  void dispose() {
    _checkTimer?.cancel();
    _checkTimer = null;
    _isInitialized = false;
  }
}
