import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../components/standard_app_bar.dart';
import '../../constants.dart';
import '../../models/iot_device_model.dart';
import '../../models/support_ticket_model.dart';
import '../../services/iot_firestore_service.dart';
import '../../services/support_ticket_service.dart';
import '../auth/login_screen.dart';
import 'support_ticket_detail_screen.dart';

class SupportSubmitTicketScreen extends StatefulWidget {
  final String? initialDeviceId;
  final String? initialCategory;

  const SupportSubmitTicketScreen({
    super.key,
    this.initialDeviceId,
    this.initialCategory,
  });

  @override
  State<SupportSubmitTicketScreen> createState() => _SupportSubmitTicketScreenState();
}

class _SupportSubmitTicketScreenState extends State<SupportSubmitTicketScreen> {
  final _formKey = GlobalKey<FormState>();
  final SupportTicketService _ticketService = SupportTicketService();
  final IotFirestoreService _iotFirestoreService = IotFirestoreService();

  final TextEditingController _subjectController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _unlistedNoteController = TextEditingController();

  List<IotDevice> _userDevices = [];
  bool _isLoadingDevices = true;
  String _selectedDeviceId = SupportTicket.unlistedDeviceId;

  String _issueCategory = 'IoT Connection & Wi-Fi';
  String _priority = 'Medium';
  String _connectionType = 'Home 2.4GHz Wi-Fi';
  String _frequency = 'Every Time';
  String _ledStatus = 'LED Solid / Blinking';

  bool _isSubmitting = false;

  static const List<String> _categories = [
    'IoT Connection & Wi-Fi',
    'Watering & Pump Issue',
    'Sensor Reading Inaccuracy',
    'Plant Pathology Diagnosis',
    'Order & Delivery Inquiry',
    'Account & Other',
  ];

  static const List<String> _priorities = ['Low', 'Medium', 'High', 'Urgent'];

  static const List<String> _connectionTypes = [
    'Home 2.4GHz Wi-Fi',
    'Mobile Phone Hotspot',
    'Setup Hotspot (SoftAP)',
    'Not Applicable',
  ];

  static const List<String> _frequencies = [
    'Every Time',
    'Intermittent',
    'Happened Once',
  ];

