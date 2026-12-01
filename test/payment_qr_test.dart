import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/features/payment_qr.dart';

const payment = <String, dynamic>{
  'amount': 10000,
  'orderCode': 321,
  'qrCode': '000201TEST-PAYMENT',
  'recipientName': 'Shop Hoa',
  'recipientAccountMasked': '***1234',
};

void main() {
  testWidgets(
    'failed status read does not mark payment successful and can be retried',
    (tester) async {
      var fail = true;
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentQrPage(
            payment: payment,
            checkStatus: () async {
              if (fail) throw const ApiError(0, 'Offline');
              return QrPaymentStatus.paid;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.text('Chưa kiểm tra được thanh toán. Vui lòng thử lại.'),
        findsOneWidget,
      );
      expect(find.text('Thanh toán thành công'), findsNothing);
      fail = false;
      await tester.ensureVisible(find.text('Kiểm tra thanh toán'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kiểm tra thanh toán'));
      await tester.pumpAndSettle();
      expect(find.text('Thanh toán thành công'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'native QR shows backend payload and waits for backend-confirmed payment',
    (tester) async {
      var checks = 0;
      var response = QrPaymentStatus.pending;
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentQrPage(
            payment: payment,
            checkStatus: () async {
              checks++;
              return response;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Shop Hoa'), findsOneWidget);
      expect(find.text('Thanh toán thành công'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(checks, 1);
      expect(find.text('Đang chờ thanh toán'), findsOneWidget);
      response = QrPaymentStatus.paid;
      await tester.ensureVisible(find.text('Kiểm tra thanh toán'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kiểm tra thanh toán'));
      await tester.pumpAndSettle();
      expect(find.text('Thanh toán thành công'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      await tester.pump(const Duration(seconds: 15));
      expect(checks, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'polling pauses in background, avoids overlapping reads and stops on close',
    (tester) async {
      var checks = 0;
      final read = Completer<QrPaymentStatus>();
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentQrPage(
            payment: payment,
            checkStatus: () {
              checks++;
              return read.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 15));
      expect(checks, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(checks, 1);
      read.complete(QrPaymentStatus.closed);
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Yêu cầu không còn chờ thanh toán'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 15));
      expect(checks, 1);
    },
  );
  testWidgets('missing QR is rejected rather than opening checkout URL', (
    tester,
  ) async {
    Object? failure;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              try {
                await showPaymentQr(context, {
                  'amount': 10000,
                  'checkoutUrl': 'https://pay.payos.vn/x',
                }, checkStatus: () async => QrPaymentStatus.pending);
              } catch (e) {
                failure = e;
              }
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(failure, isA<ApiError>());
    expect(find.byType(PaymentQrPage), findsNothing);
  });
}
