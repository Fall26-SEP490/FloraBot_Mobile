import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

enum QrPaymentStatus { pending, paid, closed }

Future<void> showPaymentQr(
  BuildContext context,
  Json payment, {
  required Future<QrPaymentStatus> Function() checkStatus,
}) async {
  final qr = payment['qrCode'];
  final amount = payment['amount'];
  if (qr is! String ||
      !qr.startsWith('000201') ||
      qr.length > 4096 ||
      qr.runes.any((char) => char < 32 || char == 127) ||
      amount is! num ||
      !amount.isFinite ||
      amount <= 0) {
    throw const ApiError(
      502,
      'Chưa có mã QR thanh toán hợp lệ. Vui lòng thử lại.',
    );
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => PaymentQrPage(payment: payment, checkStatus: checkStatus),
    ),
  );
}

class PaymentQrPage extends StatefulWidget {
  const PaymentQrPage({
    required this.payment,
    required this.checkStatus,
    super.key,
  });
  final Json payment;
  final Future<QrPaymentStatus> Function() checkStatus;
  @override
  State<PaymentQrPage> createState() => _PaymentQrPageState();
}

class _PaymentQrPageState extends State<PaymentQrPage>
    with WidgetsBindingObserver {
  Timer? timer;
  bool checking = false, foreground = true;
  String? error;
  QrPaymentStatus status = QrPaymentStatus.pending;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 5), (_) => check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) unawaited(check());
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> check() async {
    if (checking || !foreground || status != QrPaymentStatus.pending) return;
    setState(() {
      checking = true;
      error = null;
    });
    try {
      final updated = await widget.checkStatus();
      if (!mounted) return;
      setState(() => status = updated);
      if (updated != QrPaymentStatus.pending) timer?.cancel();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Chưa kiểm tra được thanh toán. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Thanh toán')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              money(widget.payment['amount']),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: forest,
              ),
            ),
            const SizedBox(height: 8),
            if (widget.payment['orderCode'] != null)
              Text(
                'Mã thanh toán: ${widget.payment['orderCode']}',
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 24),
            if (status == QrPaymentStatus.pending) ...[
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: QrImageView(
                      data: widget.payment['qrCode'] as String,
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.all(20),
                      semanticsLabel: 'Mã QR thanh toán',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Quét mã bằng ứng dụng ngân hàng để thanh toán.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              if (valueOf(widget.payment, 'recipientName', '').isNotEmpty)
                Text(
                  valueOf(widget.payment, 'recipientName'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              if (valueOf(
                widget.payment,
                'recipientAccountMasked',
                '',
              ).isNotEmpty)
                Text(
                  valueOf(widget.payment, 'recipientAccountMasked'),
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 20),
              const Text(
                'Đang chờ thanh toán',
                textAlign: TextAlign.center,
                style: TextStyle(color: forest),
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                InfoBox(error!, warning: true),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: checking ? null : check,
                icon: const Icon(Icons.sync),
                label: Text(
                  checking ? 'Đang kiểm tra…' : 'Kiểm tra thanh toán',
                ),
              ),
            ] else ...[
              Icon(
                status == QrPaymentStatus.paid
                    ? Icons.check_circle_outline
                    : Icons.info_outline,
                size: 64,
                color: status == QrPaymentStatus.paid
                    ? forest
                    : Colors.orange.shade800,
              ),
              const SizedBox(height: 16),
              Text(
                status == QrPaymentStatus.paid
                    ? 'Thanh toán thành công'
                    : 'Yêu cầu không còn chờ thanh toán',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Hoàn tất'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
