import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/auth.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/brand.dart';
import '../ui/workspace_style.dart';
import 'account.dart';
import 'auth_screens.dart';
import 'chat.dart';
import 'inventory.dart';
import 'orders.dart';
import 'receipt.dart';
import 'tasks.dart';
import 'technician_iot_health.dart';
import 'seller_overview.dart';

class GuestWorkspace extends StatefulWidget {
  const GuestWorkspace(
    this.auth, {
    this.onPendingOrder,
    this.onPendingChat,
    this.onClearPending,
    super.key,
  });
  final AuthController auth;
  final void Function(PendingFlowerOrder)? onPendingOrder;
  final void Function(Json)? onPendingChat;
  final VoidCallback? onClearPending;

  @override
  State<GuestWorkspace> createState() => _GuestWorkspaceState();
}

class _GuestWorkspaceState extends State<GuestWorkspace> {
  int selected = 0;
  String? loginEmail, loginNotice;
  int loginVersion = 0;

  void _showLogin(String? email, String? notice) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (!mounted) return;
    setState(() {
      selected = 1;
      loginEmail = email;
      loginNotice = notice;
      loginVersion++;
    });
  }

  Future<void> _promptOrder(
    BuildContext context,
    Json row,
    List<Json> rows,
  ) async {
    widget.onPendingOrder?.call((item: row, rows: rows));
    await showGuestAuthPrompt(
      context,
      auth: widget.auth,
      title: 'Đăng nhập để đặt hoa',
      subtitle: '${valueOf(row, 'name')} · ${valueOf(row, 'shopName')}',
      onCancelled: widget.onClearPending,
      onLogin: _showLogin,
    );
  }

  Future<void> _promptChat(BuildContext context, Json row) async {
    widget.onPendingChat?.call(row);
    await showGuestAuthPrompt(
      context,
      auth: widget.auth,
      title: 'Đăng nhập để nhắn shop',
      subtitle: valueOf(row, 'shopName'),
      onCancelled: widget.onClearPending,
      onLogin: _showLogin,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: selected == 0
        ? AppBar(
            centerTitle: false,
            toolbarHeight: 64,
            title: const BrandWordmark(height: 52),
            actions: [
              IconButton(
                tooltip: 'Tra cứu biên nhận',
                onPressed: () => openReceiptLookup(context, widget.auth.api),
                icon: const Icon(Icons.receipt_long_outlined),
              ),
              TextButton(
                onPressed: () {
                  widget.onClearPending?.call();
                  _showLogin(null, null);
                },
                child: const Text(
                  'Đăng nhập',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 6),
            ],
          )
        : null,
    body: SafeArea(
      child: KeyedSubtree(
        key: ValueKey('guest:$selected'),
        child: selected == 0
            ? CatalogPage(
                widget.auth.api,
                null,
                onGuestOrder: _promptOrder,
                onGuestChat: _promptChat,
              )
            : LoginScreen(
                widget.auth,
                key: ValueKey(loginVersion),
                initialEmail: loginEmail,
                notice: loginNotice,
              ),
      ),
    ),
    bottomNavigationBar: NavigationBar(
      animationDuration: const Duration(milliseconds: 250),
      selectedIndex: selected,
      onDestinationSelected: (index) {
        if (index == 1) widget.onClearPending?.call();
        setState(() => selected = index);
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.grid_view_rounded),
          label: 'Tổng quan',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Tài khoản',
        ),
      ],
    ),
  );
}

class Workspace extends StatefulWidget {
  const Workspace(
    this.auth,
    this.session, {
    this.pendingOrder,
    this.pendingChat,
    this.onPendingConsumed,
    super.key,
  });
  final AuthController auth;
  final Session session;
  final PendingFlowerOrder? pendingOrder;
  final Json? pendingChat;
  final VoidCallback? onPendingConsumed;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  int selected = 0;

