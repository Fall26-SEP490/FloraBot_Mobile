import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import 'payment_qr.dart';
import '../ui/inventory_widgets.dart';
import 'inventory.dart' show openPage;
import 'kiosk_application.dart';
import 'lease_review.dart';
import 'seller_tools.dart' show TerminationDetail;
import 'rental_plans.dart' show rentalBoardPath, readRentalBoard;

const rentalLabels = {
  'ACTIVE': 'Đang hiệu lực',
  'PENDING_PAYMENT': 'Chờ thanh toán',
  'PAST_DUE': 'Quá hạn',
  'EXPIRED': 'Hết hạn',
  'CANCELLED': 'Đã hủy',
  'TERMINATED': 'Đã hủy',
};

String rentalDate(dynamic value) {
  final date = DateTime.tryParse('$value');
  return date == null ? 'Chưa có' : DateFormat('dd/MM/yyyy').format(date);
}

class RentalStatus extends StatelessWidget {
  const RentalStatus(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) =>
      StatusChip(status, label: rentalLabels[status] ?? statusText(status));
}

Future<List<Json>> rentalPeriods(
  ApiClient api,
  String sellerId, {
  String? kioskId,
}) async {
  final rows = <Json>[];
  for (var page = 1; page <= 100000; page++) {
    final result = objectOf(
      await api.get(
        '/api/sellers/$sellerId/subscriptions?page=$page${kioskId == null ? '' : '&kioskId=${Uri.encodeQueryComponent(kioskId)}'}',
      ),
    );
    rows.addAll(itemsOf(result['subscriptions'] ?? []));
    if (result['hasMore'] != true) {
      return newestFirst(rows, fallback: 'periodFrom');
    }
  }
  throw const ApiError(400, 'Lịch sử kỳ thuê quá dài để tải đầy đủ.');
}

Json? _findPeriod(List<Json> rows, String kioskId, List<String> states) {
  for (final row in rows) {
    if (row['kioskId'] == kioskId && states.contains(row['status'])) return row;
  }
  return null;
}

Widget _card(List<Widget> children) => Card(
  margin: const EdgeInsets.only(bottom: 12),
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);

Widget _periodFacts(Json row) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    const SizedBox(height: 12),
    Text(
      '${rentalDate(row['periodFrom'])} – ${rentalDate(row['periodTo'])}',
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    const SizedBox(height: 8),
    Text(
      money(row['price']),
      style: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: forest,
      ),
    ),
    if (valueOf(row, 'terminationReason', '').isNotEmpty) ...[
      const SizedBox(height: 8),
      Text(
        valueOf(row, 'terminationReason'),
        style: const TextStyle(fontSize: 13, color: Color(0xFF617568)),
      ),
    ],
  ],
);

String _rentalPackageLabel(Json row) {
  final name = valueOf(row, 'packageName', 'Kiosk').trim();
  final offer = RegExp(
    r'^Kiosk offer (.+) [0-9a-f-]{36}$',
    caseSensitive: false,
  ).firstMatch(name);
  if (offer != null) return 'Thuê kiosk ${offer[1]}';
  return RegExp(
        r'^Kiosk pricing [0-9a-f-]{36}$',
        caseSensitive: false,
      ).hasMatch(name)
      ? 'Giá thuê theo kiosk'
      : name;
}

class _RefundHistory extends StatefulWidget {
  const _RefundHistory(this.api, {super.key});
  final ApiClient api;
  @override
  State<_RefundHistory> createState() => _RefundHistoryState();
}

class _RefundHistoryState extends State<_RefundHistory> {
  late Future<Json> result = load();

