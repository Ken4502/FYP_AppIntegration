import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Canonical word counter used across UI and validation for 350-word limit.
int countSupportWords(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

class SupportTicketStatus {
  static const String open = 'open';
  static const String inProgress = 'in_progress';
  static const String awaitingUser = 'awaiting_user';
  static const String resolved = 'resolved';
  static const String closed = 'closed';

  static const List<String> allStatuses = [
    open,
    inProgress,
    awaitingUser,
    resolved,
    closed,
  ];

  static bool isResolvedState(String status) {
    final s = status.toLowerCase();
    return s == resolved || s == closed;
  }

  static String label(String status) {
    switch (status.toLowerCase()) {
      case open:
        return 'Open';
      case inProgress:
        return 'In Progress';
      case awaitingUser:
        return 'Awaiting Reply';
      case resolved:
        return 'Resolved';
      case closed:
        return 'Closed';
      default:
        return 'Open';
    }
  }

  static Color color(String status) {
    switch (status.toLowerCase()) {
      case open:
        return const Color(0xFFD97706); // Warm amber
      case inProgress:
        return const Color(0xFF2563EB); // Vibrant blue
      case awaitingUser:
        return const Color(0xFF7C3AED); // Purple
      case resolved:
        return const Color(0xFF16A34A); // Healthy emerald
      case closed:
        return const Color(0xFF64748B); // Slate gray
      default:
        return const Color(0xFFD97706);
    }
  }

  static IconData icon(String status) {
    switch (status.toLowerCase()) {
      case open:
        return Icons.mark_email_unread_rounded;
      case inProgress:
        return Icons.engineering_rounded;
      case awaitingUser:
        return Icons.forum_rounded;
      case resolved:
        return Icons.check_circle_rounded;
      case closed:
        return Icons.lock_outline_rounded;
      default:
        return Icons.support_agent_rounded;
    }
  }
}

class SupportTicket {
  static const int maxDescriptionWords = 350;
  static const String unlistedDeviceId = 'NOT_IN_LIST';

  final String id;
  final String userId;
  final String userName;
  final String userEmail;

  final String? iotDeviceId;
  final String iotDeviceName;
  final bool isDeviceUnlisted;
  final String? unlistedDeviceNote;
  final String? linkedPlantName;
  final String? wifiSsid;

  final String issueCategory;
  final String priority;
  final String subject;
  final String description;
  final Map<String, dynamic> specifics;

  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? resolvedAt;
  final String? resolvedBy;
  final String? resolutionNote;
  final int? userRating;

  final String lastMessagePreview;
  final String lastSenderRole;
  final int messageCount;
  final bool hasUnreadForAdmin;
  final bool hasUnreadForUser;

  const SupportTicket({
    required this.id,
    required this.userId,
    required this.userName,
    required this.userEmail,
    this.iotDeviceId,
    required this.iotDeviceName,
    this.isDeviceUnlisted = false,
    this.unlistedDeviceNote,
    this.linkedPlantName,
    this.wifiSsid,
    required this.issueCategory,
    required this.priority,
    required this.subject,
    required this.description,
    this.specifics = const {},
    this.status = SupportTicketStatus.open,
    required this.createdAt,
    required this.updatedAt,
    this.resolvedAt,
    this.resolvedBy,
    this.resolutionNote,
    this.userRating,
    this.lastMessagePreview = '',
    this.lastSenderRole = 'user',
    this.messageCount = 1,
    this.hasUnreadForAdmin = true,
    this.hasUnreadForUser = false,
  });

  bool get isResolved => SupportTicketStatus.isResolvedState(status);

  static DateTime _parseDateTime(dynamic val) {
    if (val is Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val) ?? DateTime.now();
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    return DateTime.now();
  }

  static DateTime? _parseNullableDateTime(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val);
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    return null;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'ticketId': id,
      'userId': userId,
      'userName': userName,
      'userEmail': userEmail,
      'iotDeviceId': iotDeviceId,
      'iotDeviceName': iotDeviceName,
      'isDeviceUnlisted': isDeviceUnlisted,
      'unlistedDeviceNote': unlistedDeviceNote,
      'linkedPlantName': linkedPlantName,
      'wifiSsid': wifiSsid,
      'issueCategory': issueCategory,
      'priority': priority,
      'subject': subject,
      'description': description,
      'wordCount': countSupportWords(description),
      'specifics': specifics,
      'status': status,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'resolvedAt': resolvedAt != null ? Timestamp.fromDate(resolvedAt!) : null,
      'resolvedBy': resolvedBy,
      'resolutionNote': resolutionNote,
      'userRating': userRating,
      'lastMessagePreview': lastMessagePreview,
      'lastSenderRole': lastSenderRole,
      'messageCount': messageCount,
      'hasUnreadForAdmin': hasUnreadForAdmin,
      'hasUnreadForUser': hasUnreadForUser,
    };
  }

  factory SupportTicket.fromMap(Map<String, dynamic> map, {String? docId}) {
    final resolvedId = (docId != null && docId.isNotEmpty)
        ? docId
        : (map['id'] ?? map['ticketId'] ?? '').toString();
    final rawSpecifics = map['specifics'];
    final specifics = rawSpecifics is Map
        ? Map<String, dynamic>.from(rawSpecifics)
        : <String, dynamic>{};

    return SupportTicket(
      id: resolvedId,
      userId: (map['userId'] ?? '').toString(),
      userName: (map['userName'] ?? 'UrbanGreen User').toString(),
      userEmail: (map['userEmail'] ?? '').toString(),
      iotDeviceId: map['iotDeviceId']?.toString(),
      iotDeviceName: (map['iotDeviceName'] ?? 'Not in the list').toString(),
      isDeviceUnlisted: map['isDeviceUnlisted'] as bool? ?? false,
      unlistedDeviceNote: map['unlistedDeviceNote']?.toString(),
      linkedPlantName: map['linkedPlantName']?.toString(),
      wifiSsid: map['wifiSsid']?.toString(),
      issueCategory: (map['issueCategory'] ?? 'Other').toString(),
      priority: (map['priority'] ?? 'Medium').toString(),
      subject: (map['subject'] ?? 'Support Request').toString(),
      description: (map['description'] ?? '').toString(),
      specifics: specifics,
      status: (map['status'] ?? SupportTicketStatus.open).toString(),
      createdAt: _parseDateTime(map['createdAt']),
      updatedAt: _parseDateTime(map['updatedAt'] ?? map['createdAt']),
      resolvedAt: _parseNullableDateTime(map['resolvedAt']),
      resolvedBy: map['resolvedBy']?.toString(),
      resolutionNote: map['resolutionNote']?.toString(),
      userRating: (map['userRating'] as num?)?.toInt(),
      lastMessagePreview: (map['lastMessagePreview'] ?? map['description'] ?? '').toString(),
      lastSenderRole: (map['lastSenderRole'] ?? 'user').toString(),
      messageCount: (map['messageCount'] as num?)?.toInt() ?? 1,
      hasUnreadForAdmin: map['hasUnreadForAdmin'] as bool? ?? false,
      hasUnreadForUser: map['hasUnreadForUser'] as bool? ?? false,
    );
  }
}

