import 'package:flutter_test/flutter_test.dart';
import 'package:urbangreen/data/flora_250_data.dart';
import 'package:urbangreen/models/plant_species_profile_model.dart';

void main() {
  group('FloraNet Botanical Encyclopedia Tests', () {
    test('Contains verified plant species including Pandan', () {
      expect(Flora250Data.speciesList.length, equals(261));
      expect(Flora250Data.findByNameOrSpecies('Pandan'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Curry Leaf'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Kaffir Lime'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Bunga Telang'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Kangkung'), isNotNull);
    });

    test('Every species has complete, non-empty care metadata', () {
      final seenIds = <String>{};
      final seenRawNames = <String>{};

      for (final s in Flora250Data.speciesList) {
        expect(s.id, isNotEmpty);
        expect(seenIds.contains(s.id), isFalse, reason: 'Duplicate ID: ${s.id}');
        seenIds.add(s.id);

        expect(s.commonName, isNotEmpty);
        expect(s.scientificName, isNotEmpty);
        expect(s.rawName, isNotEmpty);
        expect(seenRawNames.contains(s.rawName), isFalse, reason: 'Duplicate species: ${s.rawName}');
        seenRawNames.add(s.rawName);

        expect(s.category, isNotEmpty);
        expect(s.description, isNotEmpty);
        expect(s.imageUrl, isNotEmpty);
        expect(s.lowMoistureThreshold, greaterThan(0));
        expect(s.highMoistureThreshold, greaterThan(s.lowMoistureThreshold));
        expect(s.wateringIntervalDays, greaterThan(0));
        expect(s.wateringRecommendation, isNotEmpty);
        expect(s.sunlight, isNotEmpty);
        expect(s.idealTemperature, isNotEmpty);
        expect(s.petToxicity, isNotEmpty);
        expect(s.soilType, isNotEmpty);
      }
    });

    test('Category distribution is accurate and covers all 261 plants', () {
      final categoryCounts = <String, int>{};
      for (final s in Flora250Data.speciesList) {
        categoryCounts[s.category] = (categoryCounts[s.category] ?? 0) + 1;
      }

      expect(categoryCounts['Ferns'], equals(6));
      expect(categoryCounts['Succulents & Cacti'], equals(16));
      expect(categoryCounts['Herbs & Aromatics'], equals(30)); // + Pandan + 4 SEA
      expect(categoryCounts['Fruits & Vegetables'], equals(44)); // + 4 SEA
      expect(categoryCounts['Trees & Palms'], equals(19));
      expect(categoryCounts['Flowers & Ornamentals'], equals(52)); // + 2 SEA
      expect(categoryCounts['Wild & Urban Flora'], equals(35));
      expect(categoryCounts['Houseplants & Tropicals'], equals(59));

      final total = categoryCounts.values.reduce((a, b) => a + b);
      expect(total, equals(261));
    });

    test('toPlant() converts seamlessly with intact care parameters', () {
      final aloe = Flora250Data.findById('flora_005'); // Aloe Vera
      expect(aloe, isNotNull);
      final plant = aloe!.toPlant();

      expect(plant.id, equals('flora_005'));
      expect(plant.name, equals('Aloe Vera'));
      expect(plant.species, contains('Aloe barbadensis'));
      expect(plant.wateringIntervalDays, equals(14));
      expect(plant.sunlight, contains('Full sun'));
    });

    test('PlantSpeciesProfile.resolveForSpecies resolves accurately across classes including Pandan', () {
      final pandanProfile = PlantSpeciesProfile.resolveForSpecies('Pandan (Pandanus amaryllifolius)');
      expect(pandanProfile.speciesName, contains('Pandan'));
      expect(pandanProfile.lowMoistureThreshold, equals(25));
      expect(pandanProfile.highMoistureThreshold, equals(79));
      expect(pandanProfile.criticalMinMoisture, equals(10));
      expect(pandanProfile.overwaterMaxMoisture, equals(80));

      final tomatoProfile = PlantSpeciesProfile.resolveForSpecies('Tomato (Solanum lycopersicum)');
      expect(tomatoProfile.speciesName, contains('Tomato'));
      expect(tomatoProfile.lowMoistureThreshold, equals(25));
      expect(tomatoProfile.highMoistureThreshold, equals(79));

      final aloeProfile = PlantSpeciesProfile.resolveForSpecies('Aloe Vera');
      expect(aloeProfile.lowMoistureThreshold, equals(25));
      expect(aloeProfile.highMoistureThreshold, equals(79));

      final fernProfile = PlantSpeciesProfile.resolveForSpecies('Boston Fern (Nephrolepis exaltata)');
      expect(fernProfile.lowMoistureThreshold, equals(25));
      expect(fernProfile.highMoistureThreshold, equals(79));
    });

    test('findByNameOrSpecies performs robust case-insensitive lookups', () {
      expect(Flora250Data.findByNameOrSpecies('monstera'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Monstera Deliciosa'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Ocimum basilicum'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Sweet Basil'), isNotNull);
      expect(Flora250Data.findByNameOrSpecies('Unknown Alien Plant XYZ'), isNull);
    });

    test('Uniform moisture spectrum (0-9% wilting, 10-24% thirsty, 25-79% optimal, 80-100% overwater) applies to all species', () {
      // 1. Chinese evergreen (Aglaonema)
      final evergreenProfile = PlantSpeciesProfile.resolveForSpecies('Chinese evergreen (Aglaonema)');
      expect(evergreenProfile.criticalMinMoisture, equals(10));
      expect(evergreenProfile.lowMoistureThreshold, equals(25));
      expect(evergreenProfile.optimalMinMoisture, equals(25));
      expect(evergreenProfile.highMoistureThreshold, equals(79));
      expect(evergreenProfile.optimalMaxMoisture, equals(79));
      expect(evergreenProfile.overwaterMaxMoisture, equals(80));

      // 2. All profiles adhere to uniform spectrum
      for (final profile in PlantSpeciesProfile.profiles.values) {
        expect(profile.criticalMinMoisture, equals(10));
        expect(profile.optimalMinMoisture, equals(25));
        expect(profile.optimalMaxMoisture, equals(79));
        expect(profile.overwaterMaxMoisture, equals(80));
      }

      // 3. Verify all 250 species in encyclopedia resolve to uniform spectrum
      for (final species in Flora250Data.speciesList) {
        final profile = species.toProfile();
        expect(profile.criticalMinMoisture, equals(10));
        expect(profile.optimalMinMoisture, equals(25));
        expect(profile.optimalMaxMoisture, equals(79));
        expect(profile.overwaterMaxMoisture, equals(80));
      }
    });

    test('Indoor-only classification correctly identifies rain-sensitive plants and disables outdoor', () {
      // Succulents & Cacti
      expect(PlantSpeciesProfile.resolveForSpecies('Desert Cactus').isIndoorOnly, isTrue);
      expect(PlantSpeciesProfile.resolveForSpecies('Aloe Vera').isIndoorOnly, isTrue);
      expect(PlantSpeciesProfile.resolveForSpecies('Snake Plant (Sansevieria)').isIndoorOnly, isTrue);
      expect(PlantSpeciesProfile.resolveForSpecies('ZZ Plant (Zamioculcas)').isIndoorOnly, isTrue);

      // Delicate houseplants & tropicals prone to rain rot
      expect(PlantSpeciesProfile.resolveForSpecies('Chinese evergreen (Aglaonema)').isIndoorOnly, isTrue);
      expect(PlantSpeciesProfile.resolveForSpecies('Peace Lily (Spathiphyllum)').isIndoorOnly, isTrue);
      expect(PlantSpeciesProfile.resolveForSpecies('African Violet').isIndoorOnly, isTrue);
      expect(PlantSpeciesProfile.resolveForSpecies('Calathea').isIndoorOnly, isTrue);
      expect(PlantSpeciesProfile.resolveForSpecies('Fiddle Leaf Fig').isIndoorOnly, isTrue);

      // Outdoor-tolerant herbs, vegetables, and trees
      expect(PlantSpeciesProfile.resolveForSpecies('Pandan (Pandanus amaryllifolius)').isIndoorOnly, isFalse);
      expect(PlantSpeciesProfile.resolveForSpecies('Sweet Basil').isIndoorOnly, isFalse);
      expect(PlantSpeciesProfile.resolveForSpecies('Tomato').isIndoorOnly, isFalse);
    });
  });
}
