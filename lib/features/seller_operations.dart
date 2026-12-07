import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/workspace_style.dart';
import 'inventory.dart';
import 'seller_tools.dart';
import 'tasks.dart';
import 'insights.dart';
import 'subscriptions.dart';
import 'orders.dart';
import 'preorder_retrievals.dart';

class SellerOperationGrid extends StatelessWidget {
  const SellerOperationGrid({required this.api, required this.user, super.key});
  final ApiClient api;
  final Session user;
  @override
  Widget build(BuildContext context) {
    final entries = <(IconData, String, Widget Function())>[
      (
        Icons.local_florist_outlined,
        'Mẫu hoa và phụ kiện',
        () => _SellerSectionTabs(
          labels: const ['Mẫu hoa', 'Phụ kiện'],
          pages: [
            () => ProductsPage(api, user),
            () => AccessoriesPage(api, user),
          ],
        ),
      ),
      (
        Icons.support_agent_outlined,
        'Phản ánh chất lượng',
        () => ComplaintsPage(api, user),
      ),
      (
        Icons.people_outline,
        'Nhân viên shop',
        () => _SellerSectionTabs(
          labels: const ['Nhân viên', 'Giao việc'],
          pages: [
            () => StaffManagementPage(api, user),
            () => TasksPage(api, user),
          ],
        ),
      ),
      (
        Icons.account_balance_outlined,
        'Kênh thanh toán',
        () => PaymentChannelPage(api, user),
      ),
      (
        Icons.payments_outlined,
        'Hoàn tiền trực tiếp',
        () => SellerRefundsPage(api, user),
      ),
      (
        Icons.bar_chart_rounded,
        'Doanh số và dự báo',
        () => InsightsPage(api, user),
      ),
      (
        Icons.event_repeat_outlined,
        'Kỳ thuê kiosk',
        () => _SellerSectionTabs(
          labels: const ['Kỳ thuê & gia hạn', 'Chấm dứt thuê'],
          pages: [
            () => SubscriptionsPage(api, user),
            () => TerminationsPage(api, user),
          ],
        ),
      ),
      (
        Icons.event_note_outlined,
        'Đơn hàng đặt trước',
        () => OrdersPage(api, user),
      ),
      (
        Icons.assignment_return_outlined,
        'Thu hồi hoa quá hạn',
        () => PreorderRetrievalsPage(api, user),
      ),
    ];
    return WorkspaceActions(
      edgeToEdge: true,
      actions: [
        for (final entry in entries)
          (
            icon: entry.$1,
            label: entry.$2,
            onTap: () => openPage(context, entry.$2, entry.$3()),
          ),
      ],
    );
  }
}

class _SellerSectionTabs extends StatefulWidget {
  const _SellerSectionTabs({required this.labels, required this.pages});
  final List<String> labels;
  final List<Widget Function()> pages;

  @override
  State<_SellerSectionTabs> createState() => _SellerSectionTabsState();
}

class _SellerSectionTabsState extends State<_SellerSectionTabs> {
  int selected = 0;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: widget.labels.length,
    child: Column(
      children: [
        TabBar(
          labelColor: forest,
          unselectedLabelColor: const Color(0xFF617568),
          indicatorColor: forest,
          dividerColor: Colors.transparent,
          onTap: (index) => setState(() => selected = index),
          tabs: [for (final label in widget.labels) Tab(text: label)],
        ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey(selected),
            child: widget.pages[selected](),
          ),
        ),
      ],
    ),
  );
}