class SupportTicketMessage {
  final String id;
  final String senderId;
  final String senderName;
  final String senderRole; // 'user' | 'admin' | 'system'
  final String text;
  final DateTime createdAt;
  final String? statusChange;

  const SupportTicketMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    required this.text,
    required this.createdAt,
    this.statusChange,
  });

  bool get isUser => senderRole == 'user';
  bool get isAdmin => senderRole == 'admin';
  bool get isSystem => senderRole == 'system';

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'senderId': senderId,
      'senderName': senderName,
      'senderRole': senderRole,
      'text': text,
      'createdAt': Timestamp.fromDate(createdAt),
      'statusChange': statusChange,
    };
  }

  factory SupportTicketMessage.fromMap(Map<String, dynamic> map, {String? docId}) {
    DateTime parsedTime = DateTime.now();
    final rawTime = map['createdAt'];
    if (rawTime is Timestamp) {
      parsedTime = rawTime.toDate();
    } else if (rawTime is DateTime) {
      parsedTime = rawTime;
    } else if (rawTime is String) {
      parsedTime = DateTime.tryParse(rawTime) ?? DateTime.now();
    }

    return SupportTicketMessage(
      id: (docId != null && docId.isNotEmpty) ? docId : (map['id'] ?? '').toString(),
      senderId: (map['senderId'] ?? '').toString(),
      senderName: (map['senderName'] ?? 'Support').toString(),
      senderRole: (map['senderRole'] ?? 'user').toString(),
      text: (map['text'] ?? '').toString(),
      createdAt: parsedTime,
      statusChange: map['statusChange']?.toString(),
    );
  }
}

class FaqItem {
  final String id;
  final String category;
  final String question;
  final String answer;
  final IconData icon;

  const FaqItem({
    required this.id,
    required this.category,
    required this.question,
    required this.answer,
    required this.icon,
  });
}