  Future<void> _openChats(BuildContext context, ApiClient api, Session user) =>
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: const Text(
                'Tin nhắn',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            body: SafeArea(child: ChatsPage(api, user)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final api = widget.auth.api, user = widget.session;
    final hasChat = user.role != AppRole.technician;
    final labels = switch (user.role) {
      AppRole.technician => [
        'Tổng quan',
        'Công việc',
        'Lắp đặt',
        'Thiết bị',
        'Tài khoản',
      ],
      AppRole.staff => ['Tổng quan', 'Công việc', 'Tài khoản'],
      AppRole.seller => ['Tổng quan', 'Tủ hoa', 'Đơn hàng', 'Tài khoản'],
      AppRole.customer => ['Tổng quan', 'Đơn đặt', 'Tài khoản'],
    };
    final icons = switch (user.role) {
      AppRole.technician => [
        Icons.grid_view_rounded,
        Icons.assignment_outlined,
        Icons.build_outlined,
        Icons.monitor_heart_outlined,
        Icons.person_outline,
      ],
      AppRole.staff => [
        Icons.grid_view_rounded,
        Icons.assignment_outlined,
        Icons.person_outline,
      ],
      AppRole.seller => [
        Icons.grid_view_rounded,
        Icons.kitchen_outlined,
        Icons.shopping_bag_outlined,
        Icons.person_outline,
      ],
      AppRole.customer => [
        Icons.grid_view_rounded,
        Icons.shopping_bag_outlined,
        Icons.person_outline,
      ],
    };
    final active = selected.clamp(0, labels.length - 1);
    Widget body;
    if (active == 0) {
      body = user.role == AppRole.seller
          ? SellerOverviewPage(api, user, (index) {
              if (index == 3) {
                _openChats(context, api, user);
              } else {
                setState(() => selected = index);
              }
            })
          : user.role == AppRole.customer
          ? CatalogPage(
              api,
              user,
              onOpenOrders: () => setState(() => selected = 1),
              pendingOrder: widget.pendingOrder,
              pendingChat: widget.pendingChat,
              onPendingConsumed: widget.onPendingConsumed,
            )
          : OverviewPage(api, user, (index) {
              if (user.role == AppRole.staff && index == 2) {
                _openChats(context, api, user);
              } else {
                setState(() => selected = index);
              }
            });
    } else if (active == labels.length - 1) {
      body = AccountPage(widget.auth, user);
    } else {
      body = switch (user.role) {
        AppRole.technician => switch (active) {
          1 => TasksPage(api, user),
          2 => InstallationsPage(api),
          _ => TechnicianKioskHealthPage(api: api),
        },
        AppRole.staff => TasksPage(api, user),
        AppRole.seller =>
          active == 1 ? KiosksPage(api, user) : OrdersPage(api, user),
        AppRole.customer => OrdersPage(api, user),
      };
    }
    return Scaffold(
      appBar: active == 0 || user.role == AppRole.seller
          ? AppBar(
              centerTitle: false,
              toolbarHeight: 60,
              title: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BrandWordmark(height: 40),
                  SizedBox(width: 10),
                  Text(
                    'FloraBot',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            )
          : null,
      body: SafeArea(
        child: KeyedSubtree(key: ValueKey('${user.role}:$active'), child: body),
      ),
      floatingActionButton: hasChat
          ? FloatingActionButton(
              tooltip: 'Tin nhắn',
              backgroundColor: forest,
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
              onPressed: () => _openChats(context, api, user),
              child: const Icon(Icons.chat_bubble_outline_rounded),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        animationDuration: const Duration(milliseconds: 250),
        selectedIndex: active,
        onDestinationSelected: (index) => setState(() => selected = index),
        destinations: [
          for (var i = 0; i < labels.length; i++)
            NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
        ],
      ),
    );
  }
}

class OverviewPage extends StatelessWidget {
  const OverviewPage(this.api, this.session, this.navigate, {super.key});
  final ApiClient api;
  final Session session;
  final void Function(int) navigate;
  @override
  Widget build(BuildContext context) {
    final path = switch (session.role) {
      AppRole.technician || AppRole.staff => '/api/staff/tasks?page=1',
      AppRole.seller => '/api/sellers/${session.sellerId}/preorders?page=1',
      AppRole.customer => '/api/member/preorders?page=1',
    };
    return ResourceView(
      load: () => api.get(path),
      builder: (context, data, state) {
        final items = itemsOf(data);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkspaceHero(
              title: session.role == AppRole.technician
                  ? 'Công việc hôm nay'
                  : 'Nhân viên cửa hàng',
              subtitle: 'Xin chào, ${session.name}',
              image: session.role == AppRole.staff
                  ? BrandImages.stock
                  : BrandImages.hero,
            ),
            const SizedBox(height: 14),
            if (session.sellerStatus != null &&
                session.sellerStatus != 'ACTIVE')
              InfoBox(
                'Shop: ${statusText(session.sellerStatus)}',
                warning: true,
              ),
            WorkspaceActions(
              actions: [
                (
                  icon: Icons.assignment_outlined,
                  label: 'Công việc được giao',
                  onTap: () => navigate(1),
                ),
                (
                  icon: session.role == AppRole.technician
                      ? Icons.handyman_outlined
                      : Icons.chat_bubble_outline,
                  label: session.role == AppRole.technician
                      ? 'Lắp đặt kiosk'
                      : 'Nhắn với chủ shop',
                  onTap: () => navigate(2),
                ),
                if (session.role == AppRole.technician)
                  (
                    icon: Icons.sensors_outlined,
                    label: 'Tình trạng thiết bị',
                    onTap: () => navigate(3),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Gần đây',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            if (items.isEmpty) const InfoBox('Chưa có công việc.'),
            for (final item in items.take(3))
              RecordCard(
                title: valueOf(
                  item,
                  'productName',
                  valueOf(item, 'kioskName', 'Theo dõi tiến độ'),
                ),
                subtitle: valueOf(
                  item,
                  'instructions',
                  valueOf(item, 'orderCode', ''),
                ),
                onTap: () async {
                  if (session.role == AppRole.technician ||
                      session.role == AppRole.staff) {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TaskDetailPage(api, session, item),
                      ),
                    );
                    if (context.mounted) await state.reload(background: true);
                  } else {
                    navigate(1);
                  }
                },
                status: item['status'] ?? item['orderStatus'] ?? item['state'],
                statusLabel: dismantlingTaskStatusLabel(item),
              ),
          ],
        );
      },
    );
  }
}
