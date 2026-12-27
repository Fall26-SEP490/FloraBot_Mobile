import 'direct_refund.dart';
import 'inventory_history.dart';
import 'dart:async';
import 'preorder_support.dart';
import 'preorder_quote.dart';
import '../ui/inventory_widgets.dart';
import 'flower_advisor.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import 'payment_qr.dart';
import 'inventory.dart';
import 'chat.dart';
import 'receipt.dart';
import 'customer_reviews.dart';
import 'customer_kiosks.dart';
import '../ui/customer_flower_card.dart';
import '../ui/workspace_style.dart';
import 'customer_catalog_filters.dart';
import 'catalog_distance.dart';
import 'customer_preorder_form.dart';

Future<DateTime?> choosePickup(
  BuildContext context, {
  DateTime? initial,
  required DateTime Function() now,
}) async {
  const vietnamOffset = Duration(hours: 7);
  final localNow = now().toUtc().add(vietnamOffset);
  final earliest = localNow.add(quoteMinLead);
  final latest = localNow.add(quoteMaxLead);
  final localInitial = initial?.toUtc().add(vietnamOffset);
  final start =
      localInitial != null &&
          localInitial.isAfter(earliest) &&
          localInitial.isBefore(latest)
      ? localInitial
      : localNow.add(const Duration(hours: 2));
  final day = await showDatePicker(
    context: context,
    initialDate: start,
    firstDate: localNow,
    lastDate: latest,
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(start),
  );
  if (time == null) return null;
  final result = DateTime.utc(
    day.year,
    day.month,
    day.day,
    time.hour,
    time.minute,
  ).subtract(vietnamOffset);
  final error = quotePickupError(result, now: now());
  if (error != null) throw ApiError(400, error);
  return result;
}

typedef PendingFlowerOrder = ({Json item, List<Json> rows});

class CatalogPage extends StatefulWidget {
  const CatalogPage(
    this.api,
    this.session, {
    this.onOpenOrders,
    this.initialSearch = '',
    this.sellerId,
    this.onGuestOrder,
    this.onGuestChat,
    this.pendingOrder,
    this.pendingChat,
    this.onPendingConsumed,
    super.key,
  });
  final ApiClient api;
  final Session? session;
  final String initialSearch;
  final String? sellerId;
  final VoidCallback? onOpenOrders;
  final Future<void> Function(BuildContext, Json, List<Json>)? onGuestOrder;
  final Future<void> Function(BuildContext, Json)? onGuestChat;
  final PendingFlowerOrder? pendingOrder;
  final Json? pendingChat;
  final VoidCallback? onPendingConsumed;
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final _resourceKey = GlobalKey<ResourceViewState>();
  String search = '';
  final overviewSearch = TextEditingController();
  CustomerCatalogFilters filters = const CustomerCatalogFilters();
  int visibleFlowers = 6;
  KioskDistances _distances = const {};
  bool _pendingHandled = false;

  @override
  void initState() {
    super.initState();
    search = widget.initialSearch.trim();
    overviewSearch.text = search;
    catalogDistances(widget.api).then((distances) {
      if (mounted && distances.isNotEmpty) {
        setState(() => _distances = distances);
      }
    });
    _resumePendingIfNeeded();
  }

