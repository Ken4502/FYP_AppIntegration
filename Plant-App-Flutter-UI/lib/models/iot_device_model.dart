import 'package:cloud_firestore/cloud_firestore.dart';

class IotDevice {
  /// In-memory registry tracking real-time telemetry arrival from Firestore snapshots or local HTTP
  static final Map<String, DateTime> _liveSignalTimes = {};
  static DateTime _appSessionStartTime = DateTime.now();

  /// Records that live telemetry was just received for a device
  static void recordLiveSignal(String deviceId) {
    if (deviceId.isEmpty) return;
    _liveSignalTimes[deviceId] = DateTime.now();
  }

  /// Returns the most recent live telemetry arrival timestamp for a device
  static DateTime? getLiveSignalTime(String deviceId) => _liveSignalTimes[deviceId];

  /// Whether the app is currently within its initial startup grace window (25 seconds)
  static bool get isWithinStartupGrace =>
      DateTime.now().difference(_appSessionStartTime).inSeconds < 25;

  /// Resets the startup grace timer
  static void resetStartupGrace() {
    _appSessionStartTime = DateTime.now();
  }

  final String id;
  String name;
  String? userId;
  List<String> linkedUserIds;
  bool isBluetoothConnected; // Deprecated: Kept for serialization compatibility
  bool isWifiConnected;
  String? wifiSsid;
  String ntfyTopic;
  int batteryLevel;
  int signalStrength;
  final bool supportsMoistureSensor;
  final bool supportsAutoWater;
  double? moistureLevel;
  int? rawAdc;
  bool isPumpRunning;
  bool autoWaterEnabled;
  String? autoWaterSchedule;
  bool isVerifiedCompatible;
  String serviceUuid;
  String firmwareVersion;
  DateTime lastSeen;
  DateTime? lastReadingAt;
  DateTime? lastWateredAt;

  // Threshold Configuration
  int lowMoistureThreshold; // in percent (e.g. 25)
  int highMoistureThreshold; // in percent (e.g. 60)
  int? customCriticalMinMoisture; // Custom Wilting/Thirsty split (default 10)
  int? customOptimalMinMoisture;  // Custom Thirsty/Optimal split (default 25)
  int? customOptimalMaxMoisture;  // Custom Optimal max (default 79)
  int? customOverwaterMaxMoisture; // Custom Optimal/Overwater split (default 80)

  // Low Moisture Notification & Decision Configuration
  bool lowMoistureAlertEnabled;
  DateTime? lowMoistureIgnoredUntil;
  bool lowMoistureAlwaysIgnored;

  // Linked Plant (Strict 1-to-1 Mapping)
  String? linkedPlantId;
  String? linkedPlantName;
  String? linkedPlantImage;

  // Remote Commands
  Map<String, dynamic>? pendingCommand;

  // Hardware State Machine & Diagnostics
  String? systemState;
  String? stateReason;
  int reconnectAttempts;
  String? stationIp;

  // Physical IoT-Bound Location (stored in Firestore so outstation users always see IoT site weather)
  String? locationCity;
  String? locationRegion;
  String? locationCountry;
  double? locationLatitude;
  double? locationLongitude;

  // Environment Setting: Indoor (sheltered, fixed target) vs Outdoor (dynamic weather-reactive)
  bool isIndoor;

  // Notification Automation & Preferences
  bool dynamicMoistureAlertEnabled;
  bool dailyWeatherNotificationEnabled;

