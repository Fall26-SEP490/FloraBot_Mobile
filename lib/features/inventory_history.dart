import 'dart:async';
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/inventory_widgets.dart';

class InventoryHistoryPage extends StatefulWidget {
  const InventoryHistoryPage(this.api, this.kioskId, {super.key});
  final ApiClient api;
  final String kioskId;
  @override
  State<InventoryHistoryPage> createState() => _InventoryHistoryPageState();
}

class _InventoryHistoryPageState extends State<InventoryHistoryPage> {
  final scroll = ScrollController();
  List<Json> items = [];
  int page = 0, generation = 0;
  bool loading = false, hasMore = true, retryReset = false;
  Object? error;

  @override
  void initState() {
    super.initState();
    scroll.addListener(loadNearEnd);
    unawaited(fetch(reset: true));
  }

  @override
  void didUpdateWidget(InventoryHistoryPage old) {
    super.didUpdateWidget(old);
    if (old.kioskId != widget.kioskId || old.api != widget.api) {
      items = [];
      unawaited(fetch(reset: true));
    }
  }

  @override
  void dispose() {
    generation++;
    scroll.dispose();
    super.dispose();
  }

  void loadNearEnd() {
    if (mounted &&
        scroll.hasClients &&
        scroll.position.extentAfter < 240 &&
        !loading &&
        error == null &&
        hasMore) {
      unawaited(fetch());
    }
  }

  String eventKey(Json row) =>
      '${row['seq'] ?? '${row['createdAt']}:${row['movementType']}:${row['slotCode']}:${row['bouquetId']}:${row['orderId']}'}';

  Future<void> fetch({bool reset = false}) async {
    if (!reset && (loading || !hasMore)) return;
    final epoch = reset ? ++generation : generation;
    final nextPage = reset ? 1 : page + 1;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = objectOf(
        await widget.api.get(
          '/api/me/inventory-history?kioskId=${Uri.encodeComponent(widget.kioskId)}&page=$nextPage',
        ),
      );
      if (!mounted || epoch != generation) return;
      final incoming = itemsOf(result);
      final seen = reset ? <String>{} : items.map(eventKey).toSet();
      final fresh = incoming.where((row) => seen.add(eventKey(row))).toList();
      setState(() {
        items = reset ? fresh : [...items, ...fresh];
        page = nextPage;
        hasMore = result['hasMore'] == true && fresh.isNotEmpty;
      });
      if (reset && scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      if (!mounted || epoch != generation) return;
      setState(() {
        error = e;
        retryReset = reset;
      });
    } finally {
      if (mounted && epoch == generation) {
        setState(() => loading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) => loadNearEnd());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty && loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: () => fetch(reset: true),
      child: ListView.builder(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index < items.length) return _HistoryEntry(items[index]);
          if (loading) {
            return const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          if (error != null) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  Text(
                    items.isEmpty
                        ? 'Chưa tải được lịch sử.'
                        : retryReset
                        ? 'Chưa làm mới được lịch sử.'
                        : 'Chưa tải thêm được lịch sử.',
                    style: const TextStyle(color: Color(0xFFB42318)),
                  ),
                  TextButton(
                    onPressed: () => fetch(reset: retryReset),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            );
          }
          if (items.isEmpty) {
            return SizedBox(
              height: MediaQuery.sizeOf(context).height * .6,
              child: const Center(
                child: Text(
                  'Chưa có lịch sử tại tủ.',
                  style: TextStyle(color: Color(0xFF617267)),
                ),
              ),
            );
          }
          return const SizedBox(height: 8);
        },
      ),
    );
  }
}

