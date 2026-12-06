import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/iot_device_model.dart';
import '../models/plant_model.dart';
import 'iot_firestore_service.dart';
import 'iot_hybrid_connectivity_service.dart';
import 'low_moisture_decision_service.dart';
import 'plant_service.dart';
import 'platform/web_hardware_bridge.dart';
import 'weather_service.dart';

/// Background IoT Presence & Soil Moisture Auto-Watering Orchestrator Service
///
/// Responsibilities:
/// 1. Continuously tracks live heartbeat signals (`lastSeen`) from user's IoT probes.
/// 2. If a device stops transmitting telemetry for >90 seconds, marks the probe OFFLINE in
///    Firestore, records a network activity log, and dispatches an instant native phone notification.
/// 3. When an offline device powers back on and resumes sending heartbeats, alerts the user
///    that connection has been restored and flips status back to ONLINE.
/// 4. Background Soil Moisture Monitor & Closed-Loop Auto-Watering Orchestrator:
///    - When `autoWaterEnabled` is true, continuously evaluates live capacitive telemetry.
///    - If soil moisture drops to or below the low threshold (e.g. 2% <= 24% or dynamic threshold),
///      automatically triggers watering pulses via Cloud Firestore (`triggerManualPulse`).
///    - Immediately pushes a native notification alerting that auto-watering has started.
///    - Regulates pulse-and-soak cycles (25-second infiltration intervals, max 15 safety pulses)
///      until soil moisture reaches the optimal target (minimum 70%).
///    - When the target is reached, immediately pushes a native notification confirming that
///      auto-watering is completed (with total moisture increase).
/// 5. When `autoWaterEnabled` is false (Manual Mode), evaluates low moisture and overwater alerts
///    so that users are notified to decide between Smart Hydrate or Ignore.
class IotPresenceWatchdogService {
  static final IotPresenceWatchdogService _instance = IotPresenceWatchdogService._internal();
  factory IotPresenceWatchdogService() => _instance;
  IotPresenceWatchdogService._internal();

  Timer? _watchdogTimer;
  StreamSubscription<List<IotDevice>>? _deviceSubscription;
  StreamSubscription<User?>? _authSubscription;

  List<IotDevice> _monitoredDevices = [];
  final Map<String, bool> _previousOnlineState = {};
  final Map<String, DateTime> _lastAlertTime = {};
  final Map<String, int> _consecutiveOfflineCounts = {};

  // Auto-Watering & Moisture State Tracking
  final Map<String, bool> _autoWateringActive = {};
  final Map<String, int> _autoWateringStartMoisture = {};
  final Map<String, DateTime> _autoWateringStartTime = {};
  final Map<String, DateTime> _lastAutoWaterPulseTime = {};
  final Map<String, int> _autoWaterPulseCount = {};
  final Map<String, bool> _previousPumpState = {};
  final Map<String, DateTime> _lastStartNotifTime = {};
  final Map<String, DateTime> _lastCompleteNotifTime = {};

  bool _isInitialized = false;

