import 'package:urbangreen/data/flora_250_data.dart';

/// Model representing botanical care profiles for plant species.
/// Used to auto-tailor IoT moisture thresholds and watering parameters.
class PlantSpeciesProfile {
  /// Uniform moisture spectrum thresholds across all species:
  /// - 0% to 9%: Wilting
  /// - 10% to 24%: Thirsty
  /// - 25% to 79%: Optimal
  /// - 80% to 100%: Overwater
  static const int kWiltingMax = 9;
  static const int kThirstyMin = 10;
  static const int kThirstyMax = 24;
  static const int kOptimalMin = 25;
  static const int kOptimalMax = 79;
  static const int kOverwaterMin = 80;

  final String speciesName;
  final String category;
  final int lowMoistureThreshold;  // 25 (% that triggers thirsty watering)
  final int highMoistureThreshold; // 79 (% upper optimal boundary)
  final int criticalMinMoisture;   // 10 (% below which wilting occurs, i.e. 0-9%)
  final int overwaterMaxMoisture;  // 80 (% at or above which overwatering occurs, i.e. 80-100%)
  final bool? _isIndoorOnly;
  final String recommendedCycle;
  final String sunlight;
  final String careSummary;

  const PlantSpeciesProfile({
    required this.speciesName,
    required this.category,
    int? lowMoistureThreshold,
    int? highMoistureThreshold,
    int? criticalMinMoisture,
    int? overwaterMaxMoisture,
    bool? isIndoorOnly,
    required this.recommendedCycle,
    required this.sunlight,
    required this.careSummary,
  })  : lowMoistureThreshold = kOptimalMin,
        highMoistureThreshold = kOptimalMax,
        criticalMinMoisture = 10,
        overwaterMaxMoisture = kOverwaterMin,
        _isIndoorOnly = isIndoorOnly;

  bool get isIndoorOnly => _isIndoorOnly ?? isSpeciesIndoorOnly(speciesName: speciesName, category: category);

  int get optimalMinMoisture => kOptimalMin;
  int get optimalMaxMoisture => kOptimalMax;

  /// Botanical classification helper: identifies plants that must remain indoors
  /// and cannot tolerate heavy rain or overflow.
  static bool isSpeciesIndoorOnly({required String speciesName, String? category}) {
    final lowerName = speciesName.toLowerCase();
    final lowerCat = (category ?? '').toLowerCase();

    // 1. All Succulents and Cacti: extreme root rot sensitivity to rain overflow
    if (lowerCat.contains('succulent') ||
        lowerCat.contains('cacti') ||
        lowerName.contains('cactus') ||
        lowerName.contains('cacti') ||
        lowerName.contains('succulent') ||
        lowerName.contains('sansevieria') ||
        lowerName.contains('snake plant') ||
        lowerName.contains('aloe') ||
        lowerName.contains('haworthia') ||
        lowerName.contains('echeveria') ||
        lowerName.contains('crassula') ||
        lowerName.contains('jade plant') ||
        lowerName.contains('kalanchoe') ||
        lowerName.contains('sedum') ||
        lowerName.contains('lithops') ||
        lowerName.contains('zz plant') ||
        lowerName.contains('zamioculcas')) {
      return true;
    }

    // 2. Sensitive indoor houseplants and tropicals prone to crown rot, foliar fungal rot, or waterlogging
    if (lowerName.contains('aglaonema') ||
        lowerName.contains('chinese evergreen') ||
        lowerName.contains('african violet') ||
        lowerName.contains('saintpaulia') ||
        lowerName.contains('calathea') ||
        lowerName.contains('maranta') ||
        lowerName.contains('prayer plant') ||
        lowerName.contains('ctenanthe') ||
        lowerName.contains('stromanthe') ||
        lowerName.contains('begonia') ||
        lowerName.contains('orchid') ||
        lowerName.contains('phalaenopsis') ||
        lowerName.contains('peperomia') ||
        lowerName.contains('anthurium') ||
        lowerName.contains('spathiphyllum') ||
        lowerName.contains('peace lily') ||
        lowerName.contains('ficus lyrata') ||
        lowerName.contains('fiddle leaf') ||
        lowerName.contains('maidenhair') ||
        lowerName.contains('adiantum')) {
      return true;
    }

    return false;
  }

