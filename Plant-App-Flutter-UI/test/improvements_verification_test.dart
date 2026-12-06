import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:urbangreen/components/moisture_threshold_customizer_sheet.dart';
import 'package:urbangreen/models/cart_model.dart';
import 'package:urbangreen/models/iot_device_model.dart';
import 'package:urbangreen/models/plant_model.dart';
import 'package:urbangreen/models/support_ticket_model.dart';
import 'package:urbangreen/screens/camera/plant_diagnostic_screen.dart';
import 'package:urbangreen/screens/support/support_faq_screen.dart';
import 'package:urbangreen/services/support_ticket_service.dart';

void main() {
  group('1. Customer Support Models & FAQ Screen Tests', () {
    test('countSupportWords enforces accurate 350-word boundaries', () {
      expect(countSupportWords(''), 0);
      expect(countSupportWords('   \n\t  '), 0);
      expect(countSupportWords('One two   three\nfour'), 4);

      final exactly350 = List.generate(350, (i) => 'word$i').join(' ');
      expect(countSupportWords(exactly350), SupportTicket.maxDescriptionWords);

      final over350 = List.generate(351, (i) => 'word$i').join(' ');
      expect(countSupportWords(over350), greaterThan(SupportTicket.maxDescriptionWords));
    });

    test('SupportTicket & SupportTicketMessage serialize registered and unlisted IoT cases', () {
      final now = DateTime(2026, 11, 26, 14, 30);
      final ticket = SupportTicket(
        id: 'TKT-261126-ABCD',
        userId: 'uid_test_1',
        userName: 'Kennard',
        userEmail: 'kennard@example.com',
        iotDeviceId: SupportTicket.unlistedDeviceId,
        iotDeviceName: 'Not in the list',
        isDeviceUnlisted: true,
        unlistedDeviceNote: 'ESP32 MAC 30:C6:F7:11:22:33 fails Wi-Fi pairing',
        issueCategory: 'IoT Connection & Wi-Fi',
        priority: 'Urgent',
        subject: 'Unable to link new probe during provisioning',
        description: 'Probe hotspot appears but Wi-Fi provisioning times out after step 3.',
        specifics: const {
          'connectionEnvironment': 'Mobile Phone Hotspot',
          'occurrenceFrequency': 'Every Time',
          'hardwareLedStatus': 'LED Solid / Blinking',
        },
        status: SupportTicketStatus.awaitingUser,
        createdAt: now,
        updatedAt: now,
        userRating: 5,
        hasUnreadForAdmin: false,
        hasUnreadForUser: true,
      );

      final roundTrip = SupportTicket.fromMap(ticket.toMap(), docId: ticket.id);
      expect(roundTrip.id, 'TKT-261126-ABCD');
      expect(roundTrip.isDeviceUnlisted, isTrue);
      expect(roundTrip.unlistedDeviceNote, contains('30:C6:F7'));
      expect(roundTrip.specifics['connectionEnvironment'], 'Mobile Phone Hotspot');
      expect(roundTrip.status, SupportTicketStatus.awaitingUser);
      expect(roundTrip.hasUnreadForUser, isTrue);
      expect(roundTrip.userRating, 5);

      final msg = SupportTicketMessage(
        id: 'msg_1',
        senderId: 'admin_1',
        senderName: 'UrbanGreen Support',
        senderRole: 'admin',
        text: 'Please confirm your hotspot AP band is 2.4 GHz.',
        createdAt: now,
        statusChange: SupportTicketStatus.awaitingUser,
      );
      final parsedMsg = SupportTicketMessage.fromMap(msg.toMap(), docId: msg.id);
      expect(parsedMsg.isAdmin, isTrue);
      expect(parsedMsg.isUser, isFalse);
      expect(parsedMsg.text, contains('2.4 GHz'));
      expect(parsedMsg.statusChange, SupportTicketStatus.awaitingUser);
    });

    testWidgets('CustomerSupportFaqScreen expands FAQ row when pressed & shows Submit Ticket button',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: CustomerSupportFaqScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final firstFaq = SupportTicketService.faqItems.first;
      expect(find.text(firstFaq.question), findsOneWidget);
      // Answer starts hidden before pressing question row
      expect(find.text(firstFaq.answer), findsNothing);
      // Submit a Ticket button sits below all FAQs
      expect(find.text('Submit a Support Ticket'), findsOneWidget);

      // Press question row -> expands and shows answer
      await tester.tap(find.text(firstFaq.question));
      await tester.pumpAndSettle();
      expect(find.text(firstFaq.answer), findsOneWidget);

      // Press again -> collapses answer back
      await tester.tap(find.text(firstFaq.question));
      await tester.pumpAndSettle();
      expect(find.text(firstFaq.answer), findsNothing);
    });
  });

  group('2. Customizable Soil Moisture Level Tests', () {
    test('MoistureThresholdConfig defaults & non-crossing validation work accurately', () {
      const defaults = MoistureThresholdConfig();
      expect(defaults.isDefault, isTrue);
      expect(defaults.point1, 10);
      expect(defaults.point2, 25);
      expect(defaults.point3, 80);
      expect(defaults.wiltingRangeLabel, '0-9%');
      expect(defaults.thirstyRangeLabel, '10-24%');
      expect(defaults.optimalRangeLabel, '25-79%');
      expect(defaults.overwaterRangeLabel, '80-100%');

      // Crossing & gap validation
      expect(MoistureThresholdConfig.validatePoints(15, 35, 75), isNull);
      expect(MoistureThresholdConfig.validatePoints(30, 25, 80), isNotNull); // P1 crosses P2
      expect(MoistureThresholdConfig.validatePoints(10, 82, 80), isNotNull); // P2 crosses P3
      expect(MoistureThresholdConfig.validatePoints(10, 11, 80), isNotNull); // < minGap (2)
      expect(MoistureThresholdConfig.validatePoints(1, 25, 80), isNotNull);  // < minGap
      expect(MoistureThresholdConfig.validatePoints(10, 25, 99), isNotNull); // > 98
    });

    test('Plant & IotDevice propagate custom moisture bounds and clear cleanly on reset', () {
      final plant = Plant(
        id: 'plant_custom_1',
        name: 'Fern',
        species: 'Nephrolepis exaltata',
        imageUrl: 'assets/images/image_1.png',
        iotDeviceId: 'esp_01',
        customCriticalMinMoisture: 15,
        customOptimalMinMoisture: 35,
        customOptimalMaxMoisture: 74,
        customOverwaterMaxMoisture: 75,
      );
      expect(plant.criticalMinMoisture, 15);
      expect(plant.optimalMinMoisture, 35);
      expect(plant.optimalMaxMoisture, 74);
      expect(plant.overwaterMaxMoisture, 75);

      final resetPlant = plant.copyWith(clearCustomMoisture: true);
      expect(resetPlant.customCriticalMinMoisture, isNull);
      expect(resetPlant.criticalMinMoisture, 10);
      expect(resetPlant.optimalMinMoisture, 25);
      expect(resetPlant.optimalMaxMoisture, 79);
      expect(resetPlant.overwaterMaxMoisture, 80);

      final dev = IotDevice(
        id: 'esp_01',
        name: 'Living Room Probe',
        moistureLevel: 30,
        customCriticalMinMoisture: 15,
        customOptimalMinMoisture: 35,
        customOptimalMaxMoisture: 74,
        customOverwaterMaxMoisture: 75,
      );
      final parsedDev = IotDevice.fromMap(dev.toMap());
      expect(parsedDev.customCriticalMinMoisture, 15);
      expect(parsedDev.customOptimalMinMoisture, 35);
      expect(parsedDev.customOptimalMaxMoisture, 74);
      expect(parsedDev.customOverwaterMaxMoisture, 75);
    });

    testWidgets('MoistureThresholdCustomizerSheet syncs 3-point slider & text inputs, resets, and confirms',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      MoistureThresholdConfig? confirmed;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MoistureThresholdCustomizerSheet(
              plantName: 'Monstera Deliciosa',
              initialPoint1: 10,
              initialPoint2: 25,
              initialPoint3: 80,
              onConfirm: (cfg) async {
                confirmed = cfg;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default ranges visible
      expect(find.text('0-9%'), findsOneWidget);
      expect(find.text('10-24%'), findsOneWidget);
      expect(find.text('25-79%'), findsOneWidget);
      expect(find.text('80-100%'), findsOneWidget);

      // Edit the 3 synchronized TextFields directly
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));

      await tester.enterText(fields.at(0), '18');
      await tester.pump();
      await tester.enterText(fields.at(1), '40');
      await tester.pump();
      await tester.enterText(fields.at(2), '75');
      await tester.pumpAndSettle();

      // Live zone cards reflect entered text values
      expect(find.text('0-17%'), findsOneWidget);
      expect(find.text('18-39%'), findsOneWidget);
      expect(find.text('40-74%'), findsOneWidget);
      expect(find.text('75-100%'), findsOneWidget);

      // Crossing value blocks Confirm Customization
      await tester.enterText(fields.at(0), '50'); // > P2 (40)
      await tester.pumpAndSettle();
      expect(find.textContaining('cannot cross Point 1'), findsOneWidget);
      final confirmBtnWhileInvalid = tester.widget<ElevatedButton>(
        find.byKey(const Key('confirmMoistureCustomBtn')),
      );
      expect(confirmBtnWhileInvalid.onPressed, isNull);

      // Reset to Default button restores 10 / 25 / 80
      await tester.tap(find.byKey(const Key('resetMoistureDefaultsBtn')));
      await tester.pumpAndSettle();
      expect(find.text('0-9%'), findsOneWidget);
      expect(find.text('25-79%'), findsOneWidget);

      // Drag Thumb 2 (at 25%) rightwards to ~45% on ThreePointMoistureSlider -> syncs TextField 2!
      final sliderFinder = find.byType(ThreePointMoistureSlider);
      final sliderRect = tester.getRect(sliderFinder);
      final trackWidth = sliderRect.width - 36.0; // _horizontalPadding * 2
      final startThumb2 = Offset(sliderRect.left + 18.0 + trackWidth * 0.25, sliderRect.center.dy);
      final endThumb2 = Offset(sliderRect.left + 18.0 + trackWidth * 0.45, sliderRect.center.dy);
      await tester.dragFrom(startThumb2, endThumb2 - startThumb2);
      await tester.pumpAndSettle();

      final p2ControllerValue = tester.widget<TextField>(fields.at(1)).controller?.text;
      final draggedP2 = int.tryParse(p2ControllerValue ?? '');
      expect(draggedP2, isNotNull);
      expect(draggedP2!, greaterThan(30));
      expect(draggedP2, lessThan(80));

      // Confirm Customization returns updated config
      await tester.tap(find.byKey(const Key('confirmMoistureCustomBtn')));
      await tester.pumpAndSettle();
      expect(confirmed, isNotNull);
      expect(confirmed!.point1, 10);
      expect(confirmed!.point2, draggedP2);
      expect(confirmed!.point3, 80);
    });
  });

  group('3. Plant Diagnosis Report Press-to-Expand Symptom Boxes Tests', () {
    testWidgets('Symptom boxes start collapsed and expand individually when pressed',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ChangeNotifierProvider<CartModel>(
          create: (_) => CartModel(),
          child: const MaterialApp(
            home: PlantDiagnosticScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Comprehensive Diagnostics & Regimen'), findsOneWidget);
      expect(find.text('Microorganism Infestation'), findsWidgets);
      expect(find.text('Pest & Insect Infestation'), findsWidgets);
      expect(find.text('Dark Spots & Necrosis'), findsWidgets);
      expect(find.text('Dehydration / Water Stress'), findsWidgets);

      // Diagnostic bodies must be collapsed initially until a symptom label is pressed
      expect(find.text('Diagnostic Verdict:'), findsNothing);

      // Scroll to & press the 'Pest & Insect Infestation' symptom box header label
      final pestHeader = find.text('Pest & Insect Infestation').last;
      await tester.ensureVisible(pestHeader);
      await tester.pumpAndSettle();
      await tester.tap(pestHeader);
      await tester.pumpAndSettle();

      // Only the pressed symptom box shows its diagnostic details
      expect(find.text('Diagnostic Verdict:'), findsOneWidget);

      // Press the same symptom label again -> collapses back
      await tester.tap(pestHeader);
      await tester.pumpAndSettle();
      expect(find.text('Diagnostic Verdict:'), findsNothing);

      // Expand All reveals all symptom diagnostic boxes
      final expandAllBtn = find.text('Expand All');
      await tester.ensureVisible(expandAllBtn);
      await tester.pumpAndSettle();
      await tester.tap(expandAllBtn);
      await tester.pumpAndSettle();
      expect(find.text('Diagnostic Verdict:'), findsNWidgets(4));
    });
  });
}
