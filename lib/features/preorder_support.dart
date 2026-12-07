import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

String preorderState(Json row) {
  // A retrieved preorder remains a paid order, but its customer-facing state
  // must take precedence over PAID so it is not incorrectly shown as ready
  // for kiosk pickup.
  final requestState = '${row['state'] ?? ''}';
  if (requestState == 'RETRIEVAL_PENDING' ||
      requestState == 'STORE_PICKUP_READY' ||
      requestState == 'STORE_PICKUP_REVIEW') {
    return requestState;
  }
  return '${row['orderStatus'] ?? row['state'] ?? ''}';
}

bool preorderClosed(Json row) => [
  'COMPLETED',
  'REFUNDED',
  'CANCELLED',
  'EXPIRED',
  'REJECTED',
].contains(preorderState(row));
bool preorderCanCancel(Json row, bool seller) =>
    !preorderClosed(row) &&
    ![
      'RETRIEVAL_PENDING',
      'STORE_PICKUP_READY',
      'STORE_PICKUP_REVIEW',
    ].contains(preorderState(row)) &&
    (row['orderStatus'] == null
        ? ['REQUESTED', 'QUOTED'].contains(row['state'])
        : row['orderStatus'] == 'AWAITING_PAYMENT' ||
              (seller && row['orderStatus'] == 'PAID'));
bool preorderQuoteExpired(Json row, [DateTime? now]) {
  final expiry = DateTime.tryParse('${row['quoteExpiresAt']}');
  return expiry != null && !expiry.isAfter(now ?? DateTime.now());
}

bool preorderCanSendOtp(Json row, [DateTime? now]) =>
    row['kind'] == 'CUSTOM' &&
    row['state'] == 'ORDERED' &&
    row['orderStatus'] == 'PAID' &&
    row['ready'] == true &&
    (DateTime.tryParse(
          '${row['pickupBefore']}',
        )?.isAfter(now ?? DateTime.now()) ??
        false);
(String, Color) preorderAppearance(Json row, {bool seller = true}) {
  final code = preorderState(row);
  if (code == 'PAID') {
    return (
      row['ready'] == true
          ? 'Sẵn sàng nhận'
          : seller
          ? 'Cần nạp hoa'
          : 'Đang chuẩn bị',
      const Color(0xFF075985),
    );
  }
  if (code == 'REQUESTED') return ('Chờ báo giá', const Color(0xFF925B0A));
  if (code == 'QUOTED') {
    return (
      preorderQuoteExpired(row) ? 'Báo giá hết hạn' : 'Đã báo giá',
      preorderQuoteExpired(row)
          ? const Color(0xFFB42318)
          : const Color(0xFF925B0A),
    );
  }
  const labels = {
    'AWAITING_PAYMENT': 'Chờ thanh toán',
    'DISPENSING': 'Đang nhận hoa',
    'COMPLETED': 'Đã nhận hoa',
    'REFUNDED': 'Đã hoàn tiền',
    'DISPENSE_FAILED': 'Chờ xử lý hoàn tiền',
    'DISPUTED': 'Đang phản ánh',
    'CANCELLED': 'Đã hủy',
    'REJECTED': 'Đã từ chối',
    'EXPIRED': 'Hết hạn thanh toán',
    'RETRIEVAL_PENDING': 'Shop đang thu hồi hoa',
    'STORE_PICKUP_READY': 'Nhận tại cửa hàng',
    'STORE_PICKUP_REVIEW': 'Shop đang xử lý việc nhận hoa',
  };
  final color = ['COMPLETED', 'REFUNDED', 'STORE_PICKUP_READY'].contains(code)
      ? forest
      : ['CANCELLED', 'REJECTED', 'EXPIRED', 'DISPENSE_FAILED'].contains(code)
      ? const Color(0xFFB42318)
      : const Color(0xFF925B0A);
  return (labels[code] ?? statusText(code), color);
}

bool preorderNeedsAttention(Json row, {required bool seller}) {
  if (preorderClosed(row)) return false;
  if (seller) {
    return (row['orderStatus'] == null && row['state'] == 'REQUESTED') ||
        (row['orderStatus'] == 'PAID' && row['ready'] != true);
  }
  return (row['orderStatus'] == null &&
          row['state'] == 'QUOTED' &&
          !preorderQuoteExpired(row)) ||
      row['orderStatus'] == 'AWAITING_PAYMENT';
}

