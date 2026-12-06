import 'dart:async';
import 'package:flutter/material.dart';
import 'package:urbangreen/models/iot_device_model.dart';
import 'package:urbangreen/models/plant_model.dart';
import 'package:urbangreen/screens/garden/plant_detail_screen.dart';
import 'package:urbangreen/screens/iot/low_moisture_decision_screen.dart';
import 'package:urbangreen/services/iot_hybrid_connectivity_service.dart';
import 'package:urbangreen/services/plant_service.dart';
import 'package:urbangreen/services/weather_service.dart';
import 'package:urbangreen/services/platform/web_hardware_bridge.dart';
import 'package:urbangreen/services/iot_presence_watchdog_service.dart';

class LowMoistureAlertEvent {
  final IotDevice device;
  final Plant plant;
  final int moisture;
  final DateTime timestamp;

  LowMoistureAlertEvent({
    required this.device,
    required this.plant,
    required this.moisture,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class LowMoistureDecisionService {
  static final LowMoistureDecisionService _instance = LowMoistureDecisionService._internal();
  factory LowMoistureDecisionService() => _instance;

  final Map<String, DateTime> _lastAlertTimes = {};
  final ValueNotifier<LowMoistureAlertEvent?> activeAlertNotifier = ValueNotifier(null);

  GlobalKey<NavigatorState>? navigatorKey;

  LowMoistureDecisionService._internal();

  void init(GlobalKey<NavigatorState> navKey) {
    navigatorKey = navKey;

    // Register native notification click callback
    WebHardwareBridge.setNotificationTapCallback((payload) {
      final action = payload['action']?.toString() ?? 'low_moisture_decision';
      final deviceId = payload['deviceId']?.toString() ?? '';
      final plantId = payload['plantId']?.toString() ?? '';
      _handleNotificationTap(deviceId: deviceId, plantId: plantId, action: action);
    });

    // Check if the app was launched by tapping a notification
    _checkPendingIntent();
  }

  void checkPendingNotification() {
    _checkPendingIntent();
  }

  void _checkPendingIntent() async {
    final payload = await WebHardwareBridge.getPendingNotificationPayload();
    if (payload != null) {
      final action = payload['action']?.toString() ?? 'low_moisture_decision';
      final deviceId = payload['deviceId']?.toString() ?? '';
      final plantId = payload['plantId']?.toString() ?? '';
      _handleNotificationTap(deviceId: deviceId, plantId: plantId, action: action);
    }
  }

  void _handleNotificationTap({required String deviceId, required String plantId, String action = 'low_moisture_decision'}) {
    final iotService = IotHybridConnectivityService();
    final plantService = PlantService();

    IotDevice? device;
    if (deviceId.isNotEmpty) {
      final matches = iotService.connectedIotDevices.where((d) => d.id == deviceId);
      if (matches.isNotEmpty) {
        device = matches.first;
      } else {
        device = IotPresenceWatchdogService().getDevice(deviceId);
      }
    }
    device ??= iotService.connectedIotDevices.isNotEmpty
        ? iotService.connectedIotDevices.first
        : (IotPresenceWatchdogService().monitoredDevices.isNotEmpty ? IotPresenceWatchdogService().monitoredDevices.first : null);

    Plant? plant;
    if (plantId.isNotEmpty) {
      final matches = plantService.myPlants.where((p) => p.id == plantId);
      if (matches.isNotEmpty) {
        plant = matches.first;
      }
    }
    if (plant == null && device != null) {
      final matches = plantService.myPlants.where((p) => p.iotDeviceId == device!.id);
      if (matches.isNotEmpty) {
        plant = matches.first;
      }
    }

    if (action == 'plant_reminder' && plant != null) {
      _openPlantDetails(plant);
      return;
    }

    if ((action == 'auto_water_started' || action == 'auto_water_completed') && plant != null) {
      _openPlantDetails(plant);
      return;
    }

    // Guardrail: If no real plant is linked or if the notification was a pairing / online event,
    // NEVER fabricate a fake specimen or force open the plant hydration decision screen!
    if (plant == null || device == null) {
      debugPrint('Notification tap: Device $deviceId is not assigned to a plant. Suppressing hydration decision.');
      return;
    }

    openDecisionScreen(device: device, plant: plant);
  }

  void _openPlantDetails(Plant plant) {
    final targetContext = navigatorKey?.currentContext;
    if (targetContext != null) {
      Navigator.push(
        targetContext,
        MaterialPageRoute(
          builder: (_) => PlantDetailScreen(
            plant: plant,
            onUpdate: (updated) => PlantService().updatePlant(updated),
            onDelete: (p) => PlantService().deletePlant(plant.id),
          ),
        ),
      );
    } else if (navigatorKey?.currentState != null) {
      navigatorKey!.currentState!.push(
        MaterialPageRoute(
          builder: (_) => PlantDetailScreen(
            plant: plant,
            onUpdate: (updated) => PlantService().updatePlant(updated),
            onDelete: (p) => PlantService().deletePlant(plant.id),
          ),
        ),
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openPlantDetails(plant);
      });
    }
  }

  Future<void> dispatchLowMoistureAlert({
    required IotDevice device,
    required int currentMoisture,
    bool force = false,
  }) async {
    // 0. Auto watering mode check: if set to auto watering, manual decision alerts do NOT apply!
    if (device.autoWaterEnabled && !force) {
      return;
    }

    // 1. Check if disabled or ignored
    if (!device.lowMoistureAlertEnabled && !force) {
      return;
    }
    if (device.isLowMoistureAlertIgnored && !force) {
      return;
    }

    // 2. Resolve associated plant & species calibration
    final plantService = PlantService();
    Plant? plant;
    final matches = plantService.myPlants.where((p) => p.iotDeviceId == device.id);
    if (matches.isNotEmpty) {
      plant = matches.first;
    }

    // Guardrail: If this IoT probe is unassigned (not linked to any plant in the garden),
    // do NOT fire plant hydration alerts for a probe measuring room air!
    if (plant == null) {
      return;
    }

    final String plantName = plant.name;

    // Check weather forecast for outdoor plant & resolved plant moisture zones
    final weather = WeatherService().currentWeather;
    final bool isOutdoor = plant.isOutdoor;
    final bool willRainToday = isOutdoor && ((weather?.willRainToday ?? false) || (weather?.isRainGuardActive ?? false));

    final int wiltingBoundary = plant.criticalMinMoisture; // default 10 -> 0-9% wilting
    final int wiltingMax = wiltingBoundary - 1;            // default 9
    final int thirstyBoundary = plant.optimalMinMoisture;  // default 25 -> 10-24% thirsty
    final int thirstyMax = thirstyBoundary - 1;            // default 24
    final int optimalMax = plant.optimalMaxMoisture;       // default 79
    final int overwaterMin = plant.overwaterMaxMoisture;   // default 80 -> 80-100% overwater
    final int hydratedTarget = (70 >= thirstyBoundary && 70 <= optimalMax)
        ? 70
        : ((thirstyBoundary + optimalMax) ~/ 2).clamp(thirstyBoundary, optimalMax);

    // CASE A: OVERWATERED ALERT (Soil saturated at overwaterMin% to 100%)
    if (currentMoisture >= overwaterMin) {
      final now = DateTime.now();
      final lastTime = _lastAlertTimes['${device.id}_overwater'];
      if (!force && lastTime != null && now.difference(lastTime).inMinutes < 15) {
        return;
      }
      _lastAlertTimes['${device.id}_overwater'] = now;

      await WebHardwareBridge.showNativeNotification(
        title: '⚠️ Overwater Warning: $plantName',
        body: 'Soil moisture is saturated at $currentMoisture% (exceeds $overwaterMin% limit). Risk of root rot. Cease watering and ensure drainage.',
        deviceId: device.id,
        plantId: plant.id,
      );

      final event = LowMoistureAlertEvent(
        device: device,
        plant: plant,
        moisture: currentMoisture,
      );
      activeAlertNotifier.value = event;
      return;
    }

    // CASE B: OUTDOOR PLANT + RAIN EXPECTED TODAY
    if (willRainToday) {
      if (currentMoisture > wiltingMax && !force) {
        // Soil is above critical wilting point, and rain will naturally hydrate it today!
        return;
      }

      // Soil is strictly wiltingMax or below (wilting): Emergency wilting alert!
      final now = DateTime.now();
      final lastTime = _lastAlertTimes[device.id];
      if (!force && lastTime != null && now.difference(lastTime).inMinutes < 15) {
        return;
      }
      _lastAlertTimes[device.id] = now;

      await WebHardwareBridge.showNativeNotification(
        title: '🚨 Critical Wilting Alert: $plantName',
        body: 'Soil moisture is down to $currentMoisture% (wilting <= $wiltingMax%). Rain is forecast soon! Tap to decide if you want to hydrate to $wiltingBoundary% minimum or wait for rain.',
        deviceId: device.id,
        plantId: plant.id,
      );

      final event = LowMoistureAlertEvent(
        device: device,
        plant: plant,
        moisture: currentMoisture,
      );
      activeAlertNotifier.value = event;
      return;
    }

    // CASE C: ANY OTHER TIMES (NO RAIN TODAY, OR INDOOR PLANT)
    if (currentMoisture > thirstyMax && !force) {
      // Soil moisture is in optimal range
      return;
    }

    final now = DateTime.now();
    final lastTime = _lastAlertTimes[device.id];
    if (!force && lastTime != null && now.difference(lastTime).inMinutes < 15) {
      return;
    }
    _lastAlertTimes[device.id] = now;

    // Fire native heads-up system notification (sound & banner)
    await WebHardwareBridge.showNativeNotification(
      title: '💧 Thirsty Alert: $plantName',
      body: 'Soil moisture is down to $currentMoisture% (thirsty <= $thirstyMax%). No rain expected. Tap to water until at least $hydratedTarget% moisture or ignore.',
      deviceId: device.id,
      plantId: plant.id,
    );

    // Broadcast event for in-app floating banner
    final event = LowMoistureAlertEvent(
      device: device,
      plant: plant,
      moisture: currentMoisture,
    );
    activeAlertNotifier.value = event;
  }

  void openDecisionScreen({
    required IotDevice device,
    Plant? plant,
    BuildContext? context,
  }) {
    // Dismiss active in-app banner
    activeAlertNotifier.value = null;

    final plantService = PlantService();
    Plant? targetPlant = plant;
    if (targetPlant == null) {
      final matches = plantService.myPlants.where((p) => p.iotDeviceId == device.id);
      if (matches.isNotEmpty) {
        targetPlant = matches.first;
      }
    }

    // Never open a plant watering decision screen without a legitimate plant!
    if (targetPlant == null) {
      debugPrint('openDecisionScreen: No real plant assigned to device ${device.id}. Suppressing decision screen.');
      return;
    }

    final targetContext = context ?? navigatorKey?.currentContext;
    if (targetContext != null) {
      Navigator.push(
        targetContext,
        MaterialPageRoute(
          builder: (_) => LowMoistureDecisionScreen(
            device: device,
            plant: targetPlant!,
          ),
        ),
      );
    } else if (navigatorKey?.currentState != null) {
      navigatorKey!.currentState!.push(
        MaterialPageRoute(
          builder: (_) => LowMoistureDecisionScreen(
            device: device,
            plant: targetPlant!,
          ),
        ),
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        openDecisionScreen(device: device, plant: targetPlant);
      });
    }
  }

  void setIgnoreDuration({
    required String deviceId,
    required Duration? duration,
    required bool always,
  }) {
    final iotService = IotHybridConnectivityService();
    final matches = iotService.connectedIotDevices.where((d) => d.id == deviceId);
    if (matches.isNotEmpty) {
      final device = matches.first;
      if (always) {
        device.ignoreAlertAlways();
      } else if (duration != null) {
        device.ignoreAlertFor(duration);
      }
      iotService.persistDevices();
    }
  }

  void resetIgnore({required String deviceId}) {
    final iotService = IotHybridConnectivityService();
    final matches = iotService.connectedIotDevices.where((d) => d.id == deviceId);
    if (matches.isNotEmpty) {
      final device = matches.first;
      device.resetAlertIgnore();
      iotService.persistDevices();
    }
  }

  void updateDeviceAlertConfig({
    required String deviceId,
    required bool enabled,
    required int threshold,
  }) {
    final iotService = IotHybridConnectivityService();
    final matches = iotService.connectedIotDevices.where((d) => d.id == deviceId);
    if (matches.isNotEmpty) {
      final device = matches.first;
      device.lowMoistureAlertEnabled = enabled;
      device.lowMoistureThreshold = threshold;
      iotService.persistDevices();
    }
  }
}