  static const List<String> _ledStatuses = [
    'LED Solid / Blinking',
    'No LED / Power Issue',
    'Not Sure / Not Applicable',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialCategory != null && _categories.contains(widget.initialCategory)) {
      _issueCategory = widget.initialCategory!;
    }
    _loadRegisteredDevices();
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _descriptionController.dispose();
    _unlistedNoteController.dispose();
    super.dispose();
  }

  Future<void> _loadRegisteredDevices() async {
    try {
      final devices = await _iotFirestoreService.getUserDevices();
      if (!mounted) return;
      setState(() {
        _userDevices = devices;
        _isLoadingDevices = false;
        if (widget.initialDeviceId != null &&
            devices.any((d) => d.id == widget.initialDeviceId)) {
          _selectedDeviceId = widget.initialDeviceId!;
        } else if (devices.isNotEmpty) {
          _selectedDeviceId = devices.first.id;
        } else {
          _selectedDeviceId = SupportTicket.unlistedDeviceId;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingDevices = false;
          _selectedDeviceId = SupportTicket.unlistedDeviceId;
        });
      }
    }
  }

  IotDevice? get _selectedDevice {
    if (_selectedDeviceId == SupportTicket.unlistedDeviceId) return null;
    try {
      return _userDevices.firstWhere((d) => d.id == _selectedDeviceId);
    } catch (_) {
      return null;
    }
  }

  String _platformLabel() {
    if (kIsWeb) return 'Web Browser';
    try {
      if (Platform.isAndroid) return 'Android';
      if (Platform.isIOS) return 'iOS';
      if (Platform.isWindows) return 'Windows';
      return Platform.operatingSystem;
    } catch (_) {
      return 'Mobile';
    }
  }

  Future<void> _submitTicket() async {
    if (!_formKey.currentState!.validate()) return;

    final wordCount = countSupportWords(_descriptionController.text);
    if (wordCount > SupportTicket.maxDescriptionWords) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Description must not exceed 350 words.'),
          backgroundColor: kStatusDanger,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final selectedDev = _selectedDevice;
      final isUnlisted = _selectedDeviceId == SupportTicket.unlistedDeviceId || selectedDev == null;

      final ticket = await _ticketService.createTicket(
        subject: _subjectController.text.trim(),
        description: _descriptionController.text.trim(),
        issueCategory: _issueCategory,
        priority: _priority,
        selectedDevice: selectedDev,
        isDeviceUnlisted: isUnlisted,
        unlistedDeviceNote: isUnlisted ? _unlistedNoteController.text.trim() : null,
        specifics: {
          'connectionType': _connectionType,
          'frequency': _frequency,
          'ledStatus': _ledStatus,
          'platform': _platformLabel(),
          'deviceStateSnapshot': selectedDev?.stateDisplayLabel ?? 'Unlisted / Offline',
        },
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ticket ${ticket.id} submitted to UrbanGreen Support!'),
          backgroundColor: kPrimaryColor,
          behavior: SnackBarBehavior.floating,
        ),
      );

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => SupportTicketDetailScreen(ticketId: ticket.id),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not submit ticket: $e'),
          backgroundColor: kStatusDanger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final isSignedIn = _ticketService.currentUserId != null;
    final wordCount = countSupportWords(_descriptionController.text);
    final bool overWordLimit = wordCount > SupportTicket.maxDescriptionWords;
    final selectedDev = _selectedDevice;
    final bool isUnlistedSelected = _selectedDeviceId == SupportTicket.unlistedDeviceId;

    return Scaffold(
      backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
      appBar: const StandardAppBar(
        title: 'Submit Support Ticket',
        subtitle: 'Report an issue & attach IoT diagnostics',
      ),
      body: !isSignedIn
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: isDark ? kDarkCardColor : kSurfaceColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_person_rounded, size: 48, color: kPrimaryColor),
                      const SizedBox(height: 12),
                      Text(
                        'Sign In Required for Tickets',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: isDark ? kDarkTextPrimary : kTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Please sign in so our support admins can link your ticket to your registered IoT devices and notify you when replying.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark ? kDarkTextSecondary : kTextSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const LoginScreen()),
                          );
                        },
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('Sign In / Create Account'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimaryColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Registered IoT Device Selector
                    _buildSectionCard(
                      isDark: isDark,
                      icon: Icons.sensors_rounded,
                      title: '1. Select IoT Probe in Question',
                      subtitle: 'Choose a registered probe or select "Not in the list"',
                      children: [
                        if (_isLoadingDevices)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(strokeWidth: 2, color: kPrimaryColor),
                            ),
                          )
                        else ...[
                          DropdownButtonFormField<String>(
                            key: ValueKey('deviceDropdown_$_selectedDeviceId'),
                            initialValue: _selectedDeviceId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            ),
                            items: [
                              ..._userDevices.map(
                                (dev) => DropdownMenuItem<String>(
                                  value: dev.id,
                                  child: Text(
                                    '${dev.name} (${dev.id})',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                              const DropdownMenuItem<String>(
                                value: SupportTicket.unlistedDeviceId,
                                child: Text(
                                  'Not in the list (Unable to connect / Special case)',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _selectedDeviceId = val);
                              }
                            },
                          ),
                          const SizedBox(height: 10),
                          if (selectedDev != null && !isUnlistedSelected)
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: kPrimaryColor.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: kPrimaryColor.withValues(alpha: 0.25)),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    selectedDev.isOnline ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                                    size: 16,
                                    color: selectedDev.isOnline ? kStatusSuccess : const Color(0xFFD97706),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Status: ${selectedDev.stateDisplayLabel} • Wi-Fi: ${selectedDev.wifiSsid ?? "Unconfigured"}'
                                      '${selectedDev.linkedPlantName != null ? " • Plant: ${selectedDev.linkedPlantName}" : ""}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isDark ? kDarkTextPrimary : kPrimaryDark,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (isUnlistedSelected) ...[
                            Container(
                              padding: const EdgeInsets.all(10),
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFFB45309)),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Special Case Selected: Use this when your probe cannot pair, shows no hotspot, or your question isn\'t tied to a registered device.',
                                      style: TextStyle(fontSize: 11, color: Color(0xFF92400E), height: 1.3),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextFormField(
                              controller: _unlistedNoteController,
                              decoration: InputDecoration(
                                labelText: 'Hardware ID / Network Name / Special Case Detail (Optional)',
                                hintText: 'e.g. "ESP32-WROOM, Hotspot ESP32_Plant_Irrigation not showing"',
                                filled: true,
                                fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 2. Diagnostics Specifics
                    _buildSectionCard(
                      isDark: isDark,
                      icon: Icons.tune_rounded,
                      title: '2. Issue Specifics',
                      subtitle: 'Helps our admin team diagnose and resolve faster',
                      children: [
                        DropdownButtonFormField<String>(
                          key: ValueKey('categoryDropdown_$_issueCategory'),
                          initialValue: _issueCategory,
                          decoration: InputDecoration(
                            labelText: 'Issue Category',
                            filled: true,
                            fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: _categories
                              .map((c) => DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontSize: 13))))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _issueCategory = v);
                          },
                        ),
                        const SizedBox(height: 12),

                        Text(
                          'Urgency / Priority',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDark ? kDarkTextPrimary : kTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: _priorities.map((p) {
                            final selected = _priority == p;
                            final color = _priorityColor(p);
                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(right: p == _priorities.last ? 0 : 6),
                                child: InkWell(
                                  onTap: () => setState(() => _priority = p),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 9),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: selected ? color : (isDark ? kDarkSurfaceColor : kBackgroundColor),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: selected ? color : (isDark ? kDarkBorderSubtle : kBorderSubtle),
                                      ),
                                    ),
                                    child: Text(
                                      p,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: selected ? Colors.white : (isDark ? kDarkTextPrimary : kTextPrimary),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),

                        DropdownButtonFormField<String>(
                          initialValue: _connectionType,
                          decoration: InputDecoration(
                            labelText: 'Wi-Fi / Network Environment',
                            filled: true,
                            fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: _connectionTypes
                              .map((c) => DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontSize: 13))))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _connectionType = v);
                          },
                        ),
                        const SizedBox(height: 12),

                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _frequency,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: 'How Often',
                                  filled: true,
                                  fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                items: _frequencies
                                    .map((f) => DropdownMenuItem(value: f, child: Text(f, style: const TextStyle(fontSize: 12))))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setState(() => _frequency = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _ledStatus,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: 'Hardware LED / Power',
                                  filled: true,
                                  fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                items: _ledStatuses
                                    .map((l) => DropdownMenuItem(value: l, child: Text(l, style: const TextStyle(fontSize: 12))))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setState(() => _ledStatus = v);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 3. Subject & Description (<= 350 words)
                    _buildSectionCard(
                      isDark: isDark,
                      icon: Icons.description_outlined,
                      title: '3. Problem Description',
                      subtitle: 'Summarize the issue clearly (max 350 words)',
                      children: [
                        TextFormField(
                          controller: _subjectController,
                          maxLength: 100,
                          decoration: InputDecoration(
                            labelText: 'Subject / Short Title *',
                            hintText: 'e.g. Probe disconnects from mobile hotspot',
                            filled: true,
                            fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          validator: (val) {
                            if (val == null || val.trim().length < 3) {
                              return 'Please enter a short subject (at least 3 characters).';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _descriptionController,
                          maxLines: 7,
                          minLines: 5,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Detailed Description (Max 350 words) *',
                            alignLabelWithHint: true,
                            hintText:
                                'Describe what happened, steps you tried (e.g. switched to 2.4GHz, held BOOT button), and any messages or readings you saw...',
                            filled: true,
                            fillColor: isDark ? kDarkSurfaceColor : kBackgroundColor,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          validator: (val) {
                            final text = val?.trim() ?? '';
                            if (text.isEmpty) {
                              return 'Please describe your issue.';
                            }
                            final words = countSupportWords(text);
                            if (words < 3) {
                              return 'Please provide at least a brief sentence (3+ words).';
                            }
                            if (words > SupportTicket.maxDescriptionWords) {
                              return 'Description is $words words (limit is 350 words).';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              overWordLimit
                                  ? 'Exceeds the 350-word limit!'
                                  : 'Word limit enforced cleanly on submission',
                              style: TextStyle(
                                fontSize: 11,
                                color: overWordLimit
                                    ? kStatusDanger
                                    : (isDark ? kDarkTextSecondary : kTextSecondary),
                                fontWeight: overWordLimit ? FontWeight.bold : FontWeight.normal,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: overWordLimit
                                    ? kStatusDanger.withValues(alpha: 0.12)
                                    : kPrimaryColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$wordCount / ${SupportTicket.maxDescriptionWords} words',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: overWordLimit ? kStatusDanger : kPrimaryColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Submit Button
                    SizedBox(
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: (_isSubmitting || overWordLimit) ? null : _submitTicket,
                        icon: _isSubmitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.send_rounded, size: 19),
                        label: Text(
                          _isSubmitting ? 'Submitting to Firebase...' : 'Submit Ticket to Support',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimaryColor,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Color _priorityColor(String priority) {
    switch (priority.toLowerCase()) {
      case 'urgent':
        return const Color(0xFFDC2626);
      case 'high':
        return const Color(0xFFEA580C);
      case 'medium':
        return const Color(0xFF2563EB);
      case 'low':
      default:
        return kPrimaryColor;
    }
  }

  Widget _buildSectionCard({
    required bool isDark,
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.03),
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
                  color: kPrimaryColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: kPrimaryColor, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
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
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}
