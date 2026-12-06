import 'package:flutter_test/flutter_test.dart';
import 'package:urbangreen/models/cart_item_model.dart';
import 'package:urbangreen/models/order_model.dart';
import 'package:urbangreen/models/plant_model.dart';
import 'package:urbangreen/services/care_log_service.dart';
import 'package:urbangreen/services/order_service.dart';
import 'package:urbangreen/services/weather_service.dart';

void main() {
  group('OrderModel & OrderService Tests (Pure Firebase Cloud Firestore)', () {
    test('OrderModel toJson and fromJson roundtrip correctly', () {
      final now = DateTime.now();
      final order = OrderModel(
        id: 'ord_test_123',
        userId: 'user_456',
        items: [
          CartItem(
            productId: 'item_1',
            name: 'Monstera Deliciosa',
            price: 29.99,
            quantity: 2,
            imageUrl: 'assets/images/image_1.png',
          ),
        ],
        subtotal: 59.98,
        deliveryFee: 5.0,
        totalAmount: 64.98,
        createdAt: now,
        status: 'Processing',
        shippingAddress: {
          'street': '123 Flora Way',
          'city': 'Botanical City',
          'state': 'Selangor',
          'zipCode': '63000',
        },
        paymentMethod: 'Credit Card',
        trackingNumber: 'JT9876543210MY',
        deliveryNotes: 'Leave package with security guard at front lobby',
        lastUpdated: now,
      );

      final json = order.toJson();
      expect(json['id'], 'ord_test_123');
      expect(json['userId'], 'user_456');
      expect(json['totalAmount'], 64.98);
      expect((json['items'] as List).length, 1);
      expect(order.formattedAddress.contains('123 Flora Way'), true);
      expect(json['trackingNumber'], 'JT9876543210MY');
      expect(json['deliveryNotes'], 'Leave package with security guard at front lobby');

      final reconstructed = OrderModel.fromJson(json);
      expect(reconstructed.id, 'ord_test_123');
      expect(reconstructed.items.first.name, 'Monstera Deliciosa');
      expect(reconstructed.status, 'Processing');
      expect(reconstructed.totalItemCount, 2);
      expect(reconstructed.trackingNumber, 'JT9876543210MY');
      expect(reconstructed.deliveryNotes, 'Leave package with security guard at front lobby');
      expect(reconstructed.lastUpdated != null, true);

      final map = reconstructed.toMap();
      expect(map['id'], 'ord_test_123');
      expect(map['userId'], 'user_456');
      expect(map['trackingNumber'], 'JT9876543210MY');
      expect(map['deliveryNotes'], 'Leave package with security guard at front lobby');
    });

    test('OrderService creates demo sample order with valid ID', () async {
      final orderService = OrderService();
      final orderId = await orderService.createSampleOrder('test_user');

      expect(orderId.startsWith('UG-'), true);
      expect(orderId.length, greaterThan(5));
    });

    test('OrderService formatDatabaseError provides clear human feedback', () {
      final permError = OrderService.formatDatabaseError('FirebaseException: permission-denied');
      expect(permError.contains('permission denied'), true);

      final networkError = OrderService.formatDatabaseError('SocketException: network unavailable');
      expect(networkError.contains('internet connection'), true);
    });
  });

  group('CareLogService & Hydration Analytics Tests', () {
    test('CareLogService records hydration logs and calculates total weekly volume', () async {
      final careLogService = CareLogService();
      await careLogService.init();
      careLogService.clearLogs();

      final now = DateTime.now();
      await careLogService.logWatering(
        plantId: '1',
        plantName: 'Samantha',
        species: 'Monstera Deliciosa',
        imageUrl: 'assets/images/image_1.png',
        amountMl: 250,
        mode: 'Hardware Pump Pulse',
        timestamp: now.subtract(const Duration(hours: 3)),
      );
      await careLogService.logWatering(
        plantId: '2',
        plantName: 'Angelica',
        species: 'Ficus Lyrata (Fiddle Leaf)',
        imageUrl: 'assets/images/image_2.png',
        amountMl: 350,
        mode: 'Manual Hydration',
        timestamp: now.subtract(const Duration(days: 1)),
      );

      expect(careLogService.wateringLogs.isNotEmpty, true);
      final weeklyVol = careLogService.totalWeeklyVolumeMl;
      expect(weeklyVol, greaterThan(0));

      final weeklyDays = careLogService.getWeeklyHydrationByDay();
      expect(weeklyDays.containsKey('Mon'), true);
      expect(weeklyDays.containsKey('Sun'), true);

      final list = careLogService.getWeeklyHydrationList();
      expect(list.length, 7);
    });

    test('CareLogService logWatering adds entry and updates volume immediately', () async {
      final careLogService = CareLogService();
      final initialCount = careLogService.wateringLogs.length;
      final initialVol = careLogService.totalWeeklyVolumeMl;

      await careLogService.logWatering(
        plantId: 'plant_99',
        plantName: 'Test Ficus',
        species: 'Ficus Elastica',
        imageUrl: 'assets/images/image_1.png',
        volumeMl: 300,
        careMode: 'Hardware Pump Pulse',
        moistureBeforePct: 20,
        moistureAfterPct: 70,
        notes: 'Automated test hydration',
      );

      expect(careLogService.wateringLogs.length, initialCount + 1);
      expect(careLogService.totalWeeklyVolumeMl, initialVol + 300);

      final latest = careLogService.lastWateringEvent;
      expect(latest, isNotNull);
      expect(latest!.plantName, 'Test Ficus');
      expect(latest.amountMl, 300);
      expect(latest.mode, 'Hardware Pump Pulse');
      expect(latest.notes, 'Automated test hydration');
    });
  });

  group('Botanical Analytics & Diagnostic Report Calculations Tests', () {
    test('Species biodiversity, spatial allocation and moisture zones calculate accurately', () {
      final plants = [
        Plant(
          id: 'p1',
          name: 'Snake Plant',
          species: 'Sansevieria trifasciata',
          imageUrl: 'assets/images/image_1.png',
          environment: 'indoor',
          wateringIntervalDays: 14,
          customOptimalMinMoisture: 15,
          customOptimalMaxMoisture: 30,
        ),
        Plant(
          id: 'p2',
          name: 'Golden Pothos',
          species: 'Epipremnum aureum',
          imageUrl: 'assets/images/image_2.png',
          environment: 'indoor',
          wateringIntervalDays: 5,
          customOptimalMinMoisture: 30,
          customOptimalMaxMoisture: 50,
        ),
        Plant(
          id: 'p3',
          name: 'Balcony Fern',
          species: 'Nephrolepis exaltata',
          imageUrl: 'assets/images/image_3.png',
          environment: 'outdoor',
          wateringIntervalDays: 2,
          customOptimalMinMoisture: 60,
          customOptimalMaxMoisture: 80,
        ),
      ];

      // Biodiversity
      final uniqueCount = plants.map((p) => p.species.trim().toLowerCase()).toSet().length;
      expect(uniqueCount, equals(3));

      // Spatial allocation
      final indoorCount = plants.where((p) => p.isIndoor).length;
      final outdoorCount = plants.where((p) => !p.isIndoor).length;
      expect(indoorCount, equals(2));
      expect(outdoorCount, equals(1));

      // Moisture zoning
      final lowMoisture = plants.where((p) => p.optimalMaxMoisture <= 35).toList();
      final highMoisture = plants.where((p) => p.optimalMinMoisture >= 55).toList();
      final moderateMoisture = plants
          .where((p) => !lowMoisture.contains(p) && !highMoisture.contains(p))
          .toList();

      expect(lowMoisture.length, equals(1)); // Snake Plant
      expect(highMoisture.length, equals(1)); // Balcony Fern
      expect(moderateMoisture.length, equals(1)); // Golden Pothos

      // Care Cadence
      final frequent = plants.where((p) => p.wateringIntervalDays <= 3).toList();
      final weekly = plants.where((p) => p.wateringIntervalDays > 3 && p.wateringIntervalDays <= 7).toList();
      final lowMaintenance = plants.where((p) => p.wateringIntervalDays > 7).toList();

      expect(frequent.length, equals(1)); // Balcony Fern
      expect(weekly.length, equals(1)); // Golden Pothos
      expect(lowMaintenance.length, equals(1)); // Snake Plant
    });

    test('Microclimate weather metrics and Rain Guard correctly flag precipitation risk', () {
      final rainyWeather = WeatherData(
        temperature: 27.5,
        relativeHumidity: 88,
        rainAmount: 4.5,
        precipitationProbability: 75,
        isRaining: true,
        weatherCondition: 'Heavy Rain Shower',
        weatherIcon: '10d',
        locationName: 'Penang, Malaysia',
        timestamp: DateTime.now(),
      );

      expect(rainyWeather.isRainGuardActive, isTrue);
      expect(rainyWeather.willRainToday, isTrue);
      expect(rainyWeather.rainGuardMessage.contains('Active Rain'), isTrue);

      final dryWeather = WeatherData(
        temperature: 33.0,
        relativeHumidity: 45,
        rainAmount: 0.0,
        precipitationProbability: 10,
        isRaining: false,
        weatherCondition: 'Clear Sky',
        weatherIcon: '01d',
        locationName: 'Penang, Malaysia',
        timestamp: DateTime.now(),
      );

      expect(dryWeather.isRainGuardActive, isFalse);
      expect(dryWeather.willRainToday, isFalse);
    });
  });
}
