import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:urbangreen/models/cart_model.dart';
import 'package:urbangreen/models/plant_diagnosis_model.dart';
import 'package:urbangreen/screens/camera/plant_diagnostic_screen.dart';

void main() {
  group('PlantDiagnosticScreen Widget Tests', () {
    testWidgets('PlantDiagnosticScreen builds and displays all sections for healthy plant', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final diag = DiagnosisInfo(
        conditionName: 'Healthy Foliage',
        category: 'Healthy',
        isHealthy: true,
        confidence: 96.0,
        severity: 'None',
      );
      final species = SpeciesInfo(
        name: 'Monstera Deliciosa',
        confidence: 0.95,
        detectedMode: 'Botanical Identification',
        topCandidates: [],
      );

      final response = PlantDiagnosisResponse(
        status: 'success',
        inferenceTimeMs: 120,
        diseaseAvailable: true,
        isPlant: true,
        species: species,
        diagnosis: diag,
        careGuide: CareGuide(
          plantName: 'Monstera Deliciosa',
          conditionName: 'Healthy',
          isHealthy: true,
          severity: 'None',
          category: 'Healthy',
          summary: 'Healthy plant specimen with balanced foliage.',
          immediateActions: ['Routine care.'],
          organicTreatments: [],
          chemicalTreatments: [],
          prevention: ['Water regularly.'],
          symptoms: [],
          causes: [],
        ),
        spots: SpotsInfo(hasSpots: false, spotsCount: 0, infectedAreaPct: 0.0, statusMessage: 'Clean'),
        predictions: [],
        coAlerts: [],
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<CartModel>(
          create: (_) => CartModel(),
          child: MaterialApp(
            home: PlantDiagnosticScreen(
              diagnosis: response,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(PlantDiagnosticScreen), findsOneWidget);
      expect(find.text('Pathology Diagnostics'), findsOneWidget);
      expect(find.text('Monstera Deliciosa'), findsOneWidget);
      expect(find.text('Healthy Foliage'), findsWidgets);
      expect(find.text('Diagnostic Overview'), findsOneWidget);
      expect(find.text('Comprehensive Diagnostics & Regimen'), findsOneWidget);
    });

    testWidgets('PlantDiagnosticScreen builds and displays all cards for diseased plant with detections', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final diag = DiagnosisInfo(
        conditionName: 'Dark Spots & Necrosis',
        category: 'Pathology',
        isHealthy: false,
        confidence: 88.0,
        severity: 'Moderate',
      );
      final species = SpeciesInfo(
        name: 'Tomato (Solanum lycopersicum)',
        confidence: 0.92,
        detectedMode: 'Botanical Identification',
        topCandidates: [],
      );

      final response = PlantDiagnosisResponse(
        status: 'success',
        inferenceTimeMs: 150,
        diseaseAvailable: true,
        isPlant: true,
        species: species,
        diagnosis: diag,
        careGuide: CareGuide(
          plantName: 'Tomato',
          conditionName: 'Dark Spots & Necrosis',
          isHealthy: false,
          severity: 'Moderate',
          category: 'Pathology',
          summary: 'Foliar dark spots and necrotic lesions observed.',
          immediateActions: ['Isolate plant', 'Prune affected leaves'],
          organicTreatments: ['Copper fungicide'],
          chemicalTreatments: ['Mancozeb'],
          prevention: ['Avoid overhead watering'],
          symptoms: ['Brown necrotic spots with chlorotic halo'],
          causes: ['Alternaria solani fungal infection'],
        ),
        spots: SpotsInfo(hasSpots: true, spotsCount: 5, infectedAreaPct: 8.5, statusMessage: '5 spots detected'),
        predictions: [
          PredictionItem(rank: 1, className: 'Tomato___Early_blight', conditionName: 'Early Blight', confidence: 88.0, isHealthy: false, severity: 'Moderate', category: 'Pathology'),
        ],
        coAlerts: [
          CoAlert(type: 'Fungal Threat', badge: 'Active', message: 'Early stage foliar blight detected.'),
        ],
        detections: [
          SymptomDetection(
            class_: 'dark_spots_necrosis',
            displayLabel: 'Dark Spots & Necrosis',
            confidence: 0.88,
            confidenceTier: 'high',
            bbox: [50, 60, 200, 220],
            source: 'yolo',
            probableCauses: ['Early Blight', 'Septoria Leaf Spot'],
            recommendedCheck: 'Inspect lower foliage',
          ),
        ],
        imageWidth: 640,
        imageHeight: 640,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<CartModel>(
          create: (_) => CartModel(),
          child: MaterialApp(
            home: PlantDiagnosticScreen(
              diagnosis: response,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(PlantDiagnosticScreen), findsOneWidget);
      expect(find.text('Pathology Diagnostics'), findsOneWidget);
      expect(find.text('Tomato (Solanum lycopersicum)'), findsOneWidget);
      expect(find.text('Dark Spots & Necrosis'), findsWidgets);
      expect(find.text('Interactive Category Area Inspector'), findsOneWidget);
      expect(find.text('Comprehensive Diagnostics & Regimen'), findsOneWidget);

      // Verify category filter tap
      await tester.tap(find.text('Dark Spots & Necrosis').first);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('PlantDiagnosticScreen displays Dehydration / Water Stress when needsUserSoilCheck is true', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final diag = DiagnosisInfo(
        conditionName: 'Abiotic_Dehydration_Underwatering',
        category: 'Physiological',
        isHealthy: false,
        confidence: 82.0,
        severity: 'Manageable',
      );
      final species = SpeciesInfo(
        name: 'Ficus Elastica',
        confidence: 0.90,
        detectedMode: 'Botanical Identification',
        topCandidates: [],
      );

      final response = PlantDiagnosisResponse(
        status: 'success',
        inferenceTimeMs: 110,
        diseaseAvailable: true,
        isPlant: true,
        species: species,
        diagnosis: diag,
        needsUserSoilCheck: true,
        careGuide: CareGuide(
          plantName: 'Ficus Elastica',
          conditionName: 'Dehydration / Water Stress',
          isHealthy: false,
          severity: 'Manageable',
          category: 'Physiological',
          summary: 'Water stress detected.',
          immediateActions: ['Check soil moisture 2 inches down'],
          organicTreatments: [],
          chemicalTreatments: [],
          prevention: ['Maintain consistent watering schedule'],
          symptoms: ['Drooping leaves', 'Dry crisp edges'],
          causes: ['Underwatering or poor drainage'],
        ),
        spots: SpotsInfo(hasSpots: false, spotsCount: 0, infectedAreaPct: 0.0, statusMessage: 'Clean'),
        predictions: [],
        coAlerts: [],
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<CartModel>(
          create: (_) => CartModel(),
          child: MaterialApp(
            home: PlantDiagnosticScreen(
              diagnosis: response,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(PlantDiagnosticScreen), findsOneWidget);
      expect(find.text('Dehydration / Water Stress'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DiagnosticFullScreenImageViewer displays zoomable image and bounding box overlay', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final detections = [
        SymptomDetection(
          class_: 'dark_spots_necrosis',
          displayLabel: 'Dark Spots & Necrosis',
          confidence: 0.88,
          confidenceTier: 'high',
          bbox: [50, 60, 200, 220],
          source: 'yolo',
          probableCauses: ['Early Blight'],
          recommendedCheck: 'Inspect lower foliage',
        ),
        SymptomDetection(
          class_: 'chew_damage',
          displayLabel: 'Chew Damage',
          confidence: 0.75,
          confidenceTier: 'medium',
          bbox: [100, 120, 250, 300],
          source: 'yolo',
          probableCauses: ['Caterpillar'],
          recommendedCheck: 'Inspect undersides',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: DiagnosticFullScreenImageViewer(
            plantName: 'Tomato Specimen',
            conditionName: 'Dark Spots & Necrosis',
            detections: detections,
            selectedCategory: 'all',
            imageWidth: 640,
            imageHeight: 640,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(DiagnosticFullScreenImageViewer), findsOneWidget);
      expect(find.text('Dark Spots & Necrosis'), findsOneWidget);
      expect(find.text('Tomato Specimen'), findsOneWidget);

      // Verify InteractiveViewer is present with zoom constraints
      final interactiveViewerFinder = find.byType(InteractiveViewer);
      expect(interactiveViewerFinder, findsOneWidget);
      final interactiveViewer = tester.widget<InteractiveViewer>(interactiveViewerFinder);
      expect(interactiveViewer.minScale, 1.0);
      expect(interactiveViewer.maxScale, 4.0);
      expect(interactiveViewer.constrained, true);

      // Verify DetectionBoxPainter is mounted inside the zoomable stack
      expect(find.byType(CustomPaint), findsWidgets);
      final customPaints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      final hasDetectionPainter = customPaints.any((cp) => cp.painter is DetectionBoxPainter);
      expect(hasDetectionPainter, isTrue);

      // Verify category normalization: matching 'pest_insect' to 'pestInsect'
      final painter = customPaints.firstWhere((cp) => cp.painter is DetectionBoxPainter).painter as DetectionBoxPainter;
      expect(painter.shouldRepaint(DetectionBoxPainter(
        detections: detections,
        selectedCategory: 'microorganism',
        imageWidth: 640,
        imageHeight: 640,
      )), isTrue);
    });

    testWidgets('CategoryDetectionOverlay wraps content in FittedBox with BoxFit.contain', (WidgetTester tester) async {
      final detections = [
        SymptomDetection(
          class_: 'yellowing_chlorosis',
          displayLabel: 'Yellowing / Chlorosis',
          confidence: 0.90,
          confidenceTier: 'high',
          bbox: [10, 10, 100, 100],
          source: 'yolo',
          probableCauses: ['Nitrogen deficiency'],
          recommendedCheck: 'Soil test',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CategoryDetectionOverlay(
              detections: detections,
              selectedCategory: 'watering',
              imageWidth: 500,
              imageHeight: 500,
              child: Container(width: 500, height: 500, color: Colors.green),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final fittedBoxFinder = find.byType(FittedBox);
      expect(fittedBoxFinder, findsOneWidget);
      final fittedBox = tester.widget<FittedBox>(fittedBoxFinder);
      expect(fittedBox.fit, BoxFit.contain);
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
