import 'dart:io';
import 'package:flutter/material.dart';
import 'package:urbangreen/components/standard_app_bar.dart';
import 'package:urbangreen/constants.dart';
import 'package:urbangreen/screens/garden/plant_detail_screen.dart';
import 'package:urbangreen/services/plant_service.dart';

/// Comprehensive Botanical Species Diversity & Environmental Distribution Report
/// Analyzes garden biodiversity, indoor vs. outdoor micro-environments,
/// and moisture requirement zoning using 100% existing in-memory plant records.
class SpeciesDistributionReportScreen extends StatefulWidget {
  const SpeciesDistributionReportScreen({super.key});

  @override
  State<SpeciesDistributionReportScreen> createState() =>
      _SpeciesDistributionReportScreenState();
}

class _SpeciesDistributionReportScreenState
    extends State<SpeciesDistributionReportScreen> {
  final PlantService _plantService = PlantService();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
      appBar: const StandardAppBar(
        title: 'Species & Environment',
        subtitle: 'Biodiversity, zones & moisture requirement profiles',
        toolbarHeight: 68,
      ),
      body: AnimatedBuilder(
        animation: _plantService,
        builder: (context, _) {
          final plants = _plantService.myPlants;

          if (plants.isEmpty) {
            return _buildEmptyState(isDark);
          }

          // Analytics computations
          final totalPlants = plants.length;
          final uniqueSpeciesCount =
              plants.map((p) => p.species.trim().toLowerCase()).toSet().length;

          final indoorPlants = plants.where((p) => p.isIndoor).toList();
          final outdoorPlants = plants.where((p) => !p.isIndoor).toList();

          final int indoorCount = indoorPlants.length;
          final int outdoorCount = outdoorPlants.length;
          final double indoorRatio = totalPlants > 0 ? indoorCount / totalPlants : 0.0;
          final double outdoorRatio = totalPlants > 0 ? outdoorCount / totalPlants : 0.0;

          // Moisture requirement zoning:
          // Low (<30%), Moderate (30-60%), High (>60%)
          final lowMoisturePlants = plants.where((p) => p.optimalMaxMoisture <= 35).toList();
          final highMoisturePlants = plants.where((p) => p.optimalMinMoisture >= 55).toList();
          final moderateMoisturePlants = plants
              .where((p) => !lowMoisturePlants.contains(p) && !highMoisturePlants.contains(p))
              .toList();

          // Care cadence frequency:
          final frequentPlants = plants.where((p) => p.wateringIntervalDays <= 3).toList();
          final weeklyPlants = plants.where((p) => p.wateringIntervalDays > 3 && p.wateringIntervalDays <= 7).toList();
          final lowMaintenancePlants = plants.where((p) => p.wateringIntervalDays > 7).toList();

          // Species frequency map:
          final Map<String, int> speciesFrequency = {};
          for (final p in plants) {
            final sName = p.species.trim().isNotEmpty ? p.species.trim() : 'Unspecified Species';
            speciesFrequency[sName] = (speciesFrequency[sName] ?? 0) + 1;
          }
          final sortedSpecies = speciesFrequency.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          return SingleChildScrollView(
            padding: const EdgeInsets.all(kDefaultPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Biodiversity Hero Card
                _buildDiversityHero(
                  totalPlants: totalPlants,
                  uniqueSpecies: uniqueSpeciesCount,
                  isDark: isDark,
                ),
                const SizedBox(height: 18),

                // 2. Indoor vs Outdoor Environmental Allocation
                _buildEnvironmentCard(
                  indoorCount: indoorCount,
                  outdoorCount: outdoorCount,
                  indoorRatio: indoorRatio,
                  outdoorRatio: outdoorRatio,
                  isDark: isDark,
                ),
                const SizedBox(height: 18),

                // 3. Moisture Requirement Zones (Arid vs Temperate vs Tropical)
                _buildMoistureZoningCard(
                  lowCount: lowMoisturePlants.length,
                  moderateCount: moderateMoisturePlants.length,
                  highCount: highMoisturePlants.length,
                  total: totalPlants,
                  isDark: isDark,
                ),
                const SizedBox(height: 18),

                // 4. Care Cadence & Watering Frequency Profile
                _buildCareCadenceCard(
                  frequentCount: frequentPlants.length,
                  weeklyCount: weeklyPlants.length,
                  lowMaintenanceCount: lowMaintenancePlants.length,
                  total: totalPlants,
                  isDark: isDark,
                ),
                const SizedBox(height: 18),

                // 5. Species Breakdown Registry
                Text(
                  'Species Representation (${sortedSpecies.length} varieties)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: sortedSpecies.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) {
                    final item = sortedSpecies[idx];
                    final matchingPlants = plants.where((p) => p.species.trim() == item.key).toList();
                    final samplePlant = matchingPlants.first;

                    return Card(
                      color: isDark ? kDarkCardColor : kSurfaceColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: isDark ? const BorderSide(color: kDarkBorderSubtle) : BorderSide.none,
                      ),
                      elevation: isDark ? 0 : 1,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: _buildPlantThumbnail(samplePlant.imageUrl),
                          ),
                        ),
                        title: Text(
                          item.key,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: isDark ? kDarkTextPrimary : kTextPrimary,
                          ),
                        ),
                        subtitle: Text(
                          '${matchingPlants.length} specimen(s) • ${samplePlant.isIndoor ? "Indoor" : "Outdoor"} • Req: ${samplePlant.optimalMinMoisture}%-${samplePlant.optimalMaxMoisture}%',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? kDarkTextSecondary : kTextSecondary,
                          ),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: kPrimaryColor.withValues(alpha: isDark ? 0.25 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${((matchingPlants.length / totalPlants) * 100).toStringAsFixed(0)}%',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: kPrimaryColor,
                            ),
                          ),
                        ),
                        onTap: () {
                          if (matchingPlants.isNotEmpty) {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PlantDetailScreen(
                                  plant: matchingPlants.first,
                                  onDelete: (p) => _plantService.deletePlant(p.id),
                                  onUpdate: (p) => _plantService.updatePlant(p),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildDiversityHero({
    required int totalPlants,
    required int uniqueSpecies,
    required bool isDark,
  }) {
    final double diversityRatio = totalPlants > 0 ? (uniqueSpecies / totalPlants) : 1.0;
    String diversityRating = 'High Biodiversity';
    Color ratingColor = const Color(0xFF16A34A);

    if (diversityRatio < 0.4) {
      diversityRating = 'Focused Cultivar';
      ratingColor = const Color(0xFF2563EB);
    } else if (diversityRatio < 0.7) {
      diversityRating = 'Balanced Garden';
      ratingColor = const Color(0xFF0D9488);
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            isDark ? kDarkSurfaceColor : const Color(0xFFE8F5E9),
            isDark ? kDarkCardColor : const Color(0xFFC8E6C9),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? kDarkBorderSubtle : const Color(0xFFA5D6A7),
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
                  const Icon(Icons.forest_rounded, color: kPrimaryColor, size: 24),
                  const SizedBox(width: 8),
                  Text(
                    'Biodiversity Index',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: ratingColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ratingColor.withValues(alpha: 0.3)),
                ),
                child: Text(
                  diversityRating,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: ratingColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildMetricTile(
                  label: 'Total Specimens',
                  value: '$totalPlants',
                  icon: Icons.yard_rounded,
                  color: kPrimaryColor,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricTile(
                  label: 'Unique Species',
                  value: '$uniqueSpecies',
                  icon: Icons.category_rounded,
                  color: const Color(0xFF0288D1),
                  isDark: isDark,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? kDarkBackgroundColor.withValues(alpha: 0.6) : Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
                Text(
                  label,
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
    );
  }

  Widget _buildEnvironmentCard({
    required int indoorCount,
    required int outdoorCount,
    required double indoorRatio,
    required double outdoorRatio,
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
                Text(
                  'Micro-Environment Allocation',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
                const Icon(Icons.home_work_outlined, color: kPrimaryColor, size: 20),
              ],
            ),
            const SizedBox(height: 14),
            // Multi-segment progress bar
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    if (indoorRatio > 0)
                      Expanded(
                        flex: (indoorRatio * 100).toInt(),
                        child: Container(color: const Color(0xFF2E7D32)),
                      ),
                    if (outdoorRatio > 0)
                      Expanded(
                        flex: (outdoorRatio * 100).toInt(),
                        child: Container(color: const Color(0xFFF59E0B)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildLegendItem(
                  color: const Color(0xFF2E7D32),
                  label: 'Indoor Specimens',
                  count: '$indoorCount (${(indoorRatio * 100).toStringAsFixed(0)}%)',
                  isDark: isDark,
                ),
                _buildLegendItem(
                  color: const Color(0xFFF59E0B),
                  label: 'Outdoor / Balcony',
                  count: '$outdoorCount (${(outdoorRatio * 100).toStringAsFixed(0)}%)',
                  isDark: isDark,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMoistureZoningCard({
    required int lowCount,
    required int moderateCount,
    required int highCount,
    required int total,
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
                Text(
                  'Hydration Requirement Zoning',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
                const Icon(Icons.water_drop_outlined, color: Color(0xFF0288D1), size: 20),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Botanical water affinity based on optimal soil moisture target intervals.',
              style: TextStyle(fontSize: 11.5, color: isDark ? kDarkTextSecondary : kTextSecondary),
            ),
            const SizedBox(height: 16),
            _buildZoneRow(
              title: 'Arid / Succulents (Opt ≤ 35%)',
              count: lowCount,
              total: total,
              color: const Color(0xFFF97316),
              icon: Icons.wb_sunny_outlined,
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _buildZoneRow(
              title: 'Temperate Foliage (Opt 36%–54%)',
              count: moderateCount,
              total: total,
              color: const Color(0xFF10B981),
              icon: Icons.grass_rounded,
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _buildZoneRow(
              title: 'Tropical / Moist (Opt ≥ 55%)',
              count: highCount,
              total: total,
              color: const Color(0xFF06B6D4),
              icon: Icons.water_rounded,
              isDark: isDark,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildZoneRow({
    required String title,
    required int count,
    required int total,
    required Color color,
    required IconData icon,
    required bool isDark,
  }) {
    final double pct = total > 0 ? (count / total) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 16),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
              ],
            ),
            Text(
              '$count plants (${(pct * 100).toStringAsFixed(0)}%)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: pct,
          backgroundColor: isDark ? Colors.white10 : Colors.grey.shade100,
          valueColor: AlwaysStoppedAnimation<Color>(color),
          borderRadius: BorderRadius.circular(4),
          minHeight: 6,
        ),
      ],
    );
  }

  Widget _buildCareCadenceCard({
    required int frequentCount,
    required int weeklyCount,
    required int lowMaintenanceCount,
    required int total,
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
                Text(
                  'Care Cadence Distribution',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? kDarkTextPrimary : kTextPrimary,
                  ),
                ),
                const Icon(Icons.schedule_rounded, color: Color(0xFF8B5CF6), size: 20),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Scheduled irrigation frequency across collection.',
              style: TextStyle(fontSize: 11.5, color: isDark ? kDarkTextSecondary : kTextSecondary),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _buildCadencePill(
                    label: 'High (≤3d)',
                    count: frequentCount,
                    color: const Color(0xFFEF4444),
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildCadencePill(
                    label: 'Standard (4-7d)',
                    count: weeklyCount,
                    color: const Color(0xFF3B82F6),
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildCadencePill(
                    label: 'Drought (>7d)',
                    count: lowMaintenanceCount,
                    color: const Color(0xFF10B981),
                    isDark: isDark,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCadencePill({
    required String label,
    required int count,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: isDark ? kDarkTextSecondary : kTextSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem({
    required Color color,
    required String label,
    required String count,
    required bool isDark,
  }) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? kDarkTextSecondary : kTextSecondary,
              ),
            ),
            Text(
              count,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? kDarkTextPrimary : kTextPrimary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.park_outlined, size: 64, color: isDark ? Colors.white24 : Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              'No Botanical Specimens in Sanctuary',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: isDark ? kDarkTextPrimary : kTextPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              'Add plants to your garden to automatically generate species diversity, microclimate and moisture zone distribution analytics.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: isDark ? kDarkTextSecondary : kTextSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlantThumbnail(String imageUrl) {
    if (imageUrl.startsWith('http')) {
      return Image.network(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _thumbnailPlaceholder(),
      );
    } else if (imageUrl.startsWith('assets/')) {
      return Image.asset(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _thumbnailPlaceholder(),
      );
    } else if (imageUrl.isNotEmpty) {
      final file = File(imageUrl);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _thumbnailPlaceholder(),
        );
      }
    }
    return _thumbnailPlaceholder();
  }

  Widget _thumbnailPlaceholder() {
    return Container(
      color: kPrimaryColor.withValues(alpha: 0.1),
      child: const Icon(Icons.eco, color: kPrimaryColor, size: 20),
    );
  }
}
