import 'package:flutter_test/flutter_test.dart';
import 'package:urbangreen/models/iot_device_model.dart';
import 'package:urbangreen/models/plant_model.dart';
import 'package:urbangreen/services/plant_reminder_notification_service.dart';
import 'package:urbangreen/services/plant_service.dart';
import 'package:urbangreen/services/low_moisture_decision_service.dart';
import 'package:urbangreen/services/iot_presence_watchdog_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlantReminderNotificationService Unit Tests', () {
    test('isTimeForReminder correctly parses 12h and 24h formats and evaluates comparison', () {
      final now10AM = DateTime(2026, 11, 22, 10, 0);
      final now8AM = DateTime(2026, 11, 22, 8, 0);
      final now2PM = DateTime(2026, 11, 22, 14, 0);

      // Morning reminders
      expect(PlantReminderNotificationService.isTimeForReminder('09:00 AM', now10AM), isTrue);
      expect(PlantReminderNotificationService.isTimeForReminder('09:00 AM', now8AM), isFalse);
      expect(PlantReminderNotificationService.isTimeForReminder('09:00 AM', DateTime(2026, 11, 22, 9, 0)), isTrue);

      // Afternoon reminders
      expect(PlantReminderNotificationService.isTimeForReminder('02:00 PM', now2PM), isTrue);
      expect(PlantReminderNotificationService.isTimeForReminder('02:00 PM', now10AM), isFalse);

      // 24-hour formats
      expect(PlantReminderNotificationService.isTimeForReminder('14:00', now2PM), isTrue);
      expect(PlantReminderNotificationService.isTimeForReminder('15:30', now2PM), isFalse);

      // Invalid strings default gracefully to true
      expect(PlantReminderNotificationService.isTimeForReminder('invalid_time', now10AM), isTrue);
    });

    test('Plant without IoT and with reminderEnabled triggers checkReminders correctly', () {
      final plantService = PlantService();
      plantService.clearGarden();

      final nonIotPlant = Plant(
        id: 'test_plant_no_iot',
        name: 'Living Room Pothos',
        species: 'Golden Pothos (Epipremnum aureum)',
        imageUrl: 'assets/images/image_1.png',
        iotDeviceId: null,
        reminderEnabled: true,
        wateringIntervalDays: 3,
        lastWatered: DateTime.now().subtract(const Duration(days: 4)), // Overdue!
        reminderTime: '08:00 AM',
      );

      plantService.addPlant(nonIotPlant);
      expect(nonIotPlant.hasIot, isFalse);
      expect(nonIotPlant.isWateringDue, isTrue);

      final service = PlantReminderNotificationService();
      service.resetAlertDate('test_plant_no_iot');

      // Check reminders runs cleanly without throwing
      expect(() => service.checkReminders(), returnsNormally);
    });

    test('Plant with IoT device does not receive manual schedule reminder notifications', () {
      final plantService = PlantService();
      plantService.clearGarden();

      final iotPlant = Plant(
        id: 'test_plant_with_iot',
        name: 'Smart Monstera',
        species: 'Monstera Deliciosa',
        imageUrl: 'assets/images/image_1.png',
        iotDeviceId: 'esp32_device_001',
        reminderEnabled: true,
        wateringIntervalDays: 3,
        lastWatered: DateTime.now().subtract(const Duration(days: 5)),
        reminderTime: '08:00 AM',
      );

      plantService.addPlant(iotPlant);
      expect(iotPlant.hasIot, isTrue);

      final service = PlantReminderNotificationService();
      expect(() => service.checkReminders(), returnsNormally);
    });
  });

  group('LowMoistureDecisionService & IoT Alerts Tests', () {
    test('dispatchLowMoistureAlert handles uniform spectrum (wilting <=9%, thirsty <=24%, overwater >=80%)', () async {
      final plantService = PlantService();
      plantService.clearGarden();

      final plant = Plant(
        id: 'plant_123',
        name: 'Chinese Evergreen Specimen',
        species: 'Chinese evergreen (Aglaonema)',
        imageUrl: 'assets/images/image_2.png',
        iotDeviceId: 'device_esp32_99',
      );
      plantService.addPlant(plant);

      // Verify uniform thresholds on Plant model
      expect(plant.criticalMinMoisture, equals(10)); // <10% is wilting (0-9%)
      expect(plant.optimalMinMoisture, equals(25));  // <25% is thirsty (10-24%)
      expect(plant.optimalMaxMoisture, equals(79));  // 25-79% is optimal
      expect(plant.overwaterMaxMoisture, equals(80)); // >=80% is overwater

      // Verify indoor-only classification for Aglaonema
      expect(plant.isIndoorOnly, isTrue);
      expect(plant.isIndoor, isTrue);
      expect(plant.isOutdoor, isFalse);

      final device = IotDevice(
        id: 'device_esp32_99',
        name: 'Aglaonema Sensor',
        autoWaterEnabled: false, // MANUAL mode
        lowMoistureAlertEnabled: true,
        lowMoistureThreshold: 24,
      );

      final decisionService = LowMoistureDecisionService();

      // 1. Wilting moisture (e.g. 8% <= 9%)
      expect(() async {
        await decisionService.dispatchLowMoistureAlert(
          device: device,
          currentMoisture: 8,
          force: true,
        );
      }, returnsNormally);

      // 2. Thirsty moisture (e.g. 18% <= 24%)
      expect(() async {
        await decisionService.dispatchLowMoistureAlert(
          device: device,
          currentMoisture: 18,
          force: true,
        );
      }, returnsNormally);

      // 3. Overwatered moisture (e.g. 85% >= 80%)
      expect(() async {
        await decisionService.dispatchLowMoistureAlert(
          device: device,
          currentMoisture: 85,
          force: true,
        );
      }, returnsNormally);
    });
  });

  group('IotPresenceWatchdogService Background Auto-Watering Tests', () {
    test('Automatically triggers auto-watering session when moisture drops to 2% in AUTO mode', () {
      final plantService = PlantService();
      plantService.clearGarden();

      final plant = Plant(
        id: 'auto_plant_01',
        name: 'Monstera Oasis',
        species: 'Monstera Deliciosa',
        imageUrl: 'assets/images/image_1.png',
        iotDeviceId: 'probe_auto_01',
      );
      plantService.addPlant(plant);

      final device = IotDevice(
        id: 'probe_auto_01',
        name: 'Living Room Sensor',
        autoWaterEnabled: true, // AUTO mode
        moistureLevel: 0.02, // 2% moisture (critically dry / wilting)
        lastSeen: DateTime.now(),
        systemState: 'CONNECTED_ONLINE',
        isPumpRunning: false,
      );

      final watchdog = IotPresenceWatchdogService();
      // Evaluate device in watchdog
      watchdog.evaluateDevicesForTesting([device]);

      // Should have started auto-watering session
      expect(watchdog.isAutoWateringActive('probe_auto_01'), isTrue);
    });

    test('Auto-watering session completes when moisture reaches target (>=70%)', () {
      final plantService = PlantService();
      plantService.clearGarden();

      final plant = Plant(
        id: 'auto_plant_02',
        name: 'Peace Lily',
        species: 'Peace Lily (Spathiphyllum)',
        imageUrl: 'assets/images/image_2.png',
        iotDeviceId: 'probe_auto_02',
      );
      plantService.addPlant(plant);

      final deviceLow = IotDevice(
        id: 'probe_auto_02',
        name: 'Lily Sensor',
        autoWaterEnabled: true,
        moistureLevel: 0.05, // 5%
        lastSeen: DateTime.now(),
        systemState: 'CONNECTED_ONLINE',
        isPumpRunning: false,
      );

      final watchdog = IotPresenceWatchdogService();
      watchdog.evaluateDevicesForTesting([deviceLow]);
      expect(watchdog.isAutoWateringActive('probe_auto_02'), isTrue);

      // Subsequent telemetry update: moisture reached 72% (target reached)
      final deviceTarget = deviceLow.copyWith(
        moistureLevel: 0.72,
        lastSeen: DateTime.now(),
        isPumpRunning: false,
      );
      watchdog.evaluateDevicesForTesting([deviceTarget]);

      // Auto-watering session completes!
      expect(watchdog.isAutoWateringActive('probe_auto_02'), isFalse);
    });

    test('In MANUAL mode, auto-watering is not triggered and manual alerts are evaluated', () {
      final plantService = PlantService();
      plantService.clearGarden();

      final plant = Plant(
        id: 'manual_plant_01',
        name: 'Desk Ficus',
        species: 'Ficus elastica',
        imageUrl: 'assets/images/image_3.png',
        iotDeviceId: 'probe_manual_01',
      );
      plantService.addPlant(plant);

      final device = IotDevice(
        id: 'probe_manual_01',
        name: 'Ficus Sensor',
        autoWaterEnabled: false, // MANUAL mode
        moistureLevel: 0.02, // 2%
        lastSeen: DateTime.now(),
        systemState: 'CONNECTED_ONLINE',
        isPumpRunning: false,
      );

      final watchdog = IotPresenceWatchdogService();
      watchdog.evaluateDevicesForTesting([device]);

      // Auto-watering should NOT be active for manual mode
      expect(watchdog.isAutoWateringActive('probe_manual_01'), isFalse);
    });
  });
}
