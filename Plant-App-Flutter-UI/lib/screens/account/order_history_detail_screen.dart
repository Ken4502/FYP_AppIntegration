import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:urbangreen/components/standard_app_bar.dart';
import 'package:urbangreen/constants.dart';
import 'package:urbangreen/models/cart_model.dart';
import 'package:urbangreen/models/order_model.dart';
import 'package:urbangreen/screens/shop/cart_screen.dart';
import 'package:urbangreen/services/order_service.dart';

class OrderHistoryDetailScreen extends StatelessWidget {
  final OrderModel? order;
  final String? orderId;

  const OrderHistoryDetailScreen({
    super.key,
    this.order,
    this.orderId,
  }) : assert(order != null || orderId != null, 'Either order or orderId must be provided');

  String _formatDate(DateTime? date) {
    if (date == null) return 'N/A';
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    final y = date.year;
    final hr = date.hour.toString().padLeft(2, '0');
    final min = date.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hr:$min';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final targetOrderId = orderId ?? order?.id ?? '';

    // Real-time live Firestore Stream: automatically updates whenever the Admin
    // changes delivery status, adds courier tracking number, or adds delivery notes!
    return StreamBuilder<OrderModel?>(
      initialData: order,
      stream: OrderService().getOrderStream(targetOrderId, userId: order?.userId),
      builder: (context, snapshot) {
        final currentOrder = snapshot.data ?? order;

        if (currentOrder != null) {
          return _buildContent(context, currentOrder);
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
            appBar: StandardAppBar(title: 'Order $targetOrderId', toolbarHeight: 68),
            body: const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Retrieving live order status from Firebase...', style: TextStyle(color: Colors.grey, fontSize: 13)),
                ],
              ),
            ),
          );
        }

        final errorDetails = snapshot.hasError
            ? OrderService.formatDatabaseError(snapshot.error, 'orders/$targetOrderId')
            : 'Order record #$targetOrderId could not be located in your Firebase Firestore database.';

        return Scaffold(
          backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
          appBar: StandardAppBar(title: 'Order $targetOrderId', toolbarHeight: 68),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(28.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.search_off_rounded, size: 72, color: Colors.orange.shade800),
                  const SizedBox(height: 18),
                  Text(
                    'Unable to Query Firebase Order',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: isDark ? kDarkTextPrimary : kTextPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    errorDetails,
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? kDarkTextSecondary : Colors.grey.shade700,
                      height: 1.4,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                    label: const Text('Return to Order History', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimaryColor,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, OrderModel order) {
    final theme = Theme.of(context);
    final isDark = context.isDarkMode;
    final dateStr = order.createdAt != null
        ? 'Placed on ${order.createdAt!.toLocal().toString().split(" ")[0]}'
        : 'Order Details';

    final isCancellable = order.status.toLowerCase() == 'processing' || order.status.toLowerCase() == 'pending';

    return Scaffold(
      backgroundColor: isDark ? kDarkBackgroundColor : kBackgroundColor,
      appBar: StandardAppBar(
        title: 'Order #${order.id}',
        subtitle: dateStr,
        toolbarHeight: 68,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(kDefaultPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status Tracking Timeline (Live synced with Admin)
            _buildStatusTracker(context, order),
            const SizedBox(height: 16),

            // Live Courier Fulfillment & Tracking Card (Reflects Admin Updates)
            if ((order.trackingNumber != null && order.trackingNumber!.trim().isNotEmpty) ||
                (order.deliveryNotes != null && order.deliveryNotes!.trim().isNotEmpty) ||
                order.lastUpdated != null) ...[
              _buildDeliveryTrackingCard(context, order),
              const SizedBox(height: 16),
            ],

            // Order Metadata
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Order Placed',
                          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatDate(order.createdAt),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Status',
                          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          order.status.toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: order.status.toLowerCase() == 'cancelled' ? Colors.redAccent : theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Ordered Items List
            Text(
              'Items Ordered (${order.totalItemCount})',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 1,
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: order.items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = order.items[index];
                  final isNetwork = item.imageUrl.startsWith('http');

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 50,
                        height: 50,
                        child: isNetwork
                            ? Image.network(
                                item.imageUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  color: Colors.grey.shade200,
                                  child: const Icon(Icons.spa, size: 24),
                                ),
                              )
                            : Image.asset(
                                item.imageUrl.isNotEmpty
                                    ? item.imageUrl
                                    : 'assets/images/image_1.png',
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  color: Colors.grey.shade200,
                                  child: const Icon(Icons.spa, size: 24),
                                ),
                              ),
                      ),
                    ),
                    title: Text(
                      item.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text('Qty: ${item.quantity} × RM ${item.price.toStringAsFixed(2)}'),
                    trailing: Text(
                      'RM ${(item.price * item.quantity).toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),

            // Delivery Address
            Text(
              'Delivery Address',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: ListTile(
                leading: const Icon(Icons.location_on_outlined, color: kPrimaryColor),
                title: Text(order.formattedAddress),
              ),
            ),
            const SizedBox(height: 20),

            // Payment Method
            Text(
              'Payment Method',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: ListTile(
                leading: const Icon(Icons.payment_outlined, color: kPrimaryColor),
                title: Text(order.paymentMethod),
                subtitle: const Text('Secured Payment'),
              ),
            ),
            const SizedBox(height: 20),

            // Pricing Summary Card
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Subtotal'),
                        Text('RM ${order.subtotal.toStringAsFixed(2)}'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Delivery Fee'),
                        Text(order.deliveryFee == 0 ? 'FREE' : 'RM ${order.deliveryFee.toStringAsFixed(2)}'),
                      ],
                    ),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Paid',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'RM ${order.totalAmount.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Buy Again Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.replay_rounded, size: 20),
                label: const Text('Buy Again (Re-add to Cart)', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimaryColor,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  final cart = Provider.of<CartModel>(context, listen: false);
                  for (final item in order.items) {
                    cart.addItem(item);
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('🛒 Added ${order.totalItemCount} items from ${order.id} back to Cart!'),
                      backgroundColor: kPrimaryColor,
                      action: SnackBarAction(
                        label: 'View Cart',
                        textColor: Colors.white,
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const CartScreen()),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),

            // Copy Digital Receipt Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.receipt_rounded, size: 20),
                label: const Text('Copy Digital Receipt'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kTextPrimary,
                  side: const BorderSide(color: kBorderSubtle),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  final receipt = StringBuffer();
                  receipt.writeln('==============================');
                  receipt.writeln('       URBANGREEN RECEIPT     ');
                  receipt.writeln('==============================');
                  receipt.writeln('Order ID: ${order.id}');
                  receipt.writeln('Date: ${_formatDate(order.createdAt)}');
                  receipt.writeln('Status: ${order.status}');
                  if (order.trackingNumber != null && order.trackingNumber!.trim().isNotEmpty) {
                    receipt.writeln('Tracking #: ${order.trackingNumber}');
                  }
                  if (order.deliveryNotes != null && order.deliveryNotes!.trim().isNotEmpty) {
                    receipt.writeln('Delivery Notes: ${order.deliveryNotes}');
                  }
                  receipt.writeln('Payment: ${order.paymentMethod}');
                  receipt.writeln('Address: ${order.formattedAddress}');
                  receipt.writeln('------------------------------');
                  for (final item in order.items) {
                    receipt.writeln('${item.name} x${item.quantity} - RM ${(item.price * item.quantity).toStringAsFixed(2)}');
                  }
                  receipt.writeln('------------------------------');
                  receipt.writeln('Delivery Fee: RM ${order.deliveryFee.toStringAsFixed(2)}');
                  receipt.writeln('TOTAL PAID: RM ${order.totalAmount.toStringAsFixed(2)}');
                  receipt.writeln('==============================');

                  Clipboard.setData(ClipboardData(text: receipt.toString()));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('📋 Receipt copied to clipboard!'),
                      backgroundColor: Colors.black87,
                    ),
                  );
                },
              ),
            ),

            // Cancel Order in Firebase Button (if Processing/Pending)
            if (isCancellable) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.cancel_outlined, size: 20, color: Colors.redAccent),
                  label: const Text('Cancel Order in Firebase', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.5)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _confirmCancelOrder(context, order),
                ),
              ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  void _confirmCancelOrder(BuildContext context, OrderModel order) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Cancel Order in Firebase?'),
        content: Text('Are you sure you want to cancel Order #${order.id}? This will immediately update the status in Firebase Firestore and release inventory.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep Order'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await OrderService().cancelOrder(order.id, order.userId);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Order #${order.id} cancelled in Firebase Firestore.'),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                  Navigator.pop(context);
                }
              } catch (e) {
                if (context.mounted) {
                  final explanation = OrderService.formatDatabaseError(e, 'cancelOrder');
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Failed to cancel order: $explanation'),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Yes, Cancel Order', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusTracker(BuildContext context, OrderModel order) {
    final isDark = context.isDarkMode;
    final statusLower = order.status.toLowerCase();

    if (statusLower == 'cancelled') {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF3B1E1E) : Colors.red.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isDark ? const Color(0xFF6B2B2B) : Colors.red.shade200),
        ),
        child: Row(
          children: [
            Icon(Icons.cancel_outlined, color: isDark ? const Color(0xFFEF9A9A) : Colors.red.shade700, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Order Cancelled in Firebase',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isDark ? const Color(0xFFFFCDD2) : Colors.red.shade900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'This order was cancelled in Firestore and will not be fulfilled.',
                    style: TextStyle(
                      color: isDark ? const Color(0xFFEF9A9A) : Colors.red.shade700,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final steps = ['Processing', 'Shipped', 'Delivered'];
    int activeIndex = 0;
    if (statusLower == 'shipped') {
      activeIndex = 1;
    } else if (statusLower == 'delivered' || statusLower == 'completed') {
      activeIndex = 2;
    }

    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? kDarkCardColor : theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? kDarkBorderSubtle : Colors.grey.shade200),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(steps.length, (idx) {
          final isCompleted = idx <= activeIndex;
          final isCurrent = idx == activeIndex;

          IconData icon;
          if (idx == 0) {
            icon = Icons.receipt;
          } else if (idx == 1) {
            icon = Icons.local_shipping;
          } else {
            icon = Icons.check_circle;
          }

          return Column(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: isCompleted
                    ? theme.colorScheme.primary
                    : (isDark ? kDarkSurfaceColor : Colors.grey.shade300),
                child: Icon(
                  icon,
                  size: 18,
                  color: isCompleted ? Colors.white : (isDark ? kDarkTextSecondary : Colors.grey.shade600),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                steps[idx],
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                  color: isCompleted ? theme.colorScheme.primary : (isDark ? kDarkTextSecondary : Colors.grey),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildDeliveryTrackingCard(BuildContext context, OrderModel order) {
    final isDark = context.isDarkMode;
    final theme = Theme.of(context);
    final hasTracking = order.trackingNumber != null && order.trackingNumber!.trim().isNotEmpty;
    final hasNotes = order.deliveryNotes != null && order.deliveryNotes!.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF162A22) : const Color(0xFFF1F8F5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF2E7D32) : const Color(0xFFA5D6A7),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1B5E20) : const Color(0xFFC8E6C9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.local_shipping_rounded,
                  color: isDark ? const Color(0xFFA5D6A7) : const Color(0xFF1B5E20),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Fulfillment & Courier Tracking',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: isDark ? kDarkTextPrimary : kTextPrimary,
                      ),
                    ),
                    Text(
                      'Live sync with UrbanGreen Fulfillment Dispatch',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark ? kDarkTextSecondary : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2E7D32) : const Color(0xFF43A047),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sync_rounded, color: Colors.white, size: 12),
                    SizedBox(width: 4),
                    Text(
                      'Live',
                      style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (hasTracking) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? kDarkCardColor : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: isDark ? kDarkBorderSubtle : Colors.grey.shade300),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'WAYBILL / TRACKING NUMBER',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        SelectableText(
                          order.trackingNumber!,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: const Text('Copy', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: order.trackingNumber!));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('📦 Tracking number "${order.trackingNumber}" copied!'),
                          backgroundColor: kPrimaryColor,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
          if (hasNotes) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? kDarkCardColor : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: isDark ? kDarkBorderSubtle : Colors.grey.shade300),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.notes_rounded, size: 18, color: Colors.blueGrey),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Courier / Delivery Instructions',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          order.deliveryNotes!,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? kDarkTextPrimary : kTextPrimary,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (order.lastUpdated != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.history_toggle_off_rounded, size: 13, color: isDark ? kDarkTextSecondary : Colors.grey.shade600),
                const SizedBox(width: 5),
                Text(
                  'Fulfillment status updated: ${_formatDate(order.lastUpdated)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? kDarkTextSecondary : Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
