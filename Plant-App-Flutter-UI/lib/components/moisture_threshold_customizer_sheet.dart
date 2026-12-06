import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants.dart';

/// Immutable 3-point threshold configuration defining the 4 soil moisture tiers:
/// - Wilting:    0% .. (wiltingEnd - 1)%
/// - Thirsty:    wiltingEnd% .. (thirstyEnd - 1)%
/// - Optimal:    thirstyEnd% .. (overwaterStart - 1)%
/// - Overwater:  overwaterStart% .. 100%
class MoistureThresholdConfig {
  static const int defaultPoint1 = 10; // Wilting: 0-9%
  static const int defaultPoint2 = 25; // Thirsty: 10-24%
  static const int defaultPoint3 = 80; // Optimal: 25-79%, Overwater: 80-100%
  static const int minGap = 2;

  final int point1; // Boundary between Wilting and Thirsty
  final int point2; // Boundary between Thirsty and Optimal
  final int point3; // Boundary between Optimal and Overwater

  const MoistureThresholdConfig({
    this.point1 = defaultPoint1,
    this.point2 = defaultPoint2,
    this.point3 = defaultPoint3,
  });

  bool get isDefault =>
      point1 == defaultPoint1 && point2 == defaultPoint2 && point3 == defaultPoint3;

  int get wiltingMax => point1 - 1;
  int get thirstyMin => point1;
  int get thirstyMax => point2 - 1;
  int get optimalMin => point2;
  int get optimalMax => point3 - 1;
  int get overwaterMin => point3;

  String get wiltingRangeLabel => '0-$wiltingMax%';
  String get thirstyRangeLabel => '$thirstyMin-$thirstyMax%';
  String get optimalRangeLabel => '$optimalMin-$optimalMax%';
  String get overwaterRangeLabel => '$overwaterMin-100%';

  /// Validates that points never cross and preserve at least [minGap]% per band.
  static String? validatePoints(int? p1, int? p2, int? p3) {
    if (p1 == null || p2 == null || p3 == null) {
      return 'Enter valid whole percentages for all 3 threshold points.';
    }
    if (p1 < minGap || p1 > 98 - (minGap * 2)) {
      return 'Point 1 (Thirsty start) must be between $minGap% and ${98 - minGap * 2}%.';
    }
    if (p2 < p1 + minGap) {
      return 'Point 2 (Optimal start) cannot cross Point 1 (must be at least ${p1 + minGap}%).';
    }
    if (p3 < p2 + minGap) {
      return 'Point 3 (Overwater start) cannot cross Point 2 (must be at least ${p2 + minGap}%).';
    }
    if (p3 > 98) {
      return 'Point 3 (Overwater start) must be 98% or below.';
    }
    return null;
  }
}

/// Shows the interactive 3-point soil moisture customization bottom sheet.
Future<void> showMoistureThresholdCustomizerSheet(
  BuildContext context, {
  required String plantName,
  required int initialPoint1,
  required int initialPoint2,
  required int initialPoint3,
  required Future<void> Function(MoistureThresholdConfig config) onConfirm,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => MoistureThresholdCustomizerSheet(
      plantName: plantName,
      initialPoint1: initialPoint1,
      initialPoint2: initialPoint2,
      initialPoint3: initialPoint3,
      onConfirm: onConfirm,
    ),
  );
}

class MoistureThresholdCustomizerSheet extends StatefulWidget {
  final String plantName;
  final int initialPoint1;
  final int initialPoint2;
  final int initialPoint3;
  final Future<void> Function(MoistureThresholdConfig config) onConfirm;

  const MoistureThresholdCustomizerSheet({
    super.key,
    required this.plantName,
    required this.initialPoint1,
    required this.initialPoint2,
    required this.initialPoint3,
    required this.onConfirm,
  });

  @override
  State<MoistureThresholdCustomizerSheet> createState() =>
      _MoistureThresholdCustomizerSheetState();
}

