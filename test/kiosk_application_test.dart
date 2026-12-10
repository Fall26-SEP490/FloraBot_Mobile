import 'dart:convert';

import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';
import 'package:florabot_mobile/features/kiosk_application.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
final seller = Session.fromJson({
  'id': 'owner',
  'name': 'Shop Hoa',
  'role': 'SELLER',
  'sellerId': 'shop',
});
final awaiting = <String, dynamic>{
  'id': 'app',
  'status': 'AWAITING_PAYMENT',
  'annualFee': 20000,
  'paymentId': 'payment',
  'canVoluntaryCancel': true,
  'installationAddress': '12 Nguyễn Trãi, Hà Nội',
  'walkInSlots': 1,
  'preorderSlots': 1,
};

http.Response setup(
  http.Request request, {
  bool bankReady = true,
  int price = 20000,
}) {
  return switch (request.url.path) {
    '/api/kiosk-rental-inventory' => json([
      {
        'id': 'kiosk-1',
        'code': 'K-01',
        'name': 'Tủ Nguyễn Trãi',
        'address': '12 Nguyễn Trãi, Hà Nội',
        'annualRentalPrice': price,
        'walkInSlots': 1,
        'preorderSlots': 1,
      },
    ]),
    '/api/sellers/shop/bank' => json({
      'status': bankReady ? 'READY' : 'MISSING',
      'bankName': 'MB Bank',
      'holder': 'NGUYEN VAN A',
      'accountSuffix': '1234',
    }),
    '/api/me/shop' => json({'shopName': 'Shop Hoa', 'status': 'ACTIVE'}),
    _ => json({'detail': 'Not found'}, 404),
  };
}

Future<void> host(WidgetTester tester, ApiClient api) async {
  tester.view.physicalSize = const Size(360, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(api.dispose);
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: KioskApplicationPage(api, seller))),
  );
  await tester.pumpAndSettle();
}

