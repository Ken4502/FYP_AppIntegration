import 'package:flutter/material.dart';
import '../../components/standard_app_bar.dart';
import '../../constants.dart';
import '../../models/support_ticket_model.dart';
import '../../services/support_ticket_service.dart';
import 'support_submit_ticket_screen.dart';
import 'support_tickets_list_screen.dart';

class CustomerSupportFaqScreen extends StatefulWidget {
  final String? initialCategory;

  const CustomerSupportFaqScreen({super.key, this.initialCategory});

  @override
  State<CustomerSupportFaqScreen> createState() => _CustomerSupportFaqScreenState();
}

class _CustomerSupportFaqScreenState extends State<CustomerSupportFaqScreen> {
  final SupportTicketService _ticketService = SupportTicketService();
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _expandedIds = <String>{};
  String _selectedCategory = 'All';

  static const List<String> _categories = [
    'All',
    'IoT Connection',
    'Watering & Sensors',
    'Plant Care & AI',
    'Orders & Account',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialCategory != null && _categories.contains(widget.initialCategory)) {
      _selectedCategory = widget.initialCategory!;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<FaqItem> get _filteredFaqs {
    final query = _searchController.text.trim().toLowerCase();
    return SupportTicketService.faqItems.where((item) {
      if (_selectedCategory != 'All' && item.category != _selectedCategory) {
        return false;
      }
      if (query.isEmpty) return true;
      return item.question.toLowerCase().contains(query) ||
          item.answer.toLowerCase().contains(query) ||
          item.category.toLowerCase().contains(query);
    }).toList();
  }

  void _openSubmitTicket() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SupportSubmitTicketScreen()),
    );
  }

  void _openMyTickets() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SupportTicketsListScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final faqs = _filteredFaqs;

    return Scaffold(
      backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
      appBar: StandardAppBar(
        title: 'Customer Support & FAQ',
        subtitle: 'Instant answers & technical assistance',
        actions: [
          StreamBuilder<List<SupportTicket>>(
            stream: _ticketService.streamUserTickets(),
            builder: (context, snapshot) {
              final tickets = snapshot.data ?? [];
              final unreadCount = tickets.where((t) => t.hasUnreadForUser).length;
              return Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton.icon(
                  onPressed: _openMyTickets,
                  style: TextButton.styleFrom(
                    foregroundColor: kPrimaryColor,
                    backgroundColor: kPrimaryColor.withValues(alpha: 0.1),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.forum_outlined, size: 18),
                      if (unreadCount > 0)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(
                              color: kStatusDanger,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                  label: Text(
                    tickets.isEmpty ? 'My Tickets' : 'Tickets (${tickets.length})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Search Box
            Container(
              decoration: BoxDecoration(
                color: isDark ? kDarkCardColor : kSurfaceColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                style: TextStyle(
                  fontSize: 13.5,
                  color: isDark ? kDarkTextPrimary : kTextPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Search FAQs (e.g. hotspot, 5GHz, watering, reset)...',
                  hintStyle: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? kDarkTextSecondary : kTextSecondary,
                  ),
                  prefixIcon: const Icon(Icons.search_rounded, color: kPrimaryColor, size: 20),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Category Filter Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _categories.map((cat) {
                  final selected = _selectedCategory == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: selected
                              ? Colors.white
                              : (isDark ? kDarkTextPrimary : kTextPrimary),
                        ),
                      ),
                      selected: selected,
                      selectedColor: kPrimaryColor,
                      backgroundColor: isDark ? kDarkCardColor : kSurfaceColor,
                      side: BorderSide(
                        color: selected ? kPrimaryColor : (isDark ? kDarkBorderSubtle : kBorderSubtle),
                      ),
                      onSelected: (_) => setState(() => _selectedCategory = cat),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 18),

            // Header Row + Expand Hint
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Frequently Asked Questions (${faqs.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_expandedIds.length == faqs.length && faqs.isNotEmpty) {
                        _expandedIds.clear();
                      } else {
                        _expandedIds
                          ..clear()
                          ..addAll(faqs.map((e) => e.id));
                      }
                    });
                  },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    _expandedIds.length == faqs.length && faqs.isNotEmpty
                        ? 'Collapse All'
                        : 'Expand All',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kPrimaryColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // FAQ Rows (Press a question row to expand its answer)
            if (faqs.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: isDark ? kDarkCardColor : kSurfaceColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                ),
                child: Column(
                  children: [
                    Icon(Icons.search_off_rounded, size: 38, color: Colors.grey.shade400),
                    const SizedBox(height: 8),
                    Text(
                      'No matching FAQ found',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Try another keyword or submit a support ticket below.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: isDark ? kDarkTextSecondary : kTextSecondary),
                    ),
                  ],
                ),
              )
            else
              ...faqs.map((faq) => _buildFaqRow(faq, isDark)),

            const SizedBox(height: 22),

            // Submit a Ticket CTA Card below all FAQs
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: isDark ? kDarkCardColor : kSurfaceColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: kPrimaryColor.withValues(alpha: 0.35), width: 1.3),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: kPrimaryColor.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.support_agent_rounded, color: kPrimaryColor, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Still need assistance?',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: isDark ? kDarkTextPrimary : kTextPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Submit a support ticket with your IoT device diagnostics and chat directly with our admin team.',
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
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: _openSubmitTicket,
                    icon: const Icon(Icons.confirmation_number_outlined, size: 19),
                    label: const Text(
                      'Submit a Support Ticket',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _openMyTickets,
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: const Text(
                      'View My Submitted Tickets',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kPrimaryColor,
                      side: const BorderSide(color: kPrimaryColor),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFaqRow(FaqItem faq, bool isDark) {
    final isExpanded = _expandedIds.contains(faq.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : kSurfaceColor,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: isExpanded
              ? kPrimaryColor.withValues(alpha: 0.45)
              : (isDark ? kDarkBorderSubtle : kBorderSubtle),
          width: isExpanded ? 1.4 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: () {
            setState(() {
              if (isExpanded) {
                _expandedIds.remove(faq.id);
              } else {
                _expandedIds.add(faq.id);
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Question Row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: kPrimaryColor.withValues(alpha: isExpanded ? 0.16 : 0.09),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        faq.icon,
                        size: 18,
                        color: isDark ? kSecondaryColor : kPrimaryColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            faq.category.toUpperCase(),
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: isDark ? kSecondaryColor : kPrimaryColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            faq.question,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? kDarkTextPrimary : kTextPrimary,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedRotation(
                      turns: isExpanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: isExpanded
                            ? kPrimaryColor
                            : (isDark ? kDarkTextSecondary : kTextSecondary),
                        size: 24,
                      ),
                    ),
                  ],
                ),

                // Expandable Answer Body
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeInOut,
                  alignment: Alignment.topCenter,
                  child: !isExpanded
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark ? kDarkSurfaceColor : kBackgroundColor,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: isDark ? kDarkBorderSubtle : kBorderSubtle),
                            ),
                            child: Text(
                              faq.answer,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: isDark ? kDarkTextSecondary : Colors.grey.shade800,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