class _MoistureThresholdCustomizerSheetState
    extends State<MoistureThresholdCustomizerSheet> {
  late int _p1;
  late int _p2;
  late int _p3;

  late final TextEditingController _p1Controller;
  late final TextEditingController _p2Controller;
  late final TextEditingController _p3Controller;

  late final FocusNode _p1Focus;
  late final FocusNode _p2Focus;
  late final FocusNode _p3Focus;

  String? _validationError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _p1 = widget.initialPoint1.clamp(2, 94);
    _p2 = widget.initialPoint2.clamp(_p1 + 2, 96);
    _p3 = widget.initialPoint3.clamp(_p2 + 2, 98);

    _p1Controller = TextEditingController(text: _p1.toString());
    _p2Controller = TextEditingController(text: _p2.toString());
    _p3Controller = TextEditingController(text: _p3.toString());

    _p1Focus = FocusNode()..addListener(() => _onFieldFocusChanged(1, _p1Focus));
    _p2Focus = FocusNode()..addListener(() => _onFieldFocusChanged(2, _p2Focus));
    _p3Focus = FocusNode()..addListener(() => _onFieldFocusChanged(3, _p3Focus));
  }

  @override
  void dispose() {
    _p1Controller.dispose();
    _p2Controller.dispose();
    _p3Controller.dispose();
    _p1Focus.dispose();
    _p2Focus.dispose();
    _p3Focus.dispose();
    super.dispose();
  }

  void _syncControllersFromPoints() {
    if (_p1Controller.text != _p1.toString()) {
      _p1Controller.value = TextEditingValue(
        text: _p1.toString(),
        selection: TextSelection.collapsed(offset: _p1.toString().length),
      );
    }
    if (_p2Controller.text != _p2.toString()) {
      _p2Controller.value = TextEditingValue(
        text: _p2.toString(),
        selection: TextSelection.collapsed(offset: _p2.toString().length),
      );
    }
    if (_p3Controller.text != _p3.toString()) {
      _p3Controller.value = TextEditingValue(
        text: _p3.toString(),
        selection: TextSelection.collapsed(offset: _p3.toString().length),
      );
    }
  }

  void _onSliderChanged(int newP1, int newP2, int newP3) {
    setState(() {
      _p1 = newP1;
      _p2 = newP2;
      _p3 = newP3;
      _validationError = null;
      _syncControllersFromPoints();
    });
  }

  void _onFieldFocusChanged(int index, FocusNode node) {
    if (!node.hasFocus) {
      // If user left the field empty or crossed, re-sync cleanly to clamped state
      _validateAndSyncAllInputs();
    }
  }

  void _onTextInputChanged(int pointIndex, String raw) {
    final v1 = int.tryParse(_p1Controller.text.trim());
    final v2 = int.tryParse(_p2Controller.text.trim());
    final v3 = int.tryParse(_p3Controller.text.trim());

    final candidateP1 = pointIndex == 1 ? v1 : _p1;
    final candidateP2 = pointIndex == 2 ? v2 : _p2;
    final candidateP3 = pointIndex == 3 ? v3 : _p3;

    final err = MoistureThresholdConfig.validatePoints(
      candidateP1,
      candidateP2,
      candidateP3,
    );

    setState(() {
      _validationError = err;
      if (err == null) {
        _p1 = candidateP1!;
        _p2 = candidateP2!;
        _p3 = candidateP3!;
      }
    });
  }

  void _validateAndSyncAllInputs() {
    final v1 = int.tryParse(_p1Controller.text.trim());
    final v2 = int.tryParse(_p2Controller.text.trim());
    final v3 = int.tryParse(_p3Controller.text.trim());
    final err = MoistureThresholdConfig.validatePoints(v1, v2, v3);
    if (err == null) {
      setState(() {
        _p1 = v1!;
        _p2 = v2!;
        _p3 = v3!;
        _validationError = null;
      });
    } else {
      setState(() {
        _validationError = err;
      });
    }
  }

  void _resetToDefault() {
    FocusScope.of(context).unfocus();
    setState(() {
      _p1 = MoistureThresholdConfig.defaultPoint1;
      _p2 = MoistureThresholdConfig.defaultPoint2;
      _p3 = MoistureThresholdConfig.defaultPoint3;
      _validationError = null;
      _syncControllersFromPoints();
    });
  }

  Future<void> _confirmCustomization() async {
    FocusScope.of(context).unfocus();
    final v1 = int.tryParse(_p1Controller.text.trim());
    final v2 = int.tryParse(_p2Controller.text.trim());
    final v3 = int.tryParse(_p3Controller.text.trim());
    final err = MoistureThresholdConfig.validatePoints(v1, v2, v3);

    if (err != null) {
      setState(() => _validationError = err);
      return;
    }

    setState(() {
      _p1 = v1!;
      _p2 = v2!;
      _p3 = v3!;
      _validationError = null;
      _isSaving = true;
    });

    try {
      await widget.onConfirm(
        MoistureThresholdConfig(point1: _p1, point2: _p2, point3: _p3),
      );
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _validationError = 'Failed to save levels: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final config = MoistureThresholdConfig(point1: _p1, point2: _p2, point3: _p3);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        decoration: BoxDecoration(
          color: isDark ? kDarkCardColor : kSurfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),

              // Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: kPrimaryColor.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.tune_rounded, color: kPrimaryColor, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Customize Soil Moisture Levels',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? kDarkTextPrimary : kTextPrimary,
                            ),
                          ),
                          Text(
                            'Calibrate the 4 hydration tiers for ${widget.plantName}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? kDarkTextSecondary : kTextSecondary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 18),

              // Scrollable Main Content
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. Live 4-Tier Range Preview Cards
                      Row(
                        children: [
                          _buildZoneCard(
                            label: 'Wilting',
                            range: config.wiltingRangeLabel,
                            color: const Color(0xFFDC2626),
                            isDark: isDark,
                          ),
                          const SizedBox(width: 6),
                          _buildZoneCard(
                            label: 'Thirsty',
                            range: config.thirstyRangeLabel,
                            color: const Color(0xFFD97706),
                            isDark: isDark,
                          ),
                          const SizedBox(width: 6),
                          _buildZoneCard(
                            label: 'Optimal',
                            range: config.optimalRangeLabel,
                            color: const Color(0xFF16A34A),
                            isDark: isDark,
                          ),
                          const SizedBox(width: 6),
                          _buildZoneCard(
                            label: 'Overwater',
                            range: config.overwaterRangeLabel,
                            color: const Color(0xFFB91C1C),
                            isDark: isDark,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // 2. 3-Point Non-Crossing Interactive Slider
                      Text(
                        'Adjust the 3 Moisture Threshold Points (%)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Drag the 3 markers along the bar. Markers cannot cross each other.',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? kDarkTextSecondary : kTextSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),

                      ThreePointMoistureSlider(
                        point1: _p1,
                        point2: _p2,
                        point3: _p3,
                        minGap: MoistureThresholdConfig.minGap,
                        onChanged: _onSliderChanged,
                      ),
                      const SizedBox(height: 18),

                      // 3. Synchronized Text Inputs for Each of the 3 Points
                      Text(
                        'Direct Percentage Inputs (Synced Live with Slider)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),

                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildPointTextField(
                              controller: _p1Controller,
                              focusNode: _p1Focus,
                              title: 'Point 1',
                              caption: 'Thirsty starts at',
                              accentColor: const Color(0xFFDC2626),
                              isDark: isDark,
                              onChanged: (v) => _onTextInputChanged(1, v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildPointTextField(
                              controller: _p2Controller,
                              focusNode: _p2Focus,
                              title: 'Point 2',
                              caption: 'Optimal starts at',
                              accentColor: const Color(0xFFD97706),
                              isDark: isDark,
                              onChanged: (v) => _onTextInputChanged(2, v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildPointTextField(
                              controller: _p3Controller,
                              focusNode: _p3Focus,
                              title: 'Point 3',
                              caption: 'Overwater starts',
                              accentColor: const Color(0xFFB91C1C),
                              isDark: isDark,
                              onChanged: (v) => _onTextInputChanged(3, v),
                            ),
                          ),
                        ],
                      ),

                      if (_validationError != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: kStatusDanger.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: kStatusDanger.withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded, size: 16, color: kStatusDanger),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _validationError!,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: kStatusDanger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // 4. Bottom Sticky Bar: Reset to Default + Confirmation of Customization
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  color: isDark ? kDarkSurfaceColor : kBackgroundColor,
                  border: Border(
                    top: BorderSide(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: OutlinedButton.icon(
                        key: const Key('resetMoistureDefaultsBtn'),
                        onPressed: _isSaving ? null : _resetToDefault,
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Reset to Default',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark ? kDarkTextPrimary : kTextPrimary,
                          side: BorderSide(color: isDark ? kDarkBorderSubtle : Colors.grey.shade400),
                          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 5,
                      child: ElevatedButton.icon(
                        key: const Key('confirmMoistureCustomBtn'),
                        onPressed: (_isSaving || _validationError != null) ? null : _confirmCustomization,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.check_circle_rounded, size: 18),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _isSaving ? 'Saving...' : 'Confirm Customization',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimaryColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildZoneCard({
    required String label,
    required String range,
    required Color color,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              range,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: isDark ? kDarkTextPrimary : kTextPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPointTextField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String title,
    required String caption,
    required Color accentColor,
    required bool isDark,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? kDarkSurfaceColor : kBackgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: accentColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Text(
                title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: accentColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            style: TextStyle(
              fontSize: 10,
              color: isDark ? kDarkTextSecondary : kTextSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            focusNode: focusNode,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            textAlign: TextAlign.center,
            onChanged: onChanged,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: isDark ? kDarkTextPrimary : kTextPrimary,
            ),
            decoration: InputDecoration(
              isDense: true,
              suffixText: '%',
              suffixStyle: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: accentColor,
              ),
              filled: true,
              fillColor: isDark ? kDarkCardColor : Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: accentColor.withValues(alpha: 0.4)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive horizontal 3-thumb multi-point slider for the 4 moisture tiers.
/// Guarantees that Thumb 1 < Thumb 2 < Thumb 3 with at least [minGap]% separation.
class ThreePointMoistureSlider extends StatefulWidget {
  final int point1;
  final int point2;
  final int point3;
  final int minGap;
  final void Function(int p1, int p2, int p3) onChanged;

  const ThreePointMoistureSlider({
    super.key,
    required this.point1,
    required this.point2,
    required this.point3,
    this.minGap = 2,
    required this.onChanged,
  });

  @override
  State<ThreePointMoistureSlider> createState() => _ThreePointMoistureSliderState();
}

class _ThreePointMoistureSliderState extends State<ThreePointMoistureSlider> {
  static const double _horizontalPadding = 18.0;
  int? _activeThumb; // 1, 2, or 3

  int _selectClosestThumb(double dx, double trackWidth) {
    final pct = (((dx - _horizontalPadding) / trackWidth) * 100.0).clamp(0.0, 100.0);
    final d1 = (pct - widget.point1).abs();
    final d2 = (pct - widget.point2).abs();
    final d3 = (pct - widget.point3).abs();

    if (d1 <= d2 && d1 <= d3) return 1;
    if (d2 <= d3) return 2;
    return 3;
  }

  void _updateFromDx(double dx, double trackWidth) {
    if (_activeThumb == null || trackWidth <= 0) return;
    final rawPct = (((dx - _horizontalPadding) / trackWidth) * 100.0).round();
    final gap = widget.minGap;

    int next1 = widget.point1;
    int next2 = widget.point2;
    int next3 = widget.point3;

    if (_activeThumb == 1) {
      next1 = rawPct.clamp(gap, widget.point2 - gap);
    } else if (_activeThumb == 2) {
      next2 = rawPct.clamp(widget.point1 + gap, widget.point3 - gap);
    } else if (_activeThumb == 3) {
      next3 = rawPct.clamp(widget.point2 + gap, 98);
    }

    if (next1 != widget.point1 || next2 != widget.point2 || next3 != widget.point3) {
      widget.onChanged(next1, next2, next3);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double totalWidth = constraints.maxWidth;
        final double trackWidth = math.max(10.0, totalWidth - (_horizontalPadding * 2));

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            setState(() {
              _activeThumb = _selectClosestThumb(details.localPosition.dx, trackWidth);
            });
            _updateFromDx(details.localPosition.dx, trackWidth);
          },
          onHorizontalDragUpdate: (details) {
            _updateFromDx(details.localPosition.dx, trackWidth);
          },
          onHorizontalDragEnd: (_) {
            setState(() => _activeThumb = null);
          },
          onTapDown: (details) {
            final chosen = _selectClosestThumb(details.localPosition.dx, trackWidth);
            setState(() => _activeThumb = chosen);
            _updateFromDx(details.localPosition.dx, trackWidth);
          },
          onTapUp: (_) {
            setState(() => _activeThumb = null);
          },
          child: SizedBox(
            height: 76,
            width: totalWidth,
            child: CustomPaint(
              painter: _ThreePointTrackPainter(
                p1: widget.point1,
                p2: widget.point2,
                p3: widget.point3,
                activeThumb: _activeThumb,
                horizontalPadding: _horizontalPadding,
                isDark: isDark,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ThreePointTrackPainter extends CustomPainter {
  final int p1;
  final int p2;
  final int p3;
  final int? activeThumb;
  final double horizontalPadding;
  final bool isDark;

  _ThreePointTrackPainter({
    required this.p1,
    required this.p2,
    required this.p3,
    required this.activeThumb,
    required this.horizontalPadding,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double trackLeft = horizontalPadding;
    final double trackWidth = size.width - (horizontalPadding * 2);
    final double centerY = size.height * 0.56;
    const double trackHeight = 12.0;

    double xForPct(int pct) => trackLeft + (pct / 100.0) * trackWidth;

    final double x0 = xForPct(0);
    final double x1 = xForPct(p1);
    final double x2 = xForPct(p2);
    final double x3 = xForPct(p3);
    final double x100 = xForPct(100);

    // Draw 4 colored track segments
    void drawSeg(double left, double right, Color color, {bool roundLeft = false, bool roundRight = false}) {
      if (right <= left) return;
      final r = RRect.fromLTRBAndCorners(
        left,
        centerY - trackHeight / 2,
        right,
        centerY + trackHeight / 2,
        topLeft: roundLeft ? const Radius.circular(6) : Radius.zero,
        bottomLeft: roundLeft ? const Radius.circular(6) : Radius.zero,
        topRight: roundRight ? const Radius.circular(6) : Radius.zero,
        bottomRight: roundRight ? const Radius.circular(6) : Radius.zero,
      );
      canvas.drawRRect(r, Paint()..color = color);
    }

    drawSeg(x0, x1, const Color(0xFFDC2626), roundLeft: true);
    drawSeg(x1, x2, const Color(0xFFD97706));
    drawSeg(x2, x3, const Color(0xFF16A34A));
    drawSeg(x3, x100, const Color(0xFFB91C1C), roundRight: true);

    // Draw 0% and 100% endpoint labels
    void drawScaleLabel(String text, double x) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, centerY + 14));
    }

    drawScaleLabel('0%', x0);
    drawScaleLabel('100%', x100);

    // Draw each of the 3 thumbs + floating percentage pill above
    void drawThumb(int thumbIdx, int pct, double x, Color color) {
      final bool isActive = activeThumb == thumbIdx;
      final double radius = isActive ? 13.0 : 11.0;

      // Shadow
      canvas.drawCircle(
        Offset(x, centerY + 1.5),
        radius + 1,
        Paint()..color = Colors.black.withValues(alpha: 0.22),
      );
      // Outer colored halo
      canvas.drawCircle(
        Offset(x, centerY),
        radius,
        Paint()..color = color,
      );
      // Inner white core
      canvas.drawCircle(
        Offset(x, centerY),
        radius - 3.5,
        Paint()..color = Colors.white,
      );

      // Value label badge above thumb (stagger vertically slightly if close to avoid overlap)
      final label = '$pct%';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      double pillY = centerY - 34;
      if (thumbIdx == 2 && ((x2 - x1).abs() < 34 || (x3 - x2).abs() < 34)) {
        pillY = centerY + 14; // Place Point 2 callout below bar if adjacent thumbs are close!
      }

      final pillRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, pillY),
          width: tp.width + 10,
          height: 17,
        ),
        const Radius.circular(6),
      );
      canvas.drawRRect(pillRect, Paint()..color = color);
      tp.paint(canvas, Offset(x - tp.width / 2, pillY - tp.height / 2));
    }

    drawThumb(1, p1, x1, const Color(0xFFDC2626));
    drawThumb(2, p2, x2, const Color(0xFFD97706));
    drawThumb(3, p3, x3, const Color(0xFFB91C1C));
  }

  @override
  bool shouldRepaint(covariant _ThreePointTrackPainter oldDelegate) {
    return oldDelegate.p1 != p1 ||
        oldDelegate.p2 != p2 ||
        oldDelegate.p3 != p3 ||
        oldDelegate.activeThumb != activeThumb ||
        oldDelegate.isDark != isDark;
  }
}