  /// Comprehensive botanical species dictionary
  static final Map<String, PlantSpeciesProfile> profiles = {
    // 1. Succulents & Cacti (Drought-tolerant, prone to root rot)
    'Sansevieria trifasciata': const PlantSpeciesProfile(
      speciesName: 'Snake Plant (Sansevieria)',
      category: 'Succulent',
      lowMoistureThreshold: 15,
      highMoistureThreshold: 28,
      criticalMinMoisture: 10,
      overwaterMaxMoisture: 56,
      recommendedCycle: 'Allow soil to dry out deeply between cycles (10-14 days)',
      sunlight: 'Low to bright indirect light',
      careSummary: 'Tolerates low moisture; excess water causes root rot.',
    ),
    'Aloe barbadensis': const PlantSpeciesProfile(
      speciesName: 'Aloe Vera',
      category: 'Succulent',
      lowMoistureThreshold: 15,
      highMoistureThreshold: 32,
      criticalMinMoisture: 10,
      overwaterMaxMoisture: 58,
      recommendedCycle: 'Deep soaking every 2-3 weeks',
      sunlight: 'Bright direct to indirect sunlight',
      careSummary: 'Requires well-draining soil and dry intervals.',
    ),
    'Cactus': const PlantSpeciesProfile(
      speciesName: 'Desert Cactus',
      category: 'Succulent',
      lowMoistureThreshold: 12,
      highMoistureThreshold: 26,
      criticalMinMoisture: 8,
      overwaterMaxMoisture: 52,
      recommendedCycle: 'Monthly watering or when fully parched',
      sunlight: 'Full direct sunlight',
      careSummary: 'Very low water requirements; extreme drought adapted.',
    ),
    'Zamioculcas zamiifolia': const PlantSpeciesProfile(
      speciesName: 'ZZ Plant (Zamioculcas)',
      category: 'Succulent',
      lowMoistureThreshold: 15,
      highMoistureThreshold: 30,
      criticalMinMoisture: 10,
      overwaterMaxMoisture: 58,
      recommendedCycle: 'Allow soil to completely dry out; water every 2-3 weeks',
      sunlight: 'Low to moderate indirect light',
      careSummary: 'Underground rhizomes store water; highly sensitive to overwatering.',
    ),

    // 2. Moisture Loving & Tropical (High humidity & damp soil)
    'Monstera deliciosa': const PlantSpeciesProfile(
      speciesName: 'Monstera Deliciosa (Swiss Cheese Plant)',
      category: 'Tropical',
      lowMoistureThreshold: 32,
      highMoistureThreshold: 56,
      criticalMinMoisture: 22,
      overwaterMaxMoisture: 88,
      recommendedCycle: 'Keep soil evenly moist, water every 5-7 days',
      sunlight: 'Medium to bright indirect light',
      careSummary: 'Loves consistent mild dampness without waterlogging.',
    ),
    'Spathiphyllum': const PlantSpeciesProfile(
      speciesName: 'Peace Lily',
      category: 'Tropical',
      lowMoistureThreshold: 38,
      highMoistureThreshold: 62,
      criticalMinMoisture: 30,
      overwaterMaxMoisture: 95,
      recommendedCycle: 'Water as soon as topsoil begins drying (every 4-5 days)',
      sunlight: 'Low to medium indirect light',
      careSummary: 'Highly sensitive to under-watering; foliage wilts quickly below 30%.',
    ),
    'Nephrolepis exaltata': const PlantSpeciesProfile(
      speciesName: 'Boston Fern',
      category: 'Fern',
      lowMoistureThreshold: 42,
      highMoistureThreshold: 68,
      criticalMinMoisture: 34,
      overwaterMaxMoisture: 100,
      recommendedCycle: 'Maintain continuous moisture, mist frequently',
      sunlight: 'Filtered shade / indirect light',
      careSummary: 'Roots must never dry out completely; brown fronds occur below 34%.',
    ),

    // 3. Culinary Herbs & Vegetables
    'Ocimum basilicum': const PlantSpeciesProfile(
      speciesName: 'Sweet Basil',
      category: 'Herb',
      lowMoistureThreshold: 30,
      highMoistureThreshold: 55,
      criticalMinMoisture: 22,
      overwaterMaxMoisture: 88,
      recommendedCycle: 'Water every 3-4 days when soil feels dry to touch',
      sunlight: 'Full sun (6+ hours daily)',
      careSummary: 'Fast-growing herb needing regular hydration.',
    ),
    'Solanum lycopersicum': const PlantSpeciesProfile(
      speciesName: 'Tomato Plant',
      category: 'Vegetable',
      lowMoistureThreshold: 32,
      highMoistureThreshold: 58,
      criticalMinMoisture: 24,
      overwaterMaxMoisture: 90,
      recommendedCycle: 'Consistent deep watering during fruit development',
      sunlight: 'Full direct sun',
      careSummary: 'Irregular watering can cause blossom end rot.',
    ),

    // 4. Common Houseplants (Default balanced)
    'Epipremnum aureum': const PlantSpeciesProfile(
      speciesName: 'Golden Pothos (Devil\'s Ivy)',
      category: 'Houseplant',
      lowMoistureThreshold: 24,
      highMoistureThreshold: 48,
      criticalMinMoisture: 16,
      overwaterMaxMoisture: 80,
      recommendedCycle: 'Water every 7-10 days',
      sunlight: 'Low to moderate indirect light',
      careSummary: 'Hardy and forgiving; tolerates slight underwatering.',
    ),
    'Ficus lyrata': const PlantSpeciesProfile(
      speciesName: 'Fiddle Leaf Fig',
      category: 'Houseplant',
      lowMoistureThreshold: 26,
      highMoistureThreshold: 46,
      criticalMinMoisture: 18,
      overwaterMaxMoisture: 78,
      recommendedCycle: 'Water every 7-10 days when top 2 inches feel dry',
      sunlight: 'Bright filtered sunlight',
      careSummary: 'Sensitive to overwatering; drops leaves if waterlogged.',
    ),
  };

