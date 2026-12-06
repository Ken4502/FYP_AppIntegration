import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../models/iot_device_model.dart';
import '../models/support_ticket_model.dart';

class SupportTicketService {
  static final SupportTicketService _instance = SupportTicketService._internal();
  factory SupportTicketService() => _instance;
  SupportTicketService._internal();

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _ticketsCol =>
      _firestore.collection('support_tickets');

  String? get currentUserId {
    try {
      return _auth.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  String get currentUserName {
    try {
      final user = _auth.currentUser;
      if (user == null) return 'Guest Gardener';
      if (user.displayName != null && user.displayName!.trim().isNotEmpty) {
        return user.displayName!.trim();
      }
      if (user.email != null && user.email!.contains('@')) {
        return user.email!.split('@').first;
      }
      return 'UrbanGreen User';
    } catch (_) {
      return 'UrbanGreen User';
    }
  }

  String get currentUserEmail {
    try {
      return _auth.currentUser?.email ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Built-in UrbanGreen FAQ Catalog derived directly from ecosystem capabilities.
  static const List<FaqItem> faqItems = [
    FaqItem(
      id: 'faq_hotspot_missing',
      category: 'IoT Connection',
      icon: Icons.wifi_tethering_rounded,
      question: 'Why cannot I find the ESP32 setup hotspot ("ESP32_Plant_Irrigation")?',
      answer:
          'Make sure the ESP32 is powered via USB and look specifically for the open Wi-Fi network named "ESP32_Plant_Irrigation" (no password).\n\n'
          '• If you previously paired it to a working Wi-Fi router, the ESP32 skips setup mode on boot. Press and hold the physical BOOT button on the board for 5 seconds to reset Wi-Fi and reopen the hotspot.\n'
          '• When your phone joins "ESP32_Plant_Irrigation", tap "Stay Connected" if prompted about no internet access, then return to the setup wizard.',
    ),
    FaqItem(
      id: 'faq_mobile_hotspot',
      category: 'IoT Connection',
      icon: Icons.cell_tower_rounded,
      question: 'Why won\'t my ESP32 connect to my phone\'s Mobile Data Hotspot?',
      answer:
          'The ESP32 hardware only contains a 2.4 GHz (Wi-Fi 4 / 802.11b/g/n) radio and cannot detect 5 GHz (Wi-Fi 5) hotspots.\n\n'
          '• iPhone: Open Settings > Personal Hotspot and turn ON "Maximize Compatibility" (forces 2.4 GHz).\n'
          '• Android: In Hotspot Settings, set AP Band to "2.4 GHz" and Security to "WPA2-Personal" (avoid WPA3).\n'
          '• Tip: A single phone cannot broadcast a hotspot and connect to "ESP32_Plant_Irrigation" at the same time — configure using a second device or home router first if needed.',
    ),
    FaqItem(
      id: 'faq_offline_standby',
      category: 'IoT Connection',
      icon: Icons.cloud_off_rounded,
      question: 'My IoT probe shows "Standby" or "Offline". How do I bring it back online?',
      answer:
          'A probe appears offline when Cloud Firestore has not received a heartbeat within 90 seconds.\n\n'
          '1. Check USB power or battery source.\n'
          '2. Verify your 2.4 GHz Wi-Fi router or hotspot is turned on.\n'
          '3. After 3 failed reconnect attempts, the ESP32 automatically opens its Grace Fallback Hotspot ("ESP32_Plant_Irrigation") while keeping local auto-watering protections active.\n'
          '4. You can use "Change Wi-Fi Network" or tap Reconfigure Wi-Fi without losing any plant history.',
    ),
    FaqItem(
      id: 'faq_moisture_zones',
      category: 'Watering & Sensors',
      icon: Icons.water_drop_outlined,
      question: 'What do Wilting, Thirsty, Optimal, and Overwater mean — and can I customize them?',
      answer:
          'By default, UrbanGreen classifies capacitive soil readings into 4 hydration tiers:\n'
          '• Wilting (0%–9%): Critical dry zone with cellular wilt risk.\n'
          '• Thirsty (10%–24%): Moisture deficit; hydration alerts trigger here.\n'
          '• Optimal (25%–79%): Healthy equilibrium.\n'
          '• Overwater (80%–100%): Saturated substrate; risk of root rot.\n\n'
          'You can customize these 4 zones per plant anytime under IoT > Plant & Care > Soil Moisture Level > Customize Water Levels.',
    ),
    FaqItem(
      id: 'faq_auto_manual',
      category: 'Watering & Sensors',
      icon: Icons.autorenew_rounded,
      question: 'How does AUTO Mode differ from MANUAL Mode, and why does watering pause?',
      answer:
          '• AUTO Mode: Automatically triggers closed-loop Pulse-and-Soak watering cycles whenever soil falls into the Thirsty/Wilting zone until it reaches target hydration.\n'
          '• MANUAL Mode: Sends phone alerts so you can choose to Smart Hydrate, Snooze/Ignore, or trigger a manual 3-second pulse.\n\n'
          'For hardware and root safety, the ESP32 enforces brief soil-soak intervals and cooldowns between pulses to prevent flooding and power-rail brownouts.',
    ),
    FaqItem(
      id: 'faq_rainguard',
      category: 'Plant Care & AI',
      icon: Icons.beach_access_rounded,
      question: 'How does RainGuard work with Indoor vs Outdoor plants?',
      answer:
          '• Outdoor plants sync with live local weather at your probe\'s registered site. When rain is forecast today, non-critical Thirsty alerts are held so rain hydrates naturally, alerting only if soil drops to the Critical Wilting zone.\n'
          '• Indoor plants bypass RainGuard completely because they are sheltered from rainfall; alerts always trigger as soon as moisture enters the Thirsty range.',
    ),
    FaqItem(
      id: 'faq_pathology_scan',
      category: 'Plant Care & AI',
      icon: Icons.biotech_rounded,
      question: 'How do I read the Plant Pathology Diagnosis report?',
      answer:
          'The scanner audits 4 distinct dimensions ranked by biological severity: (1) Microorganism Infestation, (2) Pest & Insect Infestation, (3) Dark Spots & Necrosis, and (4) Dehydration / Water Stress.\n\n'
          'Tap any symptom box in Comprehensive Diagnostics to expand its specific verdict, visual indicators, treatments, and prevention protocol, or tap "View in Photo" to highlight regions directly on your leaf image.',
    ),
    FaqItem(
      id: 'faq_factory_reset',
      category: 'Orders & Account',
      icon: Icons.restart_alt_rounded,
      question: 'How can I factory reset an IoT probe or track my store orders?',
      answer:
          '• Reset IoT Probe: Hold the physical BOOT button on the ESP32 for 5 seconds, or open the probe menu (⋮) and choose "Factory Reset & Wipe".\n'
          '• Multi-User Sharing: Use "Unlink from Account" if you only want to remove it from your phone without resetting hardware.\n'
          '• Order Tracking: Open Account > Order History and tap any order to see real-time courier status and waybill tracking.',
    ),
  ];

  /// Generates a clean human-readable ticket ID: e.g. TKT-261126-A4F2
  String generateTicketId() {
    final now = DateTime.now();
    final y = (now.year % 100).toString().padLeft(2, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = math.Random();
    final suffix = List.generate(4, (_) => chars[rand.nextInt(chars.length)]).join();
    return 'TKT-$y$m$d-$suffix';
  }

  /// Submits a new customer support ticket + initial conversation message to Firestore.
  Future<SupportTicket> createTicket({
    required String subject,
    required String description,
    required String issueCategory,
    required String priority,
    IotDevice? selectedDevice,
    bool isDeviceUnlisted = false,
    String? unlistedDeviceNote,
    String? guestContactEmail,
    Map<String, dynamic> specifics = const {},
  }) async {
    final wordCount = countSupportWords(description);
    if (wordCount > SupportTicket.maxDescriptionWords) {
      throw ArgumentError('Description cannot exceed ${SupportTicket.maxDescriptionWords} words.');
    }

    final uid = currentUserId;
    if (uid == null || uid.isEmpty) {
      throw Exception('Please sign in to submit and track support tickets.');
    }

    // Resolve user profile name & email gracefully
    String resolvedName = currentUserName;
    String resolvedEmail = (guestContactEmail != null && guestContactEmail.trim().isNotEmpty)
        ? guestContactEmail.trim()
        : currentUserEmail;

    try {
      final userDoc = await _firestore.collection('users').doc(uid).get();
      if (userDoc.exists && userDoc.data() != null) {
        final uData = userDoc.data()!;
        final dbName = (uData['username'] ?? uData['name'] ?? '').toString().trim();
        final dbEmail = (uData['email'] ?? '').toString().trim();
        if (dbName.isNotEmpty) resolvedName = dbName;
        if (resolvedEmail.isEmpty && dbEmail.isNotEmpty) resolvedEmail = dbEmail;
      }
    } catch (_) {}

    final now = DateTime.now();
    final ticketId = generateTicketId();
    final cleanDesc = description.trim();
    final cleanSubj = subject.trim();
    final String deviceName = isDeviceUnlisted || selectedDevice == null
        ? 'Not in the list (Special Case)'
        : '${selectedDevice.name} (${selectedDevice.id})';

    final ticket = SupportTicket(
      id: ticketId,
      userId: uid,
      userName: resolvedName,
      userEmail: resolvedEmail,
      iotDeviceId: isDeviceUnlisted || selectedDevice == null
          ? SupportTicket.unlistedDeviceId
          : selectedDevice.id,
      iotDeviceName: deviceName,
      isDeviceUnlisted: isDeviceUnlisted || selectedDevice == null,
      unlistedDeviceNote: unlistedDeviceNote?.trim().isNotEmpty == true
          ? unlistedDeviceNote!.trim()
          : null,
      linkedPlantName: selectedDevice?.linkedPlantName,
      wifiSsid: selectedDevice?.wifiSsid,
      issueCategory: issueCategory,
      priority: priority,
      subject: cleanSubj,
      description: cleanDesc,
      specifics: {
        ...specifics,
        'submittedAtIso': now.toIso8601String(),
      },
      status: SupportTicketStatus.open,
      createdAt: now,
      updatedAt: now,
      lastMessagePreview: cleanDesc.length > 110
          ? '${cleanDesc.substring(0, 107)}...'
          : cleanDesc,
      lastSenderRole: 'user',
      messageCount: 1,
      hasUnreadForAdmin: true,
      hasUnreadForUser: false,
    );

    final batch = _firestore.batch();
    final ticketRef = _ticketsCol.doc(ticketId);
    final payload = ticket.toMap();
    payload['createdAt'] = FieldValue.serverTimestamp();
    payload['updatedAt'] = FieldValue.serverTimestamp();
    batch.set(ticketRef, payload);

    // Initial conversation message from the user's description
    final firstMsgRef = ticketRef.collection('messages').doc();
    batch.set(firstMsgRef, {
      'id': firstMsgRef.id,
      'senderId': uid,
      'senderName': resolvedName,
      'senderRole': 'user',
      'text': cleanDesc,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
    return ticket;
  }

  /// Real-time stream of all support tickets submitted by the current user.
  /// Sorted client-side in Dart to avoid requiring manual Firestore composite indexes.
  Stream<List<SupportTicket>> streamUserTickets([String? targetUid]) {
    final uid = targetUid ?? currentUserId;
    if (uid == null || uid.isEmpty) {
      return Stream.value([]);
    }

    return _ticketsCol
        .where('userId', isEqualTo: uid)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => SupportTicket.fromMap(d.data(), docId: d.id))
          .toList();
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  /// Real-time stream of a single ticket document.
  Stream<SupportTicket?> streamTicket(String ticketId) {
    return _ticketsCol.doc(ticketId).snapshots().map((snap) {
      if (!snap.exists || snap.data() == null) return null;
      return SupportTicket.fromMap(snap.data()!, docId: snap.id);
    });
  }

  /// Real-time stream of conversation messages for a specific ticket.
  Stream<List<SupportTicketMessage>> streamTicketMessages(String ticketId) {
    return _ticketsCol
        .doc(ticketId)
        .collection('messages')
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((snap) {
      return snap.docs
          .map((d) => SupportTicketMessage.fromMap(d.data(), docId: d.id))
          .toList();
    });
  }

  /// Clears unread flag when user opens the ticket thread.
  Future<void> markReadByUser(String ticketId) async {
    try {
      await _ticketsCol.doc(ticketId).update({
        'hasUnreadForUser': false,
      });
    } catch (_) {}
  }

  /// Sends a user reply to the ticket conversation thread.
  Future<void> sendUserReply({
    required String ticketId,
    required String text,
    String? senderNameOverride,
    bool reopenIfAwaiting = true,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;

    final uid = currentUserId ?? 'user';
    final name = senderNameOverride ?? currentUserName;

    final ticketRef = _ticketsCol.doc(ticketId);
    final msgRef = ticketRef.collection('messages').doc();

    final batch = _firestore.batch();
    batch.set(msgRef, {
      'id': msgRef.id,
      'senderId': uid,
      'senderName': name,
      'senderRole': 'user',
      'text': clean,
      'createdAt': FieldValue.serverTimestamp(),
    });

    final updateData = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessagePreview': clean.length > 110 ? '${clean.substring(0, 107)}...' : clean,
      'lastSenderRole': 'user',
      'hasUnreadForAdmin': true,
      'hasUnreadForUser': false,
      'messageCount': FieldValue.increment(1),
    };
    if (reopenIfAwaiting) {
      // Check current status safely; move awaiting_user back to in_progress on user reply
      try {
        final snap = await ticketRef.get();
        final curStatus = (snap.data()?['status'] ?? '').toString();
        if (curStatus == SupportTicketStatus.awaitingUser) {
          updateData['status'] = SupportTicketStatus.inProgress;
        }
      } catch (_) {}
    }
    batch.update(ticketRef, updateData);
    await batch.commit();
  }

  /// Marks a ticket as resolved by the user, with optional satisfaction rating & note.
  Future<void> resolveTicketByUser({
    required String ticketId,
    int? rating,
    String? resolutionNote,
  }) async {
    final uid = currentUserId ?? 'user';
    final ticketRef = _ticketsCol.doc(ticketId);
    final msgRef = ticketRef.collection('messages').doc();

    final ratingText = rating != null ? ' ($rating/5 ⭐)' : '';
    final cleanNote = resolutionNote?.trim();
    final sysText = (cleanNote != null && cleanNote.isNotEmpty)
        ? 'User marked this ticket as Resolved$ratingText: "$cleanNote"'
        : 'User confirmed the issue is Resolved$ratingText.';

    final batch = _firestore.batch();
    batch.set(msgRef, {
      'id': msgRef.id,
      'senderId': uid,
      'senderName': currentUserName,
      'senderRole': 'system',
      'text': sysText,
      'statusChange': SupportTicketStatus.resolved,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(ticketRef, {
      'status': SupportTicketStatus.resolved,
      'resolvedAt': FieldValue.serverTimestamp(),
      'resolvedBy': 'user:$uid',
      if (cleanNote != null && cleanNote.isNotEmpty) 'resolutionNote': cleanNote,
      if (rating != null) 'userRating': rating,
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessagePreview': sysText,
      'lastSenderRole': 'system',
      'hasUnreadForAdmin': true,
      'hasUnreadForUser': false,
      'messageCount': FieldValue.increment(1),
    });
    await batch.commit();
  }

  /// Reopens a resolved/closed ticket if the issue recurs.
  Future<void> reopenTicketByUser(String ticketId, {String? reason}) async {
    final uid = currentUserId ?? 'user';
    final ticketRef = _ticketsCol.doc(ticketId);
    final msgRef = ticketRef.collection('messages').doc();
    final sysText = (reason != null && reason.trim().isNotEmpty)
        ? 'User reopened ticket: "${reason.trim()}"'
        : 'User reopened this ticket for follow-up assistance.';

    final batch = _firestore.batch();
    batch.set(msgRef, {
      'id': msgRef.id,
      'senderId': uid,
      'senderName': currentUserName,
      'senderRole': 'system',
      'text': sysText,
      'statusChange': SupportTicketStatus.open,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(ticketRef, {
      'status': SupportTicketStatus.open,
      'resolvedAt': null,
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessagePreview': sysText,
      'lastSenderRole': 'system',
      'hasUnreadForAdmin': true,
      'hasUnreadForUser': false,
      'messageCount': FieldValue.increment(1),
    });
    await batch.commit();
  }
}
