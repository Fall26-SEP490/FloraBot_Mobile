import 'dart:convert';

import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';
import 'package:florabot_mobile/features/kiosk_application.dart';
import 'package:florabot_mobile/ui/location_picker.dart';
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

http.Response setup(http.Request request, {int price = 20000}) {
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
  for (final status in ['CANCELLED', 'REFUNDED']) {
    testWidgets('seller new rental hides previous $status application', (
      tester,
    ) async {
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.url.path.endsWith('/current')) {
            return json({
              ...awaiting,
              'status': status,
              'paymentStatus': status,
            });
          }
          if (r.url.path.endsWith('/kiosk-rentals')) {
            return json({
              'types': [],
              'requests': [],
              'units': [],
              'configured': true,
            });
          }
          return setup(r);
        }),
      );
      await host(tester, api);
      expect(find.text('Hồ sơ gần nhất'), findsNothing);
      expect(find.text('Đã hoàn tiền'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('only the matching booking can expire checkout', (tester) async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((request) async {
        if (request.url.path.endsWith('/current')) return json(awaiting);
        if (request.url.path == '/api/kiosk-rentals') {
          return json({
            'requests': [
              {
                'applicationId': 'previous-application',
                'deadline': '2099-01-01T00:00:00Z',
              },
              {'applicationId': 'app', 'deadline': '2000-12-10T00:00:00Z'},
            ],
          });
        }
        return setup(request);
      }),
    );
    await host(tester, api);
    expect(find.text('Hạn thanh toán'), findsOneWidget);
    expect(find.text('10/12/2000 07:00 (giờ Việt Nam)'), findsOneWidget);
    expect(find.textContaining('Đã hết thời gian giữ tủ'), findsOneWidget);
    final pay = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Thanh toán phí thuê'),
    );
    expect(pay.onPressed, isNull);
    expect(find.text('Kiểm tra thanh toán'), findsOneWidget);
  });

  testWidgets(
    'the suggested installation address is submitted with a normalized phone',
    (tester) async {
      Json? submitted;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          if (request.url.path.endsWith('/current')) return json({}, 404);
          if (request.url.path == '/api/kiosk-rentals') {
            if (request.method == 'POST') {
              submitted = objectOf(jsonDecode(request.body));
              return json({'id': 'request'});
            }
            return json({
              'configured': true,
              'units': [],
              'requests': [],
              'types': [
                {
                  'id': 'type',
                  'name': 'Tủ 6 ô',
                  'slots': 6,
                  'fee': 80000,
                  'available': 1,
                },
              ],
            });
          }
          return setup(request);
        }),
      );
      await host(tester, api);
      await tester.tap(find.text('Tủ 6 ô · 6 ô'));
      await tester.pumpAndSettle();
      expect(find.text('Cách chia ô'), findsNothing);
      expect(
        find.textContaining('Mặc định 3 ô bán tại chỗ · 3 ô đặt trước'),
        findsOneWidget,
      );
      final phone = find.widgetWithText(TextFormField, 'Số điện thoại');
      await tester.enterText(phone, '+84901234567');
      final mapButton = find.text('Chọn trên bản đồ');
      await tester.ensureVisible(mapButton);
      await tester.tap(mapButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(KioskLocationPicker), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pop<KioskLocation>((
        point: (latitude: 10.78, longitude: 106.69),
        address: '12 Nguyễn Huệ, Hồ Chí Minh',
      ));
      await tester.pumpAndSettle();
      expect(find.text('12 Nguyễn Huệ, Hồ Chí Minh'), findsOneWidget);
      final submit = find.text('Xem hợp đồng và nộp hồ sơ');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Hợp đồng thuê kiosk'), findsOneWidget);
      await tester.tap(find.text('Không đồng ý'));
      await tester.pumpAndSettle();
      expect(submitted, isNull);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đồng ý và nộp hồ sơ'));
      await tester.pumpAndSettle();
      expect(submitted?['contractAccepted'], isTrue);
      expect(submitted?['contractVersion'], 'kiosk-lease-v1');
      expect(submitted?['fee'], 80000);
      expect(submitted?['slots'], 6);
      expect(submitted?['typeName'], 'Tủ 6 ô');
      expect(submitted?['address'], '12 Nguyễn Huệ, Hồ Chí Minh');
      expect(submitted?['phone'], '0901234567');
      expect(submitted?['lat'], 10.78);
      expect(submitted?['lng'], 106.69);
      expect(submitted?['region'], 'HCM');
      expect(submitted?['walk'], 3);
    },
  );

  testWidgets('configured availability replaces the old rental form', (
    tester,
  ) async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((request) async {
        if (request.url.path.endsWith('/current')) return json({}, 404);
        if (request.url.path == '/api/kiosk-rentals') {
          return json({'configured': false, 'units': [], 'requests': []});
        }
        return setup(request);
      }),
    );
    await host(tester, api);
    expect(find.text('Tạm ngừng nhận hồ sơ mới.'), findsOneWidget);
    expect(find.text('K-01 · Tủ Nguyễn Trãi'), findsNothing);
  });

  testWidgets('regional rental shows only stock in selected area', (
    tester,
  ) async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.url.path.endsWith('/current')) return json({}, 404);
        if (r.url.path.endsWith('/kiosk-rentals')) {
          return json({
            'configured': true,
            'regional': true,
            'areas': [
              {
                'id': 'q1',
                'name': 'Quận 1',
                'stock': {'t': 3},
              },
              {'id': 'q9', 'name': 'Quận 9', 'stock': {}},
            ],
            'types': [
              {
                'id': 't',
                'name': 'Standard',
                'slots': 4,
                'fee': 50000,
                'enabled': true,
                'available': 15,
              },
            ],
            'units': [],
            'requests': [],
          });
        }
        return setup(r);
      }),
    );
    await host(tester, api);
    expect(find.textContaining('Standard'), findsNothing);
    for (final area in ['Quận 1', 'Quận 9']) {
      final picker = find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text(area).last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          area == 'Quận 1' ? 'Quận 1 còn 3 tủ' : 'Khu vực này đã hết tủ',
        ),
        findsOneWidget,
      );
    }
    expect(find.textContaining('Còn 3 tủ'), findsNothing);
  });
  testWidgets('out of stock type is labelled', (tester) async {
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.url.path.endsWith('/current')) return json({}, 404);
        if (r.url.path.endsWith('/kiosk-rentals')) {
          return json({
            'configured': true,
            'types': [
              {
                'id': 't',
                'enabled': true,
                'name': 'Standard',
                'slots': 4,
                'fee': 50000,
                'available': 0,
              },
            ],
            'units': [],
            'requests': [],
          });
        }
        return setup(r);
      }),
    );
    await host(tester, api);
    expect(find.textContaining('Hết hàng'), findsWidgets);
  });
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

  testWidgets('unpaid cancellation sends only a reason', (tester) async {
    Json? cancelledBody;
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.url.path.endsWith('/current')) {
          return json(
            cancelledBody == null
                ? awaiting
                : {
                    ...awaiting,
                    'status': 'CANCELLED',
                    'canVoluntaryCancel': false,
                  },
          );
        }
        if (r.url.path.endsWith('/cancel')) {
          cancelledBody = jsonDecode(r.body) as Json;
          return json({
            ...awaiting,
            'status': 'CANCELLED',
            'canVoluntaryCancel': false,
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
    expect(find.text('K-01 · Tủ Nguyễn Trãi'), findsOneWidget);
    expect(find.text('Gửi hồ sơ thuê kiosk'), findsOneWidget);
    expect(find.text('Hủy hồ sơ'), findsNothing);
  });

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
        expect(r.url.path, isNot(endsWith('/bank')));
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

  testWidgets('paid seller cancellation sends only the reason', (tester) async {
    Json? sent;
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.url.path.endsWith('/cancel')) {
          sent = jsonDecode(r.body) as Json;
          return json({
            ...awaiting,
            'status': 'REFUND_PENDING',
            'canVoluntaryCancel': false,
          });
        }
        if (r.url.path.endsWith('/current')) {
          return json({...awaiting, 'status': 'PAID_REVIEW'});
        }
        return setup(r);
      }),
    );
    await host(tester, api);
    await tester.tap(find.text('Hủy hồ sơ'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Không còn nhu cầu');
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(sent, {'reason': 'Không còn nhu cầu'});
    expect(find.text('Mở hồ sơ cá nhân'), findsOneWidget);
  });

  testWidgets('pending refund opens and saves the personal profile', (
    tester,
  ) async {
    Json? sent;
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        if (r.url.path.endsWith('/current')) {
          return json({
            ...awaiting,
            'status': 'REFUND_PENDING',
            'canVoluntaryCancel': false,
          });
        }
        if (r.url.path == '/api/account/profile') {
          if (r.method == 'PUT') sent = jsonDecode(r.body) as Json;
          return json({
            'fullName': 'Nguyễn Văn A',
            'phone': '0901234567',
            'address': 'Hà Nội',
            if (sent != null)
              'bank': {
                'bankName': 'Ngoại thương Việt Nam',
                'accountHolder': 'NGUYEN VAN A',
                'accountLast4': '6789',
                'accountNumber': '0123456789',
              },
          });
        }
        expect(r.method, 'GET');
        return setup(r);
      }),
    );
    await host(tester, api);
    await tester.tap(find.text('Mở hồ sơ cá nhân'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cập nhật thông tin'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextFormField, 'Tên ngân hàng'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Tìm theo tên hoặc mã ngân hàng'),
      'vcb',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ngoại thương Việt Nam'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Tên chủ tài khoản'),
      'NGUYEN VAN A',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Số tài khoản ngân hàng'),
      '0123456789',
    );
    await tester.tap(find.text('Lưu thông tin'));
    await tester.pumpAndSettle();
    expect(sent, {
      'fullName': 'Nguyễn Văn A',
      'phone': '0901234567',
      'address': 'Hà Nội',
      'bank': {
        'bankName': 'Ngoại thương Việt Nam',
        'accountHolder': 'NGUYEN VAN A',
        'accountNumber': '0123456789',
      },
    });
    expect(find.textContaining('••••6789'), findsOneWidget);
    expect(find.textContaining('0123456789'), findsNothing);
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
