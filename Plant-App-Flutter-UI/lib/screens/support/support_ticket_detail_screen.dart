import 'package:flutter/material.dart';
import '../../components/standard_app_bar.dart';
import '../../constants.dart';
import '../../models/support_ticket_model.dart';
import '../../services/support_ticket_service.dart';

class SupportTicketDetailScreen extends StatefulWidget {
  final String ticketId;

  const SupportTicketDetailScreen({super.key, required this.ticketId});

  @override
  State<SupportTicketDetailScreen> createState() => _SupportTicketDetailScreenState();
}

class _SupportTicketDetailScreenState extends State<SupportTicketDetailScreen> {
  final SupportTicketService _ticketService = SupportTicketService();
  final TextEditingController _replyController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isSending = false;
  bool _showSpecs = false;

  @override
  void initState() {
    super.initState();
    _ticketService.markReadByUser(widget.ticketId);
  }

  @override
  void dispose() {
    _replyController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hr = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day}, $hr:$min';
  }

  Future<void> _sendReply() async {
    final text = _replyController.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() => _isSending = true);
    try {
      await _ticketService.sendUserReply(
        ticketId: widget.ticketId,
        text: text,
      );
      _replyController.clear();
      if (_scrollController.hasClients) {
        await Future.delayed(const Duration(milliseconds: 150));
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send reply: $e'), backgroundColor: kStatusDanger),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _promptResolveTicket() async {
    int selectedRating = 5;
    final noteController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: kStatusSuccess, size: 24),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mark Ticket as Resolved?',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Confirm that your issue has been fixed. You can still reopen this ticket anytime if needed.',
                    style: TextStyle(fontSize: 12.5, height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Rate Support Experience:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (index) {
                      final star = index + 1;
                      return IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        icon: Icon(
                          star <= selectedRating ? Icons.star_rounded : Icons.star_border_rounded,
                          color: Colors.amber.shade600,
                          size: 30,
                        ),
                        onPressed: () => setDialogState(() => selectedRating = star),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Closing Note (Optional)',
                      hintText: 'e.g. "2.4GHz fix worked!"',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: kStatusSuccess,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirm Resolved', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true && mounted) {
      await _ticketService.resolveTicketByUser(
        ticketId: widget.ticketId,
        rating: selectedRating,
        resolutionNote: noteController.text,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ticket marked as Resolved. Thank you for your feedback!'),
            backgroundColor: kStatusSuccess,
          ),
        );
      }
    }
    noteController.dispose();
  }

  Future<void> _reopenTicket() async {
    await _ticketService.reopenTicketByUser(widget.ticketId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ticket reopened. You can continue chatting below.'),
          backgroundColor: kPrimaryColor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;

    return StreamBuilder<SupportTicket?>(
      stream: _ticketService.streamTicket(widget.ticketId),
      builder: (context, ticketSnap) {
        final ticket = ticketSnap.data;
        if (ticket != null && ticket.hasUnreadForUser) {
          _ticketService.markReadByUser(ticket.id);
        }

        final bool isResolved = ticket?.isResolved ?? false;
        final Color statusColor = ticket != null
            ? SupportTicketStatus.color(ticket.status)
            : kPrimaryColor;

        return Scaffold(
          backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
          appBar: StandardAppBar(
            title: widget.ticketId,
            subtitle: ticket?.subject ?? 'Support Conversation',
            actions: [
              if (ticket != null && !isResolved)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: TextButton.icon(
                    onPressed: _promptResolveTicket,
                    style: TextButton.styleFrom(
                      backgroundColor: kStatusSuccess.withValues(alpha: 0.12),
                      foregroundColor: kStatusSuccess,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                    label: const Text('Resolve', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ),
            ],
          ),
          body: ticketSnap.connectionState == ConnectionState.waiting && ticket == null
              ? const Center(child: CircularProgressIndicator(color: kPrimaryColor))
              : ticket == null
                  ? const Center(child: Text('Ticket not found.'))
                  : Column(
                      children: [
                        // Ticket Context Header + Expandable Specifics
                        Container(
                          margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: isDark ? kDarkCardColor : kSurfaceColor,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      SupportTicketStatus.label(ticket.status).toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: statusColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${ticket.issueCategory} • ${ticket.priority} Priority',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: isDark ? kDarkTextSecondary : kTextSecondary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => setState(() => _showSpecs = !_showSpecs),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _showSpecs ? 'Hide Details' : 'Details',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                            color: kPrimaryColor,
                                          ),
                                        ),
                                        Icon(
                                          _showSpecs
                                              ? Icons.keyboard_arrow_up_rounded
                                              : Icons.keyboard_arrow_down_rounded,
                                          size: 18,
                                          color: kPrimaryColor,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (_showSpecs) ...[
                                const Divider(height: 16),
                                _buildSpecRow('IoT Device', ticket.iotDeviceName, isDark),
                                if (ticket.unlistedDeviceNote != null &&
                                    ticket.unlistedDeviceNote!.isNotEmpty)
                                  _buildSpecRow('Special Note', ticket.unlistedDeviceNote!, isDark),
                                if (ticket.wifiSsid != null && ticket.wifiSsid!.isNotEmpty)
                                  _buildSpecRow('Wi-Fi SSID', ticket.wifiSsid!, isDark),
                                if (ticket.specifics['connectionType'] != null)
                                  _buildSpecRow('Network', ticket.specifics['connectionType'].toString(), isDark),
                                if (ticket.specifics['frequency'] != null)
                                  _buildSpecRow('Frequency', ticket.specifics['frequency'].toString(), isDark),
                                if (ticket.specifics['ledStatus'] != null)
                                  _buildSpecRow('Hardware LED', ticket.specifics['ledStatus'].toString(), isDark),
                                if (ticket.resolutionNote != null && ticket.resolutionNote!.isNotEmpty)
                                  _buildSpecRow('Resolution', ticket.resolutionNote!, isDark),
                              ],
                            ],
                          ),
                        ),

                        // Conversation Messages Stream
                        Expanded(
                          child: StreamBuilder<List<SupportTicketMessage>>(
                            stream: _ticketService.streamTicketMessages(widget.ticketId),
                            builder: (context, msgSnap) {
                              final messages = msgSnap.data ?? [];
                              if (messages.isEmpty) {
                                return const Center(child: CircularProgressIndicator(color: kPrimaryColor));
                              }
                              return ListView.builder(
                                controller: _scrollController,
                                padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                                itemCount: messages.length,
                                itemBuilder: (context, idx) {
                                  return _buildMessageBubble(messages[idx], isDark);
                                },
                              );
                            },
                          ),
                        ),

                        // Resolved Banner OR Live Reply Composer
                        if (isResolved)
                          SafeArea(
                            top: false,
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: kStatusSuccess.withValues(alpha: 0.1),
                                border: Border(
                                  top: BorderSide(color: kStatusSuccess.withValues(alpha: 0.3)),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.verified_rounded, color: kStatusSuccess, size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Ticket ${SupportTicketStatus.label(ticket.status)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: kStatusSuccess,
                                          ),
                                        ),
                                        if (ticket.userRating != null)
                                          Text(
                                            'Rated ${ticket.userRating}/5 ⭐',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isDark ? kDarkTextSecondary : kTextSecondary,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: _reopenTicket,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: kPrimaryColor,
                                      side: const BorderSide(color: kPrimaryColor),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    child: const Text('Reopen', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          SafeArea(
                            top: false,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                              decoration: BoxDecoration(
                                color: isDark ? kDarkSurfaceColor : kSurfaceColor,
                                border: Border(
                                  top: BorderSide(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _replyController,
                                      maxLines: 3,
                                      minLines: 1,
                                      textInputAction: TextInputAction.send,
                                      onSubmitted: (_) => _sendReply(),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'Write a message to support...',
                                        filled: true,
                                        fillColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(20),
                                          borderSide: BorderSide(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  CircleAvatar(
                                    radius: 22,
                                    backgroundColor: kPrimaryColor,
                                    child: IconButton(
                                      icon: _isSending
                                          ? const SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                            )
                                          : const Icon(Icons.send_rounded, color: Colors.white, size: 19),
                                      onPressed: _isSending ? null : _sendReply,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
        );
      },
    );
  }

  Widget _buildSpecRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              '$label:',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isDark ? kDarkTextSecondary : kTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isDark ? kDarkTextPrimary : kTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(SupportTicketMessage msg, bool isDark) {
    if (msg.isSystem) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isDark ? Colors.white10 : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '${msg.text} • ${_formatDateTime(msg.createdAt)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? kDarkTextSecondary : Colors.grey.shade700,
            ),
          ),
        ),
      );
    }

    final bool isUser = msg.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isUser
              ? kPrimaryColor
              : (isDark ? const Color(0xFF1E293B) : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isUser ? 16 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 16),
          ),
          border: isUser
              ? null
              : Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isUser) ...[
                  const Icon(Icons.verified_user_rounded, size: 13, color: Color(0xFF2563EB)),
                  const SizedBox(width: 4),
                ],
                Text(
                  isUser ? 'You' : '${msg.senderName} (Admin Support)',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: isUser
                        ? Colors.white.withValues(alpha: 0.85)
                        : const Color(0xFF2563EB),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              msg.text,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: isUser ? Colors.white : (isDark ? kDarkTextPrimary : kTextPrimary),
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.bottomRight,
              child: Text(
                _formatDateTime(msg.createdAt),
                style: TextStyle(
                  fontSize: 9.5,
                  color: isUser
                      ? Colors.white.withValues(alpha: 0.7)
                      : (isDark ? kDarkTextSecondary : Colors.grey.shade500),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
