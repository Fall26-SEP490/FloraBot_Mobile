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
        items = newestFirst(reset ? fresh : [...items, ...fresh]);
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
      final requests = newestFirst(itemsOf(layout['requests']));
      final occupied = {
        for (final row in widget.slots)
          if (row['id'] != null && slotHasFlowers(row)) row['id'],
      };
      final slots = [
        for (final row in itemsOf(layout['slots']))
          <String, dynamic>{
            ...row,
            if (occupied.contains(row['id'])) ...{
              'hasFlowers': true,
              'reason': row['reason'] ?? 'Ô có hoa',
            },
          },
      ];
      selected.removeWhere(
        (id) => slots.any((s) => s['id'] == id && s['reason'] != null),
      );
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (blocked != null) ...[
            InfoBox(blocked.toString(), warning: true),
            const SizedBox(height: 12),
          ],
          _SlotCabinet(
            slots: slots,
            selected: selected,
            onSelect: editable
                ? (row) => setState(() {
                    if (from != row['zone']) selected.clear();
                    final id = row['id'] as String;
                    if (!selected.remove(id)) selected.add(id);
                  })
                : null,
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final zone in _slotZoneLabels.keys)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: zone == 'PREORDER' ? 4 : 0,
                      right: zone == 'WALK_IN' ? 4 : 0,
                    ),
                    child: _SlotZoneTotal(
                      zone: zone,
                      total: zone == 'WALK_IN' ? walk : pre,
                      free: slots
                          .where(
                            (slot) =>
                                slot['zone'] == zone && slot['reason'] == null,
                          )
                          .toList(),
                      onSelect: editable
                          ? (free) => setState(() {
                              selected
                                ..clear()
                                ..addAll(
                                  free.map((slot) => slot['id'] as String),
                                );
                            })
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          if (chosen.isNotEmpty) ...[
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFF2F7F3),
                border: Border.all(color: const Color(0xFFD9E6DB)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      chosen.map((slot) => slot['code']).join(', '),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: forest,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(_slotZoneLabels[from] ?? ''),
                        const Icon(Icons.arrow_forward, size: 15),
                        Text(_slotZoneLabels[toPre ? 'PREORDER' : 'WALK_IN']!),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(after),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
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
                            after,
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

const _slotZoneLabels = {'WALK_IN': 'Bán tại chỗ', 'PREORDER': 'Đặt trước'};

Color _slotInk(String? zone) =>
    zone == 'PREORDER' ? const Color(0xFF204C77) : forest;

Color _slotFill(String? zone) =>
    zone == 'PREORDER' ? const Color(0xFFEDF4FD) : const Color(0xFFEDF6EF);

class _SlotCabinet extends StatelessWidget {
  const _SlotCabinet({
    required this.slots,
    required this.selected,
    required this.onSelect,
  });

  final List<Json> slots;
  final Set<String> selected;
  final ValueChanged<Json>? onSelect;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 9, 10, 13),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFF1B342B)),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF406457), Color(0xFF203A32)],
      ),
      boxShadow: const [
        BoxShadow(color: Color(0xFFD8E5DC), offset: Offset(0, 4)),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Sơ đồ tủ hoa',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF162F26),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: slots.isEmpty
                ? const Text(
                    'Tủ chưa có ô.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 6.0;
                      final leftCount = (slots.length + 1) ~/ 2;
                      final doors = [
                        for (var row = 0; row < leftCount; row++) ...[
                          slots[row],
                          if (row + leftCount < slots.length)
                            slots[row + leftCount],
                        ],
                      ];
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final slot in doors)
                            SizedBox(
                              key: ValueKey(slot['id']),
                              width: (constraints.maxWidth - gap) / 2,
                              child: _SlotDoor(
                                slot: slot,
                                selected: selected.contains(slot['id']),
                                onPressed:
                                    onSelect == null ||
                                        slot['zone'] == null ||
                                        slot['reason'] != null
                                    ? null
                                    : () => onSelect!(slot),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ],
    ),
  );
}

class _SlotDoor extends StatelessWidget {
  const _SlotDoor({
    required this.slot,
    required this.selected,
    required this.onPressed,
  });

  final Json slot;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final zone = slot['zone'] as String?;
    final unavailable = zone == null || slot['reason'] != null;
    final ink = unavailable ? const Color(0xFF4C5C53) : _slotInk(zone);
    final fill = unavailable ? const Color(0xFFEDF1EE) : _slotFill(zone);
    final foreground = selected ? Colors.white : ink;
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        Semantics(
          selected: selected,
          child: OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(98),
              padding: const EdgeInsets.fromLTRB(9, 8, 17, 8),
              alignment: Alignment.centerLeft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              side: BorderSide(
                color: selected
                    ? const Color(0xFFA6C5B1)
                    : const Color(0xFFA8BDB1),
                width: selected ? 2 : 1,
              ),
              foregroundColor: foreground,
              disabledForegroundColor: foreground,
              backgroundColor: selected ? ink : fill,
              disabledBackgroundColor: selected ? ink : fill,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        valueOf(slot, 'code'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (slot['hasFlowers'] == true || slotHasFlowers(slot))
                      flowerLock
                    else if (selected || unavailable)
                      Icon(
                        selected ? Icons.check : Icons.lock_outline,
                        size: 15,
                      ),
                  ],
                ),
                Text(
                  _slotZoneLabels[zone] ?? 'Chưa phân loại',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  slot['reason']?.toString() ??
                      (zone == null ? 'Chưa thể đổi' : 'Trống'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 5,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: foreground.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(2),
              ),
              child: const SizedBox(width: 3, height: 14),
            ),
          ),
        ),
      ],
    );
  }
}

class _SlotZoneTotal extends StatelessWidget {
  const _SlotZoneTotal({
    required this.zone,
    required this.total,
    required this.free,
    required this.onSelect,
  });

  final String zone;
  final int total;
  final List<Json> free;
  final ValueChanged<List<Json>>? onSelect;

  @override
  Widget build(BuildContext context) {
    final ink = _slotInk(zone);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: _slotFill(zone),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_slotZoneLabels[zone]!, style: TextStyle(color: ink)),
              Text(
                '$total',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ],
          ),
          if (free.isNotEmpty)
            TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
                foregroundColor: ink,
                textStyle: const TextStyle(
                  fontSize: 12,
                  decoration: TextDecoration.underline,
                ),
              ),
              onPressed: onSelect == null ? null : () => onSelect!(free),
              child: Text('Chọn tất cả ${free.length} ô trống'),
            ),
        ],
      ),
    );
  }
}
