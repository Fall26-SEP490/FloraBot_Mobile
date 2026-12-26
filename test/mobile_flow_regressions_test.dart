import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';
import 'package:florabot_mobile/features/tasks.dart';
import 'package:florabot_mobile/features/preorder_quote.dart';
import 'package:florabot_mobile/features/seller_operations.dart';
import 'package:florabot_mobile/ui/common.dart';

http.Response json(Object value) => http.Response(
  jsonEncode(value),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
final technician = Session.fromJson({
  'id': 'tech',
  'name': 'Kỹ thuật',
  'role': 'TECHNICIAN',
});
Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets(
    'seller opens overdue retrievals with one title and back button',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final seller = Session.fromJson({
        'id': 'owner',
        'name': 'Chủ shop',
        'role': 'SELLER',
        'sellerId': 'shop',
      });
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          expect(request.url.path, '/api/sellers/shop/preorder-retrievals');
          return json({'items': []});
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: SellerOperationGrid(api: api, user: seller),
          ),
        ),
      );
      final entry = find.text('Thu hồi hoa quá hạn');
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('Thu hồi hoa quá hạn'), findsOneWidget);
      expect(
        find.text('Không có đơn cần thu hồi hoặc giao tại shop.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(SellerOperationGrid), findsOneWidget);
    },
  );

  for (final action in ['LOAD', 'REMOVE', 'REPLACE']) {
    testWidgets('staff sees only the flowers assigned for $action', (
      tester,
    ) async {
      final staff = Session.fromJson({
        'id': 'staff',
        'name': 'Nhân viên',
        'role': 'SELLER_STAFF',
        'sellerId': 'shop',
      });
      final hasCurrent = action != 'LOAD';
      final hasTarget = action != 'REMOVE';
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          switch (request.url.path) {
            case '/api/staff/tasks/task':
              return json({'status': 'ASSIGNED', 'history': []});
            case '/api/staff/tasks/task/inventory-maintenance':
              return json({
                'action': action,
                'slotCode': 'S01',
                if (hasCurrent) ...{
                  'expectedBouquetId': 'bouquet',
                  'currentFlowerName': 'Hồng đỏ',
                  'currentFlowerPhoto': 'https://example.test/current.jpg',
                },
                if (hasTarget) ...{
                  'productId': 'design',
                  'targetFlowerName': 'Tulip vàng',
                  'targetFlowerPhoto': 'https://example.test/target.jpg',
                },
              });
            default:
              throw StateError('Unexpected request: ${request.url.path}');
          }
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        host(
          TaskDetailPage(api, staff, {
            'id': 'task',
            'kind': 'DELIVERY',
            'kioskName': 'Kiosk 17',
            'status': 'ASSIGNED',
          }),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thao tác ô S01'), findsOneWidget);
      expect(
        find.text('Bó hoa cần lấy ra'),
        hasCurrent ? findsOneWidget : findsNothing,
      );
      expect(find.text('Hồng đỏ'), hasCurrent ? findsOneWidget : findsNothing);
      expect(
        find.text('Mẫu hoa cần nạp'),
        hasTarget ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Tulip vàng'),
        hasTarget ? findsOneWidget : findsNothing,
      );
      final imageUrls = tester
          .widgetList<Image>(find.byType(Image))
          .map((image) => (image.image as NetworkImage).url);
      expect(imageUrls, [
        if (hasCurrent) 'https://example.test/current.jpg',
        if (hasTarget) 'https://example.test/target.jpg',
      ]);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('staff sees fixed assigned preorder and slot without selectors', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final staff = Session.fromJson({
      'id': 'staff',
      'name': 'Nhân viên',
      'role': 'SELLER_STAFF',
      'sellerId': 'shop',
    });
    final posts = <String, Json>{};
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((request) async {
        if (request.method == 'POST') {
          posts[request.url.path] = objectOf(jsonDecode(request.body));
          if (request.url.path.endsWith('/loading-access')) {
            return json({
              'id': 'access-1',
              'requiresCode': false,
              'expiresAt': DateTime.now()
                  .add(const Duration(minutes: 5))
                  .toUtc()
                  .toIso8601String(),
            });
          }
          return json({'requestId': 'req-1', 'bouquetId': 'b-1'});
        }
        switch (request.url.path) {
          case '/api/staff/tasks/task':
            return json({
              'status': 'IN_PROGRESS',
              'kioskStatus': 'ONLINE',
              'history': [],
            });
          case '/api/staff/tasks/task/inventory-maintenance':
            return http.Response('{}', 404);
          case '/api/staff/tasks/task/preorders':
            return json({
              'preorders': [
                {
                  'requestId': 'req-1',
                  'orderCode': 'ORD-01',
                  'productName': 'Bó hồng đỏ',
                  'pickupAt': '2026-12-08T08:00:00Z',
                  'accessories': [
                    {'name': 'Nơ lụa', 'quantity': 2},
                  ],
                },
              ],
              'slots': [
                {'id': 'slot-p02', 'slotCode': 'P02', 'zone': 'PREORDER'},
              ],
            });
          case '/api/staff/tasks/task/stock':
            return json({'products': [], 'slots': [], 'actions': []});
          default:
            throw StateError('Unexpected request: ${request.url.path}');
        }
      }),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      host(
        TaskDetailPage(api, staff, {
          'id': 'task',
          'kind': 'DELIVERY',
          'kioskName': 'Kiosk 17',
          'status': 'IN_PROGRESS',
        }),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nạp hoa cho đơn đặt trước'), findsOneWidget);
    expect(
      find.textContaining('Nạp đúng đơn và ô chủ shop đã giao'),
      findsNothing,
    );
    final bouquetName = find.text('Bó hồng đỏ');
    expect(tester.widget<Text>(bouquetName).style?.fontWeight, FontWeight.w700);
    expect(
      find.textContaining(
        'Phụ kiện kèm theo: Nơ lụa ×2\nMã đơn: ORD-01\nÔ đặt trước: P02',
      ),
      findsOneWidget,
    );
    expect(find.text('Nạp hoa bán tại tủ'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Xác nhận đã nạp vào ô P02'), findsNothing);

    await tester.tap(find.text('Mở ô P02 để nạp hoa'));
    await tester.pumpAndSettle();
    expect(posts['/api/staff/tasks/task/preorders/req-1/loading-access'], {
      'slotId': 'slot-p02',
    });
    expect(find.text('Mở ô P02 để nạp hoa'), findsNothing);

    await tester.tap(find.text('Xác nhận đã nạp vào ô P02'));
    await tester.pumpAndSettle();
    expect(posts['/api/staff/tasks/task/preorders/req-1/fulfill'], {
      'slotId': 'slot-p02',
      'loadingAccessId': 'access-1',
    });
    await tester.pumpWidget(const SizedBox());
  });

  test('quote follows backend price and pickup boundaries', () {
    final now = DateTime.utc(2026, 11, 27, 8);
    for (final amount in ['abc', '0', '999', '100000001']) {
      expect(quotePriceError(amount), isNotNull);
    }
    for (final amount in ['1000', '100000000']) {
      expect(quotePriceError(amount), isNull);
    }
    expect(quotePickupError(null, now: now), isNotNull);
    expect(
      quotePickupError(now.add(const Duration(minutes: 59)), now: now),
      isNotNull,
    );
    expect(
      quotePickupError(now.add(const Duration(hours: 1)), now: now),
      isNull,
    );
    expect(
      quotePickupError(now.add(const Duration(days: 30)), now: now),
      isNull,
    );
    expect(
      quotePickupError(now.add(const Duration(days: 30, seconds: 1)), now: now),
      isNotNull,
    );
  });

  for (final kind in ['KIOSK_REMOVAL', 'INCIDENT']) {
    testWidgets('$kind submits to its own backend workflow', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var hasPhoto = false;
      String? postedPath;
      Json? posted;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          if (request.method == 'POST') {
            postedPath = request.url.path;
            posted = objectOf(jsonDecode(request.body));
            return json({'version': 8});
          }
          if (request.url.path.endsWith('/repair-readiness')) {
            return json({'code': null, 'pendingCommandIds': []});
          }
          if (request.url.path.endsWith('/evidence')) {
            expect(request.url.queryParameters['page'], '1');
            return json({
              'items': [
                if (hasPhoto) {'id': 'photo'},
              ],
            });
          }
          expect(request.url.path, '/api/staff/tasks/task');
          return json({
            'version': 7,
            'status': 'IN_PROGRESS',
            'history': [],
            'kioskStatus': 'ONLINE',
            if (kind == 'INCIDENT') 'slotCode': 'S01',
          });
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        host(
          TaskDetailPage(api, technician, {
            'id': 'task',
            'kind': kind,
            'kioskName': 'Kiosk 12',
            'version': 1,
            'status': 'IN_PROGRESS',
            'instructions': 'Kiểm tra tại tủ',
          }),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Lấy OTP sửa ô'),
        kind == 'INCIDENT' ? findsOneWidget : findsNothing,
      );
      await tester.ensureVisible(find.text('Gửi báo cáo để duyệt'));
      if (kind == 'INCIDENT') {
        await tester.tap(find.text('Gửi báo cáo để duyệt'));
        await tester.pumpAndSettle();
        expect(
          find.text('Thêm ảnh minh chứng trước khi gửi báo cáo.'),
          findsOneWidget,
        );
        expect(postedPath, isNull);
        hasPhoto = true;
      }
      await tester.tap(find.text('Gửi báo cáo để duyệt'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.byType(TextFormField),
        'Đã kiểm tra và hoàn tất công việc',
      );
      final submit = find.widgetWithText(
        FilledButton,
        kind == 'INCIDENT' ? 'Xác nhận' : 'Gửi báo cáo',
      );
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        postedPath,
        '/api/staff/tasks/task/${kind == 'INCIDENT' ? 'resolve-incident' : 'transition'}',
      );
      expect(posted?['version'], 7);
      if (kind == 'KIOSK_REMOVAL') expect(posted?['status'], 'SUBMITTED');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('task search and kiosk selection include later API pages', (
    tester,
  ) async {
    final pages = <String>[];
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((request) async {
        final page = request.url.queryParameters['page'];
        pages.add(page!);
        return json({
          'hasMore': page == '1',
          'items': page == '1'
              ? [
                  for (var i = 0; i < 25; i++)
                    {
                      'id': 'task-$i',
                      'kioskId': '12',
                      'kioskName': 'Kiosk HCM 12',
                      'kind': 'INCIDENT',
                      'status': 'ASSIGNED',
                      'instructions': 'Kiểm tra khóa',
                    },
                ]
              : [
                  {
                    'id': 'last',
                    'kioskId': '14',
                    'kioskName': 'Kiosk HCM 14',
                    'kind': 'KIOSK_REMOVAL',
                    'status': 'IN_PROGRESS',
                    'instructions': 'Công việc cuối cùng',
                  },
                ],
        });
      }),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(host(TasksPage(api, technician)));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2']);
    expect(find.byType(RecordCard), findsNWidgets(10));
    await tester.enterText(find.byType(TextField), 'cong viec cuoi');
    await tester.pumpAndSettle();
    expect(find.byType(RecordCard), findsOneWidget);
    expect(find.textContaining('Tháo dỡ kiosk'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kiosk HCM 14').last);
    await tester.pumpAndSettle();
    expect(find.byType(RecordCard), findsOneWidget);
    expect(pages, ['1', '2']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'slow background refresh is single flight and keeps draft on failure',
    (tester) async {
      final key = GlobalKey<ResourceViewState>();
      final slow = Completer<String>();
      var reads = 0;
      await tester.pumpWidget(
        host(
          ResourceView(
            key: key,
            load: () {
              reads++;
              return reads == 1 ? Future.value('ready') : slow.future;
            },
            builder: (_, data, _) =>
                Column(children: [Text('$data'), const TextField()]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Giữ nội dung đang nhập');
      final first = key.currentState!.reload(background: true);
      final second = key.currentState!.reload(background: true);
      await tester.pump(const Duration(seconds: 8));
      expect(reads, 2);
      expect(find.text('ready'), findsOneWidget);
      expect(find.text('Giữ nội dung đang nhập'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      slow.completeError(const ApiError(503, 'Tạm mất kết nối'));
      await Future.wait([first, second]);
      await tester.pumpAndSettle();
      expect(find.text('ready'), findsOneWidget);
      expect(find.text('Giữ nội dung đang nhập'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('initial read cannot overlap a refresh', (tester) async {
    final key = GlobalKey<ResourceViewState>();
    final slow = Completer<String>();
    var reads = 0;
    await tester.pumpWidget(
      host(
        ResourceView(
          key: key,
          load: () {
            reads++;
            return slow.future;
          },
          builder: (_, data, _) => Text('$data'),
        ),
      ),
    );
    final refresh = key.currentState!.reload(background: true);
    slow.complete('loaded');
    await refresh;
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('loaded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