int preorderProgressStep(Json row) {
  final code = preorderState(row);
  if (code == 'COMPLETED') return 3;
  if (code == 'DISPENSING' || (code == 'PAID' && row['ready'] == true)) {
    return 3;
  }
  if (code == 'PAID') return 2;
  if (code == 'AWAITING_PAYMENT' || row['state'] == 'QUOTED') return 1;
  return 0;
}

String normalizeOrderQuery(String text) {
  var value = text.toLowerCase().trim();
  const folds = {
    '[àáạảãâầấậẩẫăằắặẳẵ]': 'a',
    '[èéẹẻẽêềếệểễ]': 'e',
    '[ìíịỉĩ]': 'i',
    '[òóọỏõôồốộổỗơờớợởỡ]': 'o',
    '[ùúụủũưừứựửữ]': 'u',
    '[ỳýỵỷỹ]': 'y',
    'đ': 'd',
  };
  for (final entry in folds.entries) {
    value = value.replaceAll(RegExp(entry.key), entry.value);
  }
  return value.replaceAll(RegExp(r'\s+'), ' ');
}

String preorderCode(Json row) => valueOf(
  row,
  'orderCode',
  '#${'${row['id']}'.substring(0, '${row['id']}'.length.clamp(0, 8))}',
);

Future<List<Json>> allPreorders(ApiClient api, String base) async {
  final rows = <Json>[], seen = <String>{};
  for (int page = 1; ; page++) {
    final result = objectOf(await api.get('$base?page=$page'));
    final current = itemsOf(result);
    int added = 0;
    for (final row in current) {
      if (seen.add('${row['id']}')) {
        rows.add({...row, '_mobilePage': page});
        added++;
      }
    }
    if (result['hasMore'] != true) return rows;
    if (added == 0) {
      throw const FormatException(
        'Danh sách đơn thay đổi. Vuốt xuống để tải lại.',
      );
    }
  }
}

Future<Json> findPreorder(
  ApiClient api,
  String base,
  String id, {
  int hint = 1,
}) async {
  Json? hinted;
  if (hint > 1) {
    hinted = objectOf(await api.get('$base?page=$hint'));
    final row = itemsOf(
      hinted,
    ).where((row) => '${row['id']}' == id).firstOrNull;
    if (row != null) return row;
  }
  final seen = <String>{};
  for (int page = 1; ; page++) {
    final result = page == hint && hinted != null
        ? hinted
        : objectOf(await api.get('$base?page=$page'));
    final current = itemsOf(result);
    final row = current.where((row) => '${row['id']}' == id).firstOrNull;
    if (row != null) return row;
    if (result['hasMore'] != true) {
      throw const ApiError(404, 'Không tìm thấy đơn đặt trước.');
    }
    int added = 0;
    for (final item in current) {
      if (seen.add('${item['id']}')) added++;
    }
    if (added == 0) {
      throw const FormatException(
        'Danh sách đơn thay đổi. Quay lại danh sách để tải lại.',
      );
    }
  }
}

class PreorderStatus extends StatelessWidget {
  const PreorderStatus(this.order, {this.seller = true, super.key});
  final Json order;
  final bool seller;
  @override
  Widget build(BuildContext context) {
    final (label, color) = preorderAppearance(order, seller: seller);
    return Text(
      label,
      textAlign: TextAlign.right,
      style: TextStyle(
        fontSize: 12,
        height: 1.5,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    );
  }
}

class PreorderStepper extends StatelessWidget {
  const PreorderStepper(this.order, {super.key});
  final Json order;
  static const _steps = ['Yêu cầu', 'Báo giá', 'Chuẩn bị', 'Nhận hoa'];

