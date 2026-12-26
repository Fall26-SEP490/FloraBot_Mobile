import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

class DirectRefund extends StatefulWidget {
  const DirectRefund(
    this.api,
    this.sellerId,
    this.orderId,
    this.code, {
    super.key,
  });
  final ApiClient api;
  final String sellerId, orderId, code;
  @override
  State<DirectRefund> createState() => _DirectRefundState();
}

class _DirectRefundState extends State<DirectRefund> {
  bool busy = false, refundRequested = false;
  Future<void> submit() async {
    if (busy || refundRequested) return;
    setState(() => busy = true);
    try {
      final form = await askForm(context, 'Hoàn tiền đơn hàng', [
        const InputSpec('amount', 'Số tiền (đồng)', numeric: true),
        const InputSpec('reason', 'Lý do hoàn tiền', minLength: 5, lines: 3),
      ], submitLabel: 'Xem lại');
      if (!mounted || form == null) return;
      final amount = int.tryParse(form['amount']!.trim());
      final reason = form['reason']!.trim();
      if (amount == null ||
          amount <= 0 ||
          reason.length < 5 ||
          reason.length > 500 ||
          RegExp(r'[\x00-\x1F\x7F]').hasMatch(reason)) {
        throw const ApiError(
          400,
          'Nhập số tiền nguyên dương và lý do trên một dòng từ 5 đến 500 ký tự.',
        );
      }
      if (!await confirm(
        context,
        'Tạo yêu cầu hoàn ${money(amount)}?',
        'Đơn ${widget.code}\n$reason\nKhách cung cấp tài khoản qua hóa đơn điện tử. Shop tự chuyển khoản sau đó.',
      )) {
        return;
      }
      if (!mounted) return;
      try {
        await widget.api.post('/api/sellers/${widget.sellerId}/refunds', {
          'orderId': widget.orderId,
          'amount': amount,
          'reason': reason,
        });
        if (mounted) setState(() => refundRequested = true);
      } on ApiError catch (e) {
        if (e.ambiguous && mounted) {
          setState(() => refundRequested = true);
        }
        rethrow;
      }

      if (mounted) {
        message(context, 'Đã tạo yêu cầu. Theo dõi trong mục Hoàn tiền.');
      }
    } catch (e) {
      if (mounted) message(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: busy || refundRequested ? null : submit,
    child: Text(
      refundRequested
          ? 'Kiểm tra trong danh sách hoàn tiền'
          : 'Tạo yêu cầu hoàn tiền',
    ),
  );
}

class PaymentOrders extends StatefulWidget {
  const PaymentOrders(this.api, this.sellerId, this.paymentId, {super.key});
  final ApiClient api;
  final String sellerId, paymentId;
  @override
  State<PaymentOrders> createState() => _PaymentOrdersState();
}

class _PaymentOrdersState extends State<PaymentOrders> {
  List<Json>? orders;
  bool busy = false;
  Future<void> load() async {
    setState(() => busy = true);
    try {
      final payment = objectOf(
        await widget.api.get(
          '/api/sellers/${widget.sellerId}/payments/${widget.paymentId}',
        ),
      );
      final rows = itemsOf(
        payment['orders'],
      ).where((o) => o['status'] == 'COMPLETED').toList();
      if (mounted) setState(() => orders = rows);
    } catch (e) {
      if (mounted) message(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (orders == null)
        TextButton(
          onPressed: busy ? null : load,
          child: const Text('Xem đơn để hoàn tiền'),
        )
      else if (orders!.isEmpty)
        const Text('Chưa có đơn hoàn tất.')
      else
        for (final row in orders!) ...[
          Text('${row["orderCode"]} · ${money(row["amount"])}'),
          DirectRefund(
            widget.api,
            widget.sellerId,
            row['id'],
            row['orderCode'],
            key: ValueKey(row['id']),
          ),
        ],
    ],
  );
}