  Future<Json> load() async {
    bool incomplete = false;
    Future<dynamic> read(String path, {bool optional = false}) async {
      try {
        if (path == rentalBoardPath) return await readRentalBoard(widget.api);
        return await widget.api.get(path);
      } on ApiError catch (e) {
        if (!optional || e.status != 404) incomplete = true;
        return {};
      }
    }

    final sources = await Future.wait([
      read('/api/member/kiosk-applications/current', optional: true),
      read(rentalBoardPath),
    ]);
    final applications = sources.first is List
        ? itemsOf(sources.first)
        : [objectOf(sources.first ?? <String, dynamic>{})];
    final board = objectOf(sources.last ?? <String, dynamic>{});
    // Older requests have no payout details. Never reuse the latest bank account for them.
    final refunds = <String, Json>{};
    for (final app in applications) {
      if (app['status'] == 'REFUNDED' && app['id'] != null) {
        refunds['${app['id']}'] = app;
      }
    }
    for (final r in itemsOf(board['requests'] ?? [])) {
      if (r['status'] != 'REFUNDED') continue;
      final id = valueOf(r, 'applicationId', valueOf(r, 'id', ''));
      if (id.isNotEmpty) refunds.putIfAbsent(id, () => {...r, 'id': id});
    }
    return {
      'acceptances': board['acceptances'] ?? [],
      'rows': newestFirst(refunds.values.toList(), fallback: 'submittedAt'),
      'incomplete': incomplete,
    };
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final rows = itemsOf(snapshot.data?['rows'] ?? []);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final record in itemsOf(snapshot.data?['acceptances'] ?? []))
            Card(
              child: ListTile(
                title: Text(
                  valueOf(record, 'name', valueOf(record, 'typeName', 'Kiosk')),
                ),
                subtitle: Text('Đã xác nhận ${dateText(record['acceptedAt'])}'),
                trailing: record['version'] == leaseV1['version']
                    ? TextButton(
                        onPressed: () => showLeaseReview(
                          context,
                          record,
                          record,
                          history: true,
                        ),
                        child: const Text('Xem hợp đồng'),
                      )
                    : const Text('Phiên bản cũ'),
              ),
            ),
          if (snapshot.hasError || snapshot.data?['incomplete'] == true)
            TextButton(
              onPressed: () => setState(() => result = load()),
              child: const Text('Chưa tải đủ hồ sơ hoàn tiền. Thử lại'),
            ),
          for (final row in rows)
            _card([
              StatusHeading(
                title: Text(
                  valueOf(
                    row,
                    'name',
                    valueOf(
                      row,
                      'typeName',
                      valueOf(row, 'shopName', 'Hồ sơ thuê kiosk'),
                    ),
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: forest,
                  ),
                ),
                status: const StatusChip('REFUNDED', label: 'Đã hoàn tiền'),
              ),
              const SizedBox(height: 8),
              Text('Hồ sơ ${row['id'].toString().split('-').first}'),
              if (row['createdAt'] != null)
                Text('Ngày đăng ký: ${rentalDate(row['createdAt'])}'),
              if (row['address'] != null) Text(row['address'].toString()),
              if (row['annualFee'] != null)
                Text('Phí thuê: ${money(row['annualFee'])}'),
              if (row['bankName'] != null)
                Text(
                  [
                    row['bankName'],
                    if (row['bankAccountSuffix'] != null)
                      '•••• ${row['bankAccountSuffix']}',
                  ].join(' · '),
                ),
            ]),
        ],
      );
    },
  );
}

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage(this.api, this.session, {super.key});
  final ApiClient api;
  final Session session;
  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  Future<List<Json>> alerts() async {
    try {
      return itemsOf(await widget.api.get('/api/kiosk-leases'));
    } on ApiError catch (e) {
      if (e.status == 404) {
        return [];
      }
      rethrow;
    }
  }

  int tab = 0, visibleHistory = 15;
  Future<Json> load() async {
    final result = await Future.wait([
      widget.api.get('/api/sellers/${widget.session.sellerId}/kiosks'),
      rentalPeriods(widget.api, widget.session.sellerId!),
    ]);
    return {'kiosks': itemsOf(result[0]), 'periods': result[1]};
  }

  @override
  Widget build(BuildContext context) => ResourceView(
    load: load,
    builder: (context, data, state) {
      final rows = itemsOf(objectOf(data)['periods']);
      final kiosks = newestFirst(itemsOf(objectOf(data)['kiosks']));
      final history = rows
          .where((r) => const ['EXPIRED', 'TERMINATED'].contains(r['status']))
          .toList();
      Future<void> detail(Json kiosk) async {
        await openPage(
          context,
          'Chi tiết kỳ thuê',
          KioskRentalDetail(widget.api, widget.session, kiosk),
        );
        if (context.mounted) await state.reload();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<List<Json>>(
            future: alerts(),
            builder: (ctx, snap) {
              if (snap.hasError) {
                return const Text(
                  'Chưa tải được cảnh báo thuê tủ. Hãy tải lại.',
                );
              }
              return Column(
                children: [
                  for (final row in snap.data ?? <Json>[])
                    if (itemsOf(row['alerts'] ?? []).isNotEmpty)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.access_time),
                          title: Text('${row['name']} · ${row['code']}'),
                          subtitle: Text(
                            [
                              for (final a in itemsOf(row['alerts']))
                                '${a['message']}',
                              if (row['collectBy'] != null)
                                'Hạn thu hồi: ${DateFormat('HH:mm dd/MM/yyyy').format(DateTime.parse(row['collectBy']).toLocal())}',
                            ].join('\n'),
                          ),
                        ),
                      ),
                ],
              );
            },
          ),
          FilledButton.icon(
            onPressed: () async {
              await openPage(
                context,
                'Thuê thêm kiosk',
                KioskApplicationPage(widget.api, widget.session),
              );
              if (context.mounted) await state.reload();
            },
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Thuê thêm kiosk'),
          ),
          const SizedBox(height: 14),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Kỳ thuê hiện tại')),
              ButtonSegment(value: 1, label: Text('Lịch sử')),
            ],
            selected: {tab},
            showSelectedIcon: false,
            onSelectionChanged: (values) => setState(() => tab = values.first),
          ),
          const SizedBox(height: 14),
          if (tab == 0) ...[
            if (kiosks.isEmpty) _card([const Text('Chưa có kiosk đang thuê.')]),
            for (final kiosk in kiosks)
              Builder(
                builder: (context) {
                  final id = '${kiosk['id']}';
                  final current = _findPeriod(rows, id, ['ACTIVE', 'PAST_DUE']);
                  final pending = _findPeriod(rows, id, ['PENDING_PAYMENT']);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => detail(kiosk),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            StatusHeading(
                              title: Text(
                                valueOf(kiosk, 'name'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: forest,
                                ),
                              ),
                              status: pending != null || current != null
                                  ? RentalStatus(
                                      '${pending?['status'] ?? current?['status']}',
                                    )
                                  : null,
                            ),
                            const SizedBox(height: 10),
                            if (current != null) ...[
                              Text(
                                'Đến ${rentalDate(current['periodTo'])}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF617568),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                money(current['price']),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: forest,
                                ),
                              ),
                            ] else
                              const Text(
                                'Chưa có kỳ thuê đang hiệu lực.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF617568),
                                ),
                              ),
                            if (pending != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                'Gia hạn: ${money(pending['price'])}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF925B0A),
                                ),
                              ),
                            ],
                            if (kiosk['slotCount'] != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                '${kiosk['slotCount']} ô tủ',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF617568),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
          ] else ...[
            _RefundHistory(widget.api, key: ObjectKey(data)),
            if (history.isEmpty)
              _card([const Text('Chưa có kỳ thuê đã kết thúc.')]),
            for (final row in history.take(visibleHistory))
              _card([
                StatusHeading(
                  title: Text(
                    valueOf(
                      row,
                      'kioskName',
                      valueOf(row, 'kioskCode', _rentalPackageLabel(row)),
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                  status: RentalStatus(valueOf(row, 'status')),
                ),
                _periodFacts(row),
              ]),
            if (history.length > visibleHistory)
              OutlinedButton(
                onPressed: () => setState(() => visibleHistory += 15),
                child: const Text('Xem thêm'),
              ),
          ],
        ],
      );
    },
  );
}

