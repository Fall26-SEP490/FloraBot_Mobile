import 'package:flutter/material.dart';
import '../core/models.dart';
import '../ui/common.dart';

// Keep old versions unchanged so accepted terms can be reviewed.
const leaseV1 = <String, dynamic>{
  'version': 'kiosk-lease-v1',
  'terms': [
    'Shop thuê trọn tủ trong 12 tháng kể từ khi bàn giao. Quản lý xác nhận tủ cụ thể và phí thuê khi duyệt hồ sơ.',
    'Shop kiểm tra hồ sơ đã duyệt và thanh toán trước khi lắp đặt. Hợp đồng có hiệu lực khi quản lý xác nhận bàn giao.',
    'Shop có thể đổi trạng thái ô tủ trống nếu đủ điều kiện, mặc định tủ bàn giao cho shop có {walk} ô bán tại chỗ và {preorder} ô đặt trước.',
  ],
  'expiry': [
    {
      'label': 'Nhắc lần 1 · 30 ngày',
      'text': 'Kiểm tra hạn thuê và lên kế hoạch gia hạn.',
    },
    {'label': 'Nhắc lần 2 · 7 ngày', 'text': 'Rà soát đơn hàng và hàng tồn.'},
    {
      'label': 'Nhắc lần 3 · 3 ngày',
      'text': 'Tủ sắp ngừng nhận đơn đặt trước.',
    },
    {
      'label': 'Trước 48 giờ',
      'text':
          'Tủ ngừng nhận đơn đặt trước mới. Giờ hẹn nhận hoa của đơn mới không được muộn hơn mốc này.',
    },
    {
      'label': 'Trước 24 giờ',
      'text':
          'Tủ sắp ngừng bán. Khi còn dưới 24 giờ, shop không thể nạp hoa đặt trước. Với đơn đã thanh toán chưa nạp hoa, hãy liên hệ khách và quản lý để chuyển tủ hoặc hoàn tiền.',
    },
    {
      'label': 'Khi hết hạn',
      'text':
          'Tủ ngừng bán và không nhận thêm hàng. Shop có 72 giờ để lấy hoa, phụ kiện hoặc gia hạn thuê nếu tủ chưa trong quá trình trả hoặc thu hồi.',
    },
  ],
  'notice':
      'Các mốc mặc định tính trước khi hết hạn nếu shop chưa gia hạn. Xem nhắc hạn trên web hoặc trong Gói thuê của ứng dụng. Hệ thống cũng gửi email đến tài khoản chủ shop khi dịch vụ email được bật.',
};

Future<bool?> showLeaseReview(
  BuildContext ctx,
  Json item,
  Json body, {
  bool history = false,
}) async {
  const contract = leaseV1;
  final slots = (item['slots'] as num).toInt();
  final walk = history ? (body['walk'] as num).toInt() : slots ~/ 2;
  return await showDialog<bool>(
    context: ctx,
    builder: (dialog) => AlertDialog(
      backgroundColor: Colors.white,
      titleTextStyle: Theme.of(
        dialog,
      ).textTheme.headlineSmall?.copyWith(color: Colors.black),
      contentTextStyle: Theme.of(
        dialog,
      ).textTheme.bodyMedium?.copyWith(color: Colors.black),
      title: const Text('Hợp đồng thuê kiosk'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (history) ...[
            Text('Đã xác nhận ${dateText(body['acceptedAt'])}'),
            const Divider(),
          ],
          Text(
            "${item['typeName'] ?? item['name']} · $slots ô · ${money(item['fee'])}/12 tháng",
            style: Theme.of(
              dialog,
            ).textTheme.titleMedium?.copyWith(color: Colors.black),
          ),
          if (body['shop'] != null) Text(body['shop'].toString()),
          if ((body['name'] ?? '').toString().isNotEmpty)
            Text(body['name'].toString()),
          Text("${body['phone']} · ${body['address']}"),
          for (final term in contract['terms'] as List)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                term
                    .toString()
                    .replaceAll('{walk}', walk.toString())
                    .replaceAll('{preorder}', (slots - walk).toString()),
              ),
            ),
          const Divider(),
          Text(
            'Quy định hết hạn',
            style: Theme.of(
              dialog,
            ).textTheme.titleMedium?.copyWith(color: Colors.black),
          ),
          Text(contract['notice'].toString()),
          for (final row in itemsOf(contract['expiry']))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: "${row['label']}\n",
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    TextSpan(text: row['text'].toString()),
                  ],
                ),
              ),
            ),
        ],
      ),
      actions: history
          ? [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Đóng'),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Không đồng ý'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Đồng ý và nộp hồ sơ'),
              ),
            ],
    ),
  );
}