Future<void> fillDraft(WidgetTester tester) async {
  final offer = find.text('K-01 · Tủ Nguyễn Trãi');
  await tester.ensureVisible(offer);
  await tester.tap(offer);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byType(CheckboxListTile));
  await tester.tap(find.byType(CheckboxListTile));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'rental QR waits for backend payment and refreshes the application on return',
    (tester) async {
      var paid = false;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.url.path.endsWith('/current')) {
            return json({
              ...awaiting,
              if (paid) 'status': 'PAID_REVIEW',
              if (paid) 'paymentStatus': 'SUCCEEDED',
            });
          }
          if (r.url.path.endsWith('/payment-link')) {
            return json({
              'qrCode': '000201TEST-RENTAL',
              'amount': 20000,
              'orderCode': 123,
            });
          }
          return setup(r);
        }),
      );
      await host(tester, api);
      await tester.tap(find.text('Thanh toán phí thuê'));
      await tester.pumpAndSettle();
      expect(
        find.text('Quét mã bằng ứng dụng ngân hàng để thanh toán.'),
        findsOneWidget,
      );
      expect(find.text('Thanh toán thành công'), findsNothing);
      paid = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Thanh toán thành công'), findsOneWidget);
      await tester.tap(find.text('Hoàn tất'));
      await tester.pumpAndSettle();
      expect(find.text('Chờ duyệt'), findsOneWidget);
      expect(find.text('Thanh toán phí thuê'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'paid application cancellation sends a refund request after confirmation',
    (tester) async {
      Json? cancelledBody;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.url.path.endsWith('/current')) {
            return json({...awaiting, 'status': 'PAID_REVIEW'});
          }
          if (r.url.path.endsWith('/cancel')) {
            cancelledBody = jsonDecode(r.body) as Json;
            return json({
              ...awaiting,
              'status': 'REFUND_PENDING',
              'canVoluntaryCancel': false,
              'bankName': 'MB Bank',
              'bankHolder': 'NGUYEN VAN A',
              'bankAccountSuffix': '1234',
            });
          }
          return setup(r);
        }),
      );
      await host(tester, api);
      await tester.tap(find.text('Hủy hồ sơ'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'Không còn nhu cầu thuê',
      );
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(cancelledBody, isNull);
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(cancelledBody, {'reason': 'Không còn nhu cầu thuê'});
      expect(find.text('Chờ hoàn tiền'), findsOneWidget);
      expect(find.text('Gửi hồ sơ thuê kiosk'), findsNothing);
      expect(find.text('Hủy hồ sơ'), findsNothing);
    },
  );

  testWidgets('seller rental submits only the selected kiosk ID', (
    tester,
  ) async {
    Json? body;
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.method == 'POST') {
          expect(r.url.path, '/api/me/kiosk-applications');
          body = jsonDecode(r.body) as Json;
          return json(awaiting, 201);
        }
        return setup(r);
      }),
    );
    await host(tester, api);
    await fillDraft(tester);
    await tester.ensureVisible(find.text('Gửi hồ sơ thuê kiosk'));
    await tester.tap(find.text('Gửi hồ sơ thuê kiosk'));
    await tester.pumpAndSettle();
    expect(body, {'kioskId': 'kiosk-1'});
    expect(find.text('Thanh toán phí thuê'), findsOneWidget);
    expect(find.text('Gửi hồ sơ thuê kiosk'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'pricing change invalidates accepted total before creating application',
    (tester) async {
      var prices = 0;
      var posts = 0;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.method == 'POST') posts++;
          if (r.url.path == '/api/kiosk-rental-inventory') {
            return setup(r, price: ++prices == 1 ? 20000 : 25000);
          }
          return setup(r);
        }),
      );
      await host(tester, api);
      await fillDraft(tester);
      await tester.ensureVisible(find.text('Gửi hồ sơ thuê kiosk'));
      await tester.tap(find.text('Gửi hồ sơ thuê kiosk'));
      await tester.pumpAndSettle();
      expect(posts, 0);
      expect(
        find.text('Thông tin tủ đã thay đổi. Kiểm tra và xác nhận lại.'),
        findsOneWidget,
      );
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
    },
  );

  testWidgets('missing refund bank prevents creation', (tester) async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async => setup(r, bankReady: false)),
    );
    await host(tester, api);
    expect(find.text('Cập nhật ngân hàng shop'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Gửi hồ sơ thuê kiosk'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'existing pending application resumes native payment and reconciles on server',
    (tester) async {
      final posts = <String>[];
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.url.path.endsWith('/current')) return json(awaiting);
          if (r.method == 'POST') {
            posts.add(r.url.path);
            return json({...awaiting, 'status': 'PAID_REVIEW'});
          }
          return setup(r);
        }),
      );
      await host(tester, api);
      expect(find.text('Gửi hồ sơ thuê kiosk'), findsNothing);
      await tester.tap(find.text('Kiểm tra thanh toán'));
      await tester.pumpAndSettle();
      expect(posts, ['/api/member/kiosk-applications/app/reconcile']);
      expect(find.text('Chờ duyệt'), findsOneWidget);
      expect(find.text('Thanh toán phí thuê'), findsNothing);
    },
  );

  testWidgets('checkout refuses a link without QR data', (tester) async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.url.path.endsWith('/current')) return json(awaiting);
        if (r.url.path.endsWith('/payment-link')) {
          return json({'checkoutUrl': 'https://example.test/checkout'});
        }
        return setup(r);
      }),
    );
    await host(tester, api);
    await tester.tap(find.text('Thanh toán phí thuê'));
    await tester.pumpAndSettle();
    expect(
      find.text('Chưa có mã QR thanh toán hợp lệ. Vui lòng thử lại.'),
      findsOneWidget,
    );
    expect(find.text('Chờ thanh toán'), findsOneWidget);
  });

  testWidgets('empty inventory prevents rental submission', (tester) async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((request) async {
        if (request.url.path == '/api/kiosk-rental-inventory') return json([]);
        return setup(request);
      }),
    );
    await host(tester, api);
    expect(find.text('Hiện chưa có tủ mở cho thuê.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Gửi hồ sơ thuê kiosk'),
          )
          .onPressed,
      isNull,
    );
  });
}