class KioskRentalDetail extends StatelessWidget {
  const KioskRentalDetail(this.api, this.session, this.kiosk, {super.key});
  final ApiClient api;
  final Session session;
  final Json kiosk;
  String get kioskId => '${kiosk['id']}';
  String get base => '/api/sellers/${session.sellerId}/subscriptions';

  Future<List<Json>> load() =>
      rentalPeriods(api, session.sellerId!, kioskId: kioskId);

  Future<num?> nextFee() async {
    try {
      final board = objectOf(await readRentalBoard(api));
      final unit = itemsOf(
        board['units'] ?? [],
      ).where((row) => row['id'] == kioskId).firstOrNull;
      return num.tryParse('${unit?['nextFee']}');
    } catch (_) {
      return null;
    }
  }

  Future<void> pay(BuildContext context, Json pending) async {
    final fresh = await load();
    if (!fresh.any(
      (row) => row['id'] == pending['id'] && row['status'] == 'PENDING_PAYMENT',
    )) {
      throw const ApiError(
        409,
        'Kỳ gia hạn không còn chờ thanh toán. Đang cập nhật lại.',
      );
    }
    final payment = objectOf(
      await api.post('$base/${pending['id']}/payment-link'),
    );
    if (!context.mounted) return;
    await showPaymentQr(
      context,
      payment,
      checkStatus: () async {
        final latest = (await load())
            .where((row) => row['id'] == pending['id'])
            .firstOrNull;
        if (latest?['status'] == 'ACTIVE') return QrPaymentStatus.paid;
        return latest?['status'] == 'PENDING_PAYMENT'
            ? QrPaymentStatus.pending
            : QrPaymentStatus.closed;
      },
    );
  }