  IotDevice({
    required this.id,
    required this.name,
    this.userId,
    List<String>? linkedUserIds,
    this.isBluetoothConnected = false,
    this.isWifiConnected = true,
    this.wifiSsid,
    this.stationIp,
    this.locationCity,
    this.locationRegion,
    this.locationCountry,
    this.locationLatitude,
    this.locationLongitude,
    this.isIndoor = true,
    this.dynamicMoistureAlertEnabled = true,
    this.dailyWeatherNotificationEnabled = true,
    this.ntfyTopic = 'urbangreen_esp32_alerts',
    this.batteryLevel = 95,
    this.signalStrength = -58,
    this.supportsMoistureSensor = true,
    this.supportsAutoWater = true,
    this.moistureLevel = 0.0,
    this.rawAdc = 3200,
    this.isPumpRunning = false,
    this.autoWaterEnabled = false,
    this.autoWaterSchedule,
    this.isVerifiedCompatible = true,
    this.serviceUuid = 'SoftAP-ESP32-Setup',
    this.firmwareVersion = 'v4.1.0-StateMachine',
    DateTime? lastSeen,
    this.lastReadingAt,
    this.lastWateredAt,
    this.lowMoistureAlertEnabled = true,
    this.lowMoistureThreshold = 25,
    this.highMoistureThreshold = 70,
    this.customCriticalMinMoisture,
    this.customOptimalMinMoisture,
    this.customOptimalMaxMoisture,
    this.customOverwaterMaxMoisture,
    this.lowMoistureIgnoredUntil,
    this.lowMoistureAlwaysIgnored = false,
    this.linkedPlantId,
    this.linkedPlantName,
    this.linkedPlantImage,
    this.pendingCommand,
    this.systemState,
    this.stateReason,
    this.reconnectAttempts = 0,
  }) : lastSeen = lastSeen ?? DateTime.now(),
       linkedUserIds = linkedUserIds != null
           ? List<String>.from(linkedUserIds)
           : (userId != null && userId.isNotEmpty ? [userId] : []);

  /// Computed dynamic Online / Offline status based on 90-second heartbeat window
  bool get isOnline {
    if (systemState == 'OFFLINE') return false;
    final now = DateTime.now();
    final liveSignal = getLiveSignalTime(id);
    final effectiveLastSeen = (liveSignal != null && liveSignal.isAfter(lastSeen))
        ? liveSignal
        : lastSeen;
    return now.difference(effectiveLastSeen).inSeconds < 90 ||
        (isWithinStartupGrace && systemState == 'CONNECTED_ONLINE');
  }

  /// Safe, normalized soil moisture percentage [0..100] regardless of representation
  int get moisturePercentInt {
    if (moistureLevel == null) return 0;
    if (moistureLevel! > 1.0) {
      return moistureLevel!.round().clamp(0, 100);
    }
    return (moistureLevel! * 100).round().clamp(0, 100);
  }

  /// Current operating mode based on auto-watering configuration
  String get mode => autoWaterEnabled ? 'AUTO' : 'MANUAL';

  /// Whether the ESP32 is currently in grace fallback hotspot mode due to lost Wi-Fi
  bool get isGraceHotspotActive => systemState == 'FALLBACK_HOTSPOT';

  /// Human-friendly display label for hardware state
  String get stateDisplayLabel {
    if (isGraceHotspotActive) return 'Grace Hotspot (Wi-Fi Down)';
    if (!isOnline || systemState == 'OFFLINE') return 'Offline';
    switch (systemState) {
      case 'CONNECTED_ONLINE':
        return 'Online';
      case 'RECONNECTING':
        return reconnectAttempts > 0 ? 'Reconnecting (Try $reconnectAttempts/3)' : 'Reconnecting...';
      case 'FALLBACK_HOTSPOT':
        return 'Grace Hotspot (Wi-Fi Down)';
      case 'CONNECTING_WIFI':
        return 'Connecting to Wi-Fi';
      case 'HOTSPOT_BROADCASTING':
        return 'Setup Hotspot Active';
      case 'UNCONFIGURED':
        return 'Unconfigured';
      case 'FACTORY_RESETTING':
        return 'Resetting / Wiping';
      case 'OFFLINE':
        return 'Offline';
      default:
        return 'Online';
    }
  }

  /// Whether alerts are currently snoozed/muted
  bool get isLowMoistureAlertIgnored {
    if (!lowMoistureAlertEnabled) return true;
    if (lowMoistureAlwaysIgnored) return true;
    if (lowMoistureIgnoredUntil != null) {
      return DateTime.now().isBefore(lowMoistureIgnoredUntil!);
    }
    return false;
  }

