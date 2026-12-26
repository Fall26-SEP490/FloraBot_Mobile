import 'dart:convert';
import 'package:florabot_mobile/features/direct_refund.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';
import 'package:florabot_mobile/features/orders.dart';
import 'package:florabot_mobile/features/preorder_support.dart';
import 'package:florabot_mobile/features/preorder_quote.dart';

http.Response json(dynamic data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
Session session(bool seller) => Session.fromJson({
  'id': seller ? 'owner' : 'customer',
  'role': seller ? 'SELLER' : 'CUSTOMER',
  'name': 'Test',
  if (seller) 'sellerId': 'shop',
});
Json sample() => {
  'id': 'request',
  'kind': 'CUSTOM',
  'state': 'ORDERED',
  'productId': 'product',
  'sellerId': 'shop',
  'kioskId': 'kiosk',
  'productName': 'Bó hoa tươi - Only rose 18 (Size 50 bông)',
  'shopName': 'Shop Hoa',
  'kioskName': 'Kiosk HCM 12',
  'address': 'FPT University, Hòa Lạc, Hà Nội',
  'orderId': 'order',
  'orderCode': 'FB261121-2CE559',
  'orderStatus': 'COMPLETED',
  'ready': true,
  'pickupAt': DateTime.now()
      .add(const Duration(days: 2))
      .toUtc()
      .toIso8601String(),
  'pickupBefore': DateTime.now()
      .add(const Duration(days: 2, hours: 2))
      .toUtc()
      .toIso8601String(),
  'quotedPrice': 12000,
  'quotedFlowerPrice': 10000,
  'quotedAccessoryTotal': 2000,
  'quoteVersion': 3,
  'quoteNote': 'Chuẩn bị theo yêu cầu',
  'instructions': 'Chúc mừng khai trương, hoa màu tươi sáng',
  'requestedAccessories': [
    {'accessoryId': 'ribbon', 'name': 'Nơ', 'quantity': 2},
  ],
  'quotedAccessories': [
    {
      'accessoryId': 'ribbon',
      'name': 'Nơ',
      'quantity': 2,
      'unitPrice': 1000,
      'lineTotal': 2000,
    },
  ],
};
Future<void> render(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> tapModal(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets(
    'seller confirms only completed payment orders before requesting a refund',
    (tester) async {
      final writes = <Json>[];
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.method == 'GET') {
            expect(r.url.path, '/api/sellers/shop/payments/payment');
            return json({
              'orders': [
                {
                  'status': 'PAID',
                  'id': 'pending',
                  'orderCode': 'FB0',
                  'amount': 10000,
                },
                {
                  'status': 'COMPLETED',
                  'id': 'complete',
                  'orderCode': 'FB1',
                  'amount': 15000,
                },
              ],
            });
          }
          expect(r.method, 'POST');
          expect(r.url.path, '/api/sellers/shop/refunds');
          writes.add(objectOf(jsonDecode(r.body)));
          return json({'status': 'PENDING'});
        }),
      );
      addTearDown(api.dispose);
      await render(tester, PaymentOrders(api, 'shop', 'payment'));
      await tapModal(tester, find.text('Xem đơn để hoàn tiền'));
      expect(find.textContaining('FB0'), findsNothing);
      await tapModal(tester, find.text('Tạo yêu cầu hoàn tiền'));
      await tester.enterText(find.byType(TextFormField).first, '10000');
      await tester.enterText(find.byType(TextFormField).last, 'Hoa bị hỏng');
      await tapModal(tester, find.text('Xem lại'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      await tapModal(tester, find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(writes, [
        {'orderId': 'complete', 'amount': 10000, 'reason': 'Hoa bị hỏng'},
      ]);
      expect(find.text('Kiểm tra trong danh sách hoàn tiền'), findsOneWidget);
    },
  );
  test('slot picker reads later pages', () async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        final page = r.url.queryParameters['page'];
        return json({
          'items': [
            {'id': page},
          ],
          'hasMore': page == '1',
        });
      }),
    );
    addTearDown(api.dispose);
    expect(
      itemsOf(await api.get('/api/me/kiosks/k1/slots')).map((row) => row['id']),
      ['1', '2'],
    );
  });
  testWidgets('accessory reminder preserves quote draft across chat', (
    tester,
  ) async {
    await render(
      tester,
      PreorderQuoteEditor(
        order: sample(),
        catalog: [
          {
            'id': 'ribbon',
            'status': 'ACTIVE',
            'stockQuantity': 10,
            'price': 1000,
          },
        ],
        initialPrice: 10000,
        chooseTime: (_) async => null,
        onSubmit: (_) async {},
        onChat: (context) => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) =>
                Scaffold(appBar: AppBar(title: const Text('Chat thử'))),
          ),
        ),
      ),
    );
    final warning = find.textContaining('Phụ kiện đã thay đổi');
    expect(warning, findsNothing);
    await tester.enterText(find.byType(TextFormField).first, '25000');
    await tester.tap(find.byTooltip('Giảm Nơ'));
    await tester.pumpAndSettle();
    expect(warning, findsOneWidget);
    await tapModal(tester, find.text('Nhắn khách'));
    expect(find.text('Chat thử'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('25000'), findsOneWidget);
    expect(warning, findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Tăng Nơ'));
    await tester.tap(find.byTooltip('Tăng Nơ'));
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
  });
  testWidgets('seller opens the customer chat from the preorder request ID', (
    tester,
  ) async {
    final writes = <String>[];
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.method == 'POST') {
          writes.add(r.url.path);
          if (r.url.path.endsWith('/chat/open')) {
            return json({
              'id': 'correct-chat',
              'otherPartyName': 'Khách của đơn',
            });
          }
          return json({});
        }
        if (r.url.path.endsWith('/preorders')) {
          return json({
            'items': [sample()],
            'hasMore': false,
          });
        }
        return json({'items': [], 'hasMore': false});
      }),
    );
    addTearDown(api.dispose);
    await render(tester, OrderDetail(api, session(true), sample()));
    final button = find.text('Nhắn khách');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(writes, contains('/api/sellers/shop/preorders/request/chat/open'));
    expect(writes, contains('/api/chats/correct-chat/read'));
    expect(find.text('Khách của đơn'), findsOneWidget);
    expect(writes, isNot(contains('/api/member/chats/open')));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'staff assignment filters unsafe slots and reuses ID after retry',
    (tester) async {
      final row = {...sample(), 'orderStatus': 'PAID', 'ready': false};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var cancelled = false;
      final bodies = <Json>[];
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.method == 'POST') {
            bodies.add(objectOf(jsonDecode(r.body)));
            return json({'id': 'task-1'}, bodies.length == 1 ? 503 : 200);
          }
          if (r.url.path.endsWith('/staff-tasks/task-1')) {
            return json({'status': cancelled ? 'CANCELLED' : 'ASSIGNED'});
          }
          if (r.url.path.endsWith('/staff')) {
            return json([
              {'id': 'staff', 'name': 'Nhân viên An'},
            ]);
          }
          if (r.url.path.endsWith('/slots')) {
            return json([
              {
                'id': 'slot',
                'slotCode': 'S03',
                'kioskId': 'kiosk',
                'zone': 'PREORDER',
                'status': 'RENTED_EMPTY',
                'sensorReady': true,
              },
              {
                'id': 'busy',
                'slotCode': 'S05',
                'kioskId': 'kiosk',
                'zone': 'PREORDER',
                'status': 'RENTED_EMPTY',
                'sensorReady': true,
                'inventoryTask': {'status': 'ASSIGNED'},
              },
              {
                'id': 'bad',
                'slotCode': 'S04',
                'kioskId': 'kiosk',
                'zone': 'PREORDER',
                'status': 'RENTED_EMPTY',
                'sensorReady': false,
              },
            ]);
          }
          if (r.url.path.endsWith('/kiosks')) {
            return json([
              {'id': 'kiosk', 'status': 'OFFLINE'},
            ]);
          }
          return json({
            'items': [row],
            'hasMore': false,
          });
        }),
      );
      addTearDown(api.dispose);
      await render(tester, OrderDetail(api, session(true), row));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Tự nạp hoa'),
            )
            .onPressed,
        isNull,
      );
      await tapModal(tester, find.text('Giao nhân viên nạp hoa'));
      await tapModal(
        tester,
        find.byType(DropdownButtonFormField<String>).first,
      );
      await tapModal(tester, find.text('Nhân viên An').last);
      await tapModal(tester, find.byType(DropdownButtonFormField<String>).last);
      expect(find.text('S04'), findsNothing);
      expect(find.text('S05'), findsNothing);
      await tapModal(tester, find.text('S03').last);
      await tester.enterText(
        find.byType(TextFormField),
        'Nạp hoa và hai chiếc nơ',
      );
      await tapModal(tester, find.text('Xác nhận'));
      expect(find.text('Giao nhân viên nạp hoa?'), findsOneWidget);
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(bodies.length, 1);
      await tester.tap(find.text('Giao nhân viên nạp hoa'));
      await tester.pumpAndSettle();
      expect(bodies.length, 2);
      expect(bodies[0]['id'], bodies[1]['id']);
      expect(bodies.last['slotId'], 'slot');
      expect(bodies.last['assigneeId'], 'staff');
      expect(find.text('Giao nhân viên nạp hoa'), findsNothing);
      expect(find.text('Tự nạp hoa'), findsNothing);
      expect(find.text('Đã giao nhân viên nạp hoa'), findsOneWidget);
      cancelled = true;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Giao nhân viên nạp hoa'), findsOneWidget);
      expect(find.text('Hủy đơn'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'seller rejection sends quote rejection API only after confirmation',
    (tester) async {
      final row = {
        ...sample(),
        'state': 'REQUESTED',
        'orderId': null,
        'orderStatus': null,
      };
      Json? posted;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.method == 'POST') {
            posted = objectOf(jsonDecode(r.body));
            return json({});
          }
          return json({
            'items': [row],
            'hasMore': false,
          });
        }),
      );
      addTearDown(api.dispose);
      await render(tester, OrderDetail(api, session(true), row));
      expect(find.text('Hủy đơn'), findsNothing);
      await tapModal(tester, find.text('Báo giá'));
      final sendQuote = find.widgetWithText(FilledButton, 'Gửi báo giá');
      final rejectOrder = find.widgetWithText(
        OutlinedButton,
        'Từ chối nhận đơn',
      );
      expect(find.byType(Checkbox), findsNothing);
      await tester.ensureVisible(rejectOrder);
      await tester.pump();
      expect(
        tester.getCenter(sendQuote).dy,
        closeTo(tester.getCenter(rejectOrder).dy, 1),
      );
      await tapModal(tester, rejectOrder);
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextFormField),
        ),
        'Chưa đáp ứng yêu cầu hoa',
      );
      expect(posted, isNull);
      await tester.tap(find.text('Xác nhận từ chối'));
      await tester.pumpAndSettle();
      expect(posted?['reject'], true);
      expect(posted?['price'], 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('expired loading access is not usable for fulfillment', (
    tester,
  ) async {
    final row = {...sample(), 'orderStatus': 'PAID', 'ready': false};
    final posts = <String>[];
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.method == 'POST') {
          posts.add(r.url.path);
          return json({
            'id': 'expired',
            'requiresCode': false,
            'expiresAt': '2000-01-01T00:00:00Z',
          });
        }
        if (r.url.path.endsWith('/kiosks')) {
          return json([
            {'id': 'kiosk', 'status': 'ONLINE'},
          ]);
        }
        if (r.url.path.endsWith('/slots')) {
          return json([
            {
              'id': 'slot',
              'slotCode': 'S03',
              'kioskId': 'kiosk',
              'zone': 'PREORDER',
              'status': 'RENTED_EMPTY',
              'sensorReady': true,
            },
          ]);
        }
        return json({
          'items': [row],
          'hasMore': false,
        });
      }),
    );
    addTearDown(api.dispose);
    await render(tester, OrderDetail(api, session(true), row));
    await tapModal(tester, find.text('Tự nạp hoa'));
    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    final form = find.descendant(of: dialog, matching: find.byType(Form));
    expect(
      tester.getCenter(form).dy,
      closeTo(
        tester.view.physicalSize.height / tester.view.devicePixelRatio / 2,
        1,
      ),
    );
    await tapModal(tester, find.byType(DropdownButtonFormField<String>).first);
    await tapModal(tester, find.text('S03').last);
    expect(find.text('Mã QR trên bó hoa'), findsNothing);
    await tester.ensureVisible(find.text('Yêu cầu mở ô'));
    await tester.tap(find.text('Yêu cầu mở ô'));
    await tester.pumpAndSettle();
    expect(posts, ['/api/me/preorders/request/loading-access']);
    expect(
      find.text('Lượt nạp đã hết hạn hoặc chưa được xác nhận.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('customer can request payment link without marking order paid', (
    tester,
  ) async {
    final row = {
      ...sample(),
      'orderStatus': 'AWAITING_PAYMENT',
      'ready': false,
    };
    final paths = <String>[];
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.method == 'POST') {
          paths.add(r.url.path);
          return json({
            'amount': 12000,
            'recipientName': 'Shop Hoa',
            'qrCode': '000201TEST-PAYMENT',
            'checkoutUrl': 'https://pay.example.test/order',
          });
        }
        return json({
          'items': [row],
          'hasMore': false,
        });
      }),
    );
    addTearDown(api.dispose);
    await render(tester, OrderDetail(api, session(false), row));
    await tapModal(tester, find.text('Thanh toán qua payOS'));
    expect(
      find.text('Quét mã bằng ứng dụng ngân hàng để thanh toán.'),
      findsOneWidget,
    );
    expect(find.text('Mở trang thanh toán?'), findsNothing);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(paths, ['/api/member/preorders/request/payment-link']);
    expect(
      find.widgetWithText(PreorderStatus, 'Chờ thanh toán'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
  test('action rules match web status, readiness and deadline', () {
    final row = {...sample(), 'orderStatus': 'PAID'};
    expect(preorderCanSendOtp(row), isTrue);
    for (final status in [
      'COMPLETED',
      'REFUNDED',
      'DISPENSING',
      'CANCELLED',
      'DISPENSE_FAILED',
    ]) {
      expect(preorderCanSendOtp({...row, 'orderStatus': status}), isFalse);
    }
    expect(preorderCanSendOtp({...row, 'ready': false}), isFalse);
    expect(
      preorderCanSendOtp({...row, 'pickupBefore': '2000-01-01T00:00:00Z'}),
      isFalse,
    );
    expect(preorderCanCancel(row, false), isFalse);
    expect(preorderCanCancel(row, true), isFalse);
    expect(
      preorderCanCancel({...row, 'orderStatus': 'AWAITING_PAYMENT'}, true),
      isFalse,
    );
    expect(
      preorderCanCancel({...row, 'state': 'QUOTED', 'orderStatus': null}, true),
      isFalse,
    );
    expect(preorderCanCancel(sample(), true), isFalse);
    expect(
      preorderCanCancel({...row, 'orderStatus': 'DISPENSING'}, true),
      isFalse,
    );
  });

  test('detail finds order moved beyond hint and first page', () async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        final page = int.parse(r.url.queryParameters['page']!);
        return json({
          'items': [
            page == 3 ? sample() : {'id': 'other-$page'},
          ],
          'hasMore': page < 3,
        });
      }),
    );
    addTearDown(api.dispose);
    expect(
      (await findPreorder(
        api,
        '/api/sellers/shop/preorders',
        'request',
        hint: 2,
      ))['id'],
      'request',
    );
  });

  test('preorder stages follow web including store pickup and completion', () {
    final row = {...sample(), 'ready': false, 'orderStatus': 'PAID'};
    expect(
      preorderProgressStep({...row, 'orderStatus': null, 'state': 'REQUESTED'}),
      0,
    );
    expect(
      preorderProgressStep({...row, 'orderStatus': null, 'state': 'QUOTED'}),
      1,
    );
    expect(
      preorderProgressStep({...row, 'orderStatus': 'AWAITING_PAYMENT'}),
      1,
    );
    expect(preorderProgressStep(row), 2);
    expect(preorderProgressStep({...row, 'ready': true}), 3);
    expect(preorderProgressStep({...row, 'state': 'STORE_PICKUP_READY'}), 3);
    expect(preorderProgressStep(sample()), 4);
    expect(
      preorderNeedsAttention({
        ...row,
        'state': 'RETRIEVAL_PENDING',
      }, seller: true),
      isFalse,
    );
    final elapsed = {
      ...row,
      'state': 'REQUESTED',
      'orderStatus': null,
      'pickupAt': '2000-01-01T00:00:00Z',
    };
    expect(preorderAppearance(elapsed).$1, 'Đã quá lịch nhận');
    expect(preorderNeedsAttention(elapsed, seller: true), isFalse);
    expect(preorderCanCancel(elapsed, true), isTrue);
  });

  for (final width in [360.0, 800.0]) {
    testWidgets(
      'compact list and completed detail have correct actions at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = ApiClient(
          Uri.parse('https://example.test'),
          transport: MockClient(
            (r) async => json({
              'items': [sample()],
              'hasMore': false,
            }),
          ),
        );
        addTearDown(api.dispose);
        await render(tester, OrdersPage(api, session(true)));
        expect(find.text('Đã nhận hoa'), findsOneWidget);
        expect(find.text('Shop Hoa'), findsNothing);
        expect(find.byType(ChoiceChip), findsNothing);
        await tester.tap(find.byTooltip('Lọc trạng thái: Tất cả trạng thái'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hoàn tất (1)'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Lọc trạng thái: Hoàn tất (1)'), findsOneWidget);
        await tester.tap(find.text('FB261121-2CE559'));
        await tester.pumpAndSettle();
        expect(find.text('Đã nhận hoa'), findsOneWidget);
        expect(find.text('Nơ × 2'), findsOneWidget);
        expect(find.text('Tự nạp hoa'), findsNothing);
        expect(find.text('Gửi mã nhận hoa'), findsNothing);
        expect(find.text('Hủy đơn'), findsNothing);
        expect(find.textContaining('Hoa đã được xác nhận nạp'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('quote submits flower price and explicit accessory quantities', (
    tester,
  ) async {
    final row = {
      ...sample(),
      'state': 'REQUESTED',
      'orderId': null,
      'orderStatus': null,
      'quotedFlowerPrice': null,
      'quotedPrice': null,
      'quotedAccessories': [],
      'requestedAccessories': [
        {'accessoryId': 'ribbon', 'quantity': 1, 'name': 'Nơ'},
      ],
    };
    Json? posted;
    final paths = <String>[];
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        paths.add(r.url.toString());
        if (r.method == 'POST') {
          posted = objectOf(jsonDecode(r.body));
          return json({});
        }
        if (r.url.path.endsWith('/accessories')) {
          return json([
            {
              'id': 'ribbon',
              'name': 'Nơ',
              'status': 'ACTIVE',
              'price': 1000,
              'stockQuantity': 1,
              'kioskId': null,
            },
          ]);
        }
        if (r.url.path == '/api/me/products') {
          return json([
            {'id': 'product', 'price': 10000},
          ]);
        }
        return json({
          'items': [row],
          'hasMore': false,
        });
      }),
    );
    addTearDown(api.dispose);
    await render(tester, OrderDetail(api, session(true), row));
    await tapModal(tester, find.text('Báo giá'));
    expect(
      paths.any(
        (p) =>
            Uri.parse(p).path.endsWith('/accessories') &&
            Uri.parse(p).queryParameters['scope'] == 'ALL' &&
            Uri.parse(p).queryParameters['page'] == '1',
      ),
      isTrue,
    );
    await tester.enterText(find.byType(TextFormField).first, '20000');
    await tester.pump();
    expect(find.textContaining('Tổng báo giá: 21.000 đ'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PreorderQuoteEditor),
        matching: find.text('${row['productName']}'),
      ),
      findsOneWidget,
    );
    expect(posted, isNull);
    await tapModal(tester, find.text('Gửi báo giá'));
    await tester.pumpAndSettle();
    expect(posted?['price'], 20000);
    expect(posted?['accessories'], [
      {'accessoryId': 'ribbon', 'quantity': 1},
    ]);
    expect(posted?.containsKey('_total'), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'quote keeps its draft after rejection and shows saved status after retry',
    (tester) async {
      final row = {
        ...sample(),
        'state': 'REQUESTED',
        'orderId': null,
        'orderStatus': null,
        'quoteVersion': 0,
        'requestedAccessories': [],
        'quotedAccessories': [],
        'quotedPrice': null,
        'quotedFlowerPrice': null,
      };
      var writes = 0;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          if (request.method == 'POST') {
            expect(
              request.url.path,
              '/api/sellers/shop/preorders/request/quote',
            );
            if (++writes == 1) {
              return json({'detail': 'Báo giá chưa được lưu.'}, 409);
            }
            row.addAll({
              'state': 'QUOTED',
              'quoteVersion': 1,
              'quotedPrice': 25000,
            });
            return json({'result': null});
          }
          if (request.url.path == '/api/me/products') {
            return json([
              {'id': 'product', 'price': 10000},
            ]);
          }
          return json({
            'items': [row],
            'hasMore': false,
          });
        }),
      );
      addTearDown(api.dispose);
      await render(tester, OrderDetail(api, session(true), row));
      expect(find.text('Chờ shop báo giá'), findsOneWidget);
      await tapModal(tester, find.text('Báo giá'));
      await tester.enterText(find.byType(TextFormField).first, '25000');
      await tapModal(tester, find.text('Gửi báo giá'));
      expect(find.text('Báo giá chưa được lưu.'), findsOneWidget);
      expect(find.text('25000'), findsOneWidget);
      await tapModal(tester, find.text('Gửi báo giá'));
      await tester.pumpAndSettle();
      expect(find.text('Đã có báo giá'), findsOneWidget);
      expect(find.text('Chờ khách xác nhận'), findsOneWidget);
      expect(find.text('Chờ shop báo giá'), findsNothing);
      expect(find.text('Báo giá'), findsNothing);
      expect(find.text('Chỉnh sửa báo giá'), findsNothing);
      expect(find.text('Từ chối nhận đơn'), findsNothing);
      expect(find.text('Hủy đơn'), findsNothing);
      expect(find.text('Nhắn khách'), findsOneWidget);
      expect(writes, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('customer detail refreshes when shop sends a quote', (
    tester,
  ) async {
    final row = {
      ...sample(),
      'orderStatus': null,
      'orderId': null,
      'state': 'REQUESTED',
    };
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((request) async {
        expect(request.url.path, '/api/member/preorders');
        return json({
          'items': [row],
          'hasMore': false,
        });
      }),
    );
    addTearDown(api.dispose);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await render(tester, OrderDetail(api, session(false), row));
    expect(find.text('Chờ shop báo giá'), findsOneWidget);
    row['state'] = 'QUOTED';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Đã có báo giá'), findsOneWidget);
    expect(find.text('Chấp nhận báo giá'), findsOneWidget);
    expect(find.text('Hủy đơn'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('customer accepts exact quote version', (tester) async {
    final row = {
      ...sample(),
      'state': 'QUOTED',
      'orderId': null,
      'orderStatus': null,
    };
    Json? posted;
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.method == 'POST') {
          posted = objectOf(jsonDecode(r.body));
          return json({});
        }
        return json({
          'items': [row],
          'hasMore': false,
        });
      }),
    );
    addTearDown(api.dispose);
    await render(tester, OrderDetail(api, session(false), row));
    await tapModal(tester, find.text('Chấp nhận báo giá'));
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(posted?['quoteVersion'], 3);
    expect(posted?['price'], 12000);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ready seller order sends pickup OTP and applies cooldown', (
    tester,
  ) async {
    final row = {...sample(), 'orderStatus': 'PAID'};
    final posts = <String>[];
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.method == 'POST') {
          posts.add(r.url.path);
          return json({
            'recipientMasked': 'k***@mail.com',
            'resendAfterSeconds': 60,
          });
        }
        return json({
          'items': [row],
          'hasMore': false,
        });
      }),
    );
    addTearDown(api.dispose);
    await render(tester, OrderDetail(api, session(true), row));
    await tapModal(tester, find.text('Gửi mã nhận hoa'));
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(posts, ['/api/me/preorders/request/pickup-otp']);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Chờ trước khi gửi lại mã'),
          )
          .onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('seller detail updates when staff confirms the load elsewhere', (
    tester,
  ) async {
    var ready = false;
    Json order() => {...sample(), 'orderStatus': 'PAID', 'ready': ready};
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        expect(r.method, 'GET');
        if (r.url.path.endsWith('/kiosks')) {
          return json([
            {'id': 'kiosk', 'status': 'ONLINE'},
          ]);
        }
        return json({
          'items': [order()],
          'hasMore': false,
        });
      }),
    );
    addTearDown(api.dispose);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await render(tester, OrderDetail(api, session(true), order()));
    expect(find.text('Tự nạp hoa'), findsOneWidget);
    expect(find.text('Gửi mã nhận hoa'), findsNothing);

    ready = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Tự nạp hoa'), findsNothing);
    expect(find.text('Gửi mã nhận hoa'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final requiresCode in [false, true]) {
    testWidgets(
      'self fulfillment verifies access without a client bouquet code, requiresCode=$requiresCode',
      (tester) async {
        bool ready = false;
        Json? fulfilled;
        final posts = <String>[];
        Json order() => {...sample(), 'orderStatus': 'PAID', 'ready': ready};
        final slot = {
          'id': 'slot',
          'slotCode': 'S03',
          'kioskId': 'kiosk',
          'zone': 'PREORDER',
          'status': 'RENTED_EMPTY',
          'sensorReady': true,
        };
        final api = ApiClient(
          Uri.parse('https://example.test'),
          transport: MockClient((r) async {
            if (r.method == 'POST') {
              posts.add(r.url.path);
              if (r.url.path.endsWith('/loading-access')) {
                return json({
                  'id': 'access',
                  'requiresCode': requiresCode,
                  'expiresAt': DateTime.now()
                      .add(const Duration(minutes: 5))
                      .toUtc()
                      .toIso8601String(),
                });
              }
              if (r.url.path.endsWith('/confirm')) {
                return json({
                  'status': 'ACCEPTED',
                  'expiresAt': DateTime.now()
                      .add(const Duration(minutes: 5))
                      .toUtc()
                      .toIso8601String(),
                });
              }
              if (r.url.path.endsWith('/fulfill')) {
                fulfilled = objectOf(jsonDecode(r.body));
                ready = true;
              }
              return json({});
            }
            if (r.url.path.endsWith('/kiosks')) {
              return json([
                {'id': 'kiosk', 'status': 'ONLINE'},
              ]);
            }
            if (r.url.path.endsWith('/slots')) {
              return json([
                slot,
                {...slot, 'id': 'bad', 'slotCode': 'S04', 'sensorReady': false},
              ]);
            }
            return json({
              'items': [order()],
              'hasMore': false,
            });
          }),
        );
        addTearDown(api.dispose);
        await render(tester, OrderDetail(api, session(true), order()));
        await tapModal(tester, find.text('Tự nạp hoa'));
        final dropdowns = find.byType(DropdownButtonFormField<String>);
        await tapModal(tester, dropdowns.first);
        expect(find.text('S04'), findsNothing);
        await tapModal(tester, find.text('S03').last);
        expect(find.text('Mã QR trên bó hoa'), findsNothing);
        await tapModal(tester, find.text('Yêu cầu mở ô'));
        if (requiresCode) {
          expect(find.text('Mã OTP 6 số'), findsOneWidget);
          await tester.enterText(find.byType(TextField), '123456');
          await tester.pump();
          await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận mở ô'));
        }
        await tester.pumpAndSettle();
        expect(posts, [
          '/api/me/preorders/request/loading-access',
          if (requiresCode) '/api/me/maintenance-access/access/confirm',
        ]);
        expect(find.text('Gửi mã nhận hoa'), findsNothing);
        await tapModal(tester, find.text('Xác nhận đã nạp hoa'));
        expect(find.text('Xác nhận nạp hoa?'), findsOneWidget);
        await tester.tap(find.text('Xác nhận'));
        await tester.pumpAndSettle();
        expect(fulfilled, {'slotId': 'slot', 'loadingAccessId': 'access'});
        expect(find.text('Hoa đã sẵn sàng tại tủ'), findsOneWidget);
        expect(find.text('Gửi mã nhận hoa'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'seller sees the ordered bouquet and cannot cancel a paid preorder',
    (tester) async {
      final row = {...sample(), 'orderStatus': 'PAID', 'ready': false};
      Json? cancellation;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.method == 'POST') {
            expect(r.url.path, '/api/sellers/shop/preorders/request/cancel');
            cancellation = objectOf(jsonDecode(r.body));
            row.addAll({
              'state': 'CANCELLED',
              'orderStatus': 'DISPENSE_FAILED',
            });
            return json({'result': null});
          }
          if (r.url.path.endsWith('/kiosks')) {
            return json([
              {'id': 'kiosk', 'status': 'ONLINE'},
            ]);
          }
          return json({
            'items': [row],
            'hasMore': false,
          });
        }),
      );
      addTearDown(api.dispose);
      await render(tester, OrderDetail(api, session(true), row));
      expect(find.text('Tự nạp hoa'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PreorderPackingList),
          matching: find.text('${row['productName']}'),
        ),
        findsOneWidget,
      );
      expect(cancellation, isNull);
      expect(find.text('Hủy đơn'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'customer orders page uses customer wording, status chips, accent-free search, and detail chat at 360',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final quoted = {
        ...sample(),
        'id': 'req-quoted',
        'orderCode': 'FB-QUOTED',
        'productName': 'Bó hồng pastel',
        'state': 'QUOTED',
        'orderId': null,
        'orderStatus': null,
        'ready': false,
      };
      final preparing = {
        ...sample(),
        'id': 'req-paid',
        'orderCode': 'FB-PREP',
        'productName': 'Hướng dương rực rỡ',
        'orderStatus': 'PAID',
        'ready': false,
      };
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient(
          (r) async => json({
            'items': [quoted, preparing],
            'hasMore': false,
          }),
        ),
      );
      addTearDown(api.dispose);
      await render(tester, OrdersPage(api, session(false)));

      expect(find.text('Shop đang chuẩn bị'), findsOneWidget);
      expect(find.text('2 đơn'), findsOneWidget);
      expect(find.text('Đã có báo giá'), findsOneWidget);
      // Status text aligns to the right side of the card (matching seller cards)
      expect(
        tester.getTopRight(find.text('Đã có báo giá')).dx,
        greaterThan(300),
      );

      // Filter chip "Cần xử lý (1)" isolates quoted order
      await tester.tap(find.text('Cần xử lý (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Bó hồng pastel'), findsOneWidget);
      expect(find.text('Hướng dương rực rỡ'), findsNothing);

      // Reset to Tất cả and verify accent-free search
      await tester.tap(find.text('Tất cả'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'huong duong');
      await tester.pumpAndSettle();
      expect(find.text('Hướng dương rực rỡ'), findsOneWidget);
      expect(find.text('Bó hồng pastel'), findsNothing);

      // Open detail and verify stepper + Nhắn shop + customer preparing text
      await tester.tap(find.text('Hướng dương rực rỡ'));
      await tester.pumpAndSettle();
      expect(find.text('Shop đang chuẩn bị hoa.'), findsOneWidget);
      expect(find.text('Nhắn shop'), findsOneWidget);
      expect(find.text('Chuẩn bị'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'receipt page shows single app bar and clean summary without zero refunds',
    (tester) async {
      final row = {...sample(), 'trackingToken': 'tok-1'};
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.url.path == '/api/receipts/lookup') {
            return json({
              'orderCode': 'FB261121-2CE559',
              'status': 'COMPLETED',
              'createdAt': '2026-11-21T04:11:00Z',
              'total': 10000,
              'items': [
                {
                  'name': 'Hoa dat rieng: Bó hoa tươi - Only rose 18',
                  'quantity': 1,
                  'unitPrice': 10000,
                  'total': 10000,
                },
              ],
              'refunds': {'pendingAmount': 0, 'paidAmount': 0},
            });
          }
          return json({
            'items': [row],
            'hasMore': false,
          });
        }),
      );
      addTearDown(api.dispose);
      await render(tester, OrderDetail(api, session(false), row));
      await tapModal(tester, find.text('Biên nhận và hỗ trợ'));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Biên nhận và hỗ trợ'), findsOneWidget);
      expect(
        find.text('Hoa đặt riêng: Bó hoa tươi - Only rose 18'),
        findsOneWidget,
      );
      expect(find.text('Chờ hoàn tiền'), findsNothing);
      expect(find.text('Đã hoàn tiền'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