class _HistoryEntry extends StatelessWidget {
  const _HistoryEntry(this.row);
  final Json row;
  static const labels = {
    'STOCK_IN': 'Nạp hoa',
    'HOLD': 'Giữ hoa',
    'RELEASE': 'Hủy giữ hoa',
    'SALE_OUT': 'Đã bán',
    'EXPIRE_OUT': 'Hoa hết hạn bán',
    'DAMAGE': 'Hoa hỏng',
    'RETURN_SELLER': 'Trả hoa về shop',
  };
  @override
  Widget build(BuildContext context) {
    final movement = row['movementType'];
    final color = ['DAMAGE', 'EXPIRE_OUT'].contains(movement)
        ? const Color(0xFFB42318)
        : movement == 'HOLD'
        ? const Color(0xFF925B0A)
        : movement == 'SALE_OUT'
        ? const Color(0xFF075985)
        : forest;
    final actor = row['performedBy'] == '10000000-0000-0000-0000-0000000000ff'
        ? 'Tự động'
        : valueOf(row, 'actorName', 'Không ghi nhận');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFDDE6DF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              switch (movement) {
                'STOCK_IN' => Icons.add_circle_outline,
                'SALE_OUT' => Icons.shopping_bag_outlined,
                'HOLD' => Icons.lock_outline,
                'RELEASE' => Icons.lock_open,
                'DAMAGE' || 'EXPIRE_OUT' => Icons.error_outline,
                _ => Icons.swap_horiz,
              },
              size: 20,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        labels[movement] ?? 'Thay đổi tồn kho',
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Ô ${row['slotCode'] ?? '—'}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: forest,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  dateText(row['createdAt']),
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: Color(0xFF617267),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    actor,
                    if (row['orderCode'] != null) 'Đơn ${row['orderCode']}',
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: forest,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SlotLayoutPage extends StatefulWidget {
  const SlotLayoutPage(this.api, this.kioskId, this.slots, {super.key});
  final ApiClient api;
  final String kioskId;
  final List<Json> slots;
  @override
  State<SlotLayoutPage> createState() => _SlotLayoutPageState();
}

class _SlotLayoutPageState extends State<SlotLayoutPage> {
  final selected = <String>{};
  String? revision;
  int visibleHistory = 5;
  String get path => '/api/me/kiosks/${widget.kioskId}/slot-layout';

  @override
  Widget build(BuildContext context) => ResourceView(
    load: () async {
      final layout = objectOf(await widget.api.get(path));
      final requests = await widget.api.get(
        '/api/me/kiosks/${widget.kioskId}/layout-requests',
      );
      return {...layout, 'requests': requests};
    },
    builder: (context, data, state) {
      final layout = objectOf(data);
      final requests = itemsOf(layout['requests']);
      final slots = itemsOf(layout['slots']);
      if (revision != layout['revision']) {
        selected.clear();
        revision = layout['revision'] as String?;
      }
      final blocked = layout['blocked'];
      final editable = blocked == null && !state.busy && revision != null;
      final chosen = slots.where((s) => selected.contains(s['id'])).toList();
      final from = chosen.firstOrNull?['zone'];
      final toPre = from == 'WALK_IN';
      final target = toPre ? 'đặt trước' : 'bán tại chỗ';
      final pre = slots.where((s) => s['zone'] == 'PREORDER').length;
      final walk = slots.where((s) => s['zone'] == 'WALK_IN').length;
      final next = pre + (toPre ? chosen.length : -chosen.length);
      final after =
          'Sau khi đổi · ${walk + pre - next} bán tại chỗ · $next đặt trước';
      final waiting = layout['waiting'] ?? 0;
      final warning = [
        if (next == 0)
          layout['otherPreorder'] == true
              ? 'Tủ này sẽ tạm ngừng nhận đơn đặt trước mới.'
              : 'Shop sẽ tạm ẩn khỏi danh mục đặt trước đến khi có lại ô đặt trước.',
        if (next == walk + pre) 'Tủ sẽ tạm ngừng bán tại chỗ.',
        if (waiting != 0)
          'Cần giữ $waiting ô cho đơn chưa nạp. Hãy chuyển đủ ô sang đặt trước khi giao hoa.',
      ].join('\n');
      Widget group(String zone, String title, Color color) {
        final rows = slots.where((s) => s['zone'] == zone).toList();
        if (rows.isEmpty) return const SizedBox.shrink();
        final free = rows.where((s) => s['reason'] == null).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$title (${rows.length})',
                    style: TextStyle(fontWeight: FontWeight.bold, color: color),
                  ),
                ),
                TextButton(
                  onPressed: !editable || free.isEmpty
                      ? null
                      : () => setState(() {
                          selected
                            ..clear()
                            ..addAll(free.map((s) => s['id'] as String));
                        }),
                  child: Text('Chọn tất cả (${free.length})'),
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, box) {
                final count = (box.maxWidth / 122).floor().clamp(1, 4);
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final row in rows)
                      SizedBox(
                        width: (box.maxWidth - 8 * (count - 1)) / count,
                        child: Semantics(
                          selected: selected.contains(row['id']),
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.all(10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              side: BorderSide(
                                color: editable && row['reason'] == null
                                    ? color
                                    : Colors.black26,
                              ),
                              foregroundColor: selected.contains(row['id'])
                                  ? Colors.white
                                  : color,
                              backgroundColor: selected.contains(row['id'])
                                  ? color
                                  : color.withValues(alpha: 0.04),
                            ),
                            onPressed: !editable || row['reason'] != null
                                ? null
                                : () => setState(() {
                                    if (from != zone) selected.clear();
                                    final id = row['id'] as String;
                                    if (!selected.remove(id)) selected.add(id);
                                  }),
                            child: Column(
                              children: [
                                Text(
                                  "${row['code']}${selected.contains(row['id']) ? ' ✓' : ''}",
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  row['reason']?.toString() ?? 'Trống',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            blocked?.toString() ?? 'Chọn một hoặc nhiều ô trống cùng loại.',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (waiting != 0)
            Text(
              'Còn $waiting đơn cần nạp hoa.',
              style: const TextStyle(color: Color(0xff8b4a02)),
            ),
          group('WALK_IN', 'Bán tại chỗ', forest),
          group('PREORDER', 'Đặt trước', const Color(0xff205887)),
          for (final row in slots.where((s) => s['zone'] == null))
            Text("${row['code']} · Chưa phân loại"),
          if (chosen.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(after),
            if (warning.isNotEmpty)
              Text(warning, style: const TextStyle(color: Color(0xff844509))),
            FilledButton(
              onPressed: !editable
                  ? null
                  : () async {
                      final body = {
                        'slotIds': selected.toList(),
                        'revision': revision,
                        'zone': toPre ? 'PREORDER' : 'WALK_IN',
                      };
                      final codes = chosen.map((s) => s['code']).join(', ');
                      if (!await confirm(
                            context,
                            'Chuyển $codes sang $target?',
                            '$after\n$warning',
                          ) ||
                          !context.mounted) {
                        return;
                      }
                      await state.run(() async {
                        await widget.api.post(path, body);
                        if (!context.mounted) return;
                        selected.clear();
                        message(context, 'Đã đổi loại ô.');
                      });
                    },
              child: Text('Chuyển ${chosen.length} ô sang $target'),
            ),
            TextButton(
              onPressed: state.busy ? null : () => setState(selected.clear),
              child: const Text('Bỏ chọn'),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Lịch sử đổi ô',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: forest,
                  ),
                ),
              ),
              if (requests.isEmpty)
                const Text(
                  'Chưa có',
                  style: TextStyle(fontSize: 12, color: Color(0xFF617267)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (final row in requests.take(visibleHistory))
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFDDE6DF)),
              ),
              child: ExpansionTile(
                key: ValueKey(
                  row['id'] ?? '${row['createdAt']}:${row['status']}',
                ),
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${row['walkInSlots']} tại chỗ · ${row['preorderSlots']} đặt trước',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: forest,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: InventoryStatus('${row['status']}')),
                  ],
                ),
                subtitle: Text(
                  dateText(row['createdAt']),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF617267),
                  ),
                ),
                children: [
                  InventoryField('Lý do', valueOf(row, 'reason')),
                  if (row['reviewNote'] != null)
                    InventoryField('Phản hồi', '${row['reviewNote']}'),
                ],
              ),
            ),
          if (requests.length > visibleHistory)
            TextButton(
              onPressed: () => setState(() => visibleHistory += 5),
              child: const Text('Xem thêm'),
            ),
        ],
      );
    },
  );
}