  @override
  Widget build(BuildContext context) => ResourceView(
    load: () async {
      final quote = nextFee();
      return (rows: await load(), fee: quote);
    },
    builder: (context, data, state) {
      final detail = data as ({List<Json> rows, Future<num?> fee});
      final rows = detail.rows;
      final current = _findPeriod(rows, kioskId, ['ACTIVE', 'PAST_DUE']);
      final pending = _findPeriod(rows, kioskId, ['PENDING_PAYMENT']);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _card([
            StatusHeading(
              title: Text(
                valueOf(kiosk, 'name'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: forest,
                ),
              ),
              status: InventoryStatus(valueOf(kiosk, 'status')),
            ),
            if (valueOf(kiosk, 'address', '').isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                valueOf(kiosk, 'address'),
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: Color(0xFF617568),
                ),
              ),
            ],
          ]),
          if (current != null)
            _card([
              StatusHeading(
                title: const Text(
                  'Kỳ thuê hiện tại',
                  style: TextStyle(fontWeight: FontWeight.w700, color: forest),
                ),
                status: RentalStatus(valueOf(current, 'status')),
              ),
              _periodFacts(current),
            ]),
          if (pending != null)
            _card([
              const StatusHeading(
                title: Text(
                  'Kỳ gia hạn',
                  style: TextStyle(fontWeight: FontWeight.w700, color: forest),
                ),
                status: RentalStatus('PENDING_PAYMENT'),
              ),
              _periodFacts(pending),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: state.busy
                    ? null
                    : () => state.run(() => pay(context, pending)),
                child: const Text('Tiếp tục thanh toán'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFB42318),
                  side: const BorderSide(color: Color(0xFFB42318)),
                ),
                onPressed: state.busy
                    ? null
                    : () => state.run(() async {
                        if (!await confirm(
                          context,
                          'Hủy kỳ gia hạn?',
                          'Chỉ hủy kỳ chưa thanh toán. Kỳ thuê hiện tại giữ nguyên.',
                        )) {
                          return;
                        }
                        await api.post('$base/${pending['id']}/cancel');
                        if (context.mounted) {
                          message(context, 'Đã hủy kỳ gia hạn.');
                        }
                      }),
                child: const Text('Hủy kỳ gia hạn'),
              ),
            ])
          else ...[
            if (current == null)
              _card([const Text('Chưa có kỳ thuê đang hiệu lực.')]),
            FutureBuilder<num?>(
              future: detail.fee,
              builder: (_, quote) => quote.data == null
                  ? const SizedBox.shrink()
                  : _card([
                      Text('Giá gia hạn hiện tại · ${money(quote.data)}/năm'),
                    ]),
            ),
            FilledButton(
              onPressed: state.busy
                  ? null
                  : () => state.run(() async {
                      final fresh = await load();
                      if (_findPeriod(fresh, kioskId, ['PENDING_PAYMENT']) !=
                          null) {
                        return;
                      }
                      await api.post('/api/me/kiosks/$kioskId/renewals');
                    }),
              child: const Text('Gia hạn thêm 12 tháng'),
            ),
          ],
          if (current != null)
            OutlinedButton(
              onPressed: state.busy
                  ? null
                  : () async {
                      await openPage(
                        context,
                        'Chấm dứt thuê',
                        TerminationDetail(api, session, kiosk),
                      );
                      if (context.mounted) await state.reload();
                    },
              child: const Text('Hủy thuê'),
            ),
        ],
      );
    },
  );
}
