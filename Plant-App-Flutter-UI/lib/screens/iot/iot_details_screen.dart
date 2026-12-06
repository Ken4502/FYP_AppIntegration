import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../components/standard_app_bar.dart';
import '../../constants.dart';
import '../../models/iot_device_model.dart';
import '../../models/plant_model.dart';
import '../../services/care_log_service.dart';
import '../../services/iot_hybrid_connectivity_service.dart';
import '../../services/iot_firestore_service.dart';
import '../../services/weather_service.dart';
import '../../services/plant_service.dart';
import 'iot_network_info_screen.dart';
import 'iot_setup_wizard_screen.dart';
import 'iot_settings_screen.dart';
import '../../components/iot_connection_guide_sheet.dart';
import '../../components/city_picker_sheet.dart';
import '../../components/moisture_threshold_customizer_sheet.dart';
import '../garden/edit_plant_screen.dart';

class IotDetailsScreen extends StatefulWidget {
  final IotDevice device;

  const IotDetailsScreen({super.key, required this.device});

  @override
  State<IotDetailsScreen> createState() => _IotDetailsScreenState();
}

class _IotDetailsScreenState extends State<IotDetailsScreen>
    with SingleTickerProviderStateMixin {
  final IotHybridConnectivityService _service = IotHybridConnectivityService();
  final IotFirestoreService _firestoreService = IotFirestoreService();
  final WeatherService _weatherService = WeatherService();
  late TabController _tabController;

  // Real-time Firestore Telemetry State
  StreamSubscription<IotDevice?>? _deviceFirestoreSub;
  Timer? _telemetryTimer;
  bool _isAutoPolling = true;
  bool _isConnected = false;
  int _latencyMs = 0;
  DateTime? _lastReadingAt;
  DateTime? _lastWateredAt;

  // Real-time Local Weather
  WeatherData? _weatherData;
  bool _isLoadingWeather = false;

  // Live Hardware Values
  int _moisturePercent = 0;
  int _rawAdc = 3200;
  bool _isPumpRunning = false;
  String _mode = 'AUTO'; // 'AUTO' or 'MANUAL'
  bool _activeHigh = true;
  final List<int> _moistureHistory = [];
  static const int _maxHistoryPoints = 30;

  // Pump stopwatch
  DateTime? _pumpStartTime;
  Timer? _stopwatchTimer;
  int _pumpElapsedSeconds = 0;

  // Configuration Panel Actions
  bool _isTestingPing = false;
  String? _pingResult;
  bool _isTestingNotification = false;

  // Wi-Fi & Network Connection State
  bool _isResettingWifi = false;

  // Hardware State Machine & Reconnect Tracking
  String? _systemState;
  String? _stateReason;
  int _reconnectAttempts = 0;

  // Live Streamed Device State
  IotDevice? _liveDevice;
  IotDevice get _effectiveDevice => _liveDevice ?? widget.device;

  // Central Plant Service (for strictly 1-to-1 IoT <-> Plant mapping)
  final PlantService _plantService = PlantService();

  @override
  void initState() {
    super.initState();
    _liveDevice = widget.device;
    _tabController = TabController(length: 3, vsync: this);
    _plantService.addListener(_onPlantServiceChanged);

    _moisturePercent = widget.device.moistureLevel?.round() ?? 0;
    _mode = widget.device.autoWaterEnabled ? 'AUTO' : 'MANUAL';
    _isConnected = widget.device.isOnline;
    _lastReadingAt = widget.device.lastReadingAt ?? widget.device.lastSeen;
    _lastWateredAt = widget.device.lastWateredAt;
    _systemState = widget.device.systemState;
    _stateReason = widget.device.stateReason;
    _reconnectAttempts = widget.device.reconnectAttempts;

    _loadWeather();
    _subscribeFirestore();
    _startPolling();
  }

  void _onPlantServiceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabController.dispose();
    _plantService.removeListener(_onPlantServiceChanged);
    _deviceFirestoreSub?.cancel();
    _stopPolling();
    _stopwatchTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadWeather() async {
    if (_isLoadingWeather) return;
    setState(() => _isLoadingWeather = true);
    try {
      final dev = _effectiveDevice;
      WeatherData w;
      if (dev.locationLatitude != null && dev.locationLongitude != null) {
        w = await _weatherService.fetchLocalWeather(
          latitude: dev.locationLatitude,
          longitude: dev.locationLongitude,
          locationName: dev.locationDisplayName,
        );
      } else {
        // Fallback: resolve from phone GPS/IP and save into Cloud Firestore for this probe
        final loc = await _weatherService.resolveUserLocation();
        unawaited(_firestoreService.updateDeviceLocation(widget.device.id, loc));
        w = await _weatherService.fetchLocalWeather(
          latitude: loc.latitude,
          longitude: loc.longitude,
          locationName: loc.displayName,
        );
      }
      if (mounted) {
        setState(() {
          _weatherData = w;
          _isLoadingWeather = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingWeather = false);
    }
  }

  /// Open dedicated IoT Settings Screen
  void _openSettingsScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => IotSettingsScreen(
          device: _effectiveDevice,
          plant: _plantService.getPlantForDevice(widget.device.id),
          weatherData: _weatherData,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// Change physical location of this IoT device (permanently registered in Firestore)
  Future<void> _changeDeviceLocation() async {
    await CityPickerSheet.show(
      context,
      onCitySelected: (loc) async {
        // Optimistic local update immediately to eliminate UI flickering
        setState(() {
          _liveDevice = _effectiveDevice.copyWith(
            locationCity: loc.city,
            locationRegion: loc.region,
            locationCountry: loc.country,
            locationLatitude: loc.latitude,
            locationLongitude: loc.longitude,
          );
        });

        await _firestoreService.updateDeviceLocation(widget.device.id, loc);
        final newWeather = await _weatherService.fetchLocalWeather(
          latitude: loc.latitude,
          longitude: loc.longitude,
          locationName: loc.displayName,
        );
        if (mounted) {
          setState(() {
            _weatherData = newWeather;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('📍 IoT Location updated to ${loc.displayName} (Saved in Cloud Firestore)'),
              backgroundColor: kPrimaryColor,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      },
    );
  }

  void _subscribeFirestore() {
    _deviceFirestoreSub?.cancel();
    _deviceFirestoreSub = _firestoreService.streamDevice(widget.device.id).listen((device) {
      if (!mounted || device == null) return;
      _updateFromDevice(device);
    });
  }

  void _updateFromDevice(IotDevice device) {
    // Preserve local location if incoming Firestore stream has empty/null location
    if ((device.locationCity == null || device.locationCity!.trim().isEmpty) &&
        (_liveDevice?.locationCity != null && _liveDevice!.locationCity!.trim().isNotEmpty)) {
      device = device.copyWith(
        locationCity: _liveDevice!.locationCity,
        locationRegion: _liveDevice!.locationRegion,
        locationCountry: _liveDevice!.locationCountry,
        locationLatitude: _liveDevice!.locationLatitude,
        locationLongitude: _liveDevice!.locationLongitude,
      );
    }
    _liveDevice = device;
    final int mPct = (device.moistureLevel != null)
        ? device.moisturePercentInt
        : _moisturePercent;
    final int raw = device.rawAdc ?? _rawAdc;
    final bool pump = device.isPumpRunning;
    final String modeStr = device.autoWaterEnabled ? 'AUTO' : 'MANUAL';

    if (pump && !_isPumpRunning) {
      _pumpStartTime = DateTime.now();
      _startStopwatch();
    } else if (!pump && _isPumpRunning) {
      _pumpStartTime = null;
      _stopwatchTimer?.cancel();
      _pumpElapsedSeconds = 0;
    }

    setState(() {
      _isConnected = device.isOnline;
      _lastReadingAt = device.lastReadingAt ?? device.lastSeen;
      _lastWateredAt = device.lastWateredAt;
      _moisturePercent = mPct;
      _rawAdc = raw;
      _isPumpRunning = pump;
      _mode = modeStr;
      _systemState = device.systemState;
      _stateReason = device.stateReason;
      _reconnectAttempts = device.reconnectAttempts;

      _moistureHistory.add(mPct);
      if (_moistureHistory.length > _maxHistoryPoints) {
        _moistureHistory.removeAt(0);
      }
    });
  }

  /// Pull-to-Refresh Handler: pulls fresh telemetry & status from Cloud Firestore
  Future<void> _manualRefresh() async {
    await _fetchTelemetry();
    await _loadWeather();
    if (mounted) {
      final isNowOnline = _effectiveDevice.isOnline || _isConnected;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isNowOnline
                ? '⚡ Status: Probe is ONLINE & syncing telemetry.'
                : '⚡ Status: Probe is in STANDBY / OFFLINE mode.',
          ),
          backgroundColor: isNowOnline ? kStatusSuccess : const Color(0xFFD97706),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return 'Never';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    final monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '${monthNames[dt.month - 1]} ${dt.day}, $hour:$minute';
  }

  void _startPolling() {
    _stopPolling();
    _fetchTelemetry();
    _telemetryTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_isAutoPolling && mounted) {
        _fetchTelemetry();
      }
    });
  }

  void _stopPolling() {
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
  }

  Future<void> _fetchTelemetry() async {
    final sw = Stopwatch()..start();
    _loadWeather();
    final dev = await _firestoreService.getDevice(widget.device.id);
    sw.stop();

    if (!mounted) return;

    if (dev != null) {
      _latencyMs = sw.elapsedMilliseconds;
      _updateFromDevice(dev);
    } else {
      if (_isConnected) {
        setState(() => _isConnected = false);
      }
    }
  }

  void _startStopwatch() {
    _stopwatchTimer?.cancel();
    _stopwatchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_pumpStartTime != null && mounted) {
        setState(() {
          _pumpElapsedSeconds = DateTime.now().difference(_pumpStartTime!).inSeconds;
        });
      }
    });
  }

  // Hardware Controls
  Future<void> _toggleRelayPolarity() async {
    await _service.toggleRelayInvert();
    if (mounted) {
      setState(() {
        _activeHigh = !_activeHigh;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Relay Polarity: ${_activeHigh ? "Active HIGH (3.3V)" : "Active LOW (0V)"}'),
          backgroundColor: kPrimaryColor,
        ),
      );
    }
  }

  Future<void> _runPing() async {
    setState(() {
      _isTestingPing = true;
      _pingResult = null;
    });

    final sw = Stopwatch()..start();
    final dev = await _firestoreService.getDevice(widget.device.id);
    sw.stop();

    if (mounted) {
      final isOnline = dev != null && dev.isOnline;
      setState(() {
        _isTestingPing = false;
        if (isOnline) {
          _pingResult = 'Cloud Firestore Online (${sw.elapsedMilliseconds}ms)';
        } else {
          _pingResult = 'Offline (Heartbeat timed out)';
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isOnline
              ? '✅ Device heartbeat verified in Cloud Firestore (${sw.elapsedMilliseconds}ms).'
              : '⚠️ Device is offline or has not checked in for > 2 minutes.'),
          backgroundColor: isOnline ? kStatusSuccess : kStatusWarning,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _sendTestNotification() async {
    setState(() => _isTestingNotification = true);
    await _firestoreService.addDeviceLog(
      widget.device.id,
      title: 'Diagnostic Test Alert',
      detail: 'Manual diagnostic signal dispatched to Cloud Firestore.',
      type: IotLogType.notifying,
    );

    if (mounted) {
      setState(() => _isTestingNotification = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✅ Diagnostic notification logged to Cloud Firestore.'),
          backgroundColor: kStatusSuccess,
        ),
      );
    }
  }

  Future<void> _unpairDevice() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Factory Reset & Unpair?'),
        content: Text(
          'This will completely wipe and unpair "${widget.device.name}":\n\n'
          '• Sends a FACTORY_RESET command to erase Wi-Fi and NVS memory on the ESP32.\n'
          '• Removes the device and telemetry from Cloud Firestore.\n'
          '• Unbinds from any linked botanical specimen.\n\n'
          'The ESP32 will reboot into a clean unconfigured state, allowing the setup cycle to repeat cleanly as usual.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kStatusDanger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Wipe & Unpair'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: kPrimaryColor),
                  SizedBox(height: 16),
                  Text('Wiping ESP32 memory & resetting...', style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 6),
                  Text('Erasing Wi-Fi and NVS memory on the probe', style: TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
          ),
        ),
      );

      await _firestoreService.factoryResetDevice(widget.device.id);
      if (mounted) {
        Navigator.pop(context); // Dismiss progress dialog
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device wiped and removed. Ready for fresh setup.'),
            backgroundColor: kPrimaryColor,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, true);
      }
    }
  }

  Future<void> _reconfigureWifi() async {
    final bool isOnline = widget.device.isOnline;
    if (isOnline) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.wifi_protected_setup_rounded, color: kPrimaryColor, size: 24),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Change Wi-Fi Network',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: const Text(
            'To switch your ESP32 to a different Wi-Fi network or mobile hotspot:\n\n'
            '1. The app will send a remote command to reboot the ESP32 into Setup Mode (ESP32_Plant_Irrigation).\n'
            '2. The 3-Step Setup Wizard will launch immediately to guide network pairing.\n\n'
            '• Botanical logs, sensor calibrations, and linked specimen associations are kept safe.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: kTextSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimaryColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reboot & Launch Wizard', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );

      if (confirm != true || !mounted) return;

      // Show brief rebooting overlay/progress
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(
          child: Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(strokeWidth: 3, color: kPrimaryColor),
                  SizedBox(height: 16),
                  Text('Rebooting ESP32 into Setup Mode...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  SizedBox(height: 4),
                  Text('Broadcasting "ESP32_Plant_Irrigation"', style: TextStyle(fontSize: 11, color: kTextSecondary)),
                ],
              ),
            ),
          ),
        ),
      );

      try {
        await _firestoreService.sendResetCommand(widget.device.id);
        await Future.delayed(const Duration(milliseconds: 2000));
      } catch (_) {}

      if (mounted) Navigator.pop(context); // Close rebooting overlay
    } else {
      // Device is offline
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.wifi_off_rounded, color: Color(0xFFD97706), size: 24),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'ESP32 Probe is Offline',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: const Text(
            'The ESP32 is currently disconnected from Cloud Firestore and cannot receive remote commands.\n\n'
            'How to switch Wi-Fi:\n'
            '1. If disconnected recently, it is already broadcasting "ESP32_Plant_Irrigation".\n'
            '2. Or press & hold the physical BOOT button on the ESP32 for 5 seconds until it restarts.\n'
            '3. Tap "Launch Setup Wizard" to connect your phone to the hotspot and save new Wi-Fi credentials.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: kTextSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Launch Setup Wizard', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );

      if (proceed != true || !mounted) return;
    }

    if (!mounted) return;
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => IotSetupWizardScreen(initialDeviceId: widget.device.id),
      ),
    );

    if (updated == true && mounted) {
      final dev = await _firestoreService.getDevice(widget.device.id);
      if (dev != null && mounted) {
        setState(() {
          widget.device.isWifiConnected = dev.isWifiConnected;
          widget.device.wifiSsid = dev.wifiSsid;
          widget.device.lastSeen = dev.lastSeen;
        });
      }
      _startPolling();
    }
  }

  Future<void> _disconnectWifi() async {
    final currentSsid = widget.device.wifiSsid ?? _service.registeredHomeSsid ?? 'configured network';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Disconnect Wi-Fi & Reset IoT?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'Warning: Disconnecting "$currentSsid" will completely wipe and reset this IoT device:\n\n'
          '• Hardware: Erases all Wi-Fi credentials on the ESP32 and reboots it into setup mode ("ESP32_Plant_Irrigation").\n'
          '• Cloud Firestore: Deletes all telemetry, device configurations, and historical activity logs permanently.\n'
          '• Plant Pairing: Unbinds any linked plant specimen and reverts care to default manual mode.\n\n'
          'This probe will be completely removed from your account, reverting everything to its original state before linking. Proceed?',
          style: const TextStyle(fontSize: 13, color: kTextPrimary, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: kTextSecondary, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Disconnect & Reset Everything', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isResettingWifi = true);

    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: kPrimaryColor),
                  SizedBox(height: 16),
                  Text('Resetting everything...', style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 6),
                  Text('Erasing ESP32 NVS flash and deleting cloud data', style: TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
          ),
        ),
      );

      // Full Factory Reset: dispatches command, waits for ESP32 ACK, deletes Firestore docs & local caches
      await _firestoreService.factoryResetDevice(widget.device.id);

      if (!mounted) return;
      Navigator.pop(context); // Dismiss progress dialog
      setState(() => _isResettingWifi = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('IoT probe disconnected and all data completely reset.'),
          backgroundColor: kPrimaryColor,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 4),
        ),
      );
      Navigator.pop(context, true); // Returns to IoT screen, device is 100% gone
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Dismiss progress dialog if open
        setState(() => _isResettingWifi = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to reset device: $e'),
            backgroundColor: kStatusDanger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // Sensor & Watering Controls
  Future<void> _setWateringMode(String newMode) async {
    final bool targetAuto = (newMode == 'AUTO');
    if (_mode == newMode && widget.device.autoWaterEnabled == targetAuto) return;

    await _firestoreService.setWateringMode(widget.device.id, autoWaterEnabled: targetAuto);
    if (mounted) {
      setState(() {
        _mode = newMode;
        widget.device.autoWaterEnabled = targetAuto;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Switched to ${targetAuto ? "Automatic Watering" : "Manual Decision"} mode via Cloud Firestore.',
          ),
          backgroundColor: kPrimaryColor,
        ),
      );
    }
  }

  Future<void> _triggerWaterPulse() async {
    await _firestoreService.triggerManualPulse(widget.device.id, durationSeconds: 3);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('💧 Quick water pulse (3s) dispatched to Cloud Firestore.'),
          backgroundColor: kStatusSuccess,
        ),
      );
    }
  }

  Future<void> _togglePumpState() async {
    final nextState = !_isPumpRunning;
    await _firestoreService.setPumpState(widget.device.id, nextState);
    if (mounted) {
      setState(() {
        _isPumpRunning = nextState;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextState
                ? 'Emergency pump activated via Cloud Firestore.'
                : 'Emergency pump stopped via Cloud Firestore.',
          ),
          backgroundColor: kStatusSuccess,
        ),
      );
    }
  }

  void _togglePlantEnvironment(Plant plant) async {
    final nextEnv = plant.isIndoor ? 'outdoor' : 'indoor';
    final updated = plant.copyWith(environment: nextEnv);
    _plantService.updatePlant(updated);
    if (widget.device.id.isNotEmpty) {
      widget.device.isIndoor = (nextEnv == 'indoor');
      await _firestoreService.updateDeviceEnvironment(widget.device.id, isIndoor: nextEnv == 'indoor');
    }
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(nextEnv == 'indoor'
              ? '🏠 Set ${plant.name} to Indoor (Sheltered mode)'
              : '🌿 Set ${plant.name} to Outdoor (Live microclimate & RainGuard active)'),
          backgroundColor: kStatusSuccess,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _startSmartHydrateWorkflow(Plant? plant) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SmartHydrateModal(
        device: _effectiveDevice,
        plant: plant,
        weatherData: _weatherData,
        currentMoisture: _moisturePercent,
        firestoreService: _firestoreService,
        onMoistureUpdated: (newM) {
          if (mounted) {
            setState(() {
              _moisturePercent = newM;
              _moistureHistory.add(newM);
              if (_moistureHistory.length > _maxHistoryPoints) {
                _moistureHistory.removeAt(0);
              }
            });
          }
        },
      ),
    );
  }

  Widget _buildMiniSpectrumIndicator(String label, String range, Color color) {
    return Expanded(
      child: Column(
        children: [
          Container(
            height: 6,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            range,
            style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 8, color: Colors.grey),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;

    return Scaffold(
      backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Standardized Botanical Header (Uniform with Garden, Sensors & Shop)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    isDark ? kDarkSurfaceColor : kAccentMint.withValues(alpha: 0.55),
                    isDark ? kDarkBackgroundColor : kBackgroundColor,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      StandardBackButton(onPressed: () => Navigator.maybePop(context)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Smart Plant Sensor 🌱',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isDark ? kDarkTextSecondary : Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    widget.device.name,
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                                      letterSpacing: -0.5,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: _isConnected
                                        ? kStatusSuccess.withValues(alpha: 0.12)
                                        : kStatusWarning.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _isConnected
                                          ? kStatusSuccess.withValues(alpha: 0.3)
                                          : kStatusWarning.withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: _isConnected ? kStatusSuccess : kStatusWarning,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        _isConnected ? 'ONLINE' : 'STANDBY',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: _isConnected ? kStatusSuccess : const Color(0xFFB45309),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      // Connection Modes Guide Action Button
                      IconButton(
                        tooltip: 'IoT Hotspot vs Wi-Fi Guide',
                        icon: const Icon(Icons.help_outline_rounded, color: kPrimaryColor, size: 22),
                        onPressed: () => showIotConnectionModesGuide(context),
                      ),
                      const SizedBox(width: 2),
                      // Settings Action Button
                      IconButton(
                        tooltip: 'Probe Settings & Automations',
                        icon: const Icon(Icons.settings_outlined, color: kPrimaryColor, size: 22),
                        onPressed: _openSettingsScreen,
                      ),
                      const SizedBox(width: 4),
                      // 44x44 Circular Refresh Action matching Shop & Garden
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: isDark ? kDarkCardColor : kSurfaceColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark ? kDarkBorderSubtle : kBorderSubtle,
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: IconButton(
                          icon: Icon(Icons.sync_rounded, color: isDark ? kDarkTextPrimary : kTextPrimary, size: 21),
                          tooltip: 'Refresh Telemetry',
                          onPressed: _fetchTelemetry,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Capsule TabBar Container (Fits screen completely, zero overflow, no underline)
                  Container(
                    height: 44,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: isDark ? kDarkCardColor : kSurfaceColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: TabBar(
                      controller: _tabController,
                      dividerColor: Colors.transparent,
                      dividerHeight: 0,
                      isScrollable: false,
                      padding: EdgeInsets.zero,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: kPrimaryColor,
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: [
                          BoxShadow(
                            color: kPrimaryColor.withValues(alpha: 0.22),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      labelColor: Colors.white,
                      unselectedLabelColor: isDark ? kDarkTextSecondary : kTextSecondary,
                      labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      tabs: const [
                        Tab(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.eco_rounded, size: 14),
                                SizedBox(width: 4),
                                Text('Plant & Care'),
                              ],
                            ),
                          ),
                        ),
                        Tab(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.settings_outlined, size: 14),
                                SizedBox(width: 4),
                                Text('Device & Wi-Fi'),
                              ],
                            ),
                          ),
                        ),
                        Tab(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.receipt_long_rounded, size: 14),
                                SizedBox(width: 4),
                                Text('Activity Logs'),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // TabBarView Content in Expanded
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // PANEL 1: Plant & Hydration Care (Default)
                  _buildPlantAndCarePanel(),

                  // PANEL 2: Device Settings & Network (Wi-Fi & Diagnostics)
                  _buildDeviceAndWifiPanel(),

                  // PANEL 3: Real-Time Activity & Hardware Event Logs
                  _buildDeviceActivityLogsPanel(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // GRACE FALLBACK HOTSPOT & RECONNECTION BANNER
  // =========================================================================
  Widget _buildGraceHotspotBanner(bool isDark) {
    final bool isGraceHotspot = (_systemState == 'FALLBACK_HOTSPOT');
    final bool isReconnecting = (_systemState == 'RECONNECTING');

    if (!isGraceHotspot && !isReconnecting) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isGraceHotspot
            ? (isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7))
            : (isDark ? const Color(0xFF0F172A) : const Color(0xFFE0F2FE)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isGraceHotspot
              ? (isDark ? const Color(0xFFB45309) : const Color(0xFFF59E0B))
              : (isDark ? const Color(0xFF0284C7) : const Color(0xFF38BDF8)),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isGraceHotspot ? Icons.wifi_off_rounded : Icons.sync_problem_rounded,
                color: isGraceHotspot ? const Color(0xFFD97706) : const Color(0xFF0284C7),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isGraceHotspot
                      ? 'Wi-Fi Down — Grace Hotspot Active'
                      : 'Reconnecting Wi-Fi (Attempt $_reconnectAttempts of 3)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isGraceHotspot
                        ? (isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E))
                        : (isDark ? const Color(0xFFBAE6FD) : const Color(0xFF075985)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isGraceHotspot
                ? 'The ESP32 lost Wi-Fi after 3 reconnect retries and opened its grace setup hotspot ("ESP32_Plant_Irrigation").\n\n'
                  '• Autonomous auto-watering is STILL active on the sensor probe.\n'
                  '• The chip auto-probes the router every 60s to self-heal.\n'
                  '• To switch networks, tap Reconfigure Wi-Fi below (existing data & linked plant will NOT be lost).'
                : 'The ESP32 detected a dropped connection and is attempting to reconnect to "${widget.device.wifiSsid ?? "configured Wi-Fi"}".',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: isGraceHotspot
                  ? (isDark ? const Color(0xFFFDE68A) : const Color(0xFF78350F))
                  : (isDark ? const Color(0xFFE0F2FE) : const Color(0xFF0C4A6E)),
            ),
          ),
          if (_stateReason != null && _stateReason!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Diagnostic: $_stateReason',
              style: TextStyle(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
                color: isGraceHotspot
                    ? (isDark ? const Color(0xFFFDE68A).withValues(alpha: 0.8) : const Color(0xFF92400E))
                    : (isDark ? const Color(0xFFBAE6FD).withValues(alpha: 0.8) : const Color(0xFF0369A1)),
              ),
            ),
          ],
          if (isGraceHotspot) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.wifi_find_rounded, size: 16),
                label: const Text('Reconfigure Wi-Fi (Preserve Data)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _reconfigureWifi,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // PANEL 2: DEVICE SETTINGS & NETWORK (WI-FI & DIAGNOSTICS)
  // =========================================================================
  Widget _buildDeviceAndWifiPanel() {
    final isDark = context.isDarkMode;
    final dev = _effectiveDevice;
    final stationIp = _service.savedStationIp ?? _service.targetDeviceIp;
    final homeSsid = dev.wifiSsid ?? _service.registeredHomeSsid ?? 'Configured Wi-Fi';
    final bool isOnline = dev.isOnline || _isConnected;

    return RefreshIndicator(
      color: kPrimaryColor,
      onRefresh: _manualRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(kDefaultPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildGraceHotspotBanner(isDark),

            // 1. Device Summary Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? kDarkCardColor : kSurfaceColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kPrimaryColor.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.developer_board_rounded, color: kPrimaryColor, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                dev.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: isDark ? kDarkTextPrimary : kTextPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isOnline ? kStatusSuccess : const Color(0xFFD97706),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                isOnline ? 'ONLINE' : 'OFFLINE',
                                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isOnline
                              ? 'Probe is actively connected to Cloud Firestore.'
                              : 'Probe offline. Swipe down to refresh or check power.',
                          style: TextStyle(fontSize: 11, color: isDark ? kDarkTextSecondary : kTextSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 2. Connect IoT to Network Card (Wi-Fi Configuration & Gateway)
            _buildNetworkConnectionCard(stationIp, homeSsid),
            const SizedBox(height: 16),

            // 3. Advanced Hardware Diagnostics & Technical Tools (Collapsible at bottom)
            _buildAdvancedHardwareAccordion(stationIp, homeSsid),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  /// Collapsible Advanced Hardware Diagnostics at the bottom of Device & Wi-Fi tab
  Widget _buildAdvancedHardwareAccordion(String stationIp, String homeSsid) {
    final isDark = context.isDarkMode;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.blueGrey.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.build_circle_outlined, color: Colors.blueGrey, size: 20),
          ),
          title: const Text(
            'Advanced Hardware Diagnostics',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: kTextPrimary),
          ),
          subtitle: const Text(
            'Ping latency, push test, hardware specs & relay settings',
            style: TextStyle(fontSize: 11, color: kTextSecondary),
          ),
          children: [
            const Divider(height: 1, color: kBorderSubtle),
            const SizedBox(height: 14),

            // Diagnostic Action Buttons
            ElevatedButton.icon(
              icon: _isTestingNotification
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.notifications_active_outlined, size: 18),
              label: const Text('Test Connection (Push Notification)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _isTestingNotification ? null : _sendTestNotification,
            ),
            const SizedBox(height: 10),

            OutlinedButton.icon(
              icon: _isTestingPing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.network_ping_rounded, size: 18),
              label: const Text('Ping ESP32 (Check Latency)'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kPrimaryColor,
                side: const BorderSide(color: kPrimaryColor),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _isTestingPing ? null : _runPing,
            ),
            const SizedBox(height: 14),

            // Technical Specifications Summary
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? kDarkSurfaceColor : kBackgroundColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Hardware & Network Specs',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => IotNetworkInfoScreen(
                                device: widget.device,
                                isConnected: _isConnected,
                                latencyMs: _latencyMs,
                              ),
                            ),
                          );
                        },
                        child: const Text('Full Specs ➔', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: kPrimaryColor)),
                      ),
                    ],
                  ),
                  Divider(height: 16, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  _buildConfigRow(Icons.developer_board_rounded, 'Device Model', 'ESP32-WROOM-32 (Xtensa Dual-Core)'),
                  Divider(height: 14, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  _buildConfigRow(Icons.cloud_done_rounded, 'Architecture', 'Pure Cloud Firestore (HTTPS)'),
                  Divider(height: 14, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  _buildConfigRow(Icons.memory_rounded, 'Firmware Version', widget.device.firmwareVersion),
                  Divider(height: 14, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  _buildConfigRow(Icons.wifi_rounded, 'Connected Wi-Fi', homeSsid),
                  Divider(height: 14, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  _buildConfigRow(Icons.router_rounded, 'Station IP (Home LAN)', stationIp.isNotEmpty ? stationIp : 'DHCP Dynamic'),
                  Divider(height: 14, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  _buildConfigRow(Icons.wifi_tethering_rounded, 'SoftAP Setup Hotspot', 'ESP32_Plant_Irrigation (192.168.4.1)'),
                  Divider(height: 14, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  _buildConfigRow(
                    Icons.speed_rounded,
                    'Ping Status',
                    _pingResult ?? (_isConnected ? 'Online (${_latencyMs}ms)' : 'Untested'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Hardware Settings (Relay Polarity & ADC Range)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? kDarkSurfaceColor : kBackgroundColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hardware Calibration & Relay',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Relay Trigger Polarity',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isDark ? kDarkTextPrimary : kTextPrimary,
                              ),
                            ),
                            Text(
                              'Active HIGH (3.3V) vs Active LOW (0V GND)',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: isDark ? kDarkTextSecondary : kTextSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _activeHigh,
                        activeThumbColor: kPrimaryColor,
                        onChanged: (_) => _toggleRelayPolarity(),
                      ),
                    ],
                  ),
                  Divider(height: 12, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Sensor Range Calibration',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? kDarkTextSecondary : kTextSecondary,
                        ),
                      ),
                      Text(
                        'Dry: ${IotHybridConnectivityService.dryAdcValue} / Wet: ${IotHybridConnectivityService.wetAdcValue}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Danger Zone: Unpair
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline_rounded, color: kStatusDanger, size: 18),
                label: const Text('Unpair / Forget Device', style: TextStyle(color: kStatusDanger)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: kStatusDanger),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _unpairDevice,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Network & Cloud Connectivity Card inside Device Details
  Widget _buildNetworkConnectionCard(String stationIp, String homeSsid) {
    final isDark = context.isDarkMode;
    final dev = _effectiveDevice;
    final bool isOnline = dev.isOnline || _isConnected;
    final bool hasWifi = dev.isWifiConnected &&
        dev.wifiSsid != null &&
        dev.wifiSsid!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isOnline
              ? (isDark ? kDarkBorderSubtle : kBorderSubtle)
              : (isDark ? const Color(0xFF78350F) : const Color(0xFFFDE68A)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (isOnline ? kPrimaryColor : const Color(0xFFD97706)).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  color: isOnline ? kPrimaryColor : const Color(0xFFD97706),
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Flexible(
                          child: Text(
                            'Network & Cloud Connectivity',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: kTextPrimary),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isOnline ? kStatusSuccess : const Color(0xFFD97706),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isOnline ? 'CLOUD SYNC' : 'OFFLINE',
                            style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasWifi
                          ? 'Paired to 2.4GHz Wi-Fi "$homeSsid"'
                          : 'No active Wi-Fi connection configured',
                      style: const TextStyle(fontSize: 11, color: kTextSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'IoT Hotspot vs Wi-Fi Guide',
                icon: const Icon(Icons.help_outline_rounded, size: 20, color: kPrimaryColor),
                onPressed: () => showIotConnectionModesGuide(context),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Network & Cloud Status Strip
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isOnline
                  ? (isDark ? const Color(0xFF064E3B).withValues(alpha: 0.25) : const Color(0xFFF0FDF4))
                  : (isDark ? const Color(0xFF78350F).withValues(alpha: 0.25) : const Color(0xFFFFFBEB)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isOnline
                    ? (isDark ? const Color(0xFF047857) : const Color(0xFFBBF7D0))
                    : (isDark ? const Color(0xFF92400E) : const Color(0xFFFDE68A)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isOnline ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                      color: isOnline ? kStatusSuccess : const Color(0xFFD97706),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isOnline
                            ? 'Cloud Firestore Link Active (HTTPS)'
                            : 'Cloud link standby • Probe offline',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: isOnline
                              ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF166534))
                              : (isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E)),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isOnline)
                      Text(
                        '${_latencyMs}ms',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF166534),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        hasWifi
                            ? 'Network: $homeSsid • IP: $stationIp'
                            : 'Setup Hotspot: ESP32_Plant_Irrigation (192.168.4.1)',
                        style: TextStyle(
                          fontSize: 11,
                          color: isOnline
                              ? (isDark ? const Color(0xFFA7F3D0) : const Color(0xFF15803D))
                              : (isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309)),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Last seen: ${_formatDateTime(dev.lastSeen)}',
                      style: TextStyle(
                        fontSize: 10,
                        color: isDark ? kDarkTextSecondary : kTextSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Information notice regarding single radio channel & 2.4GHz
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.blue.shade50.withValues(alpha: isDark ? 0.15 : 0.6),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.blue.shade200.withValues(alpha: isDark ? 0.3 : 1.0)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 16, color: isDark ? Colors.blue.shade300 : Colors.blue.shade800),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'To switch to another Wi-Fi or phone hotspot, tap Change Wi-Fi below. The ESP32 will reboot into its setup hotspot ("ESP32_Plant_Irrigation") and open the 3-step setup wizard.',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark ? Colors.blue.shade200 : Colors.blue.shade900,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Action Buttons: Change Wi-Fi & Disconnect Wi-Fi
          Row(
            children: [
              if (hasWifi) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isResettingWifi ? null : _disconnectWifi,
                    icon: const Icon(Icons.wifi_off_rounded, size: 16),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Disconnect Wi-Fi',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _reconfigureWifi,
                  icon: const Icon(Icons.wifi_protected_setup_rounded, size: 16),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      hasWifi ? 'Change Wi-Fi Network' : 'Connect to Wi-Fi Wizard',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConfigRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 16, color: kPrimaryColor),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 12, color: kTextSecondary)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kTextPrimary),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // UNIFIED IOT LOCATION & REAL-TIME LOCAL MICROCLIMATE WIDGET
  // =========================================================================
  Widget _buildUnifiedLocationAndWeatherCard(bool isDark, IotDevice dev, Plant? assignedPlant) {
    final weather = _weatherData;
    final bool isIndoor = assignedPlant?.isIndoor ?? dev.isIndoor;
    final int critMin = assignedPlant?.criticalMinMoisture ?? 15;

    // Environmental & RainGuard Resolution
    String guardMessage;
    Color guardBgColor;
    Color guardBorderColor;
    Color guardTextCol;
    IconData guardIcon;

    if (isIndoor) {
      guardMessage = '🏠 Sheltered Indoors • RainGuard Bypassed\nProtected from precipitation and wind. Hydration target is kept stable at 65%.';
      guardBgColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
      guardBorderColor = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
      guardTextCol = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
      guardIcon = Icons.home_rounded;
    } else if (weather != null && weather.isRainGuardActive) {
      if (_moisturePercent < critMin) {
        guardMessage = '🚨 Rain Expected Today • Critical Wilting Warning\nSoil is critically dry ($_moisturePercent% < $critMin%). A survival pulse is advised before rain arrives.';
        guardBgColor = isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7);
        guardBorderColor = isDark ? const Color(0xFF78350F) : const Color(0xFFFDE68A);
        guardTextCol = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
        guardIcon = Icons.warning_amber_rounded;
      } else {
        guardMessage = '🌧️ Rain Expected Today • Outdoor Irrigation Paused\nSoil moisture ($_moisturePercent%) is above critical survival minimum ($critMin%). Watering held to let rain hydrate naturally.';
        guardBgColor = isDark ? const Color(0xFF172554) : const Color(0xFFEFF6FF);
        guardBorderColor = isDark ? const Color(0xFF1E40AF) : const Color(0xFFBFDBFE);
        guardTextCol = isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);
        guardIcon = Icons.beach_access_rounded;
      }
    } else {
      guardMessage = '☀️ Clear Skies • Weather-Adaptive Outdoor Hydration Active\nTranspiration buffer enabled against outdoor solar evaporation.';
      guardBgColor = isDark ? Colors.black26 : const Color(0xFFF0FDF4);
      guardBorderColor = isDark ? const Color(0xFF14532D) : const Color(0xFFBBF7D0);
      guardTextCol = isDark ? Colors.green.shade200 : const Color(0xFF15803D);
      guardIcon = Icons.wb_sunny_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Top: Title & Change Site Action
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.location_on_rounded, color: Color(0xFF0284C7), size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'IoT Physical Site & Microclimate',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                    Text(
                      'Cloud-registered to this probe • Drives adaptive care',
                      style: TextStyle(fontSize: 10.5, color: isDark ? kDarkTextSecondary : kTextSecondary),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _changeDeviceLocation,
                icon: const Icon(Icons.edit_location_alt_rounded, size: 14),
                label: const Text('Change Site', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF0284C7),
                  side: const BorderSide(color: Color(0xFF0284C7)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Location Pill (Unified)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? kDarkSurfaceColor : kBackgroundColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
            ),
            child: Row(
              children: [
                const Icon(Icons.place_rounded, size: 16, color: Color(0xFF0284C7)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dev.locationDisplayName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Cloud Saved',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0284C7),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Weather Data Row
          if (weather != null) ...[
            Row(
              children: [
                Text(
                  weather.weatherIcon,
                  style: const TextStyle(fontSize: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${weather.weatherCondition} • ${weather.temperature.toStringAsFixed(1)}°C',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${weather.relativeHumidity}% Humidity • Rain: ${weather.rainAmount}mm (${weather.precipitationProbability}%)',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? kDarkTextSecondary : kTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Environmental Context Banner
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: guardBgColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: guardBorderColor),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(guardIcon, size: 16, color: guardTextCol),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      guardMessage,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: guardTextCol,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_isLoadingWeather) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0284C7)),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Synchronizing live weather for ${dev.locationDisplayName}...',
                    style: TextStyle(fontSize: 11, color: isDark ? kDarkTextSecondary : kTextSecondary),
                  ),
                ],
              ),
            ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.cloud_off_rounded, size: 16, color: isDark ? kDarkTextSecondary : kTextSecondary),
                  const SizedBox(width: 8),
                  Text(
                    'Tap "Change Site" to update or pull to refresh weather.',
                    style: TextStyle(fontSize: 11, color: isDark ? kDarkTextSecondary : kTextSecondary),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // SUB-SECTION HEADERS & MODULAR CARDS (PRIORITIZED UI/UX ARCHITECTURE)
  // =========================================================================

  Widget _buildSectionHeader(String title, String subtitle, IconData icon, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: isDark ? kDarkTextSecondary : kTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeartbeatStatusBanner(bool isDark, IotDevice dev) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _isConnected ? kStatusSuccess.withValues(alpha: 0.1) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _isConnected ? kStatusSuccess.withValues(alpha: 0.3) : const Color(0xFFFDE68A),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _isConnected ? kStatusSuccess : const Color(0xFFD97706),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _systemState == 'FALLBACK_HOTSPOT'
                      ? 'Grace Hotspot Active • Auto-Watering Guardrails Online'
                      : (_isConnected ? 'Device Online • Live Telemetry Active' : 'Device Standby / Offline'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _systemState == 'FALLBACK_HOTSPOT'
                        ? const Color(0xFFD97706)
                        : (_isConnected ? kStatusSuccess : const Color(0xFFB45309)),
                  ),
                ),
                Text(
                  _isConnected
                      ? 'Telemetry synced: ${_formatDateTime(_lastReadingAt)}'
                      : 'Last seen: ${_formatDateTime(dev.lastSeen)}',
                  style: TextStyle(
                    fontSize: 10,
                    color: _isConnected ? kStatusSuccess.withValues(alpha: 0.8) : const Color(0xFF92400E),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: (_systemState == 'FALLBACK_HOTSPOT'
                      ? const Color(0xFFD97706)
                      : (_isConnected ? kStatusSuccess : const Color(0xFFD97706)))
                  .withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              dev.stateDisplayLabel.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: _systemState == 'FALLBACK_HOTSPOT'
                    ? const Color(0xFFD97706)
                    : (_isConnected ? kStatusSuccess : const Color(0xFFD97706)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSoilMoistureCard({
    required bool isDark,
    required IotDevice dev,
    required Plant? assignedPlant,
    required Color statusColor,
    required String statusLabel,
    required int tCrit,
    required int tOptMin,
    required int tOptMax,
    required int tMax,
    required bool willRainToday,
    required int effectiveAlertThreshold,
  }) {
    final bool isAuto = _mode == 'AUTO' || dev.autoWaterEnabled;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          // Row 1: Title & Moisture Status Badge
          Row(
            children: [
              Expanded(
                child: Text(
                  'Soil Moisture Level',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: statusColor),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Giant Moisture Value
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$_moisturePercent',
                style: TextStyle(
                  fontSize: 62,
                  fontWeight: FontWeight.w900,
                  color: statusColor,
                  height: 1.0,
                ),
              ),
              Text(
                '%',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: isDark ? kDarkTextSecondary : kTextSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: (_moisturePercent / 100.0).clamp(0.0, 1.0),
              minHeight: 14,
              backgroundColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),
          const SizedBox(height: 10),

          // Species 4-Tier Moisture Spectrum Strip + Customize Water Levels Button
          Builder(
            builder: (ctx) {
              final int wiltingMax = tCrit - 1;
              final int thirstyMax = tOptMin - 1;
              final bool hasCustom = assignedPlant != null &&
                  (assignedPlant.customCriticalMinMoisture != null ||
                      assignedPlant.customOptimalMinMoisture != null ||
                      assignedPlant.customOverwaterMaxMoisture != null);

              return Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: isDark ? kDarkSurfaceColor : kBackgroundColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _buildMiniSpectrumIndicator('Wilting', '0-$wiltingMax%', const Color(0xFFDC2626)),
                        const SizedBox(width: 4),
                        _buildMiniSpectrumIndicator('Thirsty', '$tCrit-$thirstyMax%', const Color(0xFFD97706)),
                        const SizedBox(width: 4),
                        _buildMiniSpectrumIndicator('Optimal', '$tOptMin-$tOptMax%', const Color(0xFF16A34A)),
                        const SizedBox(width: 4),
                        _buildMiniSpectrumIndicator('Overwater', '$tMax-100%', const Color(0xFFB91C1C)),
                      ],
                    ),
                    if (assignedPlant != null) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const Key('customizeSoilMoistureLevelsBtn'),
                          onPressed: () => _openMoistureThresholdCustomizer(dev, assignedPlant),
                          icon: const Icon(Icons.tune_rounded, size: 15),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Customize Water Levels',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: (hasCustom ? kPrimaryColor : Colors.grey).withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  hasCustom ? 'Custom' : 'Default',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    color: hasCustom ? kPrimaryColor : (isDark ? kDarkTextSecondary : kTextSecondary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kPrimaryColor,
                            side: BorderSide(color: kPrimaryColor.withValues(alpha: 0.4)),
                            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),

          // Dynamic Alert / Advisory Banners (calibrates automatically to custom thresholds)
          if (_moisturePercent <= (tCrit - 1)) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFDC2626)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      willRainToday
                          ? '🚨 Critical Wilting Alert ($_moisturePercent% <= ${tCrit - 1}%): Soil is critically dry! Rain is forecast soon. You can give a survival pulse to $tCrit% minimum or wait for rain.'
                          : '🚨 Critical Wilting Alert ($_moisturePercent% <= ${tCrit - 1}%): Soil is critically dry! Severe risk of foliar cellular wilt. Immediate hydration recommended.',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFB91C1C), height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_moisturePercent >= tMax) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.water_rounded, size: 16, color: Color(0xFFDC2626)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '⚠️ Overwater Warning ($_moisturePercent% >= $tMax%): Soil is saturated and waterlogged. Risk of root rot and oxygen deprivation. Halt all irrigation and ensure drainage.',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF991B1B), height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_moisturePercent <= (tOptMin - 1)) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: willRainToday ? const Color(0xFFEFF6FF) : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: willRainToday ? const Color(0xFFBFDBFE) : const Color(0xFFFDE68A)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(willRainToday ? Icons.beach_access_rounded : Icons.info_outline_rounded,
                      size: 16, color: willRainToday ? const Color(0xFF2563EB) : const Color(0xFFD97706)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      willRainToday
                          ? '🌧️ Rain Forecast Today: Soil is thirsty ($_moisturePercent% <= ${tOptMin - 1}%), but rainfall will hydrate naturally without pump action.'
                          : '💧 Soil is Thirsty: Soil moisture is low ($_moisturePercent% <= ${tOptMin - 1}%). Water until at least ${dev.calculateDynamicTargetMoisture(_weatherData, plant: assignedPlant)}% optimal moisture or ignore.',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: willRainToday ? const Color(0xFF1D4ED8) : const Color(0xFFB45309),
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Dynamic Species & Weather Soil Moisture Alert Triggered Banner
          if (dev.lowMoistureAlertEnabled && _moisturePercent < effectiveAlertThreshold && _moisturePercent >= tCrit) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.notifications_active_rounded, size: 16, color: Color(0xFFD97706)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '🚨 Low Moisture Alert Triggered ($_moisturePercent% < $effectiveAlertThreshold%)',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFB45309)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dev.getDynamicAlertThresholdExplanation(plant: assignedPlant, weatherData: _weatherData),
                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF92400E), height: 1.3),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),

          // Running Pump Banner (if running)
          if (_isPumpRunning) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.water_drop_rounded, color: Color(0xFF2563EB), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pump is currently ACTIVE (${_pumpElapsedSeconds}s)',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // IMMEDIATE ACTION BUTTONS (Hero Priority)
          Row(
            children: [
              Expanded(
                flex: 3,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.water_drop_rounded, size: 18),
                  label: const Text('Water Now (3s)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 1,
                  ),
                  onPressed: _triggerWaterPulse,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  icon: Icon(_isPumpRunning ? Icons.stop_rounded : Icons.power_settings_new_rounded, size: 16),
                  label: Text(
                    _isPumpRunning ? 'Stop' : 'Manual',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _isPumpRunning ? kStatusDanger : (isDark ? kDarkTextPrimary : kTextPrimary),
                    side: BorderSide(
                      color: _isPumpRunning ? kStatusDanger : (isDark ? kDarkBorderSubtle : kBorderSubtle),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _togglePumpState,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Mode Switcher Capsule
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: isDark ? kDarkSurfaceColor : kBackgroundColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _setWateringMode('AUTO'),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: isAuto ? Colors.teal.shade700 : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.autorenew_rounded, size: 13, color: isAuto ? Colors.white : Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            'Auto Mode',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: isAuto ? FontWeight.bold : FontWeight.w500,
                              color: isAuto ? Colors.white : Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => _setWateringMode('MANUAL'),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: !isAuto ? kPrimaryColor : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.touch_app_outlined, size: 13, color: !isAuto ? Colors.white : Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            'Manual Mode',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: !isAuto ? FontWeight.bold : FontWeight.w500,
                              color: !isAuto ? Colors.white : Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
          const SizedBox(height: 10),

          // Timestamps footer
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  'Last Reading: ${_formatDateTime(_lastReadingAt)}',
                  style: TextStyle(
                    fontSize: 10,
                    color: isDark ? kDarkTextSecondary : kTextSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.water_drop_outlined, size: 12, color: kPrimaryColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  'Last Watered: ${_formatDateTime(_lastWateredAt)}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark ? kDarkTextSecondary : kTextSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsAndAutomationsHubCard(bool isDark, IotDevice dev, Plant? assignedPlant) {
    final bool isAuto = _mode == 'AUTO' || dev.autoWaterEnabled;
    final int dynamicThreshold = dev.calculateDynamicAlertThreshold(
      plant: assignedPlant,
      weatherData: _weatherData,
    );
    final int effectiveThreshold = dev.dynamicMoistureAlertEnabled
        ? dynamicThreshold
        : dev.lowMoistureThreshold;
    final bool effectiveIndoor = assignedPlant?.isIndoor ?? dev.isIndoor;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.tune_rounded, color: Color(0xFF0F766E), size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Automation & Alert Preferences',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                    Text(
                      'Environment, irrigation mode, and smart thresholds',
                      style: TextStyle(fontSize: 11, color: isDark ? kDarkTextSecondary : kTextSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 4-item status grid
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? kDarkSurfaceColor : kBackgroundColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
            ),
            child: Column(
              children: [
                _buildSettingSummaryRow(
                  icon: effectiveIndoor ? Icons.home_rounded : Icons.park_rounded,
                  iconColor: effectiveIndoor ? const Color(0xFF0284C7) : const Color(0xFF16A34A),
                  title: 'Deployment Mode',
                  value: effectiveIndoor ? 'Indoor (Sheltered)' : 'Outdoor (Adaptive)',
                  isDark: isDark,
                ),
                const Divider(height: 14, thickness: 0.5),
                _buildSettingSummaryRow(
                  icon: isAuto ? Icons.smart_toy_rounded : Icons.touch_app_rounded,
                  iconColor: isAuto ? const Color(0xFF0D9488) : const Color(0xFFD97706),
                  title: 'Irrigation Control',
                  value: isAuto ? 'Autonomous (AUTO)' : 'Manual Decision',
                  isDark: isDark,
                ),
                const Divider(height: 14, thickness: 0.5),
                _buildSettingSummaryRow(
                  icon: Icons.notifications_active_rounded,
                  iconColor: dev.lowMoistureAlertEnabled ? const Color(0xFF16A34A) : Colors.grey,
                  title: 'Soil Moisture Alert',
                  value: !dev.lowMoistureAlertEnabled
                      ? 'Disabled'
                      : dev.dynamicMoistureAlertEnabled
                          ? 'Dynamic ($effectiveThreshold%)'
                          : 'Custom ($effectiveThreshold%)',
                  isDark: isDark,
                ),
                const Divider(height: 14, thickness: 0.5),
                _buildSettingSummaryRow(
                  icon: Icons.wb_sunny_rounded,
                  iconColor: dev.dailyWeatherNotificationEnabled ? const Color(0xFFF59E0B) : Colors.grey,
                  title: 'Daily Weather Briefing',
                  value: dev.dailyWeatherNotificationEnabled ? 'Enabled (9:00 AM)' : 'Disabled',
                  isDark: isDark,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Action Button to Open Dedicated Settings Screen
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _openSettingsScreen,
              icon: const Icon(Icons.settings_outlined, size: 17),
              label: const Text(
                'Configure Settings & Notifications',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingSummaryRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String value,
    required bool isDark,
  }) {
    return Row(
      children: [
        Icon(icon, size: 16, color: iconColor),
        const SizedBox(width: 8),
        Expanded(
          flex: 5,
          child: Text(
            title,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isDark ? kDarkTextPrimary : kTextPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: iconColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildDynamicSmartWateringCard(
    bool isDark,
    IotDevice dev,
    Plant? assignedPlant,
    int dynamicTarget,
  ) {
    final explanation = dev.getDynamicWateringExplanation(_weatherData, plant: assignedPlant);
    final bool isIndoor = assignedPlant?.isIndoor ?? dev.isIndoor;

    Color badgeColor;
    String badgeTitle;
    IconData badgeIcon;

    if (isIndoor) {
      badgeColor = const Color(0xFF0284C7);
      badgeTitle = 'Fixed Target: 65% (Indoor Sheltered)';
      badgeIcon = Icons.shield_outlined;
    } else if (_weatherData?.isRainGuardActive ?? false) {
      badgeColor = const Color(0xFF2563EB);
      badgeTitle = 'Rain Guard Active: Target 50%';
      badgeIcon = Icons.beach_access_rounded;
    } else if ((_weatherData?.temperature ?? 0) >= 32.0 || ((_weatherData?.relativeHumidity ?? 100) < 50)) {
      badgeColor = const Color(0xFFDC2626);
      badgeTitle = 'Heat Reserve Boost: Target 70%';
      badgeIcon = Icons.local_fire_department_rounded;
    } else if ((_weatherData?.relativeHumidity ?? 0) > 80 || ((_weatherData?.temperature ?? 30) < 24.0)) {
      badgeColor = const Color(0xFF0D9488);
      badgeTitle = 'Humid/Cool Relaxed: Target 60%';
      badgeIcon = Icons.cloud_outlined;
    } else {
      badgeColor = const Color(0xFF16A34A);
      badgeTitle = 'Optimal Outdoor Target: 65%';
      badgeIcon = Icons.wb_sunny_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.auto_awesome_rounded, color: badgeColor, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Smart Watering Intelligence',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                    Text(
                      isIndoor ? 'Sheltered mode (Constant target)' : 'Live microclimate adaptive target',
                      style: TextStyle(fontSize: 10.5, color: isDark ? kDarkTextSecondary : kTextSecondary),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(badgeIcon, size: 12, color: badgeColor),
                    const SizedBox(width: 4),
                    Text(
                      '$dynamicTarget%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: badgeColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Contextual Explanation Box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: badgeColor.withValues(alpha: 0.25)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(badgeIcon, size: 16, color: badgeColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        badgeTitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: badgeColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        explanation,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.grey.shade300 : Colors.blueGrey.shade900,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Action: Smart Hydrate Button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(
                'Smart Hydrate to Optimal ($dynamicTarget%)',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: badgeColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 1,
              ),
              onPressed: () => _startSmartHydrateWorkflow(assignedPlant),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // LOCKED STATE: NO PLANT SPECIMEN ASSIGNED
  // =========================================================================
  Widget _buildNoPlantAssignedLockedState(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: kPrimaryColor.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.yard_outlined,
              color: kPrimaryColor,
              size: 42,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'No Plant Specimen Assigned',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? kDarkTextPrimary : kTextPrimary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'This IoT Smart Probe is active, but soil moisture metrics, species-driven hydration spectrums, and dynamic weather alerts require an assigned plant from your garden.',
            style: TextStyle(
              fontSize: 13,
              color: isDark ? kDarkTextSecondary : kTextSecondary,
              height: 1.45,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          // Feature preview cards
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? kDarkSurfaceColor : kBackgroundColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
            ),
            child: Column(
              children: [
                _buildLockedFeatureRow(
                  icon: Icons.water_drop_outlined,
                  color: const Color(0xFF0284C7),
                  title: 'Species Moisture Spectrum',
                  subtitle: 'Customized wilting, thirsty, and optimal saturation ranges.',
                  isDark: isDark,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1),
                ),
                _buildLockedFeatureRow(
                  icon: Icons.beach_access_rounded,
                  color: const Color(0xFF2563EB),
                  title: 'Adaptive Weather & RainGuard',
                  subtitle: 'Dynamic watering adjustments based on live local rainfall.',
                  isDark: isDark,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1),
                ),
                _buildLockedFeatureRow(
                  icon: Icons.notifications_active_outlined,
                  color: const Color(0xFF16A34A),
                  title: 'Species Baseline Soil Alerts',
                  subtitle: 'Notifies you when soil drops below plant survival thresholds.',
                  isDark: isDark,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.add_link_rounded, size: 20),
              label: const Text(
                'Assign Plant to this Sensor',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 2,
              ),
              onPressed: _showPlantAssignmentModal,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '💡 You can configure probe hardware and Wi-Fi anytime from the Device & Wi-Fi tab.',
            style: TextStyle(
              fontSize: 11,
              color: isDark ? kDarkTextSecondary.withValues(alpha: 0.8) : kTextSecondary,
              fontStyle: FontStyle.italic,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildLockedFeatureRow({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required bool isDark,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: isDark ? kDarkTextPrimary : kTextPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? kDarkTextSecondary : kTextSecondary,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // PANEL 1: PLANT & HYDRATION CARE (PRIMARY & DEFAULT TAB)
  // =========================================================================
  Widget _buildPlantAndCarePanel() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dev = _effectiveDevice;
    final Plant? assignedPlant = _plantService.getPlantForDevice(dev.id);

    // If no plant is assigned to this probe, hide all care telemetry & spectrums
    if (assignedPlant == null) {
      return RefreshIndicator(
        color: kPrimaryColor,
        onRefresh: _manualRefresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(kDefaultPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildGraceHotspotBanner(isDark),
              _buildNoPlantAssignedLockedState(isDark),
            ],
          ),
        ),
      );
    }

    final statusColor = _getMoistureColor(_moisturePercent, assignedPlant);
    final statusLabel = _getMoistureStatusLabel(_moisturePercent, assignedPlant);
    final int tCrit = assignedPlant.criticalMinMoisture;
    final int tOptMin = assignedPlant.optimalMinMoisture;
    final int tOptMax = assignedPlant.optimalMaxMoisture;
    final int tMax = assignedPlant.overwaterMaxMoisture;
    final bool isOutdoor = !assignedPlant.isIndoor;
    final bool willRainToday = isOutdoor && (_weatherData?.isRainGuardActive ?? false);
    final int dynamicTarget = dev.calculateDynamicTargetMoisture(_weatherData, plant: assignedPlant);
    final int effectiveAlertThreshold = dev.dynamicMoistureAlertEnabled
        ? dev.calculateDynamicAlertThreshold(plant: assignedPlant, weatherData: _weatherData)
        : dev.lowMoistureThreshold;

    return RefreshIndicator(
      color: kPrimaryColor,
      onRefresh: _manualRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(kDefaultPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildGraceHotspotBanner(isDark),

            // ===============================================================
            // SUB-SECTION 1: HERO PRIORITY — VITAL TELEMETRY & ACTIONS
            // ===============================================================
            _buildSectionHeader(
              '1. VITAL TELEMETRY & CONTROLS',
              'Real-time soil hydration and immediate water actuation',
              Icons.water_drop_rounded,
              kPrimaryColor,
            ),
            _buildHeartbeatStatusBanner(isDark, dev),
            const SizedBox(height: 12),
            _buildHeroSoilMoistureCard(
              isDark: isDark,
              dev: dev,
              assignedPlant: assignedPlant,
              statusColor: statusColor,
              statusLabel: statusLabel,
              tCrit: tCrit,
              tOptMin: tOptMin,
              tOptMax: tOptMax,
              tMax: tMax,
              willRainToday: willRainToday,
              effectiveAlertThreshold: effectiveAlertThreshold,
            ),
            const SizedBox(height: 20),

            // ===============================================================
            // SUB-SECTION 2: CONTEXT PRIORITY — SPECIMEN & ENVIRONMENT
            // ===============================================================
            _buildSectionHeader(
              '2. SPECIMEN & SITE ENVIRONMENT',
              'Assigned botanical specimen, IoT location, and dynamic watering intelligence',
              Icons.eco_rounded,
              const Color(0xFF16A34A),
            ),
            _buildAssignedPlantSection(),
            const SizedBox(height: 12),
            _buildUnifiedLocationAndWeatherCard(isDark, dev, assignedPlant),
            const SizedBox(height: 12),
            _buildDynamicSmartWateringCard(isDark, dev, assignedPlant, dynamicTarget),
            const SizedBox(height: 20),

            // ===============================================================
            // SUB-SECTION 3: AUTOMATION RULES & SOIL NOTIFICATIONS
            // ===============================================================
            _buildSectionHeader(
              '3. AUTOMATION & ALERT RULES',
              'Threshold triggers, notification snooze, and anti-flooding cooldown',
              Icons.tune_rounded,
              const Color(0xFF0F766E),
            ),
            _buildSettingsAndAutomationsHubCard(isDark, dev, assignedPlant),
            const SizedBox(height: 20),

            // ===============================================================
            // SUB-SECTION 4: DIAGNOSTICS & TELEMETRY HISTORY
            // ===============================================================
            _buildSectionHeader(
              '4. SENSOR DIAGNOSTICS & HISTORY',
              'Raw ADC, battery estimate, polling interval, and 30-sample sparkline',
              Icons.analytics_outlined,
              Colors.blueGrey,
            ),
            _buildSensorDiagnosticsAccordion(statusColor),
            const SizedBox(height: 28),
          ],
        ),
      ),
    );
  }

  /// Collapsible Sensor History & Diagnostics at the bottom of Plant & Care tab
  Widget _buildSensorDiagnosticsAccordion(Color statusColor) {
    final isDark = context.isDarkMode;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: kPrimaryColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.analytics_outlined, color: kPrimaryColor, size: 20),
          ),
          title: Text(
            'Sensor History & Diagnostics',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: isDark ? kDarkTextPrimary : kTextPrimary,
            ),
          ),
          subtitle: Text(
            'Moisture history, raw ADC & polling controls',
            style: TextStyle(fontSize: 11, color: isDark ? kDarkTextSecondary : kTextSecondary),
          ),
          children: [
            Divider(height: 1, color: isDark ? kDarkBorderSubtle : kBorderSubtle),
            const SizedBox(height: 12),
            if (_moistureHistory.isNotEmpty) ...[
              Text(
                'Live Moisture History (30 samples)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: isDark ? kDarkTextPrimary : kTextPrimary,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 60,
                child: CustomPaint(
                  painter: _SparklinePainter(_moistureHistory, statusColor),
                  child: const SizedBox.expand(),
                ),
              ),
              const SizedBox(height: 14),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Raw Sensor ADC',
                  style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '$_rawAdc (Range: 1100–3100)',
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Auto-refresh Telemetry',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                      Text(
                        'Continuously poll probe every 4 seconds',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: isDark ? kDarkTextSecondary : kTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _isAutoPolling,
                  activeThumbColor: kPrimaryColor,
                  onChanged: (val) => setState(() => _isAutoPolling = val),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.receipt_long_rounded, size: 15),
                label: const Text('View Full Activity Logs Tab ➔', style: TextStyle(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kPrimaryColor,
                  side: BorderSide(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => _tabController.animateTo(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // PANEL 3: DEVICE ACTIVITY LOGS PANEL (FIRESTORE & LOCAL SYNC)
  // =========================================================================
  Widget _buildDeviceActivityLogsPanel() {
    return StreamBuilder<List<IotActivityLog>>(
      stream: _firestoreService.streamDeviceLogs(widget.device.id),
      builder: (context, snapshot) {
        final cloudLogs = snapshot.data ?? [];
        return ValueListenableBuilder<List<IotActivityLog>>(
          valueListenable: _service.activityLogsNotifier,
          builder: (context, localLogs, _) {
            final Set<String> seen = {};
            final List<IotActivityLog> merged = [];
            for (final log in [...cloudLogs, ...localLogs]) {
              final key = '${log.title}_${log.timestamp.millisecondsSinceEpoch ~/ 1000}';
              if (!seen.contains(key)) {
                seen.add(key);
                merged.add(log);
              }
            }
            merged.sort((a, b) => b.timestamp.compareTo(a.timestamp));

            final deviceLogs = merged.where((l) {
              if (l.deviceId == widget.device.id) return true;
              if (l.deviceId == 'SmartPlant-ESP32' && widget.device.id == _service.registeredDeviceId) return true;
              return merged.length <= 3;
            }).toList();

            if (deviceLogs.isEmpty) {
              return RefreshIndicator(
                color: kPrimaryColor,
                onRefresh: _manualRefresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Container(
                    height: MediaQuery.of(context).size.height * 0.5,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: kPrimaryColor.withValues(alpha: 0.08),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.receipt_long_rounded, size: 44, color: kPrimaryColor),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'No Logs for This Device Yet',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kTextPrimary),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Real-time sensing, auto-watering cycles, and push notifications for this IoT unit will appear here automatically as they occur. Pull down to refresh.',
                          style: TextStyle(fontSize: 12, color: kTextSecondary, height: 1.4),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return RefreshIndicator(
              color: kPrimaryColor,
              onRefresh: _manualRefresh,
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(kDefaultPadding),
                itemCount: deviceLogs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, idx) {
                final log = deviceLogs[idx];
                final timeStr = '${log.timestamp.hour.toString().padLeft(2, '0')}:${log.timestamp.minute.toString().padLeft(2, '0')}:${log.timestamp.second.toString().padLeft(2, '0')}';
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: kSurfaceColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kBorderSubtle),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: log.color.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(log.icon, size: 17, color: log.color),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    log.title,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: kTextPrimary),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(timeStr, style: const TextStyle(fontSize: 10, color: kTextSecondary)),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(log.detail, style: const TextStyle(fontSize: 11, color: kTextSecondary, height: 1.3)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: log.color.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    log.categoryLabel.toUpperCase(),
                                    style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: log.color, letterSpacing: 0.4),
                                  ),
                                ),
                                if (log.durationSeconds != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.25)),
                                    ),
                                    child: Text(
                                      '⏱️ ${log.durationSeconds}s duration',
                                      style: const TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
        );
      },
    );
  }

  // =========================================================================
  // ASSIGNED PLANT & SPECIMEN LINKING (STRICT 1-TO-1 MAPPING)
  // =========================================================================
  Widget _buildAssignedPlantSection() {
    final isDark = context.isDarkMode;
    final Plant? assignedPlant = _plantService.getPlantForDevice(widget.device.id);

    if (assignedPlant == null) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: isDark ? kDarkCardColor : kSurfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isDark ? kDarkSurfaceColor : Colors.grey.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.yard_outlined, color: isDark ? kDarkTextSecondary : Colors.grey, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Assigned Specimen',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'No plant linked to this probe',
                        style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDark ? kDarkSurfaceColor : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Unassigned',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: isDark ? kDarkTextSecondary : Colors.grey,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Link this IoT sensor to a specimen in your garden to track live hydration telemetry and automate watering routines.',
              style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary, height: 1.4),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.add_link_rounded, size: 18),
                label: const Text('Assign Plant to this Sensor'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _showPlantAssignmentModal,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kPrimaryColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: kPrimaryColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.eco_rounded, color: kPrimaryColor, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Assigned Specimen',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _togglePlantEnvironment(assignedPlant),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: assignedPlant.isIndoor
                        ? const Color(0xFF1E3A8A).withValues(alpha: isDark ? 0.35 : 0.12)
                        : const Color(0xFF14532D).withValues(alpha: isDark ? 0.35 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: assignedPlant.isIndoor ? const Color(0xFF3B82F6) : const Color(0xFF22C55E),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        assignedPlant.isIndoor ? Icons.home_rounded : Icons.park_rounded,
                        size: 13,
                        color: assignedPlant.isIndoor ? const Color(0xFF3B82F6) : const Color(0xFF22C55E),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        assignedPlant.isIndoor ? 'Indoor' : 'Outdoor',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: assignedPlant.isIndoor
                              ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8))
                              : (isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.swap_horiz_rounded,
                        size: 12,
                        color: assignedPlant.isIndoor ? const Color(0xFF3B82F6) : const Color(0xFF22C55E),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _buildPlantThumbnail(assignedPlant.imageUrl, size: 54),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      assignedPlant.name,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      assignedPlant.species,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? kDarkTextSecondary : kTextSecondary,
                        fontStyle: FontStyle.italic,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? kDarkSurfaceColor : kBackgroundColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Target Optimal Hydration: ',
                      style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
                    ),
                    Text(
                      '${assignedPlant.optimalMinMoisture}% - ${assignedPlant.optimalMaxMoisture}%',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kPrimaryColor),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Critical Wilting / Overwater: ',
                      style: TextStyle(fontSize: 11, color: isDark ? kDarkTextSecondary : kTextSecondary),
                    ),
                    Text(
                      '<${assignedPlant.criticalMinMoisture}% | >${assignedPlant.overwaterMaxMoisture}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.amber.shade300 : const Color(0xFFD97706),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  assignedPlant.isIndoor
                      ? '🏠 Indoor: Sheltered from rain. RainGuard bypassed.'
                      : '🌿 Outdoor: RainGuard active. Automatically holds watering if rain is forecast today.',
                  style: TextStyle(fontSize: 11, color: isDark ? kDarkTextSecondary : kTextSecondary, fontStyle: FontStyle.italic),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                  label: const Text('Change'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kPrimaryColor,
                    side: const BorderSide(color: kPrimaryColor),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _showPlantAssignmentModal,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit Plant'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.teal,
                    side: const BorderSide(color: Colors.teal),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () async {
                    final updated = await Navigator.push<Plant>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => EditPlantScreen(plant: assignedPlant),
                      ),
                    );
                    if (updated != null && mounted) {
                      _plantService.updatePlant(updated);
                      setState(() {});
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.link_off_rounded, size: 16, color: kStatusDanger),
                  label: const Text('Unlink', style: TextStyle(color: kStatusDanger)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: kStatusDanger.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => _confirmUnlinkPlant(assignedPlant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showPlantAssignmentModal() {
    final isDark = context.isDarkMode;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final plants = _plantService.myPlants;
        final currentAssignedPlant = _plantService.getPlantForDevice(widget.device.id);

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.75,
          ),
          decoration: BoxDecoration(
            color: isDark ? kDarkSurfaceColor : kSurfaceColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? kDarkBorderSubtle : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: kPrimaryColor.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.link_rounded, color: kPrimaryColor, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Assign Specimen to Probe',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: isDark ? kDarkTextPrimary : kTextPrimary,
                            ),
                          ),
                          Text(
                            'Probe: ${widget.device.name} (Strict 1-to-1 link)',
                            style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close, size: 20, color: isDark ? kDarkTextPrimary : null),
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: isDark ? kDarkBorderSubtle : null),
              if (plants.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    'No plants found in your garden. Add a plant from the Garden tab first!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: isDark ? kDarkTextSecondary : kTextSecondary),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    itemCount: plants.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, idx) {
                      final plant = plants[idx];
                      final isCurrent = plant.id == currentAssignedPlant?.id;
                      final isAssignedToOther = plant.iotDeviceId != null &&
                          plant.iotDeviceId!.isNotEmpty &&
                          plant.iotDeviceId != widget.device.id;

                      return Container(
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? kPrimaryColor.withValues(alpha: 0.08)
                              : (isDark ? kDarkCardColor : kBackgroundColor),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isCurrent
                                ? kPrimaryColor
                                : (isAssignedToOther
                                    ? Colors.orange.shade300
                                    : (isDark ? kDarkBorderSubtle : kBorderSubtle)),
                            width: isCurrent ? 1.5 : 1.0,
                          ),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: _buildPlantThumbnail(plant.imageUrl, size: 44),
                          ),
                          title: Text(
                            plant.name,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: isDark ? kDarkTextPrimary : kTextPrimary,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                plant.species,
                                style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
                              ),
                              const SizedBox(height: 2),
                              if (isCurrent)
                                const Text(
                                  '✓ Currently assigned to this probe',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: kPrimaryColor),
                                )
                              else if (isAssignedToOther)
                                Text(
                                  '⚠️ Linked to probe: ${plant.iotDeviceId}',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFC2410C)),
                                )
                              else
                                const Text(
                                  'Ready to pair (Available)',
                                  style: TextStyle(fontSize: 11, color: Colors.green),
                                ),
                            ],
                          ),
                          trailing: isCurrent
                              ? const Icon(Icons.check_circle, color: kPrimaryColor)
                              : const Icon(Icons.chevron_right, color: Colors.grey),
                          onTap: () async {
                            Navigator.pop(sheetContext);
                            if (isCurrent) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('${plant.name} is already assigned to this probe.')),
                              );
                              return;
                            }

                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (dlgContext) => AlertDialog(
                                title: Text(isAssignedToOther ? 'Reassign Probe?' : 'Assign Specimen?'),
                                content: Text(
                                  isAssignedToOther
                                      ? '${plant.name} is currently monitored by probe "${plant.iotDeviceId}". '
                                        'Reassigning it will transfer monitoring to "${widget.device.name}", '
                                        'clear previous logs, and reset watering configuration to defaults for this specimen. Proceed?'
                                      : 'Assigning "${plant.name}" will clear all past logs related to the previous specimen and reset watering configuration to defaults. Proceed?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(dlgContext, false),
                                    child: const Text('Cancel'),
                                  ),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(backgroundColor: kPrimaryColor),
                                    onPressed: () => Navigator.pop(dlgContext, true),
                                    child: const Text('Assign & Reset Logs', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            );
                            if (confirm != true) return;

                            _plantService.assignDeviceToPlant(
                              plantId: plant.id,
                              deviceId: widget.device.id,
                            );
                            await _firestoreService.linkPlant(
                              widget.device.id,
                              plantId: plant.id,
                              plantName: plant.name,
                              plantImage: plant.imageUrl,
                              optimalMinMoisture: plant.optimalMinMoisture,
                              optimalMaxMoisture: plant.optimalMaxMoisture,
                            );
                            _service.clearActivityLogs();

                            if (mounted) {
                              setState(() {
                                _mode = 'MANUAL';
                                widget.device.autoWaterEnabled = false;
                                widget.device.linkedPlantId = plant.id;
                                widget.device.linkedPlantName = plant.name;
                              });
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('🌿 Successfully assigned ${plant.name}! Logs and settings reset to defaults.'),
                                  backgroundColor: kPrimaryColor,
                                ),
                              );
                            }
                          },
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _confirmUnlinkPlant(Plant plant) {
    showDialog(
      context: context,
      builder: (dlgContext) => AlertDialog(
        title: const Text('Unlink Specimen?'),
        content: Text(
          'Unlinking "${plant.name}" from ${widget.device.name} will clear all past logs related to this specimen and reset watering configurations to defaults. Proceed?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kStatusDanger),
            onPressed: () async {
              Navigator.pop(dlgContext);
              _plantService.unassignDevice(widget.device.id);
              await _firestoreService.unlinkPlant(widget.device.id);
              _service.clearActivityLogs();
              if (mounted) {
                setState(() {
                  _mode = 'MANUAL';
                  widget.device.autoWaterEnabled = false;
                  widget.device.linkedPlantId = null;
                  widget.device.linkedPlantName = null;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Unlinked ${plant.name}. Previous logs cleared and reset to defaults.'),
                    backgroundColor: Colors.black87,
                  ),
                );
              }
            },
            child: const Text('Unlink & Reset', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildPlantThumbnail(String imageUrl, {double size = 44}) {
    if (imageUrl.startsWith('http')) {
      return Image.network(
        imageUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _plantPlaceholder(size),
      );
    } else if (imageUrl.startsWith('assets/')) {
      return Image.asset(
        imageUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _plantPlaceholder(size),
      );
    } else {
      final file = File(imageUrl);
      if (file.existsSync()) {
        return Image.file(
          file,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _plantPlaceholder(size),
        );
      }
      return _plantPlaceholder(size);
    }
  }

  Widget _plantPlaceholder(double size) {
    return Container(
      width: size,
      height: size,
      color: kPrimaryColor.withValues(alpha: 0.1),
      child: Icon(Icons.eco_rounded, color: kPrimaryColor, size: size * 0.5),
    );
  }

  Future<void> _openMoistureThresholdCustomizer(IotDevice dev, Plant assignedPlant) async {
    await showMoistureThresholdCustomizerSheet(
      context,
      plantName: assignedPlant.name,
      initialPoint1: assignedPlant.criticalMinMoisture,
      initialPoint2: assignedPlant.optimalMinMoisture,
      initialPoint3: assignedPlant.overwaterMaxMoisture,
      onConfirm: (config) async {
        final bool isDef = config.isDefault;
        final Plant updatedPlant = isDef
            ? assignedPlant.copyWith(clearCustomMoisture: true)
            : assignedPlant.copyWith(
                customCriticalMinMoisture: config.point1,
                customOptimalMinMoisture: config.point2,
                customOptimalMaxMoisture: config.optimalMax,
                customOverwaterMaxMoisture: config.point3,
              );

        _plantService.updatePlant(updatedPlant);

        setState(() {
          _liveDevice = dev.copyWith(
            clearCustomMoisture: isDef,
            customCriticalMinMoisture: isDef ? null : config.point1,
            customOptimalMinMoisture: isDef ? null : config.point2,
            customOptimalMaxMoisture: isDef ? null : config.optimalMax,
            customOverwaterMaxMoisture: isDef ? null : config.point3,
            lowMoistureThreshold: config.point2,
            highMoistureThreshold: config.optimalMax,
          );
        });

        try {
          await _firestoreService.updateCustomMoistureLevels(
            dev.id,
            criticalMinMoisture: config.point1,
            optimalMinMoisture: config.point2,
            optimalMaxMoisture: config.optimalMax,
            overwaterMaxMoisture: config.point3,
            resetToDefault: isDef,
          );
        } catch (_) {}

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isDef
                    ? 'Soil moisture levels restored to defaults (0-9%, 10-24%, 25-79%, 80-100%).'
                    : 'Custom moisture levels saved: Wilting ${config.wiltingRangeLabel}, Thirsty ${config.thirstyRangeLabel}, Optimal ${config.optimalRangeLabel}, Overwater ${config.overwaterRangeLabel}.',
              ),
              backgroundColor: kPrimaryColor,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      },
    );
  }

  // Helpers calibrated with 4-tier moisture spectrum (supports custom user overrides)
  Color _getMoistureColor(int moisture, [Plant? plant]) {
    final p = plant ?? _plantService.getPlantForDevice(widget.device.id);
    final int tCrit = p?.criticalMinMoisture ?? _effectiveDevice.customCriticalMinMoisture ?? 10;
    final int tOptMin = p?.optimalMinMoisture ?? _effectiveDevice.customOptimalMinMoisture ?? 25;
    final int tMax = p?.overwaterMaxMoisture ?? _effectiveDevice.customOverwaterMaxMoisture ?? 80;

    if (moisture < tCrit) return const Color(0xFFDC2626); // Wilting - Red
    if (moisture < tOptMin) return const Color(0xFFD97706); // Thirsty - Amber
    if (moisture < tMax) return kStatusSuccess; // Optimal - Green
    return const Color(0xFFB91C1C); // Overwater - Deep Red
  }

  String _getMoistureStatusLabel(int moisture, [Plant? plant]) {
    final p = plant ?? _plantService.getPlantForDevice(widget.device.id);
    final int tCrit = p?.criticalMinMoisture ?? _effectiveDevice.customCriticalMinMoisture ?? 10;
    final int tOptMin = p?.optimalMinMoisture ?? _effectiveDevice.customOptimalMinMoisture ?? 25;
    final int tMax = p?.overwaterMaxMoisture ?? _effectiveDevice.customOverwaterMaxMoisture ?? 80;
    final isRainExpected = (p == null || p.isOutdoor) && ((_weatherData?.willRainToday ?? false) || (_weatherData?.isRainGuardActive ?? false));

    if (moisture < tCrit) return 'Wilting ⚠️';
    if (moisture < tOptMin) {
      return isRainExpected ? 'Thirsty (Rain Expected Soon)' : 'Thirsty (Due for Water)';
    }
    if (moisture < tMax) return 'Optimal Hydration';
    return '⚠️ Overwatered';
  }
}

class _SparklinePainter extends CustomPainter {
  final List<int> values;
  final Color color;

  _SparklinePainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    final double stepX = size.width / (values.length - 1);

    for (int i = 0; i < values.length; i++) {
      final double normalizedY = 1.0 - (values[i] / 100.0).clamp(0.0, 1.0);
      final double x = i * stepX;
      final double y = normalizedY * (size.height - 8) + 4;

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return oldDelegate.values.length != values.length ||
        (values.isNotEmpty && oldDelegate.values.isNotEmpty && oldDelegate.values.last != values.last);
  }
}

// ===========================================================================
// SMART HYDRATE TO OPTIMAL MODAL (PULSE-AND-SOAK CLOSED LOOP WORKFLOW)
// ===========================================================================
class SmartHydrateModal extends StatefulWidget {
  final IotDevice device;
  final Plant? plant;
  final WeatherData? weatherData;
  final int currentMoisture;
  final IotFirestoreService firestoreService;
  final ValueChanged<int> onMoistureUpdated;

  const SmartHydrateModal({
    super.key,
    required this.device,
    required this.plant,
    this.weatherData,
    required this.currentMoisture,
    required this.firestoreService,
    required this.onMoistureUpdated,
  });

  @override
  State<SmartHydrateModal> createState() => _SmartHydrateModalState();
}

class _SmartHydrateModalState extends State<SmartHydrateModal> {
  late int _moisture;
  late int _targetMoisture;
  late int _optMinMoisture;
  late int _critMinMoisture;
  late int _overwaterMax;

  int _cycle = 0;
  bool _isRunning = false;
  String _phase = 'idle'; // 'idle', 'already_optimal', 'hydrating', 'completed', 'aborted'
  Timer? _monitorTimer;
  DateTime? _hydrationStartTime;
  String _statusMessage = '';

  @override
  void initState() {
    super.initState();
    _moisture = widget.currentMoisture;
    _optMinMoisture = widget.plant?.optimalMinMoisture ?? widget.device.customOptimalMinMoisture ?? 25;
    _critMinMoisture = widget.plant?.criticalMinMoisture ?? widget.device.customCriticalMinMoisture ?? 10;
    _overwaterMax = widget.plant?.overwaterMaxMoisture ?? widget.device.customOverwaterMaxMoisture ?? 80;
    final int optMax = widget.plant?.optimalMaxMoisture ?? (_overwaterMax - 1);
    _targetMoisture = widget.device.calculateDynamicTargetMoisture(widget.weatherData, plant: widget.plant);
    if (_targetMoisture > optMax) {
      _targetMoisture = ((_optMinMoisture + optMax) ~/ 2).clamp(_optMinMoisture, optMax);
    }

    final explanation = widget.device.getDynamicWateringExplanation(widget.weatherData, plant: widget.plant);

    if (_moisture >= _targetMoisture) {
      _phase = 'already_optimal';
      _statusMessage =
          'Soil moisture is currently at $_moisture%, which satisfies or exceeds the dynamic target ($_targetMoisture%).\n\n$explanation';
    } else {
      _statusMessage =
          'Soil moisture is at $_moisture% (Dynamic target: $_targetMoisture% min).\n\n$explanation\n\nWater will be applied using the power-safe Pulse-and-Soak protocol: 3-second gentle pulses followed by 10-second soak intervals until reaching at least $_targetMoisture%.';
    }
  }

  @override
  void dispose() {
    _monitorTimer?.cancel();
    if (_isRunning) {
      widget.firestoreService.clearPendingCommand(widget.device.id);
    }
    super.dispose();
  }

  Future<void> _startHydration() async {
    _hydrationStartTime = DateTime.now();
    setState(() {
      _isRunning = true;
      _cycle = 1;
      _phase = 'hydrating';
      _statusMessage =
          'Command sent! ESP32 has turned off Wi-Fi to preserve the 5V rail and is running pulse-and-soak cycles locally at the edge. Awaiting cloud telemetry sync...';
    });

    try {
      final int target = _targetMoisture >= 70 ? _targetMoisture : 70;
      await widget.firestoreService.triggerSmartHydrate(
        widget.device.id,
        targetMoisture: target,
        maxCycles: 5,
        burstSeconds: 3,
      );
    } catch (e) {
      debugPrint('Smart hydrate trigger error: $e');
    }

    _monitorTimer?.cancel();
    int secondsElapsed = 0;
    _monitorTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      secondsElapsed += 3;

      if (_isRunning && _phase == 'hydrating') {
        setState(() {
          _statusMessage =
              'Edge watering in progress (${secondsElapsed}s elapsed)... ESP32 is running power-safe pulse & soak cycles until reaching $_targetMoisture% min.';
        });
      }

      try {
        final updatedDev = await widget.firestoreService.getDevice(widget.device.id);
        if (updatedDev != null) {
          final newM = updatedDev.moisturePercentInt;
          final lastWatered = updatedDev.lastWateredAt;
          final isPendingCleared = updatedDev.pendingCommand == null || updatedDev.pendingCommand!['executed'] == true;

          final isNewlyWatered = lastWatered != null &&
              _hydrationStartTime != null &&
              lastWatered.isAfter(_hydrationStartTime!.subtract(const Duration(seconds: 5)));

          if ((isNewlyWatered && isPendingCleared) || newM >= _targetMoisture || secondsElapsed >= 75) {
            timer.cancel();
            setState(() {
              _moisture = newM;
            });
            widget.onMoistureUpdated(newM);

            if (newM >= _targetMoisture) {
              _finalizeHydration(
                summary: '🎉 Target reached! Soil moisture is now at $newM% (Optimal target: $_targetMoisture% satisfied).',
              );
            } else if (newM > widget.currentMoisture) {
              _finalizeHydration(
                summary: '✅ Watering cycle completed. Soil moisture increased from ${widget.currentMoisture}% to $newM%.',
              );
            } else {
              _finalizeHydration(
                summary: 'Watering cycle finished. Current soil moisture is at $newM%.',
              );
            }
          }
        }
      } catch (e) {
        debugPrint('Monitoring telemetry check error: $e');
      }
    });
  }

  void _finalizeHydration({required String summary}) {
    _monitorTimer?.cancel();
    widget.firestoreService.clearPendingCommand(widget.device.id);
    setState(() {
      _isRunning = false;
      _phase = 'completed';
      _statusMessage = summary;
    });

    if (widget.plant != null) {
      CareLogService().logWatering(
        plantId: widget.plant!.id,
        plantName: widget.plant!.name,
        species: widget.plant!.species,
        imageUrl: widget.plant!.imageUrl,
        amountMl: _cycle * 75,
        careMode: 'Smart Hydrate to Optimal (Pulse-and-Soak)',
        moistureBefore: widget.currentMoisture,
        moistureAfter: _moisture,
        notes: summary,
      );

      final updatedPlant = widget.plant!.copyWith(lastWatered: DateTime.now());
      PlantService().updatePlant(updatedPlant);
    }
  }

  void _abortHydration() {
    _monitorTimer?.cancel();
    widget.firestoreService.clearPendingCommand(widget.device.id);
    setState(() {
      _isRunning = false;
      _phase = 'aborted';
      _statusMessage = 'Hydration stopped by user. Current moisture is $_moisture%.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final plantName = widget.plant?.name ?? widget.device.name;
    final species = widget.plant?.species ?? 'Botanical Specimen';
    final bool isIndoor = widget.plant?.isIndoor ?? widget.device.isIndoor;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 20,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: kPrimaryColor.withValues(alpha: 0.12),
                  child: const Icon(Icons.auto_awesome_rounded, color: kPrimaryColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Smart Hydrate to Optimal',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '$plantName • $species',
                        style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    _monitorTimer?.cancel();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Dynamic Target & Environment Intelligence Badge
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isIndoor
                    ? (isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.3) : const Color(0xFFEFF6FF))
                    : (isDark ? const Color(0xFF064E3B).withValues(alpha: 0.3) : const Color(0xFFF0FDF4)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isIndoor
                      ? const Color(0xFF3B82F6).withValues(alpha: 0.4)
                      : const Color(0xFF10B981).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isIndoor ? Icons.home_rounded : Icons.park_rounded,
                    size: 16,
                    color: isIndoor ? const Color(0xFF2563EB) : const Color(0xFF059669),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isIndoor
                          ? 'Sheltered Indoor Specimen • Target: $_targetMoisture% Minimum'
                          : 'Outdoor Specimen • Target: $_targetMoisture% Weather-Adaptive',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isIndoor
                            ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8))
                            : (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Moisture Comparison & Range Gauge
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? kDarkSurfaceColor : kBackgroundColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Column(
                        children: [
                          const Text('Current Moisture', style: TextStyle(fontSize: 11, color: Colors.grey)),
                          const SizedBox(height: 4),
                          Text(
                            '$_moisture%',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                              color: _moisture >= _targetMoisture
                                  ? const Color(0xFF16A34A)
                                  : (_moisture < _critMinMoisture ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
                            ),
                          ),
                        ],
                      ),
                      Container(width: 1, height: 36, color: Colors.grey.shade300),
                      Column(
                        children: [
                          const Text('Target Hydration', style: TextStyle(fontSize: 11, color: Colors.grey)),
                          const SizedBox(height: 4),
                          Text(
                            '$_targetMoisture%',
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                              color: kPrimaryColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Dual Progress Bar showing Target Marker
                  Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: (_moisture / 100.0).clamp(0.0, 1.0),
                          minHeight: 12,
                          backgroundColor: Colors.grey.shade300,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _moisture >= _targetMoisture ? const Color(0xFF16A34A) : kPrimaryColor,
                          ),
                        ),
                      ),
                      // Target Line Marker
                      Positioned(
                        left: (_targetMoisture / 100.0) * (MediaQuery.of(context).size.width - 72),
                        child: Container(
                          width: 2,
                          height: 18,
                          color: Colors.black87,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Critical Wilting: <$_critMinMoisture%',
                        style: const TextStyle(fontSize: 10, color: Color(0xFFDC2626)),
                      ),
                      Text(
                        'Target: $_optMinMoisture% - $_targetMoisture%',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF16A34A)),
                      ),
                      Text(
                        'Max: >$_overwaterMax%',
                        style: const TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Live Phase Box
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _phase == 'completed' || _phase == 'already_optimal'
                    ? const Color(0xFFF0FDF4)
                    : (_phase == 'soaking' ? const Color(0xFFEFF6FF) : (isDark ? kDarkSurfaceColor : kBackgroundColor)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _phase == 'completed' || _phase == 'already_optimal'
                      ? const Color(0xFFBBF7D0)
                      : (_phase == 'soaking' ? const Color(0xFFBFDBFE) : (isDark ? kDarkBorderSubtle : kBorderSubtle)),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_phase == 'pulsing' || _phase == 'hydrating' || _phase == 'soaking')
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: kPrimaryColor),
                    )
                  else if (_phase == 'completed' || _phase == 'already_optimal')
                    const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 24)
                  else
                    const Icon(Icons.info_outline_rounded, color: kPrimaryColor, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _phase == 'hydrating' || _phase == 'pulsing'
                              ? 'Power-Safe Edge Hydration Active'
                              : (_phase == 'soaking'
                                  ? 'Pulse-and-Soak Absorption'
                                  : (_phase == 'completed'
                                      ? 'Hydration Complete'
                                      : (_phase == 'already_optimal' ? 'Healthy Hydration' : 'Pulse-and-Soak Protocol'))),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: _phase == 'completed' || _phase == 'already_optimal'
                                ? const Color(0xFF15803D)
                                : (_phase == 'hydrating' || _phase == 'pulsing'
                                    ? kPrimaryColor
                                    : (_phase == 'soaking' ? const Color(0xFF1D4ED8) : (isDark ? kDarkTextPrimary : kTextPrimary))),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _statusMessage,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? kDarkTextSecondary : kTextSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Bottom Action Button
            if (_isRunning)
              ElevatedButton.icon(
                icon: const Icon(Icons.stop_rounded, size: 18),
                label: const Text('Stop Hydration', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kStatusDanger,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _abortHydration,
              )
            else if (_phase == 'completed' || _phase == 'already_optimal')
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.water_drop_outlined, size: 16),
                      label: const Text('Force Pulse (3s)'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kPrimaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        await widget.firestoreService.triggerManualPulse(widget.device.id, durationSeconds: 3);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('💧 Quick 3s water pulse dispatched.')),
                          );
                          Navigator.pop(context);
                        }
                      },
                    ),
                  ),
                ],
              )
            else
              ElevatedButton.icon(
                icon: const Icon(Icons.water_drop_rounded, size: 18),
                label: Text(
                  'Begin Smart Hydration ($_moisture% → $_targetMoisture%)',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _startHydration,
              ),
          ],
        ),
      ),
    );
  }
}
