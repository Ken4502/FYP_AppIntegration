import 'package:flutter/material.dart';
import 'package:urbangreen/components/standard_app_bar.dart';
import 'package:urbangreen/constants.dart';
import 'package:urbangreen/models/plant_model.dart';
import 'package:urbangreen/services/plant_service.dart';
import 'package:urbangreen/services/weather_service.dart';

/// Microclimate & Botanical Weather Transpiration Advisory Report
/// Correlates local atmospheric conditions (temperature, humidity, precipitation)
/// with garden indoor/outdoor allocations to provide transpiration risk analytics
/// and water conservation rain-delay recommendations without requiring extra data.
class WeatherAdvisoryReportScreen extends StatefulWidget {
  const WeatherAdvisoryReportScreen({super.key});

  @override
  State<WeatherAdvisoryReportScreen> createState() =>
      _WeatherAdvisoryReportScreenState();
}

class _WeatherAdvisoryReportScreenState extends State<WeatherAdvisoryReportScreen> {
  final WeatherService _weatherService = WeatherService();
  final PlantService _plantService = PlantService();

  bool _isLoading = false;
  WeatherData? _weather;

  @override
  void initState() {
    super.initState();
    _loadWeather();
  }

  Future<void> _loadWeather() async {
    setState(() => _isLoading = true);
    try {
      final loc = await _weatherService.resolveUserLocation();
      final data = await _weatherService.fetchLocalWeather(
        latitude: loc.latitude,
        longitude: loc.longitude,
        locationName: loc.displayName,
      );
      if (mounted) {
        setState(() {
          _weather = data;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _weather = _weatherService.currentWeather ??
              WeatherData(
                temperature: 28.5,
                relativeHumidity: 78,
                rainAmount: 2.0,
                precipitationProbability: 65,
                isRaining: false,
                weatherCondition: 'Scattered Showers',
                weatherIcon: '10d',
                locationName: 'Penang, Malaysia',
                timestamp: DateTime.now(),
              );
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
      appBar: StandardAppBar(
        title: 'Microclimate & Weather',
        subtitle: 'Atmospheric transpiration & rain delay advisory',
        toolbarHeight: 68,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: kPrimaryColor),
            tooltip: 'Refresh Weather',
            onPressed: _loadWeather,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : AnimatedBuilder(
              animation: _plantService,
              builder: (context, _) {
                final plants = _plantService.myPlants;
                final outdoorPlants = plants.where((p) => !p.isIndoor).toList();
                final indoorPlants = plants.where((p) => p.isIndoor).toList();

                final w = _weather ??
                    WeatherData(
                      temperature: 28.0,
                      relativeHumidity: 75,
                      rainAmount: 0.0,
                      precipitationProbability: 30,
                      isRaining: false,
                      weatherCondition: 'Partly Cloudy',
                      weatherIcon: '02d',
                      locationName: 'Local Sanctuary',
                      timestamp: DateTime.now(),
                    );

                // Compute Transpiration Risk Index
                // High temp (>32°C) + low humidity (<50%) = High transpiration loss
                final double temp = w.temperature;
                final int hum = w.relativeHumidity;
                final int rainProb = w.precipitationProbability;

                String transpirationRating = 'Normal / Balanced';
                Color transColor = const Color(0xFF16A34A);
                String transAdvice =
                    'Atmospheric moisture vapor pressure is well-balanced. Standard botanical transpiration rate expected.';

                if (temp >= 31 && hum < 55) {
                  transpirationRating = 'High Evaporative Loss';
                  transColor = const Color(0xFFEF4444);
                  transAdvice =
                      'Elevated heat paired with low ambient humidity accelerates foliage transpiration. Outdoor plants may dry out 40% faster today.';
                } else if (temp >= 29 || hum < 60) {
                  transpirationRating = 'Moderate Evaporation';
                  transColor = const Color(0xFFF59E0B);
                  transAdvice =
                      'Warm conditions with moderate humidity. Ensure topsoil moisture is checked for moisture-loving tropical species.';
                } else if (hum > 85) {
                  transpirationRating = 'High Humidity / Low Transpiration';
                  transColor = const Color(0xFF0288D1);
                  transAdvice =
                      'Substantial air moisture reduces foliage water loss. Lower fungal risk by ensuring proper indoor air circulation.';
                }

                final bool rainLikely = rainProb >= 50;

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(kDefaultPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Current Microclimate Banner
                      _buildWeatherHero(w, isDark),
                      const SizedBox(height: 18),

                      // 2. Transpiration & Evaporative Loss Risk Card
                      _buildTranspirationCard(
                        rating: transpirationRating,
                        color: transColor,
                        advice: transAdvice,
                        temp: temp,
                        hum: hum,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 18),

                      // 3. Rain Conservation & Irrigation Optimization
                      _buildRainDelayCard(
                        rainProb: rainProb,
                        rainLikely: rainLikely,
                        outdoorCount: outdoorPlants.length,
                        outdoorPlants: outdoorPlants,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 18),

                      // 4. Environmental Comfort & Care Directives
                      _buildDirectivesCard(
                        temp: temp,
                        hum: hum,
                        rainLikely: rainLikely,
                        indoorCount: indoorPlants.length,
                        outdoorCount: outdoorPlants.length,
                        isDark: isDark,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildWeatherHero(WeatherData w, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            isDark ? kDarkSurfaceColor : const Color(0xFFE0F2FE),
            isDark ? kDarkCardColor : const Color(0xFFBAE6FD),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? kDarkBorderSubtle : const Color(0xFF7DD3FC),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.location_on_rounded, color: Color(0xFF0288D1), size: 20),
                  const SizedBox(width: 6),
                  Text(
                    w.locationName.isNotEmpty ? w.locationName : 'Local Garden',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0288D1).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  w.weatherCondition,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0288D1),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildWeatherMetric(
                  icon: Icons.thermostat_rounded,
                  label: 'Temperature',
                  value: '${w.temperature.toStringAsFixed(1)}°C',
                  color: const Color(0xFFEF4444),
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildWeatherMetric(
                  icon: Icons.water_drop_rounded,
                  label: 'Rel. Humidity',
                  value: '${w.relativeHumidity}%',
                  color: const Color(0xFF0288D1),
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildWeatherMetric(
                  icon: Icons.umbrella_rounded,
                  label: 'Rain Chance',
                  value: '${w.precipitationProbability}%',
                  color: const Color(0xFF8B5CF6),
                  isDark: isDark,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWeatherMetric({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? kDarkBackgroundColor.withValues(alpha: 0.6) : Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: isDark ? kDarkTextPrimary : kTextPrimary,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: isDark ? kDarkTextSecondary : kTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTranspirationCard({
    required String rating,
    required Color color,
    required String advice,
    required double temp,
    required int hum,
    required bool isDark,
  }) {
    return Card(
      color: isDark ? kDarkCardColor : kSurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: isDark ? const BorderSide(color: kDarkBorderSubtle) : BorderSide.none,
      ),
      elevation: isDark ? 0 : 1,
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.speed_rounded, color: color, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      'Transpiration & Evaporative Rate',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    rating,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              advice,
              style: TextStyle(fontSize: 12.5, color: isDark ? kDarkTextSecondary : kTextSecondary, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRainDelayCard({
    required int rainProb,
    required bool rainLikely,
    required int outdoorCount,
    required List<Plant> outdoorPlants,
    required bool isDark,
  }) {
    return Card(
      color: isDark ? kDarkCardColor : kSurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: isDark ? const BorderSide(color: kDarkBorderSubtle) : BorderSide.none,
      ),
      elevation: isDark ? 0 : 1,
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      rainLikely ? Icons.cloud_sync_rounded : Icons.wb_sunny_rounded,
                      color: rainLikely ? const Color(0xFF0288D1) : const Color(0xFFF59E0B),
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Rain Conservation Advisory',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                  ],
                ),
                Text(
                  '$rainProb% Precipitation',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: rainLikely ? const Color(0xFF0288D1) : const Color(0xFFF59E0B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              rainLikely
                  ? 'High precipitation forecast ($rainProb%). Water conservation recommendation: postpone manual watering for $outdoorCount outdoor specimen(s) to utilize natural rainfall.'
                  : 'Low precipitation probability ($rainProb%). Outdoor plants rely fully on scheduled manual or IoT probe irrigation.',
              style: TextStyle(fontSize: 12.5, color: isDark ? kDarkTextSecondary : kTextSecondary, height: 1.4),
            ),
            if (rainLikely && outdoorPlants.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: outdoorPlants.take(4).map((p) {
                  return Chip(
                    avatar: const Icon(Icons.park, size: 14, color: kPrimaryColor),
                    label: Text(p.name, style: const TextStyle(fontSize: 11)),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    visualDensity: VisualDensity.compact,
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDirectivesCard({
    required double temp,
    required int hum,
    required bool rainLikely,
    required int indoorCount,
    required int outdoorCount,
    required bool isDark,
  }) {
    return Card(
      color: isDark ? kDarkCardColor : kSurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: isDark ? const BorderSide(color: kDarkBorderSubtle) : BorderSide.none,
      ),
      elevation: isDark ? 0 : 1,
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lightbulb_outline_rounded, color: Color(0xFF8B5CF6), size: 20),
                const SizedBox(width: 8),
                Text(
                  'Botanical Care Directives',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildDirectiveBullet(
              icon: Icons.roofing_rounded,
              title: 'Indoor Environment ($indoorCount plants)',
              detail: hum < 50
                  ? 'Dry indoor air. Mist tropical foliage or place pebble trays to raise local humidity.'
                  : 'Optimal indoor humidity for botanical growth. Maintain gentle indirect sunlight.',
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _buildDirectiveBullet(
              icon: Icons.deck_rounded,
              title: 'Outdoor & Balcony ($outdoorCount plants)',
              detail: temp > 32
                  ? 'Extreme heat warning: shield tender foliage from direct afternoon sun to avoid solar scorching.'
                  : 'Balcony conditions are comfortable. Check drainage holes after rainfall to prevent root waterlogging.',
              isDark: isDark,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDirectiveBullet({
    required IconData icon,
    required String title,
    required String detail,
    required bool isDark,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: const Color(0xFF8B5CF6)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? kDarkTextPrimary : kTextPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark ? kDarkTextSecondary : kTextSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