  void _resumePendingIfNeeded() {
    if (_pendingHandled || widget.session == null) return;
    final pendingOrder = widget.pendingOrder;
    final pendingChat = widget.pendingChat;
    if (pendingOrder == null && pendingChat == null) return;
    _pendingHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      widget.onPendingConsumed?.call();
      if (!mounted) return;
      if (pendingOrder != null) {
        await _openPreorder(pendingOrder.item, rows: pendingOrder.rows);
      } else if (pendingChat != null) {
        final sellerId = '${pendingChat['sellerId'] ?? ''}';
        if (sellerId.isNotEmpty) {
          await openCustomerChat(
            context,
            widget.api,
            sellerId,
            productId: '${pendingChat['productId'] ?? ''}',
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _searchDelay?.cancel();
    overviewSearch.dispose();
    super.dispose();
  }

  Timer? _searchDelay;
  int _generation = 0;
  bool _loadingMore = false;
  bool _incomplete = false;

  Future<dynamic> loadOverview() async {
    final generation = ++_generation;
    _incomplete = false;
    _loadingMore = false;
    final flowers = <Json>[];
    final seen = <(String, String)>{};
    Future<bool> append(int page) async {
      final result = await widget.api.get('/api/shop/catalog?page=$page');
      if (!mounted || generation != _generation) return false;
      for (final row in itemsOf(result)) {
        if (widget.sellerId == null
            ? isCustomerFlowerSoldOut(row)
            : row['sellerId'] != widget.sellerId) {
          continue;
        }
        final product = row['productId'];
        final kiosk = row['kioskId'];
        if (product is String &&
            kiosk is String &&
            !seen.add((product, kiosk))) {
          continue;
        }
        flowers.add(row);
      }
      return result is Map && result['hasMore'] == true;
    }

    Future<void> remaining() async {
      var page = 2;
      try {
        while (await append(page++)) {
          if (!mounted || generation != _generation) return;
          setState(() {});
        }
      } catch (_) {
        if (mounted && generation == _generation) _incomplete = true;
      } finally {
        if (mounted && generation == _generation) {
          setState(() => _loadingMore = false);
        }
      }
    }

    if (await append(1) && mounted && generation == _generation) {
      _loadingMore = true;
      unawaited(remaining());
    }
    return {'items': flowers, 'hasMore': false};
  }

  Future<void> openFilters(List<Json> rows) async {
    final selected = await showCustomerCatalogFilters(context, rows, filters);
    if (selected != null && mounted) {
      setState(() {
        filters = selected.filters;
        if (selected.clearSearch) {
          search = '';
          _searchDelay?.cancel();
          overviewSearch.clear();
        }
        visibleFlowers = 6;
      });
    }
  }

  Future<void> openShop(Json row) async {
    final sellerId = '${row['sellerId'] ?? ''}';
    if (sellerId.isEmpty || sellerId == widget.sellerId) return;
    await openPage<void>(
      context,
      valueOf(row, 'shopName', 'Shop hoa'),
      CatalogPage(
        widget.api,
        widget.session,
        sellerId: sellerId,
        onGuestOrder: widget.onGuestOrder,
        onGuestChat: widget.onGuestChat,
        onOpenOrders: widget.onOpenOrders == null
            ? null
            : () {
                Navigator.of(context).popUntil((route) => route.isFirst);
                widget.onOpenOrders!();
              },
      ),
    );
  }

  Future<void> preview(
    ResourceViewState state,
    Json row,
    List<Json> rows,
  ) async {
    final sellerId = '${row['sellerId'] ?? ''}';
    final order = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (detailContext) => CustomerFlowerDetail(
          item: row,
          onShop: sellerId.isEmpty || sellerId == widget.sellerId
              ? null
              : () => openShop(row),
          onReviews: () => Navigator.push<void>(
            detailContext,
            MaterialPageRoute(
              builder: (_) => CustomerReviewsPage(
                widget.api,
                productId: '${row['productId']}',
                sellerId: sellerId,
                canReview: widget.session?.role == AppRole.customer,
              ),
            ),
          ),
          onChat: sellerId.isEmpty
              ? null
              : () {
                  if (widget.session == null) {
                    widget.onGuestChat?.call(detailContext, row);
                  } else {
                    openCustomerChat(
                      detailContext,
                      widget.api,
                      sellerId,
                      productId: '${row['productId'] ?? ''}',
                    );
                  }
                },
        ),
      ),
    );
    if (order == true && mounted) await book(state, row, rows: rows);
  }

  Future<void> openAdvisor() => openPage<void>(
    context,
    'Gợi ý chọn hoa',
    FlowerAdvisorPage(
      widget.api,
      onViewSuggestion: (suggestion) async {
        final name = valueOf(suggestion, 'name', '');
        final query = name.length > 100 ? name.substring(0, 100) : name;
        await openPage<void>(
          context,
          'Mẫu hoa gợi ý',
          CatalogPage(
            widget.api,
            widget.session,
            initialSearch: query,
            onGuestOrder: widget.onGuestOrder,
            onGuestChat: widget.onGuestChat,
            onOpenOrders: widget.onOpenOrders == null
                ? null
                : () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    widget.onOpenOrders!();
                  },
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => ResourceView(
    key: _resourceKey,
    resourceKey: 'customer-overview-all',
    padding: const EdgeInsets.only(bottom: 24),
    load: loadOverview,
    builder: (context, data, state) {
      final catalogRows = nearestOffers(itemsOf(data), _distances);
      final rows = widget.sellerId == null
          ? catalogRows
          : <Json>[
              ...catalogRows.where((row) => !isCustomerFlowerSoldOut(row)),
              ...catalogRows.where(isCustomerFlowerSoldOut),
            ];
      final matching = filterCustomerFlowers(
        rows,
        filters,
        search,
        includeSoldOut: widget.sellerId != null,
      );
      final flowers = matching.take(visibleFlowers).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loadingMore) const LinearProgressIndicator(),
          if (_incomplete)
            TextButton(
              onPressed: () => _resourceKey.currentState?.reload(),
              child: const Text('Chưa tải đủ mẫu hoa. Thử lại'),
            ),
          if (widget.sellerId == null &&
              widget.initialSearch.isEmpty &&
              search.isEmpty) ...[
            const WorkspaceHero(
              title: 'Một chút hoa,\nmột ngày vui',
              subtitle: 'Dành cho bạn',
              edgeToEdge: true,
            ),
            const SizedBox(height: 16),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: TextField(
                          controller: overviewSearch,
                          style: const TextStyle(fontSize: 14),
                          textInputAction: TextInputAction.search,
                          decoration: const InputDecoration(
                            hintText: 'Tìm hoa hoặc shop',
                            prefixIcon: Icon(Icons.search_rounded, size: 21),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            isDense: true,
                          ),
                          onChanged: (value) {
                            _searchDelay?.cancel();
                            _searchDelay = Timer(
                              const Duration(milliseconds: 275),
                              () => setState(() {
                                search = value.trim();
                                visibleFlowers = 6;
                              }),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        tooltip: 'Gợi ý chọn hoa bằng AI',
                        style: IconButton.styleFrom(
                          padding: const EdgeInsets.all(10),
                          backgroundColor: Colors.white,
                          foregroundColor: forest,
                          side: const BorderSide(color: Color(0xFFD4E0D4)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: state.busy ? null : openAdvisor,
                        icon: const Icon(
                          Icons.local_florist_outlined,
                          size: 21,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        tooltip: 'Bộ lọc',
                        style: IconButton.styleFrom(
                          padding: const EdgeInsets.all(10),
                          backgroundColor: Colors.white,
                          foregroundColor: forest,
                          side: const BorderSide(color: Color(0xFFD4E0D4)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: state.busy ? null : () => openFilters(rows),
                        icon: Icon(
                          filters.active
                              ? Icons.filter_alt_rounded
                              : Icons.filter_list,
                          size: 24,
                        ),
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CustomerKiosksPage(widget.api),
                      ),
                    ),
                    icon: const Icon(Icons.place_outlined),
                    label: const Text('Tìm kiosk'),
                  ),
                ),
                const SizedBox(height: 4),
                if (flowers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      search.isEmpty && !filters.active
                          ? 'Chưa có mẫu hoa nào.'
                          : 'Không tìm thấy mẫu hoa phù hợp.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 700 ? 3 : 2;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 12) / columns;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final row in flowers)
                            SizedBox(
                              width: width,
                              child: CustomerFlowerCard(
                                item: row,
                                onShop:
                                    state.busy ||
                                        row['sellerId'] == null ||
                                        row['sellerId'] == widget.sellerId
                                    ? null
                                    : () => openShop(row),
                                onOpen: state.busy
                                    ? null
                                    : () => preview(state, row, rows),
                                onOrder: state.busy || !canCustomerPreorder(row)
                                    ? null
                                    : () => book(state, row, rows: rows),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                if (matching.length > visibleFlowers) ...[
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: state.busy
                        ? null
                        : () => setState(() => visibleFlowers += 6),
                    child: const Text('Xem thêm mẫu hoa'),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
  Future<void> _openPreorder(
    Json row, {
    List<Json> rows = const [],
    ResourceViewState? state,
  }) async {
    final result = await openCustomerPreorderForm(
      context,
      api: widget.api,
      item: row,
      catalogRows: rows,
    );
    if (!mounted || result == null) return;
    if (result == CustomerPreorderResult.viewOrders) {
      if (widget.onOpenOrders != null) {
        widget.onOpenOrders!();
      } else {
        message(context, 'Đã gửi yêu cầu. Xem báo giá tại mục Đơn đặt.');
      }
      return;
    }
    await (state ?? _resourceKey.currentState)?.reload();
  }

  Future<void> book(
    ResourceViewState state,
    Json row, {
    List<Json> rows = const [],
  }) async {
    if (widget.session == null) {
      await widget.onGuestOrder?.call(context, row, rows);
      return;
    }
    await _openPreorder(row, rows: rows, state: state);
  }
}

class OrdersPage extends StatefulWidget {
  const OrdersPage(this.api, this.session, {super.key});
  final ApiClient api;
  final Session session;
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  final searchInput = TextEditingController();
  String search = '', filter = 'ALL';
  int page = 1;
  bool get seller => widget.session.role == AppRole.seller;
  String get base => seller
      ? '/api/sellers/${widget.session.sellerId}/preorders'
      : '/api/member/preorders';

  @override
  void dispose() {
    searchInput.dispose();
    super.dispose();
  }

  List<(String, String)> get _filters => seller
      ? const [
          ('ALL', 'Tất cả'),
          ('ATTENTION', 'Cần xử lý'),
          ('QUOTED', 'Chờ khách'),
          ('READY', 'Tại tủ'),
          ('COMPLETED', 'Hoàn tất'),
          ('CANCELLED', 'Hủy / Hết hạn'),
        ]
      : const [
          ('ALL', 'Tất cả'),
          ('ATTENTION', 'Cần xử lý'),
          ('TRACKING', 'Đang theo dõi'),
          ('READY', 'Nhận tại tủ'),
          ('STORE_PICKUP', 'Nhận tại shop'),
          ('COMPLETED', 'Hoàn tất'),
          ('CANCELLED', 'Hủy / Hết hạn'),
        ];

  bool matchesFilter(Json row, String code) => switch (code) {
    'ATTENTION' => preorderNeedsAttention(row, seller: seller),
    'TRACKING' =>
      !preorderClosed(row) && !preorderNeedsAttention(row, seller: seller),
    'QUOTED' =>
      (row['orderStatus'] == null &&
              row['state'] == 'QUOTED' &&
              !preorderQuoteExpired(row)) ||
          row['orderStatus'] == 'AWAITING_PAYMENT',
    'READY' =>
      row['state'] == 'ORDERED' &&
          row['orderStatus'] == 'PAID' &&
          row['ready'] == true,
    'STORE_PICKUP' => [
      'RETRIEVAL_PENDING',
      'STORE_PICKUP_READY',
      'STORE_PICKUP_REVIEW',
    ].contains(preorderState(row)),
    'COMPLETED' => ['COMPLETED', 'REFUNDED'].contains(preorderState(row)),
    'CANCELLED' =>
      preorderRequestElapsed(row) ||
          ['CANCELLED', 'REJECTED', 'EXPIRED'].contains(preorderState(row)) ||
          (row['orderStatus'] == null &&
              row['state'] == 'QUOTED' &&
              preorderQuoteExpired(row)),
    'ALL' => true,
    _ => preorderState(row) == code,
  };

  int filterCount(String code, List<Json> rows) =>
      rows.where((row) => matchesFilter(row, code)).length;

  String filterLabel(String code, String label, int count) =>
      code == 'ALL' || count == 0 ? label : '$label ($count)';

  void selectFilter(String code) => setState(() {
    filter = code;
    page = 1;
  });

  Widget filterChip(String code, String label, List<Json> rows) {
    final selected = filter == code;
    final count = filterCount(code, rows);
    return ChoiceChip(
      label: Text(filterLabel(code, label, count)),
      selected: selected,
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selectedColor: const Color(0xFFE4EFE8),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected
            ? forest
            : code == 'ATTENTION' && count > 0
            ? const Color(0xFFF3C677)
            : const Color(0xFFD6E1D8),
      ),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: selected || (code == 'ATTENTION' && count > 0)
            ? FontWeight.w700
            : FontWeight.w500,
        color: selected
            ? forest
            : code == 'ATTENTION' && count > 0
            ? const Color(0xFF925B0A)
            : const Color(0xFF476451),
      ),
      onSelected: (_) => selectFilter(code),
    );
  }

  @override
  Widget build(BuildContext context) => ResourceView(
    load: () => allPreorders(widget.api, base),
    builder: (context, data, state) {
      final allRows = itemsOf(data);
      final query = normalizeOrderQuery(search);
      final rows = allRows
          .where(
            (row) =>
                matchesFilter(row, filter) &&
                (query.isEmpty ||
                    normalizeOrderQuery(
                      '${row['orderCode']} ${row['id']} ${row['productName']} ${row['shopName']} ${row['kioskName']} ${row['address']}',
                    ).contains(query)),
          )
          .toList();
      final pages = ((rows.length + 9) ~/ 10).clamp(1, 1000000);
      final current = page.clamp(1, pages);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  seller ? 'Đơn đặt trước' : 'Đơn đặt của tôi',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: forest,
                  ),
                ),
              ),
              if (allRows.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF3EC),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${allRows.length} đơn',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 44,
            child: TextField(
              controller: searchInput,
              style: const TextStyle(fontSize: 14),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: seller
                    ? 'Tìm mã đơn, tên hoa, tủ...'
                    : 'Tìm mã đơn, tên hoa, shop, tủ...',
                prefixIcon: const Icon(Icons.search_rounded, size: 21),
                suffixIcon: search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Xóa tìm kiếm',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() {
                          searchInput.clear();
                          search = '';
                          page = 1;
                        }),
                      ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                isDense: true,
              ),
              onChanged: (value) => setState(() {
                search = value;
                page = 1;
              }),
            ),
          ),
          const SizedBox(height: 10),
          if (seller)
            Align(
              alignment: Alignment.centerRight,
              child: InventoryFilter(
                value: filter,
                showLabel: true,
                options: {
                  for (final (code, label) in _filters)
                    code: code == 'ALL'
                        ? 'Tất cả trạng thái'
                        : filterLabel(code, label, filterCount(code, allRows)),
                },
                onChanged: selectFilter,
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (code, label) in _filters)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: filterChip(code, label, allRows),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  const Icon(
                    Icons.receipt_long_outlined,
                    size: 40,
                    color: Color(0xFF9BB0A3),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    allRows.isEmpty
                        ? 'Chưa có đơn đặt nào.'
                        : 'Không có đơn phù hợp.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF617267),
                    ),
                  ),
                  if (filter != 'ALL' || search.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () => setState(() {
                        filter = 'ALL';
                        search = '';
                        searchInput.clear();
                        page = 1;
                      }),
                      child: const Text('Xem tất cả đơn'),
                    ),
                  ],
                ],
              ),
            ),
          for (final row in rows.skip((current - 1) * 10).take(10))
            PreorderCard(
              row,
              seller: seller,
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        OrderDetail(widget.api, widget.session, row),
                  ),
                );
                if (context.mounted) await state.reload();
              },
            ),
          if (pages > 1)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: current > 1
                        ? () => setState(() => page = current - 1)
                        : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    child: const Text(
                      'Trang trước',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      '$current / $pages',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: forest,
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: current < pages
                        ? () => setState(() => page = current + 1)
                        : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    child: const Text(
                      'Trang sau',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class OrderDetail extends StatefulWidget {
  const OrderDetail(this.api, this.session, this.order, {super.key});
  final ApiClient api;
  final Session session;
  final Json order;
  @override
  State<OrderDetail> createState() => _OrderDetailState();
}

class _OrderDetailState extends State<OrderDetail> {
  final resourceKey = GlobalKey<ResourceViewState>();
  PreorderLoadingSession? loadingSession;
  String? loadingSlotCode;
  String? selectedSlotId;
  Json? latestOrder;
  bool get owner => widget.session.role == AppRole.seller;
  String get id => '${widget.order['id']}';
  String get base => owner
      ? '/api/sellers/${widget.session.sellerId}/preorders'
      : '/api/member/preorders';
  Timer? clock;
  Timer? poll;
  DateTime? nextOtpAt;
  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    poll = Timer.periodic(const Duration(seconds: 5), (timer) {
      final state = resourceKey.currentState;
      final order = latestOrder;
      if (!mounted ||
          state == null ||
          state.busy ||
          order == null ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          !(ModalRoute.of(context)?.isCurrent ?? false) ||
          preorderClosed(order)) {
        return;
      }
      if (timer.tick % 3 == 0 ||
          const {
            'REQUESTED',
            'QUOTED',
            'AWAITING_PAYMENT',
            'DISPENSING',
          }.contains(preorderState(order)) ||
          needsPreorderLoading(order)) {
        unawaited(state.reload(background: true));
      }
    });
  }

  @override
  void dispose() {
    clock?.cancel();
    poll?.cancel();
    super.dispose();
  }

  Future<Json> load() async {
    final order = await findPreorder(
      widget.api,
      base,
      id,
      hint: widget.order['_mobilePage'] as int? ?? 1,
    );
    latestOrder = order;
    final taskId = assignedTasks[assignmentKey];
    if (taskId != null && !needsPreorderLoading(order)) {
      assignedTasks.remove(assignmentKey);
    } else if (taskId != null) {
      try {
        final task = objectOf(
          await widget.api.get(
            '/api/sellers/${widget.session.sellerId}/staff-tasks/$taskId',
          ),
        );
        if (task['status'] == 'CANCELLED' &&
            assignedTasks[assignmentKey] == taskId) {
          assignedTasks.remove(assignmentKey);
        }
      } on ApiError {
        // A failed refresh cannot prove the assignment was cancelled.
      }
      if (assignedTasks.containsKey(assignmentKey)) return order;
    }
    if (needsPreorderLoading(order)) {
      try {
        final rows = itemsOf(
          await widget.api.get(
            '/api/sellers/${widget.session.sellerId}/kiosks',
          ),
        );
        return {
          ...order,
          '_kioskStatus': rows
              .where((row) => row['id'] == order['kioskId'])
              .firstOrNull?['status'],
        };
      } on ApiError {
        return {...order, '_kioskStatus': null};
      }
    }
    return order;
  }

  bool needsPreorderLoading(Json order) =>
      owner &&
      order['kind'] == 'CUSTOM' &&
      order['state'] == 'ORDERED' &&
      order['orderStatus'] == 'PAID' &&
      order['ready'] != true &&
      (DateTime.tryParse('${order['pickupBefore']}')?.isAfter(DateTime.now()) ??
          false);

  @override
  Widget build(BuildContext context) => ResourceView(
    key: resourceKey,
    title: 'Chi tiết đơn đặt trước',
    load: load,
    builder: (context, data, state) {
      final order = objectOf(data);
      final status = preorderState(order);
      final awaitingQuote =
          owner &&
          !preorderRequestElapsed(order) &&
          order['state'] == 'REQUESTED' &&
          order['orderId'] == null;
      final needsLoad = needsPreorderLoading(order);
      final session = loadingSession;
      final canConfirmLoad =
          session != null && session.expiresAt.isAfter(DateTime.now());
      final canOtp = owner && preorderCanSendOtp(order);
      final otpCooling = nextOtpAt?.isAfter(DateTime.now()) ?? false;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PreorderSection(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      preorderCode(order),
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF617267),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: PreorderStatus(order),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                valueOf(order, 'productName', 'Đơn theo mẫu'),
                style: const TextStyle(
                  fontSize: 18,
                  height: 1.4,
                  fontWeight: FontWeight.w700,
                  color: forest,
                ),
              ),
              PreorderStepper(order, seller: owner),
              if (preorderRequestElapsed(order))
                const InfoBox(
                  'Lịch nhận đã qua. Liên hệ để thống nhất lịch mới.',
                  warning: true,
                ),
              const SizedBox(height: 12),
              if (status == 'STORE_PICKUP_READY') ...[
                InventoryField(
                  'Địa chỉ cửa hàng',
                  valueOf(order, 'storePickupAddress'),
                ),
                InventoryField('Giờ nhận', valueOf(order, 'storePickupHours')),
                InventoryField(
                  'Nhận trước',
                  preorderTimeText(order['storePickupBefore']),
                ),
                if (!owner && order['storePickupCode'] != null)
                  InventoryField(
                    'Mã nhận tại shop',
                    '${order['storePickupCode']}',
                  ),
              ] else if (status == 'RETRIEVAL_PENDING')
                const Text('Hãy chờ shop xác nhận hoa đã về cửa hàng.')
              else if (status == 'STORE_PICKUP_REVIEW')
                const Text('Liên hệ shop để được hướng dẫn xử lý đơn.')
              else if (status == 'COMPLETED' &&
                  order['storePickupAddress'] != null)
                InventoryField(
                  'Đã nhận tại cửa hàng',
                  valueOf(order, 'storePickupAddress'),
                )
              else ...[
                InventoryField(
                  'Lịch nhận',
                  preorderTimeText(order['pickupAt']),
                ),
                if (order['pickupBefore'] != null)
                  InventoryField(
                    'Nhận trước',
                    preorderTimeText(order['pickupBefore']),
                  ),
              ],
              if (order['payBefore'] != null && status == 'AWAITING_PAYMENT')
                InventoryField(
                  'Hạn trả tiền',
                  preorderTimeText(order['payBefore']),
                ),
              if (order['quoteExpiresAt'] != null && order['state'] == 'QUOTED')
                InventoryField(
                  'Hạn báo giá',
                  preorderTimeText(order['quoteExpiresAt']),
                ),
              PreorderPackingList(order),
            ],
          ),
          PreorderSection(
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    size: 18,
                    color: forest,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      valueOf(order, 'kioskName', 'Điểm nhận hoa'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: forest,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Xem đường đi',
                    onPressed: state.busy
                        ? null
                        : () => state.run(
                            () => navigateAddress(valueOf(order, 'address')),
                          ),
                    icon: const Icon(Icons.open_in_new, size: 18),
                  ),
                ],
              ),
              if (!owner)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    valueOf(order, 'shopName'),
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF617267),
                    ),
                  ),
                ),
              Text(
                valueOf(order, 'address', 'Chưa có địa chỉ'),
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: Color(0xFF617267),
                ),
              ),
            ],
          ),
          if ('${order['instructions'] ?? ''}'.trim().isNotEmpty ||
              '${order['quoteNote'] ?? ''}'.trim().isNotEmpty)
            PreorderSection(
              children: [
                if ('${order['instructions'] ?? ''}'.trim().isNotEmpty) ...[
                  const Text(
                    'Yêu cầu của khách',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF617267),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${order['instructions']}',
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: forest,
                    ),
                  ),
                ],
                if ('${order['quoteNote'] ?? ''}'.trim().isNotEmpty) ...[
                  if ('${order['instructions'] ?? ''}'.trim().isNotEmpty)
                    const SizedBox(height: 14),
                  const Text(
                    'Ghi chú báo giá',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF617267),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${order['quoteNote']}',
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: forest,
                    ),
                  ),
                ],
              ],
            ),
          if (awaitingQuote)
            FilledButton(
              onPressed: state.busy ? null : () => quote(state, order),
              child: const Text('Báo giá'),
            ),
          if (needsLoad && canConfirmLoad) ...[
            InfoBox(
              'Đặt hoa và phụ kiện vào ô $loadingSlotCode, đóng cửa rồi xác nhận.',
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: state.busy
                  ? null
                  : () => confirmPreorderLoading(state, session),
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Xác nhận đã nạp hoa'),
            ),
          ],
          if (needsLoad && assignedTasks.containsKey(assignmentKey))
            const Text('Đã giao nhân viên nạp hoa')
          else if (needsLoad && !canConfirmLoad) ...[
            if (order['_kioskStatus'] != 'ONLINE')
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Kiosk chưa trực tuyến hoặc chưa xác định kết nối. Bạn vẫn có thể giao việc cho nhân viên.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFFB42318),
                  ),
                ),
              ),
            FilledButton(
              onPressed:
                  state.busy ||
                      pendingAssignment != null ||
                      order['_kioskStatus'] != 'ONLINE'
                  ? null
                  : () => loadPreorder(state, order),
              child: Text(session == null ? 'Tự nạp hoa' : 'Yêu cầu mở ô lại'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: state.busy ? null : () => assignPreorder(state, order),
              child: const Text('Giao nhân viên nạp hoa'),
            ),
          ],
          if (!owner && status == 'PAID' && order['ready'] != true)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Shop đang chuẩn bị hoa.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF075985),
                ),
              ),
            ),
          if (status == 'PAID' && order['ready'] == true)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                (DateTime.tryParse(
                          '${order['pickupBefore']}',
                        )?.isBefore(DateTime.now()) ??
                        false)
                    ? 'Đã quá lịch nhận hoa. Cần kiểm tra với khách.'
                    : owner
                    ? (canOtp && nextOtpAt == null
                          ? 'Hoa đã sẵn sàng. Bấm Gửi mã nhận hoa để gửi OTP cho khách qua email.'
                          : 'Hoa đã sẵn sàng tại tủ.')
                    : 'Hoa đã sẵn sàng tại tủ. Dùng mã OTP trong email để nhận.',
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF075985),
                ),
              ),
            ),
          if (owner &&
              order['orderStatus'] == 'COMPLETED' &&
              order['orderId'] != null &&
              widget.session.sellerId != null)
            DirectRefund(
              widget.api,
              widget.session.sellerId!,
              order['orderId'],
              order['orderCode'] ?? order['orderId'],
              key: ValueKey(order['orderId']),
            ),
          if (canOtp)
            FilledButton.icon(
              onPressed: state.busy || otpCooling
                  ? null
                  : () => state.run(() async {
                      if (!await confirm(
                        context,
                        'Gửi mã nhận hoa?',
                        'Mã nhận hoa gửi đến email của khách. Mã cũ có thể hết hiệu lực khi gửi lại.',
                      )) {
                        return;
                      }
                      final result = objectOf(
                        await widget.api.post(
                          '/api/me/preorders/$id/pickup-otp',
                        ),
                      );
                      if (!mounted) return;
                      setState(
                        () => nextOtpAt = DateTime.now().add(
                          Duration(
                            seconds:
                                (result['resendAfterSeconds'] as num? ?? 30)
                                    .toInt(),
                          ),
                        ),
                      );
                      if (context.mounted) {
                        message(
                          context,
                          'Đã tiếp nhận gửi mã đến ${result['recipientMasked'] ?? 'email của khách'}.',
                        );
                      }
                    }),
              icon: const Icon(Icons.mail_outline, size: 18),
              label: Text(
                otpCooling ? 'Chờ trước khi gửi lại mã' : 'Gửi mã nhận hoa',
              ),
            ),
          if (!owner &&
              order['state'] == 'QUOTED' &&
              order['orderId'] == null &&
              (order['quotedPrice'] as num? ?? 0) > 0 &&
              !preorderQuoteExpired(order))
            FilledButton(
              onPressed: state.busy
                  ? null
                  : () => state.run(() async {
                      if (!await confirm(
                        context,
                        'Chấp nhận báo giá?',
                        '${money(order['quotedPrice'])}\nLịch nhận: ${preorderTimeText(order['pickupAt'])}\n${order['quoteNote'] ?? ''}',
                      )) {
                        return;
                      }
                      await widget.api.post('$base/$id/accept', {
                        'price': order['quotedPrice'],
                        'pickupAt': order['pickupAt'],
                        'note': order['quoteNote'] ?? '',
                        'quoteVersion': order['quoteVersion'],
                      });
                    }),
              child: const Text('Chấp nhận báo giá'),
            ),
          if (!owner &&
              status == 'AWAITING_PAYMENT' &&
              preorderPaymentExpired(order))
            const InfoBox(
              'Đã quá hạn thanh toán. Đang kiểm tra trạng thái đơn.',
              warning: true,
            ),
          if (!owner &&
              status == 'AWAITING_PAYMENT' &&
              !preorderPaymentExpired(order))
            FilledButton.icon(
              onPressed: state.busy
                  ? null
                  : () => state.run(() async {
                      final link = objectOf(
                        await widget.api.post(
                          '/api/member/preorders/$id/payment-link',
                        ),
                      );
                      if (!context.mounted) return;
                      await showPaymentQr(
                        context,
                        link,
                        checkStatus: () async {
                          final latest = await load();
                          if ([
                                'PAID',
                                'DISPENSING',
                                'COMPLETED',
                              ].contains(latest['orderStatus']) ||
                              latest['paymentStatus'] == 'SUCCEEDED') {
                            return QrPaymentStatus.paid;
                          }
                          return latest['orderStatus'] == 'AWAITING_PAYMENT'
                              ? QrPaymentStatus.pending
                              : QrPaymentStatus.closed;
                        },
                      );
                    }),
              icon: const Icon(Icons.qr_code_2, size: 18),
              label: const Text('Thanh toán qua payOS'),
            ),
          if (owner)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: state.busy
                    ? null
                    : () => state.run(() async {
                        final chat = objectOf(
                          await widget.api.post('$base/$id/chat/open'),
                        );
                        if (!context.mounted) return;
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => ChatThread(
                              widget.api,
                              valueOf(chat, 'id'),
                              false,
                              valueOf(chat, 'otherPartyName', 'Khách hàng'),
                            ),
                          ),
                        );
                      }),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: const Text('Nhắn khách'),
              ),
            ),
          if (!owner && '${order['sellerId'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: state.busy
                    ? null
                    : () => openCustomerChat(
                        context,
                        widget.api,
                        '${order['sellerId']}',
                        productId: '${order['productId'] ?? ''}'.isEmpty
                            ? null
                            : '${order['productId']}',
                      ),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: const Text('Nhắn shop'),
              ),
            ),
          if (!owner &&
              order['orderId'] != null &&
              order['trackingToken'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: () => openPage(
                  context,
                  'Biên nhận và hỗ trợ',
                  ReceiptPage(
                    widget.api,
                    '${order['orderId']}',
                    '${order['trackingToken']}',
                  ),
                ),
                icon: const Icon(Icons.receipt_long_outlined, size: 18),
                label: const Text('Biên nhận và hỗ trợ'),
              ),
            ),
          if (!awaitingQuote && preorderCanCancel(order, owner))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFB42318),
                  backgroundColor: const Color(0xFFFFF4F3),
                  side: const BorderSide(color: Color(0xFFFECDCA)),
                ),
                onPressed: state.busy ? null : () => cancel(state, order),
                child: const Text(
                  'Hủy đơn',
                  style: TextStyle(color: Color(0xFFB42318)),
                ),
              ),
            ),
        ],
      );
    },
  );

  Future<void> cancel(ResourceViewState state, Json order) =>
      state.run(() async {
        final form = await askForm(context, 'Hủy đơn đặt trước', [
          const InputSpec('reason', 'Lý do hủy', minLength: 5, lines: 3),
        ], submitLabel: 'Xem lại yêu cầu hủy');
        if (form == null || !mounted) return;
        final reason = form['reason']!.trim();
        if (reason.length > 1000) {
          throw const ApiError(400, 'Lý do hủy tối đa 1.000 ký tự.');
        }
        final notice = order['orderStatus'] == 'PAID'
            ? 'Hủy đơn đã thanh toán sẽ tạo yêu cầu hoàn tiền để Admin xử lý.'
            : 'Yêu cầu hủy sẽ được gửi cho hệ thống xử lý.';
        if (!await confirm(context, 'Xác nhận hủy đơn?', '$reason\n$notice')) {
          return;
        }
        await widget.api.post('$base/$id/cancel', {'reason': reason});
      });
  Future<void> quote(ResourceViewState state, Json order) async {
    String? submittedState;
    await state.run(() async {
      final requested = itemsOf(order['requestedAccessories'] ?? []);
      var catalog = <Json>[];
      if (requested.isNotEmpty) {
        try {
          catalog = itemsOf(
            await widget.api.get(
              '/api/sellers/${widget.session.sellerId}/accessories?scope=ALL',
            ),
          );
        } on ApiError {
          // Unverified accessories cannot be included in the quote.
        }
      }
      dynamic initialPrice = order['quotedFlowerPrice'] ?? order['quotedPrice'];
      if (initialPrice == null) {
        try {
          final products = itemsOf(await widget.api.get('/api/me/products'));
          initialPrice = products
              .where((p) => p['id'] == order['productId'])
              .firstOrNull?['price'];
        } on ApiError {
          // The shop can enter the price or decline the order.
        }
      }
      if (!mounted) return;
      submittedState = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: paper,
        builder: (_) => PreorderQuoteEditor(
          order: order,
          catalog: catalog,
          initialPrice: initialPrice,
          chooseTime: (initial) => choosePickup(
            context,
            initial: initial,
            now: () => widget.api.serverNow,
          ),
          now: () => widget.api.serverNow,
          onSubmit: (body) async {
            if (preorderRequestElapsed(order, widget.api.serverNow)) {
              throw const ApiError(
                409,
                'Lịch nhận đã qua. Liên hệ khách để thống nhất lịch mới.',
              );
            }
            await widget.api.post('$base/$id/quote', body);
          },
          onChat: (editorContext) async {
            final chat = objectOf(await widget.api.post('$base/$id/chat/open'));
            if (!editorContext.mounted) return;
            await Navigator.push(
              editorContext,
              MaterialPageRoute<void>(
                builder: (_) => ChatThread(
                  widget.api,
                  valueOf(chat, 'id'),
                  false,
                  valueOf(chat, 'otherPartyName', 'Khách hàng'),
                ),
              ),
            );
          },
        ),
      );
    });
    if (submittedState == null || !mounted) return;
    final latest = latestOrder;
    final confirmed =
        latest != null &&
        ((latest['quoteVersion'] as num? ?? 0) >
                (order['quoteVersion'] as num? ?? 0) ||
            (order['state'] == 'REQUESTED' &&
                (latest['state'] == submittedState ||
                    (submittedState == 'QUOTED' &&
                        latest['state'] == 'ORDERED'))));
    message(
      context,
      confirmed
          ? (submittedState == 'REJECTED'
                ? 'Đã từ chối nhận đơn.'
                : 'Đã gửi báo giá.')
          : 'Đã gửi yêu cầu. Đang kiểm tra lại trạng thái đơn.',
    );
  }

  List<Json> eligibleSlots(dynamic data, Json order) => itemsOf(data)
      .where(
        (slot) =>
            slot['kioskId'] == order['kioskId'] &&
            slot['zone'] == 'PREORDER' &&
            slot['status'] == 'RENTED_EMPTY' &&
            slot['bouquetId'] == null &&
            slot['inventoryTask'] == null &&
            slot['sensorReady'] == true,
      )
      .toList();

  Future<List<Json>> deliverySlots(Json order) async {
    final kioskId = '${order['kioskId']}';
    final path = '/api/me/kiosks/$kioskId/slots';
    final rows = itemsOf(await widget.api.get(path));
    final ready = eligibleSlots(rows, order);
    if (ready.isNotEmpty || !owner || !mounted) return ready;
    if (!await confirm(
      context,
      'Chưa có ô đặt trước sẵn sàng',
      'Mở sơ đồ tủ để chuyển ô trống sang đặt trước? Nếu ô còn hoa, hãy thu hồi hoặc chờ khách lấy hoa.',
    )) {
      return [];
    }
    if (!mounted) return [];
    await openPage(
      context,
      'Đổi loại ô',
      SlotLayoutPage(widget.api, kioskId, rows),
    );
    return eligibleSlots(await widget.api.get(path), order);
  }

  Future<void> checkPreorderSlot(Json order, String selected) async {
    final slots = await widget.api.get(
      '/api/me/kiosks/${order['kioskId']}/slots',
    );
    if (!eligibleSlots(slots, order).any((slot) => slot['id'] == selected)) {
      throw const ApiError(
        409,
        'Ô đã có việc hoặc không còn sẵn sàng. Hãy chọn ô khác.',
      );
    }
  }

  Future<void> loadPreorder(ResourceViewState state, Json order) => state.run(
    () async {
      final kiosks = itemsOf(
        await widget.api.get('/api/sellers/${widget.session.sellerId}/kiosks'),
      );
      if (kiosks
              .where((k) => k['id'] == order['kioskId'])
              .firstOrNull?['status'] !=
          'ONLINE') {
        throw const ApiError(
          409,
          'Kiosk chưa trực tuyến. Chưa thể mở ô để nạp hoa.',
        );
      }
      final slots = await deliverySlots(order);
      if (slots.isEmpty) {
        throw const ApiError(
          409,
          'Chưa có ô đặt trước trống và sẵn sàng cảm biến.',
        );
      }
      if (!mounted) return;
      final form = await askForm(
        context,
        'Nạp hoa cho đơn',
        [
          InputSpec(
            'slotId',
            'Ô đặt trước',
            initial: slots.any((s) => s['id'] == selectedSlotId)
                ? selectedSlotId!
                : '',
            choices: {
              for (final s in slots) '${s['id']}': valueOf(s, 'slotCode'),
            },
          ),
        ],
        submitLabel: 'Yêu cầu mở ô',
        centered: true,
      );
      if (form == null || !mounted) return;
      final slotId = form['slotId']!;
      await checkPreorderSlot(order, slotId);
      if (!mounted) return;
      selectedSlotId = slotId;
      final session = await openPreorderLoading(
        context,
        widget.api,
        '/api/me/preorders/$id/loading-access',
        slotId,
      );
      if (session == null || !mounted) return;
      setState(() {
        loadingSession = session;
        loadingSlotCode = valueOf(
          slots.firstWhere((slot) => slot['id'] == slotId),
          'slotCode',
        );
      });
    },
  );

  Future<void> confirmPreorderLoading(
    ResourceViewState state,
    PreorderLoadingSession session,
  ) => state.run(() async {
    if (!session.expiresAt.isAfter(DateTime.now())) {
      throw const ApiError(409, 'Quyền nạp đã hết hạn. Yêu cầu mã mở ô mới.');
    }
    if (!mounted) return;
    if (!await confirm(
      context,
      'Xác nhận nạp hoa?',
      'Ô $loadingSlotCode\nĐã đặt đúng bó hoa, đủ phụ kiện và đóng cửa ô.',
    )) {
      return;
    }
    await widget.api.post('$base/$id/fulfill', {
      'slotId': session.slotId,
      'loadingAccessId': session.id,
    });
    if (mounted) setState(() => loadingSession = null);
  });

  // Remember successful assignments across detail screens in this API session.
  static final _tasks = Expando<Map<String, String>>();
  Map<String, String> get assignedTasks => _tasks[widget.api] ??= {};
  String get assignmentKey => '$base/$id';
  Json? pendingAssignment;
  Future<void> assignPreorder(
    ResourceViewState state,
    Json order,
  ) => state.run(() async {
    if (pendingAssignment == null) {
      final staff = itemsOf(
        await widget.api.get('/api/sellers/${widget.session.sellerId}/staff'),
      );
      final slots = await deliverySlots(order);
      if (staff.isEmpty) {
        throw const ApiError(409, 'Chưa có nhân viên đang hoạt động.');
      }
      if (slots.isEmpty) {
        throw const ApiError(
          409,
          'Chưa có ô đặt trước trống và sẵn sàng cảm biến.',
        );
      }
      if (!mounted) return;
      final form = await askForm(context, 'Giao nhân viên nạp hoa', [
        InputSpec(
          'assigneeId',
          'Nhân viên',
          choices: {for (final s in staff) '${s['id']}': valueOf(s, 'name')},
        ),
        InputSpec(
          'slotId',
          'Ô đặt trước',
          choices: {
            for (final s in slots) '${s['id']}': valueOf(s, 'slotCode'),
          },
        ),
        const InputSpec('instructions', 'Hướng dẫn', minLength: 10, lines: 3),
      ]);
      if (form == null || !mounted) return;
      if (form['instructions']!.trim().length > 2000) {
        throw const ApiError(400, 'Hướng dẫn tối đa 2.000 ký tự.');
      }
      if (!await confirm(
        context,
        'Giao nhân viên nạp hoa?',
        '${staff.firstWhere((s) => s['id'] == form['assigneeId'])['name']} · Ô ${slots.firstWhere((s) => s['id'] == form['slotId'])['slotCode']}\n${form['instructions']}',
      )) {
        return;
      }
      await checkPreorderSlot(order, form['slotId']!);
      if (!mounted) return;
      pendingAssignment = {'id': const Uuid().v4(), ...form};
    }
    try {
      final result = objectOf(
        await widget.api.post('$base/$id/assignment', pendingAssignment!),
      );
      assignedTasks[assignmentKey] =
          '${result['id'] ?? pendingAssignment!['id']}';
      pendingAssignment = null;
      if (mounted) message(context, 'Đã giao nhân viên nạp hoa.');
    } on ApiError catch (e) {
      if ([400, 403, 404, 409].contains(e.status)) pendingAssignment = null;
      rethrow;
    }
  });
}
