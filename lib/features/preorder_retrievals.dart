import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import 'inventory.dart';

class PreorderRetrievalsPage extends StatelessWidget {
  const PreorderRetrievalsPage(this.api, this.session, {super.key});
  final ApiClient api;
  final Session session;

  String get base => '/api/sellers/${session.sellerId}/preorder-retrievals';

  Future<void> assign(BuildContext context, Json item) async {
    final staff = itemsOf(
      await api.get('/api/sellers/${session.sellerId}/staff'),
    );
    if (!context.mounted) return;
    final form = await askForm(context, 'Giao việc thu hồi', [
      InputSpec(
        'assigneeId',
        'Nhân viên shop',
        choices: {
          for (final member in staff) '${member['id']}': '${member['name']}',
        },
      ),
      const InputSpec(
        'instructions',
        'Hướng dẫn',
        initial: 'Thu hồi bó hoa quá hạn, đưa về shop và đóng cửa tủ.',
        minLength: 10,
        lines: 3,
      ),
    ], submitLabel: 'Giao việc');
    if (form == null) return;
    await api.post('$base/${item['requestId']}/assignment', {
      'id': const Uuid().v4(),
      'assigneeId': form['assigneeId'],
      'instructions': form['instructions'],
    });
  }

  Future<void> selfRetrieve(BuildContext context, Json item) async {
    final kioskId = '${item['kioskId']}';
    final slotId = '${item['slotId']}';
    final sessionId = item['selfSessionId'];
    final current = sessionId == null
        ? null
        : objectOf(
            await api.get(
              '/api/me/kiosks/$kioskId/slots/$slotId/maintenance-sessions/$sessionId',
            ),
          );
    if (item['state'] == 'PENDING_ASSIGNMENT' ||
        current?['stage'] == 'Recovered') {
      await api.post('/api/me/maintenance-open', {
        'operation': 'START',
        'sessionId': const Uuid().v4(),
        'kioskId': kioskId,
        'slotId': slotId,
        'action': 'REMOVE',
        'expectedBouquetId': item['bouquetId'],
        'reason': 'Seller tự thu hồi hoa đặt trước đã quá hạn.',
      });
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SlotDetail(
          api,
          session,
          {'id': kioskId},
          {'id': slotId, 'slotCode': item['slotCode']},
          preorderRetrieval: true,
        ),
      ),
    );
  }

  Future<void> update(BuildContext context, Json item, String action) async {
    if (action == 'REFUND') {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Yêu cầu hoàn tiền'),
          content: const Text(
            'Tạo yêu cầu hoàn tiền và kết thúc luồng nhận tại shop cho đơn này?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Tạo yêu cầu'),
            ),
          ],
        ),
      );
      if (approved != true) return;
      await api.post('$base/${item['requestId']}/store-pickup', {
        'action': action,
      });
      return;
    }
    final (title, fields) = switch (action) {
      'READY' => (
        'Xác nhận hoa đã về shop',
        [
          InputSpec(
            'address',
            'Địa chỉ cửa hàng',
            initial: '${item['shopAddress'] ?? ''}',
            minLength: 5,
          ),
          const InputSpec('hours', 'Giờ nhận tại cửa hàng', minLength: 2),
        ],
      ),
      'COLLECT' => (
        'Xác nhận đã giao hoa',
        [const InputSpec('code', 'Mã nhận khách cung cấp', minLength: 12)],
      ),
      _ => (
        'Báo hoa không đạt',
        [const InputSpec('reason', 'Lý do', minLength: 5, lines: 3)],
      ),
    };
    final form = await askForm(context, title, fields);
    if (form == null) return;
    await api.post('$base/${item['requestId']}/store-pickup', {
      'action': action,
      ...form,
    });
  }

  @override
  Widget build(BuildContext context) => ResourceView(
    load: () async => itemsOf(await api.get(base)),
    builder: (context, data, resource) {
      final rows = itemsOf(data);
      if (rows.isEmpty) {
        return const Card(
          margin: EdgeInsets.only(top: 8),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              children: [
                Icon(Icons.assignment_return_outlined, size: 32, color: forest),
                SizedBox(height: 12),
                Text(
                  'Không có đơn cần thu hồi hoặc giao tại shop.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      valueOf(row, 'productName'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Đơn ${valueOf(row, 'orderCode')} · ${valueOf(row, 'kioskName')} · Ô ${valueOf(row, 'slotCode')}',
                    ),
                    Text('Khách ${valueOf(row, 'customerName')}'),
                    const SizedBox(height: 12),
                    if (row['state'] == 'ASSIGNED')
                      Text(
                        'Đã giao cho ${valueOf(row, 'assigneeName', 'nhân viên shop')}',
                      ),
                    if (row['state'] == 'PENDING_ASSIGNMENT')
                      OutlinedButton(
                        onPressed: resource.busy
                            ? null
                            : () => resource.run(() => assign(context, row)),
                        child: const Text('Giao việc thu hồi'),
                      ),
                    if ([
                      'PENDING_ASSIGNMENT',
                      'SELF_ASSIGNED',
                    ].contains(row['state']))
                      FilledButton(
                        onPressed: resource.busy
                            ? null
                            : () => resource.run(
                                () => selfRetrieve(context, row),
                              ),
                        child: Text(
                          row['state'] == 'SELF_ASSIGNED'
                              ? 'Xem tiến độ thu hồi'
                              : 'Tự thu hồi tại kiosk',
                        ),
                      ),
                    if (row['state'] == 'REMOVED_FROM_KIOSK') ...[
                      const Text('Đã lấy khỏi tủ · Chờ shop kiểm tra hoa'),
                      FilledButton(
                        onPressed: resource.busy
                            ? null
                            : () => resource.run(
                                () => update(context, row, 'READY'),
                              ),
                        child: const Text('Xác nhận hoa đã về shop'),
                      ),
                    ],
                    if (row['state'] == 'STORE_READY') ...[
                      Text(
                        'Nhận tại shop trước ${dateText(row['storePickupBefore'])}',
                      ),
                      FilledButton(
                        onPressed: resource.busy
                            ? null
                            : () => resource.run(
                                () => update(context, row, 'COLLECT'),
                              ),
                        child: const Text('Xác nhận đã giao hoa'),
                      ),
                    ],
                    if ([
                      'REMOVED_FROM_KIOSK',
                      'STORE_READY',
                    ].contains(row['state']))
                      OutlinedButton(
                        onPressed: resource.busy
                            ? null
                            : () => resource.run(
                                () => update(context, row, 'ISSUE'),
                              ),
                        child: const Text('Báo hoa không đạt'),
                      ),
                    if (row['state'] == 'NEEDS_REVIEW') ...[
                      Text('Cần xử lý · ${valueOf(row, 'reviewReason')}'),
                      OutlinedButton(
                        onPressed: resource.busy
                            ? null
                            : () => resource.run(
                                () => update(context, row, 'REFUND'),
                              ),
                        child: const Text('Yêu cầu hoàn tiền'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