  /// Fallback profile for general unrecognized plant species
  static const PlantSpeciesProfile defaultProfile = PlantSpeciesProfile(
    speciesName: 'Standard Botanical Houseplant',
    category: 'General',
    lowMoistureThreshold: 26,
    highMoistureThreshold: 48,
    criticalMinMoisture: 18,
    overwaterMaxMoisture: 82,
    recommendedCycle: 'Water weekly when top 2 inches dry out',
    sunlight: 'Moderate indirect light',
    careSummary: 'Balanced threshold calibration suitable for most indoor potted plants.',
  );

  /// Resolves matching profile by fuzzy species matching
  static PlantSpeciesProfile resolveForSpecies(String? speciesOrName) {
    if (speciesOrName == null || speciesOrName.trim().isEmpty) {
      return defaultProfile;
    }

    // 1. First check verified FloraNet-250 Encyclopedia
    final flora = Flora250Data.findByNameOrSpecies(speciesOrName);
    if (flora != null) {
      return flora.toProfile();
    }

    // 2. Check internal profile cache
    final query = speciesOrName.toLowerCase();
    for (final entry in profiles.entries) {
      if (entry.key.toLowerCase().contains(query) ||
          entry.value.speciesName.toLowerCase().contains(query) ||
          query.contains(entry.key.toLowerCase())) {
        return entry.value;
      }
    }

    // Keyword matching fallbacks
    if (query.contains('snake') || query.contains('sansevieria') || query.contains('succulent') || query.contains('cactus') || query.contains('aloe')) {
      return profiles['Sansevieria trifasciata']!;
    }
    if (query.contains('zz') || query.contains('zamioculcas')) {
      return profiles['Zamioculcas zamiifolia']!;
    }
    if (query.contains('fern')) {
      return profiles['Nephrolepis exaltata']!;
    }
    if (query.contains('lily') || query.contains('peace')) {
      return profiles['Spathiphyllum']!;
    }
    if (query.contains('monstera')) {
      return profiles['Monstera deliciosa']!;
    }
    if (query.contains('herb') || query.contains('basil') || query.contains('mint')) {
      return profiles['Ocimum basilicum']!;
    }
    if (query.contains('tomato')) {
      return profiles['Solanum lycopersicum']!;
    }
    if (query.contains('ficus') || query.contains('fig')) {
      return profiles['Ficus lyrata']!;
    }
    if (query.contains('pothos') || query.contains('epipremnum')) {
      return profiles['Epipremnum aureum']!;
    }

    return defaultProfile;
  }
}