  @override
  Widget build(BuildContext context) {
    if (preorderClosed(order)) return const SizedBox.shrink();
    final active = preorderProgressStep(order);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _steps.length; i++)
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 2,
                          color: i == 0
                              ? Colors.transparent
                              : i <= active
                              ? forest
                              : const Color(0xFFDCE6DF),
                        ),
                      ),
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: i <= active ? forest : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: i <= active
                                ? forest
                                : const Color(0xFFC5D4C9),
                            width: 1.5,
                          ),
                        ),
                        child: i < active
                            ? const Icon(
                                Icons.check,
                                size: 11,
                                color: Colors.white,
                              )
                            : i == active
                            ? Center(
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              )
                            : null,
                      ),
                      Expanded(
                        child: Container(
                          height: 2,
                          color: i == _steps.length - 1
                              ? Colors.transparent
                              : i < active
                              ? forest
                              : const Color(0xFFDCE6DF),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(
                      _steps[i],
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: i == active
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: i <= active ? forest : const Color(0xFF83948A),
                      ),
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

class PreorderCard extends StatelessWidget {
  const PreorderCard(
    this.order, {
    required this.onTap,
    required this.seller,
    super.key,
  });
  final Json order;
  final VoidCallback onTap;
  final bool seller;
  @override
  Widget build(BuildContext context) {
    final accessories = itemsOf(
      order['quotedAccessories'] ?? order['requestedAccessories'] ?? [],
    );
    final accessoryCount = accessories.fold<int>(
      0,
      (sum, item) => sum + ((item['quantity'] as num?)?.toInt() ?? 1),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFDDE6DF)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        preorderCode(order),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          fontWeight: FontWeight.w700,
                          color: forest,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: PreorderStatus(order, seller: seller),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  valueOf(order, 'productName', 'Đơn theo mẫu'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: forest,
                  ),
                ),
                if (!seller && '${order['shopName'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      valueOf(order, 'shopName'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF617267),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                _Meta(Icons.location_on_outlined, valueOf(order, 'kioskName')),
                const SizedBox(height: 5),
                _Meta(Icons.schedule, dateText(order['pickupAt'])),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      order['quotedPrice'] == null
                          ? 'Chưa báo giá'
                          : money(order['quotedPrice']),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: order['quotedPrice'] == null
                            ? const Color(0xFF617267)
                            : forest,
                      ),
                    ),
                    if (accessoryCount > 0)
                      Text(
                        '· +$accessoryCount phụ kiện',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF617267),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 15, color: const Color(0xFF617267)),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12,
            height: 1.4,
            color: Color(0xFF617267),
          ),
        ),
      ),
    ],
  );
}

class PreorderSection extends StatelessWidget {
  const PreorderSection({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFDDE6DF)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class PreorderPackingList extends StatelessWidget {
  const PreorderPackingList(this.order, {super.key});
  final Json order;
  @override
  Widget build(BuildContext context) {
    final quoted = itemsOf(order['quotedAccessories'] ?? []),
        requested = itemsOf(order['requestedAccessories'] ?? []);
    final breakdown = order['quotedFlowerPrice'] != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (breakdown) _Amount('Bó hoa', money(order['quotedFlowerPrice'])),
        for (final item in breakdown ? quoted : requested)
          _Amount(
            '${valueOf(item, 'name')} × ${item['quantity']}',
            breakdown ? money(item['lineTotal']) : 'Khách yêu cầu',
          ),
        if (breakdown)
          for (final item in requested)
            if ((quoted
                            .where(
                              (q) => q['accessoryId'] == item['accessoryId'],
                            )
                            .firstOrNull?['quantity']
                        as num? ??
                    0) <
                (item['quantity'] as num? ?? 0))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '${item['name']}: nhận ${quoted.where((q) => q['accessoryId'] == item['accessoryId']).firstOrNull?['quantity'] ?? 0}/${item['quantity']}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF925B0A),
                  ),
                ),
              ),
        if (order['quotedPrice'] != null)
          _Amount(
            [
                  'PAID',
                  'DISPENSING',
                  'COMPLETED',
                  'REFUNDED',
                ].contains(order['orderStatus'])
                ? 'Tổng thanh toán'
                : 'Tổng báo giá',
            money(order['quotedPrice']),
            bold: true,
          ),
      ],
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount(this.label, this.amount, {this.bold = false});
  final String label, amount;
  final bool bold;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
              color: forest,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          amount,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: forest,
          ),
        ),
      ],
    ),
  );
}