  /// Starts the presence & auto-watering watchdog service
  void init() {
    if (_isInitialized) return;
    _isInitialized = true;

    debugPrint('[IoT Watchdog] 🛡️ Presence & Auto-Watering watchdog service initialized.');

    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        _startWatching(currentUser.uid);
      }
      _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
        if (user == null) {
          _stopWatching();
        } else {
          _startWatching(user.uid);
        }
      });
    } catch (_) {}
  }

  void _startWatching(String uid) {
    _stopWatching();
    IotDevice.resetStartupGrace();

    debugPrint('[IoT Watchdog] 🔍 Watching IoT probes & soil moisture for user: $uid');

    // Real-time stream of all devices registered to this user account
    _deviceSubscription = IotFirestoreService().streamUserDevices(uid).listen(
      (devices) {
        _monitoredDevices = devices;
        _evaluateDevices();
      },
      onError: (err) {
        debugPrint('[IoT Watchdog] ⚠️ Error streaming user devices: $err');
      },
    );

    // Periodic 15-second heartbeat and soil moisture evaluation timer
    _watchdogTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _evaluateDevices();
    });
  }

  void _evaluateDevices() {
    if (_monitoredDevices.isEmpty) return;
    final now = DateTime.now();
    final bool withinStartupGrace = IotDevice.isWithinStartupGrace;

    for (final dev in _monitoredDevices) {
      final wasOnline = _previousOnlineState[dev.id];
      final liveSignal = IotDevice.getLiveSignalTime(dev.id);
      final effectiveLastSeen = (liveSignal != null && liveSignal.isAfter(dev.lastSeen))
          ? liveSignal
          : dev.lastSeen;
      final secondsSinceSeen = now.difference(effectiveLastSeen).inSeconds;

      // Hysteresis & Debounce Safeguard:
      // A device is considered online if its state is not explicitly OFFLINE
      // and telemetry was received within a safe 105s window (providing a 15s grace buffer over 90s),
      // OR the device is in state CONNECTED_ONLINE during the initial startup grace window.
      final bool isNowOnline = dev.systemState != 'OFFLINE' &&
          (secondsSinceSeen < 105 || (withinStartupGrace && dev.systemState == 'CONNECTED_ONLINE'));

      if (wasOnline == null) {
        // Initial observation for this session
        _previousOnlineState[dev.id] = isNowOnline;
        // Never proactively mark offline during startup grace period!
        if (!withinStartupGrace && !isNowOnline && dev.systemState != 'OFFLINE' && secondsSinceSeen >= 120) {
          IotFirestoreService().markDeviceOffline(
            dev.id,
            'Heartbeat timeout: No signal received in >$secondsSinceSeen seconds',
          );
        }
      } else {
        // Track consecutive offline evaluations to prevent border jitter blips
        if (!isNowOnline) {
          _consecutiveOfflineCounts[dev.id] = (_consecutiveOfflineCounts[dev.id] ?? 0) + 1;
        } else {
          _consecutiveOfflineCounts[dev.id] = 0;
        }

        final lastAlert = _lastAlertTime[dev.id];
        final bool cooldownPassed = lastAlert == null || now.difference(lastAlert).inSeconds >= 60;

        // Case A: Device transitioned from ONLINE -> OFFLINE
        if (wasOnline == true && !isNowOnline) {
          if (!withinStartupGrace) {
            final offlineCount = _consecutiveOfflineCounts[dev.id] ?? 0;
            if (offlineCount >= 2 || secondsSinceSeen >= 120) {
              _previousOnlineState[dev.id] = false;

              if (cooldownPassed) {
                _lastAlertTime[dev.id] = now;
                debugPrint('[IoT Watchdog] ⚠️ Probe [${dev.id}] "${dev.name}" went OFFLINE!');

                WebHardwareBridge.showNativeNotification(
                  title: '⚠️ Smart Plant Probe Offline',
                  body: 'Lost connection with ${dev.name}. No telemetry received in >$secondsSinceSeen seconds.',
                  deviceId: dev.id,
                  action: 'iot_presence',
                );

                IotHybridConnectivityService().logActivity(
                  title: 'Probe Offline (Heartbeat Lost)',
                  detail: 'No signal received from ${dev.name} in >$secondsSinceSeen seconds. Please check device power or Wi-Fi router.',
                  type: IotLogType.network,
                  deviceId: dev.id,
                  deviceName: dev.name,
                );
              }

              // Persist OFFLINE state to Firestore
              IotFirestoreService().markDeviceOffline(
                dev.id,
                'Heartbeat timeout: No signal received in >$secondsSinceSeen seconds',
              );
            }
          }
        }
        // Case B: Device transitioned from OFFLINE -> ONLINE
        else if (wasOnline == false && isNowOnline && (secondsSinceSeen < 60 || liveSignal != null)) {
          _previousOnlineState[dev.id] = true;
          _consecutiveOfflineCounts[dev.id] = 0;

          if (cooldownPassed) {
            _lastAlertTime[dev.id] = now;
            debugPrint('[IoT Watchdog] 🟢 Probe [${dev.id}] "${dev.name}" is back ONLINE!');

            WebHardwareBridge.showNativeNotification(
              title: '🟢 Smart Plant Probe Online',
              body: '${dev.name} is back online! Live telemetry restored.',
              deviceId: dev.id,
              action: 'iot_presence',
            );

            IotHybridConnectivityService().logActivity(
              title: 'Probe Online (Heartbeat Restored)',
              detail: '${dev.name} reconnected and resumed live telemetry streaming.',
              type: IotLogType.network,
              deviceId: dev.id,
              deviceName: dev.name,
            );
          }

          // Restore systemState in Firestore
          IotFirestoreService().setDeviceSystemState(
            dev.id,
            'CONNECTED_ONLINE',
            'Live heartbeat restored',
          );
        }
      }

      // ========================================================
      // Soil Moisture Monitoring & Auto-Watering Orchestration
      // ========================================================
      if (isNowOnline) {
        _evaluateSoilMoistureAndWatering(dev, now);
      }
    }
  }

  void _evaluateSoilMoistureAndWatering(IotDevice dev, DateTime now) {
    final plantService = PlantService();
    Plant? plant;
    final plantMatches = plantService.myPlants.where((p) => p.iotDeviceId == dev.id);
    if (plantMatches.isNotEmpty) {
      plant = plantMatches.first;
    }
    final String plantName = plant?.name ?? (dev.linkedPlantName?.isNotEmpty == true ? dev.linkedPlantName! : dev.name);
    final String plantId = plant?.id ?? (dev.linkedPlantId ?? '');

    final int currentMoisture = dev.moisturePercentInt;
    final bool isAutoWater = dev.autoWaterEnabled || dev.mode == 'AUTO';
    final weather = WeatherService().currentWeather;

    // Thresholds:
    // Low threshold: Dynamic alert threshold (24% thirsty, or 9% for outdoor rain wilting, respecting custom overrides)
    final int lowThreshold = dev.calculateDynamicAlertThreshold(plant: plant, weatherData: weather);
    // Target moisture: Respects plant optimalMaxMoisture (default 25-79% -> target 70%)
    final int optMin = plant?.optimalMinMoisture ?? dev.customOptimalMinMoisture ?? 25;
    final int optMax = plant?.optimalMaxMoisture ?? 79;
    final int dynamicTarget = dev.calculateDynamicTargetMoisture(weather, plant: plant);
    final int targetMoisture = (dynamicTarget >= optMin && dynamicTarget <= optMax)
        ? dynamicTarget
        : ((70 >= optMin && 70 <= optMax) ? 70 : ((optMin + optMax) ~/ 2).clamp(optMin, optMax));

    final bool isPumpRunning = dev.isPumpRunning;
    final bool wasPumpRunning = _previousPumpState[dev.id] ?? false;
    _previousPumpState[dev.id] = isPumpRunning;

    // 1. Detect hardware pump state changes (Edge autonomous pump or Firestore command response)
    if (!wasPumpRunning && isPumpRunning) {
      // Pump turned ON
      if (isAutoWater && _autoWateringActive[dev.id] != true) {
        _autoWateringActive[dev.id] = true;
        _autoWateringStartMoisture[dev.id] = currentMoisture;
        _autoWateringStartTime[dev.id] = now;
        _autoWaterPulseCount[dev.id] = 1;
        _lastAutoWaterPulseTime[dev.id] = now;

        _dispatchAutoWaterStartedNotification(dev.id, plantId, plantName, currentMoisture);
      }
    } else if (wasPumpRunning && !isPumpRunning) {
      // Pump turned OFF
      if (isAutoWater && _autoWateringActive[dev.id] == true) {
        if (currentMoisture >= targetMoisture) {
          _dispatchAutoWaterCompletedNotification(dev.id, plantId, plantName, currentMoisture, targetMoisture);
          _autoWateringActive[dev.id] = false;
          _autoWaterPulseCount[dev.id] = 0;
        }
      }
    }

    // 2. Autonomous Closed-Loop Watering Orchestrator (When pump is idle)
    if (isAutoWater) {
      // A. Completion check: Has the moisture reached the target (>= 70%)?
      if (_autoWateringActive[dev.id] == true && currentMoisture >= targetMoisture) {
        _dispatchAutoWaterCompletedNotification(dev.id, plantId, plantName, currentMoisture, targetMoisture);
        _autoWateringActive[dev.id] = false;
        _autoWaterPulseCount[dev.id] = 0;
        return;
      }

      // B. Safety max cycles check (15 pulses max limit, matching Smart Hydrate)
      final int pulseCount = _autoWaterPulseCount[dev.id] ?? 0;
      if (_autoWateringActive[dev.id] == true && pulseCount >= 15 && !isPumpRunning) {
        _dispatchAutoWaterCompletedNotification(dev.id, plantId, plantName, currentMoisture, targetMoisture, safetyLimitReached: true);
        _autoWateringActive[dev.id] = false;
        _autoWaterPulseCount[dev.id] = 0;
        return;
      }

      // C. Low moisture trigger or next pulse in active cycle
      // If current moisture <= lowThreshold (e.g. 2% <= 24%) OR if an auto-watering session is active and moisture is still below target
      final bool needsWatering = currentMoisture <= lowThreshold || (_autoWateringActive[dev.id] == true && currentMoisture < targetMoisture);

      // Brownout / Boot-loop Guardrail:
      // If the probe recently booted ("power-on") within the last 20s, wait for the hardware rail
      // and sensor telemetry to stabilize before queueing another pulse.
      final bool justBooted = (dev.stateReason?.toLowerCase().contains('power-on') == true) &&
          now.difference(dev.lastSeen).inSeconds < 20;

      if (needsWatering && !isPumpRunning && !justBooted) {
        final lastPulse = _lastAutoWaterPulseTime[dev.id];
        // 25-second pulse-and-soak cooldown to allow soil percolation
        final bool canPulse = lastPulse == null || now.difference(lastPulse).inSeconds >= 25;

        if (canPulse && pulseCount < 15) {
          _lastAutoWaterPulseTime[dev.id] = now;

          if (_autoWateringActive[dev.id] != true) {
            // New auto-watering session begins
            _autoWateringActive[dev.id] = true;
            _autoWateringStartMoisture[dev.id] = currentMoisture;
            _autoWateringStartTime[dev.id] = now;
            _autoWaterPulseCount[dev.id] = 1;

            _dispatchAutoWaterStartedNotification(dev.id, plantId, plantName, currentMoisture);
          } else {
            // Subsequent pulse in existing session
            _autoWaterPulseCount[dev.id] = pulseCount + 1;
          }

          // Trigger pump pulse via Cloud Firestore
          try {
            IotFirestoreService().triggerManualPulse(dev.id, durationSeconds: 3);
          } catch (_) {}
        }
      }
    } else {
      // 3. Manual Decision Mode: Dispatch low moisture / overwater alert if threshold reached
      LowMoistureDecisionService().dispatchLowMoistureAlert(
        device: dev,
        currentMoisture: currentMoisture,
      );
    }
  }

  void _dispatchAutoWaterStartedNotification(String deviceId, String plantId, String plantName, int currentMoisture) {
    final now = DateTime.now();
    final lastNotif = _lastStartNotifTime[deviceId];
    if (lastNotif != null && now.difference(lastNotif).inSeconds < 10) return;
    _lastStartNotifTime[deviceId] = now;

    debugPrint('[IoT Auto-Water] 🌱 Auto-Watering Started for "$plantName" (Moisture: $currentMoisture%).');

    WebHardwareBridge.showNativeNotification(
      title: '🌱 Auto-Watering Started: $plantName',
      body: 'Low soil moisture detected ($currentMoisture%). Smart pump has started irrigating.',
      deviceId: deviceId,
      plantId: plantId,
      action: 'auto_water_started',
    );

    IotHybridConnectivityService().logActivity(
      title: 'Auto-Watering Started',
      detail: 'Smart irrigation started for $plantName. Initial soil moisture: $currentMoisture%. Target: 70%.',
      type: IotLogType.watering,
      deviceId: deviceId,
      deviceName: plantName,
      metadata: {'moistureStart': currentMoisture, 'mode': 'AUTO'},
    );
  }

  void _dispatchAutoWaterCompletedNotification(
    String deviceId,
    String plantId,
    String plantName,
    int currentMoisture,
    int targetMoisture, {
    bool safetyLimitReached = false,
  }) {
    final now = DateTime.now();
    final lastNotif = _lastCompleteNotifTime[deviceId];
    if (lastNotif != null && now.difference(lastNotif).inSeconds < 10) return;
    _lastCompleteNotifTime[deviceId] = now;

    final startM = _autoWateringStartMoisture[deviceId] ?? currentMoisture;
    final diff = currentMoisture - startM;
    final diffStr = diff > 0 ? ' (+$diff% to $currentMoisture%)' : ' (Soil moisture now at $currentMoisture%)';
    final String bodyMsg = safetyLimitReached
        ? 'Smart watering finished 15 cycles.$diffStr. Maximum pulse limit reached.'
        : 'Smart watering cycle finished.$diffStr. Target reached.';

    debugPrint('[IoT Auto-Water] ✅ Auto-Watering Completed for "$plantName" (Moisture: $currentMoisture%).');

    WebHardwareBridge.showNativeNotification(
      title: '✅ Auto-Watering Completed: $plantName',
      body: bodyMsg,
      deviceId: deviceId,
      plantId: plantId,
      action: 'auto_water_completed',
    );

    IotHybridConnectivityService().logActivity(
      title: 'Auto-Watering Completed',
      detail: 'Soil moisture reached $currentMoisture% (started at $startM%). Target: $targetMoisture%.',
      type: IotLogType.watering,
      deviceId: deviceId,
      deviceName: plantName,
      metadata: {'moistureStart': startM, 'moistureEnd': currentMoisture, 'target': targetMoisture},
    );
  }

  /// Get device by ID from the actively monitored probe list
  IotDevice? getDevice(String deviceId) {
    final matches = _monitoredDevices.where((d) => d.id == deviceId);
    return matches.isNotEmpty ? matches.first : null;
  }

  /// Read-only snapshot of all monitored devices
  List<IotDevice> get monitoredDevices => List.unmodifiable(_monitoredDevices);

  /// Check whether an auto-watering session is currently active for a device
  bool isAutoWateringActive(String deviceId) => _autoWateringActive[deviceId] ?? false;

  /// Trigger deterministic device evaluation (useful for tests and manual triggers)
  @visibleForTesting
  void evaluateDevicesForTesting(List<IotDevice> devices) {
    _monitoredDevices = devices;
    _evaluateDevices();
  }

  void _stopWatching() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _deviceSubscription?.cancel();
    _deviceSubscription = null;
    _monitoredDevices.clear();
    _previousOnlineState.clear();
    _lastAlertTime.clear();
    _consecutiveOfflineCounts.clear();
    _autoWateringActive.clear();
    _autoWateringStartMoisture.clear();
    _autoWateringStartTime.clear();
    _lastAutoWaterPulseTime.clear();
    _autoWaterPulseCount.clear();
    _previousPumpState.clear();
    _lastStartNotifTime.clear();
    _lastCompleteNotifTime.clear();
  }

  void dispose() {
    _stopWatching();
    _authSubscription?.cancel();
    _authSubscription = null;
    _isInitialized = false;
  }
}
