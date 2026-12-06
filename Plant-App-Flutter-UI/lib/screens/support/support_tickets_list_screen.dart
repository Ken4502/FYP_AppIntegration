import 'package:flutter/material.dart';
import '../../components/standard_app_bar.dart';
import '../../constants.dart';
import '../../models/support_ticket_model.dart';
import '../../services/support_ticket_service.dart';
import 'support_faq_screen.dart';
import 'support_submit_ticket_screen.dart';
import 'support_ticket_detail_screen.dart';

/// Unified Customer Support Hub & My Tickets screen (linked from Account & FAQ screens).
class SupportTicketsListScreen extends StatefulWidget {
  const SupportTicketsListScreen({super.key});

  @override
  State<SupportTicketsListScreen> createState() => _SupportTicketsListScreenState();
}

class _SupportTicketsListScreenState extends State<SupportTicketsListScreen> {
  final SupportTicketService _ticketService = SupportTicketService();
  String _filter = 'All'; // 'All', 'Active', 'Resolved'

  String _formatTimestamp(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;

    return Scaffold(
      backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
      appBar: const StandardAppBar(
        title: 'Customer Support Center',
        subtitle: 'FAQs, submit a ticket & live support replies',
      ),
      body: Column(
        children: [
          // Top Quick Actions (FAQ + New Ticket)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: _buildQuickActionCard(
                    isDark: isDark,
                    icon: Icons.quiz_outlined,
                    title: 'Browse FAQs',
                    subtitle: 'Quick answers & guides',
                    color: const Color(0xFF0284C7),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const CustomerSupportFaqScreen()),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildQuickActionCard(
                    isDark: isDark,
                    icon: Icons.add_comment_rounded,
                    title: 'Submit Ticket',
                    subtitle: 'Ask admin team',
                    color: kPrimaryColor,
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SupportSubmitTicketScreen()),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),

          // Filter Chips
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: ['All', 'Active', 'Resolved'].map((f) {
                final selected = _filter == f;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      f,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: selected ? Colors.white : (isDark ? kDarkTextPrimary : kTextPrimary),
                      ),
                    ),
                    selected: selected,
                    selectedColor: kPrimaryColor,
                    backgroundColor: isDark ? kDarkCardColor : kSurfaceColor,
                    side: BorderSide(color: selected ? kPrimaryColor : (isDark ? kDarkBorderSubtle : kBorderSubtle)),
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                );
              }).toList(),
            ),
          ),

          // Live Ticket List
          Expanded(
            child: StreamBuilder<List<SupportTicket>>(
              stream: _ticketService.streamUserTickets(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator(color: kPrimaryColor));
                }

                final allTickets = snapshot.data ?? [];
                final filtered = allTickets.where((t) {
                  if (_filter == 'Active') return !t.isResolved;
                  if (_filter == 'Resolved') return t.isResolved;
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.support_agent_rounded, size: 52, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(
                            allTickets.isEmpty
                                ? 'No Support Tickets Yet'
                                : 'No $_filter Tickets',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDark ? kDarkTextPrimary : kTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            allTickets.isEmpty
                                ? 'Need help connecting your ESP32 or managing plant care? Check the FAQ or submit a ticket.'
                                : 'Switch filters above to view your other support tickets.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark ? kDarkTextSecondary : kTextSecondary,
                            ),
                          ),
                          if (allTickets.isEmpty) ...[
                            const SizedBox(height: 16),
                            ElevatedButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const SupportSubmitTicketScreen()),
                                );
                              },
                              icon: const Icon(Icons.confirmation_number_outlined, size: 18),
                              label: const Text('Submit First Ticket'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kPrimaryColor,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, idx) {
                    return _buildTicketCard(filtered[idx], isDark);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionCard({
    required bool isDark,
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: isDark ? kDarkCardColor : kSurfaceColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: isDark ? kDarkTextSecondary : kTextSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

  Widget _buildTicketCard(SupportTicket ticket, bool isDark) {
    final statusCol = SupportTicketStatus.color(ticket.status);
    final statusLbl = SupportTicketStatus.label(ticket.status);

    return Material(
      color: isDark ? kDarkCardColor : kSurfaceColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SupportTicketDetailScreen(ticketId: ticket.id),
            ),
          );
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: ticket.hasUnreadForUser
                  ? kPrimaryColor
                  : (isDark ? kDarkBorderSubtle : kBorderSubtle),
              width: ticket.hasUnreadForUser ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    ticket.id,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: isDark ? kSecondaryColor : kPrimaryColor,
                    ),
                  ),
                  if (ticket.hasUnreadForUser) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: kPrimaryColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'ADMIN REPLIED',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusCol.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(SupportTicketStatus.icon(ticket.status), size: 12, color: statusCol),
                        const SizedBox(width: 4),
                        Text(
                          statusLbl,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: statusCol,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                ticket.subject,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.bold,
                  color: isDark ? kDarkTextPrimary : kTextPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                ticket.lastMessagePreview,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? kDarkTextSecondary : kTextSecondary,
                  height: 1.35,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.sensors_rounded, size: 13, color: isDark ? kDarkTextSecondary : kTextSecondary),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      ticket.iotDeviceName,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark ? kDarkTextSecondary : kTextSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatTimestamp(ticket.updatedAt),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark ? kDarkTextSecondary : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