  /// Format short date helper
  static String _formatShortDate(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[dt.month - 1]} ${dt.day}';
  }

  /// Format short time helper
  static String _formatShortTime(DateTime dt) {
    final hr = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hr:$min $ampm';
  }

  /// Human-readable ignore status text
  String get lowMoistureIgnoreStatusText {
    if (!lowMoistureAlertEnabled) {
      return 'Alerts Disabled';
    }
    if (lowMoistureAlwaysIgnored) {
      return 'Always Ignored (Muted)';
    }
    if (lowMoistureIgnoredUntil != null) {
      final now = DateTime.now();
      if (now.isBefore(lowMoistureIgnoredUntil!)) {
        final diff = lowMoistureIgnoredUntil!.difference(now);
        final totalHours = (diff.inMinutes / 60.0).ceil();
        final totalDays = (totalHours / 24.0).ceil();
        if (totalDays >= 7) {
          final weeks = (totalDays / 7.0).round();
          return 'Ignored for ${weeks}w (until ${_formatShortDate(lowMoistureIgnoredUntil!)})';
        } else if (totalDays >= 1) {
          return 'Ignored for ${totalDays}d (until ${_formatShortDate(lowMoistureIgnoredUntil!)})';
        } else if (totalHours >= 1) {
          return 'Ignored for ${totalHours}h (until ${_formatShortTime(lowMoistureIgnoredUntil!)})';
        } else {
          return 'Ignored for ${diff.inMinutes.clamp(1, 60)}m';
        }
      }
    }
    return 'Active (Alerting when < $lowMoistureThreshold%)';
  }

  void ignoreAlertFor(Duration duration) {
    lowMoistureIgnoredUntil = DateTime.now().add(duration);
    lowMoistureAlwaysIgnored = false;
  }

  void ignoreAlertAlways() {
    lowMoistureAlwaysIgnored = true;
    lowMoistureIgnoredUntil = null;
  }

  void resetAlertIgnore() {
    lowMoistureIgnoredUntil = null;
    lowMoistureAlwaysIgnored = false;
  }

  IotDevice copyWith({
    String? id,
    String? name,
    String? userId,
    List<String>? linkedUserIds,
    bool? isBluetoothConnected,
    bool? isWifiConnected,
    String? wifiSsid,
    String? stationIp,
    String? locationCity,
    String? locationRegion,
    String? locationCountry,
    double? locationLatitude,
    double? locationLongitude,
    bool? isIndoor,
    bool? dynamicMoistureAlertEnabled,
    bool? dailyWeatherNotificationEnabled,
    String? ntfyTopic,
    int? batteryLevel,
    int? signalStrength,
    bool? supportsMoistureSensor,
    bool? supportsAutoWater,
    double? moistureLevel,
    int? rawAdc,
    bool? isPumpRunning,
    bool? autoWaterEnabled,
    String? autoWaterSchedule,
    bool? isVerifiedCompatible,
    String? serviceUuid,
    String? firmwareVersion,
    DateTime? lastSeen,
    DateTime? lastReadingAt,
    DateTime? lastWateredAt,
    bool? lowMoistureAlertEnabled,
    int? lowMoistureThreshold,
    int? highMoistureThreshold,
    int? customCriticalMinMoisture,
    int? customOptimalMinMoisture,
    int? customOptimalMaxMoisture,
    int? customOverwaterMaxMoisture,
    bool clearCustomMoisture = false,
    DateTime? lowMoistureIgnoredUntil,
    bool? lowMoistureAlwaysIgnored,
    String? linkedPlantId,
    String? linkedPlantName,
    String? linkedPlantImage,
    Map<String, dynamic>? pendingCommand,
    String? systemState,
    String? stateReason,
    int? reconnectAttempts,
  }) {
    return IotDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      userId: userId ?? this.userId,
      linkedUserIds: linkedUserIds ?? this.linkedUserIds,
      isBluetoothConnected: isBluetoothConnected ?? this.isBluetoothConnected,
      isWifiConnected: isWifiConnected ?? this.isWifiConnected,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      stationIp: stationIp ?? this.stationIp,
      locationCity: locationCity ?? this.locationCity,
      locationRegion: locationRegion ?? this.locationRegion,
      locationCountry: locationCountry ?? this.locationCountry,
      locationLatitude: locationLatitude ?? this.locationLatitude,
      locationLongitude: locationLongitude ?? this.locationLongitude,
      isIndoor: isIndoor ?? this.isIndoor,
      dynamicMoistureAlertEnabled: dynamicMoistureAlertEnabled ?? this.dynamicMoistureAlertEnabled,
      dailyWeatherNotificationEnabled: dailyWeatherNotificationEnabled ?? this.dailyWeatherNotificationEnabled,
      ntfyTopic: ntfyTopic ?? this.ntfyTopic,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      signalStrength: signalStrength ?? this.signalStrength,
      supportsMoistureSensor: supportsMoistureSensor ?? this.supportsMoistureSensor,
      supportsAutoWater: supportsAutoWater ?? this.supportsAutoWater,
      moistureLevel: moistureLevel ?? this.moistureLevel,
      rawAdc: rawAdc ?? this.rawAdc,
      isPumpRunning: isPumpRunning ?? this.isPumpRunning,
      autoWaterEnabled: autoWaterEnabled ?? this.autoWaterEnabled,
      autoWaterSchedule: autoWaterSchedule ?? this.autoWaterSchedule,
      isVerifiedCompatible: isVerifiedCompatible ?? this.isVerifiedCompatible,
      serviceUuid: serviceUuid ?? this.serviceUuid,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      lastSeen: lastSeen ?? this.lastSeen,
      lastReadingAt: lastReadingAt ?? this.lastReadingAt,
      lastWateredAt: lastWateredAt ?? this.lastWateredAt,
      lowMoistureAlertEnabled: lowMoistureAlertEnabled ?? this.lowMoistureAlertEnabled,
      lowMoistureThreshold: lowMoistureThreshold ?? this.lowMoistureThreshold,
      highMoistureThreshold: highMoistureThreshold ?? this.highMoistureThreshold,
      customCriticalMinMoisture: clearCustomMoisture ? null : (customCriticalMinMoisture ?? this.customCriticalMinMoisture),
      customOptimalMinMoisture: clearCustomMoisture ? null : (customOptimalMinMoisture ?? this.customOptimalMinMoisture),
      customOptimalMaxMoisture: clearCustomMoisture ? null : (customOptimalMaxMoisture ?? this.customOptimalMaxMoisture),
      customOverwaterMaxMoisture: clearCustomMoisture ? null : (customOverwaterMaxMoisture ?? this.customOverwaterMaxMoisture),
      lowMoistureIgnoredUntil: lowMoistureIgnoredUntil ?? this.lowMoistureIgnoredUntil,
      lowMoistureAlwaysIgnored: lowMoistureAlwaysIgnored ?? this.lowMoistureAlwaysIgnored,
      linkedPlantId: linkedPlantId ?? this.linkedPlantId,
      linkedPlantName: linkedPlantName ?? this.linkedPlantName,
      linkedPlantImage: linkedPlantImage ?? this.linkedPlantImage,
      pendingCommand: pendingCommand ?? this.pendingCommand,
      systemState: systemState ?? this.systemState,
      stateReason: stateReason ?? this.stateReason,
      reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
    );
  }

  /// Formatted display name for the IoT-bound location
  String get locationDisplayName {
    if (locationCity != null && locationCity!.trim().isNotEmpty) {
      if (locationRegion != null &&
          locationRegion!.trim().isNotEmpty &&
          locationCity!.toLowerCase() != locationRegion!.toLowerCase()) {
        return '${locationCity!.trim()}, ${locationRegion!.trim()}';
      }
      return locationCity!.trim();
    }
    return 'Location Not Bound';
  }

  int _resolveWiltingBoundary(dynamic plant) {
    if (plant != null && plant.criticalMinMoisture is int) {
      return plant.criticalMinMoisture as int;
    }
    return customCriticalMinMoisture ?? 10;
  }

  int _resolveOptimalMinBoundary(dynamic plant) {
    if (plant != null && plant.optimalMinMoisture is int) {
      return plant.optimalMinMoisture as int;
    }
    return customOptimalMinMoisture ?? 25;
  }

  int _resolveOptimalMaxBoundary(dynamic plant) {
    if (plant != null && plant.optimalMaxMoisture is int) {
      return plant.optimalMaxMoisture as int;
    }
    if (customOptimalMaxMoisture != null) return customOptimalMaxMoisture!;
    if (customOverwaterMaxMoisture != null) return customOverwaterMaxMoisture! - 1;
    return 79;
  }

  int _resolveSafeHydrateTarget(dynamic plant) {
    final int optMin = _resolveOptimalMinBoundary(plant);
    final int optMax = _resolveOptimalMaxBoundary(plant);
    if (70 >= optMin && 70 <= optMax) return 70;
    return ((optMin + optMax) ~/ 2).clamp(optMin, optMax);
  }

  /// Calculates dynamic soil moisture target based on indoor/outdoor setting and live weather metrics.
  int calculateDynamicTargetMoisture(dynamic weatherData, {dynamic plant}) {
    final bool effectiveIndoor = (plant != null && plant.isIndoor is bool)
        ? (plant.isIndoor as bool)
        : isIndoor;

    final bool willRain = (weatherData != null && ((weatherData.isRainGuardActive == true) || (weatherData.isRaining == true) || (weatherData.willRainToday == true)));

    if (!effectiveIndoor && willRain) {
      return _resolveWiltingBoundary(plant); // Survival pulse minimum while awaiting rain (default 10%)
    }
    return _resolveSafeHydrateTarget(plant); // Water until safe optimal moisture (default 70%)
  }

  /// Human-readable explanation of why the target moisture is configured this way.
  String getDynamicWateringExplanation(dynamic weatherData, {dynamic plant}) {
    final int target = calculateDynamicTargetMoisture(weatherData, plant: plant);
    final int wiltingMax = _resolveWiltingBoundary(plant) - 1;
    final int thirstyMax = _resolveOptimalMinBoundary(plant) - 1;
    final bool effectiveIndoor = (plant != null && plant.isIndoor is bool)
        ? (plant.isIndoor as bool)
        : isIndoor;

    if (effectiveIndoor) {
      return '🏠 Indoor Environment: Soil moisture target is at least $target%. The plant is sheltered from outdoor rain.';
    }
    final bool willRain = (weatherData != null && ((weatherData.isRainGuardActive == true) || (weatherData.isRaining == true) || (weatherData.willRainToday == true)));
    if (willRain) {
      return '🌧️ Rain Forecast Today: Alert triggers only if soil is $wiltingMax% or below (wilting). You can hydrate to $target% survival minimum while awaiting rainfall.';
    }
    return '☀️ Clear Weather / Dry Day: Target is to water until at least $target% moisture when soil drops to thirsty (<=$thirstyMax%).';
  }

  /// Calculates dynamic soil moisture alert trigger threshold.
  int calculateDynamicAlertThreshold({dynamic plant, dynamic weatherData}) {
    if (!dynamicMoistureAlertEnabled) {
      return lowMoistureThreshold;
    }
    final bool effectiveIndoor = (plant != null && plant.isIndoor is bool)
        ? (plant.isIndoor as bool)
        : isIndoor;

    final bool willRain = (weatherData != null && ((weatherData.isRainGuardActive == true) || (weatherData.isRaining == true) || (weatherData.willRainToday == true)));

    // When outdoor and rain is forecast today: only alert at <= (tCrit - 1)% (wilting, default 9%)
    if (!effectiveIndoor && willRain) {
      return _resolveWiltingBoundary(plant) - 1;
    }
    // Any other times (no rain today, or indoor): alert at <= (tOptMin - 1)% (thirsty, default 24%)
    return _resolveOptimalMinBoundary(plant) - 1;
  }

  String getDynamicAlertThresholdExplanation({dynamic plant, dynamic weatherData}) {
    final int wiltingMax = _resolveWiltingBoundary(plant) - 1;
    final int survivalTarget = _resolveWiltingBoundary(plant);
    final int thirstyMax = _resolveOptimalMinBoundary(plant) - 1;
    final int target = _resolveSafeHydrateTarget(plant);
    final bool effectiveIndoor = (plant != null && plant.isIndoor is bool)
        ? (plant.isIndoor as bool)
        : isIndoor;
    final bool willRain = (weatherData != null && ((weatherData.isRainGuardActive == true) || (weatherData.isRaining == true) || (weatherData.willRainToday == true)));

    if (!effectiveIndoor && willRain) {
      return '🌧️ Outdoor Rain Forecast Alert: Rain is forecast today. Alert is set to $wiltingMax% (wilting) to let incoming rainfall hydrate naturally, while giving you the option to pulse to $survivalTarget% minimum.';
    }
    if (effectiveIndoor) {
      return '🏠 Sheltered Indoor Alert: Plant is indoors. Alert triggers at $thirstyMax% or below (thirsty) so you can water until at least $target% optimal moisture or ignore.';
    }
    return '☀️ Outdoor Clear Weather Alert: Alert triggers when soil moisture drops to $thirstyMax% or below (thirsty) so you can water until at least $target% moisture or ignore.';
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'userId': userId,
      'linkedUserIds': linkedUserIds,
      'isBluetoothConnected': isBluetoothConnected,
      'isWifiConnected': isWifiConnected,
      'wifiSsid': wifiSsid,
      'ntfyTopic': ntfyTopic,
      'batteryLevel': batteryLevel,
      'signalStrength': signalStrength,
      'supportsMoistureSensor': supportsMoistureSensor,
      'supportsAutoWater': supportsAutoWater,
      'moistureLevel': moistureLevel,
      'moisturePercent': moistureLevel,
      'rawADC': rawAdc,
      'raw': rawAdc,
      'isPumpRunning': isPumpRunning,
      'autoWaterEnabled': autoWaterEnabled,
      'autoWaterSchedule': autoWaterSchedule,
      'isVerifiedCompatible': isVerifiedCompatible,
      'serviceUuid': serviceUuid,
      'firmwareVersion': firmwareVersion,
      'lastSeen': lastSeen.toIso8601String(),
      'lastReadingAt': lastReadingAt?.toIso8601String(),
      'lastWateredAt': lastWateredAt?.toIso8601String(),
      'lowMoistureAlertEnabled': lowMoistureAlertEnabled,
      'lowMoistureThreshold': lowMoistureThreshold,
      'lowThreshold': lowMoistureThreshold,
      'highMoistureThreshold': highMoistureThreshold,
      'highThreshold': highMoistureThreshold,
      'customCriticalMinMoisture': customCriticalMinMoisture,
      'customOptimalMinMoisture': customOptimalMinMoisture,
      'customOptimalMaxMoisture': customOptimalMaxMoisture,
      'customOverwaterMaxMoisture': customOverwaterMaxMoisture,
      'lowMoistureIgnoredUntil': lowMoistureIgnoredUntil?.toIso8601String(),
      'lowMoistureAlwaysIgnored': lowMoistureAlwaysIgnored,
      'dynamicMoistureAlertEnabled': dynamicMoistureAlertEnabled,
      'dailyWeatherNotificationEnabled': dailyWeatherNotificationEnabled,
      'linkedPlantId': linkedPlantId,
      'linkedPlantName': linkedPlantName,
      'linkedPlantImage': linkedPlantImage,
      'pendingCommand': pendingCommand,
      'systemState': systemState,
      'stateReason': stateReason,
      'reconnectAttempts': reconnectAttempts,
      'stationIp': stationIp,
      'locationCity': locationCity,
      'locationRegion': locationRegion,
      'locationCountry': locationCountry,
      'locationLatitude': locationLatitude,
      'locationLongitude': locationLongitude,
      'isIndoor': isIndoor,
      'environment': isIndoor ? 'indoor' : 'outdoor',
    };
  }

  static DateTime? _parseDateTime(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val);
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    return null;
  }

  factory IotDevice.fromMap(Map<String, dynamic> map) {
    // Robust parsing for moisture: always normalize to fraction 0.0 - 1.0
    double parsedMoisture = 0.0;
    if (map['moistureLevel'] is num) {
      final double val = (map['moistureLevel'] as num).toDouble();
      parsedMoisture = val > 1.0 ? (val / 100.0) : val;
    } else if (map['moisturePercent'] is num) {
      final double val = (map['moisturePercent'] as num).toDouble();
      parsedMoisture = val > 1.0 ? (val / 100.0) : val;
    } else if (map['moisture'] is num) {
      final double val = (map['moisture'] as num).toDouble();
      parsedMoisture = val > 1.0 ? (val / 100.0) : val;
    }
    parsedMoisture = parsedMoisture.clamp(0.0, 1.0);

    // Robust parsing for raw ADC
    int parsedRawAdc = 3200;
    if (map['rawADC'] is num) {
      parsedRawAdc = (map['rawADC'] as num).toInt();
    } else if (map['rawAdc'] is num) {
      parsedRawAdc = (map['rawAdc'] as num).toInt();
    } else if (map['raw'] is num) {
      parsedRawAdc = (map['raw'] as num).toInt();
    }

    // Robust parsing for pump running
    bool parsedPump = false;
    if (map['isPumpRunning'] is bool) {
      parsedPump = map['isPumpRunning'] as bool;
    } else if (map['pump'] != null) {
      parsedPump = map['pump'] == 1 || map['pump'] == true || map['pump'] == '1';
    }

    // Robust parsing for timestamps
    DateTime lastSeen = _parseDateTime(map['lastSeen']) ?? DateTime.now();
    final lastReading = _parseDateTime(map['lastReadingAt'] ?? map['lastReading']);
    final lastWatered = _parseDateTime(map['lastWateredAt'] ?? map['lastWatered']);
    final ignoredUntil = _parseDateTime(map['lowMoistureIgnoredUntil']);

    final devId = map['id'] as String? ?? (map['device'] as String? ?? 'ESP32-NODE-01');

    // Self-Healing for Hardware Clock Drift / NTP Desynchronization:
    // If a live signal was received in this session within the heartbeat window (90s),
    // or if the app is within the initial startup grace window (25s) and systemState is CONNECTED_ONLINE,
    // prioritize the confirmed live arrival time over a desynced hardware timestamp.
    final liveSignal = getLiveSignalTime(devId);
    if (liveSignal != null && DateTime.now().difference(liveSignal).inSeconds < 90) {
      lastSeen = liveSignal;
    } else if (isWithinStartupGrace &&
               map['systemState'] == 'CONNECTED_ONLINE' &&
               DateTime.now().difference(lastSeen).inSeconds > 90) {
      lastSeen = DateTime.now();
    }

    // Robust parsing for thresholds
    final lowThresh = (map['lowThreshold'] as num?)?.toInt() ??
        (map['lowMoistureThreshold'] as num?)?.toInt() ??
        25;
    final highThresh = (map['highThreshold'] as num?)?.toInt() ??
        (map['highMoistureThreshold'] as num?)?.toInt() ??
        70;

    // Robust parsing for linked user accounts
    final rawLinked = map['linkedUserIds'];
    final List<String> parsedLinkedUsers = [];
    if (rawLinked is List) {
      for (final u in rawLinked) {
        if (u != null && u.toString().trim().isNotEmpty) {
          parsedLinkedUsers.add(u.toString().trim());
        }
      }
    }
    final ownerUid = map['userId'] as String? ?? map['registeredBy'] as String?;
    if (ownerUid != null && ownerUid.trim().isNotEmpty && !parsedLinkedUsers.contains(ownerUid.trim())) {
      parsedLinkedUsers.add(ownerUid.trim());
    }

    return IotDevice(
      id: map['id'] as String? ?? (map['device'] as String? ?? 'ESP32-NODE-01'),
      name: map['name'] as String? ?? 'Smart Plant Probe',
      userId: ownerUid,
      linkedUserIds: parsedLinkedUsers,
      isBluetoothConnected: map['isBluetoothConnected'] as bool? ?? false,
      isWifiConnected: map['isWifiConnected'] as bool? ?? true,
      wifiSsid: map['wifiSsid'] as String? ?? map['ssid'] as String? ?? map['homeSsid'] as String?,
      ntfyTopic: map['ntfyTopic'] as String? ?? 'urbangreen_esp32_alerts',
      batteryLevel: (map['batteryLevel'] as num?)?.toInt() ?? 95,
      signalStrength: (map['signalStrength'] as num?)?.toInt() ?? -58,
      supportsMoistureSensor: map['supportsMoistureSensor'] as bool? ?? true,
      supportsAutoWater: map['supportsAutoWater'] as bool? ?? true,
      moistureLevel: parsedMoisture,
      rawAdc: parsedRawAdc,
      isPumpRunning: parsedPump,
      autoWaterEnabled: map['autoWaterEnabled'] as bool? ?? (map['mode'] == 'AUTO'),
      autoWaterSchedule: map['autoWaterSchedule'] as String?,
      isVerifiedCompatible: map['isVerifiedCompatible'] as bool? ?? true,
      serviceUuid: map['serviceUuid'] as String? ?? 'SoftAP-ESP32-Setup',
      firmwareVersion: map['firmwareVersion'] as String? ?? 'v4.0.0-Firestore',
      lastSeen: lastSeen,
      lastReadingAt: lastReading,
      lastWateredAt: lastWatered,
      lowMoistureAlertEnabled: map['lowMoistureAlertEnabled'] as bool? ?? true,
      lowMoistureThreshold: lowThresh,
      highMoistureThreshold: highThresh,
      customCriticalMinMoisture: (map['customCriticalMinMoisture'] as num?)?.toInt(),
      customOptimalMinMoisture: (map['customOptimalMinMoisture'] as num?)?.toInt(),
      customOptimalMaxMoisture: (map['customOptimalMaxMoisture'] as num?)?.toInt(),
      customOverwaterMaxMoisture: (map['customOverwaterMaxMoisture'] as num?)?.toInt(),
      lowMoistureIgnoredUntil: ignoredUntil,
      lowMoistureAlwaysIgnored: map['lowMoistureAlwaysIgnored'] as bool? ?? false,
      dynamicMoistureAlertEnabled: map['dynamicMoistureAlertEnabled'] as bool? ?? true,
      dailyWeatherNotificationEnabled: map['dailyWeatherNotificationEnabled'] as bool? ?? true,
      linkedPlantId: map['linkedPlantId'] as String?,
      linkedPlantName: map['linkedPlantName'] as String?,
      linkedPlantImage: map['linkedPlantImage'] as String?,
      pendingCommand: map['pendingCommand'] is Map ? Map<String, dynamic>.from(map['pendingCommand'] as Map) : null,
      systemState: map['systemState'] as String?,
      stateReason: map['stateReason'] as String?,
      reconnectAttempts: (map['reconnectAttempts'] as num?)?.toInt() ?? 0,
      stationIp: map['stationIp'] as String?,
      locationCity: map['locationCity'] as String? ?? map['city'] as String?,
      locationRegion: map['locationRegion'] as String? ?? map['region'] as String?,
      locationCountry: map['locationCountry'] as String? ?? map['country'] as String?,
      locationLatitude: (map['locationLatitude'] as num?)?.toDouble() ?? (map['latitude'] as num?)?.toDouble(),
      locationLongitude: (map['locationLongitude'] as num?)?.toDouble() ?? (map['longitude'] as num?)?.toDouble(),
      isIndoor: map['isIndoor'] as bool? ?? (map['environment'] != 'outdoor'),
    );
  }
}
