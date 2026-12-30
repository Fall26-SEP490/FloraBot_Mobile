import 'dart:convert';
import 'dart:typed_data';
import 'package:florabot_mobile/features/kiosk_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';
import 'package:florabot_mobile/core/slot_labels.dart';
import 'package:florabot_mobile/features/inventory.dart';
import 'package:florabot_mobile/features/inventory_history.dart';

void main() {
  final seller = Session.fromJson({
    'id': 'owner',
    'name': 'Shop',
    'role': 'SELLER',
    'sellerId': 'shop',
  });
  final kiosk = <String, dynamic>{
    'id': 'kiosk',
    'name': 'Kiosk Hà Nội',
    'code': 'K-HN-01',
    'address': 'Hòa Lạc, Hà Nội',
    'status': 'OFFLINE',
    'canEditLocation': false,
  };
  final slot = <String, dynamic>{
    'id': 'slot',
    'slotCode': 'S01',
    'zone': 'WALK_IN',
    'status': 'RENTED_EMPTY',
    'sensorEnabled': true,
    'sensorReady': true,
  };
  ApiClient client({
    Json? overrideSlot,
    List<Json> requests = const [],
    String kioskStatus = 'OFFLINE',
    ValueChanged<Json>? onCommand,
    bool simulateLoadSession = false,
    Json? activeLoad,
    Json Function(Json)? onCheck,
    String? openError,
    String? layoutReason,
    ValueChanged<http.Request>? onRequest,
    List<Json> people = const [],
    ValueChanged<Json>? onTask,
    ValueChanged<Json>? onCancelTask,
  }) {
    return ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        onRequest?.call(r);
        dynamic body = [];
        if (r.url.path.endsWith('/kiosks')) {
          body = [
            {...kiosk, 'status': kioskStatus},
          ];
        }
        if (r.url.path.endsWith('/maintenance-open') && r.method == 'POST') {
          final command = objectOf(jsonDecode(r.body));
          onCommand?.call(command);
          if (openError != null) {
            return http.Response(
              jsonEncode({'detail': openError}),
              409,
              headers: {
                'content-type': 'application/problem+json; charset=utf-8',
              },
            );
          }
          if (simulateLoadSession && command['action'] == 'LOAD') {
            activeLoad = {
              'id': command['sessionId'],
              'stage': 'AwaitLoading',
              'action': 'LOAD',
              'availableActions': ['check', 'report-issue'],
            };
            body = activeLoad;
          }
        }
        if (r.url.path.endsWith('/slots')) {
          body = [
            {
              ...(overrideSlot ?? slot),
              if (simulateLoadSession && activeLoad?['stage'] == 'AwaitLoading')
                'status': 'LOCKED',
            },
          ];
        }
        if (r.url.path.endsWith('/staff')) body = people;
        if (r.url.path.endsWith('/inventory-tasks') && r.method == 'POST') {
          onTask?.call(objectOf(jsonDecode(r.body)));
        }
        if (r.url.path.startsWith('/api/sellers/shop/staff-tasks/') &&
            r.url.path.endsWith('/transition') &&
            r.method == 'POST') {
          onCancelTask?.call(objectOf(jsonDecode(r.body)));
        }
        if (r.url.path.endsWith('/products')) {
          body = [
            {
              'id': 'flower-id',
              'name': 'Hoa hồng',
              'status': 'ACTIVE',
              'quantity': 10,
            },
          ];
        }
        if (r.url.path.endsWith('/layout-requests')) body = requests;
        if (r.url.path.endsWith('/slot-layout')) {
          body = {
            'revision': 'initial',
            'slots': [
              {
                ...slot,
                'code': 'A01',
                'zone': 'WALK_IN',
                'reason': ?layoutReason,
              },
            ],
            'blocked': requests.isEmpty ? null : 'Đang có yêu cầu chờ duyệt.',
          };
        }
        if (r.url.path.endsWith('/inventory-history')) {
          body = {
            'items': [
              {
                'movementType': 'STOCK_IN',
                'slotCode': 'S01',
                'actorName': 'An',
                'createdAt': '2026-11-23T01:00:00Z',
              },
            ],
            'hasMore': r.url.queryParameters['page'] == '1',
          };
        }
        if (r.url.path.endsWith('/active') ||
            r.url.path.endsWith('/${activeLoad?['id']}')) {
          if (activeLoad == null ||
              (r.url.path.endsWith('/active') &&
                  activeLoad?['stage'] == 'Completed')) {
            return http.Response('', 204);
          }
          body = activeLoad;
        }
        if (r.url.path.endsWith('/${activeLoad?['id']}/check')) {
          activeLoad = onCheck?.call(activeLoad!) ?? activeLoad;
          body = activeLoad;
        }
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  Future<void> render(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> startLoad(WidgetTester tester) async {
    final picker = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Hoa hồng').last);
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Mở ô nạp hoa');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
  }

  const verifying = 'Đang xác minh cảm biến trong lần nạp đầu';
  const verified = 'Đã nạp hoa và tự xác minh cảm biến.';
  for (final enabled in [false, true]) {
    testWidgets(
      'first load verifies sensors only after slot refresh (enabled=$enabled)',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final emptySlot = {
          ...slot,
          'sensorEnabled': enabled,
          'sensorReady': false,
        };
        final commands = <Json>[];
        final writes = <String>[];
        var checks = 0;
        final api = client(
          overrideSlot: emptySlot,
          kioskStatus: 'ONLINE',
          onCommand: commands.add,
          onRequest: (request) {
            if (request.method != 'GET') writes.add(request.url.path);
          },
          simulateLoadSession: true,
          onCheck: (session) {
            if (++checks == 1) return session;
            emptySlot.addAll({
              'status': 'STOCKED',
              'bouquetId': 'new-bouquet',
              'sensorEnabled': true,
              'sensorReady': true,
            });
            return {...session, 'stage': 'Completed', 'availableActions': []};
          },
        );
        addTearDown(api.dispose);
        await render(tester, SlotDetail(api, seller, kiosk, emptySlot));
        expect(find.byType(Checkbox), findsNothing);
        await startLoad(tester);
        final command = commands.single;
        expect(command['operation'], 'START');
        expect(command['action'], 'LOAD');
        expect(command['productId'], 'flower-id');
        expect(command['expectedBouquetId'], isNull);
        expect(command.containsKey('reason'), isFalse);
        expect(find.textContaining('Chờ cửa mở thực tế'), findsOneWidget);
        expect(find.text('Thử mở lại ô'), findsNothing);
        expect(find.text(verifying), findsOneWidget);
        expect(find.text(verified), findsNothing);
        expect(find.text('Mở ô nạp hoa'), findsNothing);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        final path =
            '/api/me/kiosks/kiosk/slots/slot/maintenance-sessions/${command['sessionId']}/check';
        expect(writes, ['/api/me/maintenance-open', path, path]);
        expect(find.text(verifying), findsNothing);
        expect(find.text(verified), findsOneWidget);
        expect(find.text('Đã sẵn sàng'), findsOneWidget);
        expect(find.text('Thu hồi hoặc thay hoa'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'resumes unverified LOAD and never claims verification from Completed alone',
    (tester) async {
      final pending = {...slot, 'sensorEnabled': false, 'sensorReady': false};
      final api = client(
        overrideSlot: pending,
        kioskStatus: 'ONLINE',
        activeLoad: {
          'id': 'existing',
          'action': 'LOAD',
          'stage': 'AwaitLoading',
          'availableActions': ['check'],
        },
        onCheck: (session) {
          pending.addAll({
            'status': 'STOCKED',
            'bouquetId': 'new-bouquet',
            'sensorEnabled': true,
          });
          return {...session, 'stage': 'Completed', 'availableActions': []};
        },
      );
      addTearDown(api.dispose);
      await render(tester, SlotDetail(api, seller, kiosk, pending));
      expect(find.text(verified), findsNothing);
      expect(find.text('Mở ô nạp hoa'), findsNothing);
      expect(find.text('Chưa sẵn sàng'), findsOneWidget);
      final button = find.widgetWithText(FilledButton, 'Bắt đầu thu hồi hoa');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(find.text('Giao nhân viên'));
      await tester.pumpAndSettle();
      expect(find.text('Giao việc cho nhân viên'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a telemetry conflict displays the problem detail and allows retry',
    (tester) async {
      final pending = {...slot, 'sensorEnabled': false, 'sensorReady': false};
      const detail = 'Ô chưa báo trống hoặc cửa chưa đóng.';
      final api = client(
        overrideSlot: pending,
        kioskStatus: 'ONLINE',
        openError: detail,
      );
      addTearDown(api.dispose);
      await render(tester, SlotDetail(api, seller, kiosk, pending));
      await startLoad(tester);
      expect(find.text(detail), findsOneWidget);
      expect(find.text(verifying), findsNothing);
      expect(find.text(verified), findsNothing);
      expect(find.text('Mở ô nạp hoa'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('first LOAD can be assigned before sensors are ready', (
    tester,
  ) async {
    final pending = {...slot, 'sensorEnabled': false, 'sensorReady': false};
    Json? task;
    final api = client(
      overrideSlot: pending,
      kioskStatus: 'ONLINE',
      people: [
        {'id': 'staff', 'name': 'Nhân viên An'},
      ],
      onTask: (value) => task = value,
    );
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, pending));
    await tester.tap(find.text('Giao nhân viên'));
    await tester.pumpAndSettle();
    for (final (index, selection) in ['Nhân viên An', 'Hoa hồng'].indexed) {
      final field = find.byType(DropdownButtonFormField<String>).at(index);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(selection).last);
      await tester.pumpAndSettle();
    }
    final submit = find.widgetWithText(FilledButton, 'Giao việc');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(task?['action'], 'LOAD');
    expect(task?['assigneeId'], 'staff');
    expect(task?['productId'], 'flower-id');
    expect(task?['slotId'], 'slot');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('unverified inspection keeps only permitted actions', (
    tester,
  ) async {
    final pending = {
      ...slot,
      'status': 'LOCKED',
      'sensorEnabled': false,
      'sensorReady': false,
    };
    final writes = <String>[];
    final api = client(
      overrideSlot: pending,
      kioskStatus: 'ONLINE',
      activeLoad: {
        'id': 'load-1',
        'action': 'LOAD',
        'stage': 'NeedsInspection',
        'inspectionReason': 'DoorNotClosed',
        'availableActions': ['check', 'open-for-check', 'report-issue'],
      },
      onRequest: (r) {
        if (r.method != 'GET') writes.add(r.url.path);
      },
    );
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, pending));
    expect(find.text('Ghi nhận lỗi phiên'), findsOneWidget);
    expect(find.text('Mở ô kiểm tra'), findsOneWidget);
    expect(find.textContaining('DoorNotClosed'), findsOneWidget);
    expect(find.text('Mở ô nạp hoa'), findsNothing);
    expect(find.text('Thử mở lại ô'), findsNothing);
    expect(find.text(verifying), findsNothing);
    expect(writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  final retrySession = <String, dynamic>{
    'id': 'load-1',
    'action': 'LOAD',
    'stage': 'AwaitLoading',
    'substate': 'Initial',
    'currentCmdId': 'cmd-1',
    'retryAfterSeconds': null,
    'availableActions': ['check', 'report-issue'],
  };

  Future<void> confirmRetry(
    WidgetTester tester, {
    VoidCallback? beforeConfirm,
  }) async {
    final retry = find.text('Thử mở lại ô');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextFormField), 'Cửa chưa mở');
    beforeConfirm?.call();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'manual retry reuses the active session and sends a separate request ID',
    (tester) async {
      final locked = {...slot, 'status': 'LOCKED', 'manualRetryEnabled': true};
      final commands = <Json>[];
      final api = client(
        overrideSlot: locked,
        kioskStatus: 'ONLINE',
        onCommand: commands.add,
        activeLoad: retrySession,
      );
      addTearDown(api.dispose);
      await render(tester, SlotDetail(api, seller, kiosk, locked));
      expect(commands, isEmpty);
      await confirmRetry(tester);
      expect(commands.single['operation'], 'RETRY');
      expect(commands.single['sessionId'], 'load-1');
      expect(commands.single['requestId'], isNotEmpty);
      expect(find.text('Thử mở lại ô'), findsNothing);
      expect(find.text(verifying), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'retry requires current server permission, waiting command and elapsed cooldown',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final locked = {...slot, 'status': 'LOCKED', 'manualRetryEnabled': false};
      final current = {
        ...retrySession,
        'action': 'REMOVE',
        'stage': 'AwaitRemoval',
      };
      final commands = <Json>[];
      final api = client(
        overrideSlot: locked,
        kioskStatus: 'ONLINE',
        activeLoad: current,
        onCommand: commands.add,
      );
      addTearDown(api.dispose);
      await render(tester, SlotDetail(api, seller, kiosk, locked));
      final retry = find.text('Thử mở lại ô');
      expect(retry, findsNothing);
      Future<void> refresh() async {
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      }

      locked['manualRetryEnabled'] = true;
      current['retryAfterSeconds'] = 1;
      await refresh();
      expect(retry, findsNothing);
      current['retryAfterSeconds'] = 0;
      await refresh();
      expect(retry, findsOneWidget);
      current['currentCmdId'] = null;
      await refresh();
      expect(retry, findsNothing);
      current['currentCmdId'] = 'new-command';
      locked['doorState'] = 'OPEN';
      await refresh();
      expect(retry, findsNothing);
      locked.remove('doorState');
      current['substate'] = 'DoorOpened';
      await refresh();
      expect(retry, findsNothing);
      expect(commands, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('retry suppressed when the door opens during confirmation', (
    tester,
  ) async {
    final locked = {...slot, 'status': 'LOCKED', 'manualRetryEnabled': true};
    final commands = <Json>[];
    final api = client(
      overrideSlot: locked,
      kioskStatus: 'ONLINE',
      activeLoad: retrySession,
      onCommand: commands.add,
    );
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, locked));
    await confirmRetry(
      tester,
      beforeConfirm: () => locked['doorState'] = 'OPEN',
    );
    expect(commands, isEmpty);
    expect(find.text('Thử mở lại ô'), findsNothing);
    expect(find.text('Kiểm tra tiến độ'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('retry conflict keeps the session and shows the server detail', (
    tester,
  ) async {
    final locked = {...slot, 'status': 'LOCKED', 'manualRetryEnabled': true};
    final commands = <Json>[];
    const conflict = 'Tủ vừa ghi nhận cửa đã mở.';
    final api = client(
      overrideSlot: locked,
      kioskStatus: 'ONLINE',
      activeLoad: retrySession,
      openError: conflict,
      onCommand: (command) {
        commands.add(command);
        locked['manualRetryEnabled'] = false;
      },
    );
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, locked));
    await confirmRetry(tester);
    expect(commands.single['operation'], 'RETRY');
    expect(find.text(conflict), findsOneWidget);
    expect(find.text('Kiểm tra tiến độ'), findsOneWidget);
    expect(find.text('Ghi nhận lỗi phiên'), findsOneWidget);
    expect(find.text('Mở ô nạp hoa'), findsNothing);
    expect(find.text('Thử mở lại ô'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('replacement waits for the second opening without a new LOAD', (
    tester,
  ) async {
    final locked = {...slot, 'status': 'LOCKED', 'manualRetryEnabled': true};
    final commands = <Json>[];
    final api = client(
      overrideSlot: locked,
      kioskStatus: 'ONLINE',
      onCommand: commands.add,
      activeLoad: {
        'id': 'replacement',
        'currentCmdId': 'cmd-1',
        'action': 'REPLACE',
        'stage': 'AwaitLoading',
        'substate': 'RemovalClosedEmptyConfirmed',
        'newProductId': 'flower-id',
        'availableActions': ['open-next', 'check', 'report-issue'],
      },
    );
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, locked));
    expect(find.text(verifying), findsNothing);
    expect(find.text('Mở ô nạp hoa'), findsNothing);
    expect(find.text('Thử mở lại ô'), findsNothing);
    final next = find.text('Mở ô nạp hoa mới');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextFormField), 'Đã thu hồi bó cũ');
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(commands.single['operation'], 'OPEN_NEXT');
    expect(commands.single['sessionId'], 'replacement');
    expect(commands.single['action'], 'REPLACE');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an empty unverified preorder slot cannot start a walk-in load', (
    tester,
  ) async {
    final preorder = {
      ...slot,
      'zone': 'PREORDER',
      'sensorReady': false,
      'sensorEnabled': false,
    };
    final api = client(overrideSlot: preorder, kioskStatus: 'ONLINE');
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, preorder));
    expect(find.text('Mở ô nạp hoa'), findsNothing);
    expect(find.text('Giao nhân viên'), findsNothing);
    expect(find.textContaining('Nạp hoa đặt trước'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'unverified sensor reason returned by layout prevents switching',
    (tester) async {
      const reason = 'Cần kỹ thuật viên xác nhận cảm biến hoa';
      final api = client(layoutReason: reason);
      addTearDown(api.dispose);
      await render(tester, SlotLayoutPage(api, 'kiosk', [slot]));
      expect(find.text(reason), findsOneWidget);
      final button = find.widgetWithText(OutlinedButton, 'A01');
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('orders held or awaiting pickup block stock mutations', () {
    for (final s in [
      {'bouquetStatus': 'HELD'},
      {'bouquetStatus': 'SOLD'},
      {'orderStatus': 'PAID'},
      {'orderStatus': 'DISPENSE_FAILED'},
    ]) {
      expect(slotOrderBlocked(s), isTrue);
    }
    expect(slotOrderBlocked(slot), isFalse);
  });
  testWidgets('stocked slot gets a prominent lock and cannot change zone', (
    tester,
  ) async {
    final api = client();
    addTearDown(api.dispose);
    await render(
      tester,
      SlotLayoutPage(api, 'kiosk', [
        {...slot, 'bouquetId': 'flower'},
      ]),
    );
    expect(tester.widget<Icon>(find.byIcon(Icons.lock_rounded)).size, 24);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'A01'))
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('kiosk search works with the name-only card title', (
    tester,
  ) async {
    final api = client();
    addTearDown(api.dispose);
    await render(tester, KiosksPage(api, seller));
    expect(find.text('Kiosk Hà Nội'), findsOneWidget);
    expect(find.text('Mã: K-HN-01'), findsNothing);
    await tester.enterText(find.byType(TextField), 'không có');
    await tester.pumpAndSettle();
    expect(find.text('Không có kiosk phù hợp.'), findsOneWidget);
  });
  testWidgets(
    'status filter shows selection below full-width search and opens compact menu',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = client();
      addTearDown(api.dispose);
      await render(tester, KiosksPage(api, seller));
      final search = tester.getRect(find.byType(TextField));
      final filterMenu = find.byWidgetPredicate(
        (w) =>
            w is PopupMenuButton<String> &&
            w.tooltip == 'Lọc trạng thái: Tất cả',
      );
      final filter = tester.getRect(filterMenu);
      expect(filter.top, greaterThanOrEqualTo(search.bottom + 8));
      expect(filter.height, greaterThanOrEqualTo(48));
      expect(find.text('Tất cả'), findsOneWidget);
      await tester.tap(filterMenu);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(PopupMenuItem<String>).first).width,
        lessThanOrEqualTo(200),
      );
      await tester.tap(find.text('Trực tuyến'));
      await tester.pumpAndSettle();
      expect(find.text('Không có kiosk phù hợp.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [360.0, 800.0]) {
    testWidgets('slots show flower names without filters at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = client(
        overrideSlot: {
          ...slot,
          'productId': 'flower-id',
          'bouquetId': 'bouquet-id',
          'status': 'STOCKED',
          'priceSnapshot': 10000,
        },
      );
      addTearDown(api.dispose);
      await render(tester, SlotsPage(api, seller, kiosk));
      expect(find.text('Hoa hồng'), findsOneWidget);
      expect(find.text('flower-id'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Ô S01'), findsOneWidget);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      final appBar = find.byType(AppBar);
      expect(
        find.descendant(of: appBar, matching: find.text('Kiosk Hà Nội')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: appBar, matching: find.text('Ngoại tuyến')),
        findsOneWidget,
      );
      expect(find.text('Lịch sử'), findsOneWidget);
      expect(find.text('Đổi loại ô'), findsOneWidget);
      expect(find.byTooltip('Tùy chọn kiosk'), findsNothing);
      expect(find.text('Vị trí kiosk'), findsNothing);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('kiosk and compartment buttons open separate pages', (
    tester,
  ) async {
    final paths = <String>[];
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        paths.add(r.url.path);
        dynamic data = [];
        if (r.url.path.endsWith('/kiosks')) data = [kiosk];
        if (r.url.path.endsWith('/slots')) data = [slot];
        if (r.url.path.endsWith('/flower-presence')) {
          data = {
            'isFresh': false,
            'observedAt': null,
            'slots': [
              {'slotCode': 'S01', 'hasFlowers': null},
            ],
          };
        }
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(api.dispose);
    await render(tester, KiosksPage(api, seller));
    expect(find.text('Kiosk Hà Nội'), findsOneWidget);
    expect(find.textContaining('K-HN-01'), findsNothing);
    expect(find.text('Xem tủ hoa'), findsOneWidget);
    expect(find.text('Xem ô tủ'), findsOneWidget);
    expect(paths.where((p) => p.endsWith('/slots')), isEmpty);
    await tester.tap(find.text('Xem tủ hoa'));
    await tester.pumpAndSettle();
    expect(find.text('Mã kiosk'), findsOneWidget);
    expect(find.text('K-HN-01'), findsOneWidget);
    expect(find.text('Hòa Lạc, Hà Nội'), findsOneWidget);
    expect(find.text('Cảm biến ô tủ'), findsOneWidget);
    expect(paths, contains('/api/kiosks/kiosk/flower-presence'));
    expect(paths.where((p) => p.endsWith('/slots')), isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem ô tủ'));
    await tester.pumpAndSettle();
    expect(find.text('Ô S01'), findsOneWidget);
    expect(find.textContaining('K-HN-01'), findsNothing);
    expect(find.text('Hòa Lạc, Hà Nội'), findsNothing);
    expect(find.text('Cảm biến ô tủ'), findsNothing);
    expect(paths, contains('/api/me/kiosks/kiosk/slots'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Xem tủ hoa'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final fresh in [true, false]) {
    testWidgets(
      'kiosk presence uses live signal and hides stale readings: $fresh',
      (tester) async {
        int reads = 0;
        final api = ApiClient(
          Uri.parse('https://example.test'),
          transport: MockClient((r) async {
            dynamic data = [kiosk];
            if (r.url.path.endsWith('/flower-presence')) {
              reads++;
              if (reads > 1) return http.Response('{}', 503);
              data = {
                'isFresh': true,
                'observedAt': DateTime.now()
                    .subtract(Duration(seconds: fresh ? 0 : 60))
                    .toUtc()
                    .toIso8601String(),
                'slots': [
                  {'slotCode': 'S01', 'hasFlowers': true},
                  {'slotCode': 'S02', 'hasFlowers': false},
                ],
              };
            }
            return http.Response(
              jsonEncode(data),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        addTearDown(api.dispose);
        await render(tester, KioskOverviewPage(api, seller, kiosk));
        expect(find.text('Có hoa'), fresh ? findsOneWidget : findsNothing);
        expect(
          find.text('Không có hoa'),
          fresh ? findsOneWidget : findsNothing,
        );
        if (!fresh) expect(find.text('Chưa xác định'), findsNWidgets(2));
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(reads, 2);
        expect(find.text('Có hoa'), findsNothing);
        expect(find.text('Chưa xác định'), findsNWidgets(2));
        expect(find.text('Chưa đọc được cảm biến.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
        expect(reads, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('offline slot cannot send an open command', (tester) async {
    final api = client();
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, slot));
    expect(
      find.text('Kiosk chưa trực tuyến. Chờ kết nối để mở ô.'),
      findsNothing,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Mở ô nạp hoa'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Giao nhân viên'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có nhân viên đang hoạt động.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('assigned slot blocks other work until the seller cancels', (
    tester,
  ) async {
    Json? task, cancellation;
    final stocked = <String, dynamic>{
      ...slot,
      'status': 'STOCKED',
      'bouquetId': 'bouquet',
      'bouquetStatus': 'STOCKED',
    };
    final api = client(
      overrideSlot: stocked,
      people: [
        {'id': 'staff', 'name': 'Nhân viên An'},
      ],
      onTask: (value) {
        task = value;
        stocked['inventoryTask'] = {
          'id': value['id'],
          'action': 'REMOVE',
          'status': 'ASSIGNED',
          'version': 1,
          'canCancel': true,
        };
      },
      onCancelTask: (value) {
        cancellation = value;
        stocked.remove('inventoryTask');
      },
    );
    addTearDown(api.dispose);
    await render(tester, SlotDetail(api, seller, kiosk, stocked));
    await tester.tap(find.text('Giao nhân viên'));
    await tester.pumpAndSettle();
    expect(find.text('Giao việc cho nhân viên'), findsOneWidget);
    expect(find.text('Giao ô này cho nhân viên'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nhân viên An').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField),
      'Thu hồi hoa cũ tại ô S01',
    );
    final submit = find.widgetWithText(FilledButton, 'Giao việc');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(task?['assigneeId'], 'staff');
    expect(task?['action'], 'REMOVE');
    expect(task?['slotId'], 'slot');
    expect(task?['expectedBouquetId'], 'bouquet');
    expect(task?['instructions'], 'Thu hồi hoa cũ tại ô S01');
    expect(find.text('Tự thực hiện'), findsNothing);
    expect(submit, findsNothing);

    final cancel = find.widgetWithText(OutlinedButton, 'Hủy công việc');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Shop đổi kế hoạch.');
    await tester.tap(find.text('Xác nhận hủy công việc'));
    await tester.pumpAndSettle();

    expect(cancellation, {
      'version': 1,
      'status': 'CANCELLED',
      'report': 'Shop đổi kế hoạch.',
    });
    expect(find.text('Tự thực hiện'), findsOneWidget);
    expect(cancel, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  for (final online in [false, true]) {
    testWidgets(
      'stocked slot keeps operation form visible when online=$online',
      (tester) async {
        Json? command;
        final stocked = {
          ...slot,
          'status': 'STOCKED',
          'bouquetStatus': 'STOCKED',
          'bouquetId': 'bouquet',
        };
        final api = client(
          overrideSlot: stocked,
          kioskStatus: online ? 'ONLINE' : 'OFFLINE',
          onCommand: (value) => command = value,
        );
        addTearDown(api.dispose);
        await render(tester, SlotDetail(api, seller, kiosk, stocked));
        expect(find.text('Thu hồi hoặc thay hoa'), findsOneWidget);
        expect(find.byType(TextFormField), findsOneWidget);
        final button = find.widgetWithText(FilledButton, 'Bắt đầu thu hồi hoa');
        expect(tester.widget<FilledButton>(button).onPressed != null, online);
        if (online) {
          await tester.enterText(find.byType(TextFormField), 'Thu hồi hoa cũ');
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(command?['operation'], 'START');
          expect(command?['action'], 'REMOVE');
          expect(command?['expectedBouquetId'], 'bouquet');
          expect(command?['reason'], 'Thu hồi hoa cũ');
        } else {
          expect(command, isNull);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  for (final width in [360.0, 800.0]) {
    testWidgets(
      'slot summary hides raw sentinel and preserves bouquet details at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const bouquetCode = 'FB-01a2039db8eb7b06a90a10c698b25571';
        final stocked = {
          ...slot,
          'status': 'STOCKED',
          'bouquetId': 'bouquet',
          'productId': 'flower-id',
          'priceSnapshot': 10000,
          'sellableUntil': '9999-12-31T23:59:00Z',
          'qrCode': bouquetCode,
          'bouquetStatus': 'SOLD',
          'orderStatus': 'PAID',
        };
        final api = client(overrideSlot: stocked);
        addTearDown(api.dispose);
        await render(tester, SlotDetail(api, seller, kiosk, stocked));
        expect(find.text('Hạn bán'), findsNothing);
        expect(find.text('Không giới hạn'), findsNothing);
        expect(find.textContaining('9999'), findsNothing);
        expect(find.text('Hoa hồng'), findsOneWidget);
        expect(find.text(bouquetCode), findsNothing);
        await tester.tap(find.text('Mã bó hoa'));
        await tester.pumpAndSettle();
        expect(find.text(bouquetCode), findsOneWidget);
        await tester.tap(find.text('Giao nhân viên'));
        await tester.pumpAndSettle();
        expect(find.text('Giao ô này cho nhân viên'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('system managed location has no edit action', (tester) async {
    final api = client();
    addTearDown(api.dispose);
    await render(tester, KioskLocationPage(api, seller, kiosk));
    expect(find.text('Cập nhật vị trí kiosk'), findsNothing);
    expect(
      find.text('Vị trí do hệ thống quản lý. Shop chỉ có quyền xem.'),
      findsOneWidget,
    );
  });
  testWidgets('pending layout request prevents duplicate submission', (
    tester,
  ) async {
    final api = client(
      requests: [
        {
          'status': 'PENDING',
          'walkInSlots': 0,
          'preorderSlots': 1,
          'reason': 'Thay đổi',
          'createdAt': '2026-11-23',
        },
      ],
    );
    addTearDown(api.dispose);
    await render(tester, SlotLayoutPage(api, 'kiosk', [slot]));
    expect(find.text('Đang có yêu cầu chờ duyệt.'), findsOneWidget);
    expect(find.text('Yêu cầu đổi loại ô'), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'A01'))
          .onPressed,
      isNull,
    );
  });
  for (final (width, slotCount) in [
    (360.0, 4),
    (800.0, 4),
    (360.0, 5),
    (360.0, 6),
    (800.0, 8),
    (360.0, 10),
    (800.0, 12),
    (360.0, 14),
    (800.0, 18),
  ]) {
    testWidgets('direct layout confirms a $slotCount-slot cabinet at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Json? submitted;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.method == 'POST') submitted = objectOf(jsonDecode(r.body));
          return http.Response(
            jsonEncode(
              r.url.path.endsWith('/slot-layout')
                  ? {
                      'revision': 'one',
                      'waiting': 1,
                      'otherPreorder': false,
                      'slots': [
                        {'id': 'slot', 'code': 'S01', 'zone': 'PREORDER'},
                        {
                          'id': 'second',
                          'code': 'S02',
                          'zone': 'WALK_IN',
                          'reason': 'Đang giữ cho khách',
                        },
                        {'id': 'third', 'code': 'S03', 'zone': 'WALK_IN'},
                        {'id': 'fourth', 'code': 'S04', 'zone': null},
                        for (var i = 5; i <= slotCount; i++)
                          {
                            'id': 'slot-$i',
                            'code': 'S${i.toString().padLeft(2, '0')}',
                            'zone': 'WALK_IN',
                          },
                      ],
                    }
                  : [],
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      await render(tester, SlotLayoutPage(api, 'kiosk', [slot]));
      expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'S02'))
            .onPressed,
        isNull,
      );
      expect(find.text('Đang giữ cho khách'), findsOneWidget);
      expect(find.text('Chưa phân loại'), findsOneWidget);
      Offset doorAt(int index) => tester.getTopLeft(
        find.widgetWithText(
          OutlinedButton,
          'S${index.toString().padLeft(2, '0')}',
        ),
      );
      final door = doorAt(1);
      final leftCount = (slotCount + 1) ~/ 2;
      final topRight = doorAt(leftCount + 1);
      expect(topRight.dx, greaterThan(door.dx));
      for (var row = 1; row <= leftCount; row++) {
        final left = doorAt(row);
        expect(left.dx, door.dx);
        if (row + leftCount <= slotCount) {
          final right = doorAt(row + leftCount);
          expect(right.dx, topRight.dx);
          expect(right.dy, left.dy);
        }
        if (row > 1) expect(left.dy, greaterThan(doorAt(row - 1).dy));
      }
      await tester.tap(find.text('S03'));
      await tester.pumpAndSettle();
      expect(find.text('Chuyển 1 ô sang đặt trước'), findsOneWidget);
      await tester.tap(find.text('S01'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Shop sẽ tạm ẩn'), findsNothing);
      expect(
        find.text('Sau khi đổi · ${slotCount - 1} bán tại chỗ · 0 đặt trước'),
        findsOneWidget,
      );
      expect(doorAt(1), door);
      final change = find.text('Chuyển 1 ô sang bán tại chỗ');
      await tester.ensureVisible(change);
      await tester.tap(change);
      await tester.pumpAndSettle();
      expect(submitted, isNull);
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(submitted, {
        'slotIds': ['slot'],
        'zone': 'WALK_IN',
        'revision': 'one',
      });
      expect(tester.takeException(), isNull);
    });
  }
  for (final failOnce in [false, true]) {
    testWidgets('history scroll loads next page and handles retry: $failOnce', (
      tester,
    ) async {
      final calls = <int>[];
      bool failed = false;
      Json event(int n) => {
        'seq': n,
        'movementType': 'STOCK_IN',
        'slotCode': 'S$n',
        'actorName': 'Nhân viên',
        'createdAt': '2026-11-23T01:00:00Z',
      };
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          final page = int.parse(r.url.queryParameters['page']!);
          calls.add(page);
          if (page == 2 && failOnce && !failed) {
            failed = true;
            return http.Response('{}', 503);
          }
          return http.Response(
            jsonEncode({
              'items': page == 1
                  ? [for (int i = 1; i <= 24; i++) event(i)]
                  : [event(24), event(25)],
              'hasMore': page == 1,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      await render(tester, InventoryHistoryPage(api, 'kiosk'));
      expect(calls, [1]);
      expect(find.byTooltip('Trang sau'), findsNothing);
      await tester.scrollUntilVisible(find.text('Ô S24'), 400);
      await tester.pumpAndSettle();
      if (failOnce) {
        await tester.scrollUntilVisible(find.text('Thử lại'), 150);
        expect(find.text('Chưa tải thêm được lịch sử.'), findsOneWidget);
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(find.text('Ô S25'), 100);
      await tester.pumpAndSettle();
      expect(calls, failOnce ? [1, 2, 2] : [1, 2]);
      expect(find.text('Ô S24'), findsOneWidget);
      expect(find.text('Ô S25'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();
      expect(calls.last, 1);
      expect(find.text('Ô S25'), findsNothing);
    });
  }
  for (final initialStatus in ['RENTED_EMPTY', 'LOCKED']) {
    testWidgets(
      'seller can report device fault with evidence from $initialStatus slot',
      (tester) async {
        tester.view.physicalSize = const Size(420, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        String? uploadPath;
        String? uploadContentType;
        Json? faultBody;
        var slotStatus = initialStatus;
        final api = ApiClient(
          Uri.parse('https://example.test'),
          transport: MockClient((r) async {
            if (r.url.path.endsWith('/kiosks')) {
              return http.Response(
                jsonEncode([kiosk]),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (r.url.path.endsWith('/slots')) {
              return http.Response(
                jsonEncode([
                  {...slot, 'status': slotStatus},
                ]),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (r.url.path.endsWith('/products')) {
              return http.Response(
                jsonEncode([]),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (r.url.path.endsWith('/active')) {
              return initialStatus == 'LOCKED'
                  ? http.Response(
                      jsonEncode({
                        'id': 'maintenance',
                        'stage': 'NeedsInspection',
                        'availableActions': ['report-issue'],
                      }),
                      200,
                      headers: {
                        'content-type': 'application/json; charset=utf-8',
                      },
                    )
                  : http.Response('', 204);
            }
            if (r.url.path ==
                '/api/sellers/shop/slots/slot/evidence/report_device_fault') {
              uploadPath = r.url.path;
              uploadContentType = r.headers['content-type'];
              return http.Response(
                jsonEncode({'reference': 'evidence:v1:slot-fault-proof'}),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (r.url.path == '/api/sellers/shop/flows/report_device_fault') {
              faultBody = objectOf(jsonDecode(r.body));
              slotStatus = initialStatus == 'LOCKED' ? 'LOCKED' : 'FAULT';
              return http.Response(
                jsonEncode({'ok': true}),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            return http.Response('[]', 200);
          }),
        );
        addTearDown(api.dispose);
        final samplePng = XFile.fromData(
          Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0]),
          name: 'fault.png',
          mimeType: 'image/png',
        );
        await render(
          tester,
          SlotDetail(
            api,
            seller,
            kiosk,
            slot,
            pickEvidence: (_) async => samplePng,
          ),
        );
        await tester.ensureVisible(find.text('Báo sự cố ô S01'));
        await tester.tap(find.text('Báo sự cố ô S01'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(TextFormField),
          ),
          'Cửa ô S01 bị kẹt chốt khóa không mở được',
        );
        await tester.tap(find.text('Tiếp tục chụp / chọn ảnh'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Gửi báo cáo sự cố ô S01?'), findsOneWidget);
        expect(
          find.textContaining(
            'hủy lượt thanh toán chưa hoàn tất hoặc tạo yêu cầu hoàn tiền cho đơn đang giao',
          ),
          findsOneWidget,
        );
        expect(faultBody, isNull);
        await tester.tap(find.text('Xác nhận'));
        await tester.pumpAndSettle();
        expect(
          uploadPath,
          '/api/sellers/shop/slots/slot/evidence/report_device_fault',
        );
        expect(uploadContentType, 'image/png');
        expect(faultBody, {
          'p_kiosk': 'kiosk',
          'p_slot': 'slot',
          'p_desc': 'Cửa ô S01 bị kẹt chốt khóa không mở được',
          'p_photo': 'evidence:v1:slot-fault-proof',
        });
        expect(
          find.text(
            'Ô đã có báo cáo sự cố. Đội vận hành sẽ kiểm tra và xử lý.',
          ),
          findsOneWidget,
        );
        expect(find.text('Báo sự cố ô S01'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'seller approves technical repair directly inside FAULT slot detail',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? expiry;
      final mutations = <String>[];
      final faultSlot = {...slot, 'status': 'FAULT'};
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          if (r.url.path.endsWith('/kiosks')) {
            return http.Response(
              jsonEncode([kiosk]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.url.path.endsWith('/slots')) {
            return http.Response(
              jsonEncode([faultSlot]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.url.path.endsWith('/products')) {
            return http.Response(
              jsonEncode([]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.url.path.endsWith('/active')) return http.Response('', 204);
          if (r.url.path == '/api/me/technical-repairs') {
            return http.Response(
              jsonEncode([
                {
                  'id': 'repair-task-1',
                  'kioskId': 'kiosk',
                  'slotId': 'slot',
                  'kioskName': 'Kiosk Hà Nội',
                  'slotCode': 'S01',
                  'reason': 'Cửa ô S01 kẹt chốt khóa',
                  'expiresAt': expiry,
                },
                {
                  'id': 'wrong-task',
                  'kioskId': 'other-kiosk',
                  'slotId': 'other-slot',
                  'kioskName': 'Kiosk Hà Nội',
                  'slotCode': 'S01',
                  'reason': 'Ca sửa của kiosk trùng tên',
                  'expiresAt': null,
                },
              ]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.url.path == '/api/me/technical-repairs/repair-task-1/approve' &&
              r.method == 'POST') {
            mutations.add(r.url.path);
            expiry = DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String();
            return http.Response(
              jsonEncode({'expiresAt': expiry}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('[]', 200);
        }),
      );
      addTearDown(api.dispose);
      await render(tester, SlotDetail(api, seller, kiosk, faultSlot));
      await tester.ensureVisible(find.text('Duyệt quyền mở ô'));
      expect(find.text('Yêu cầu mở ô sửa chữa'), findsOneWidget);
      expect(find.text('Cửa ô S01 kẹt chốt khóa'), findsOneWidget);
      expect(find.text('Ca sửa của kiosk trùng tên'), findsNothing);
      expect(find.text('Chờ duyệt'), findsOneWidget);
      await tester.tap(find.text('Duyệt quyền mở ô'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Duyệt quyền mở ô?'), findsOneWidget);
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(mutations, ['/api/me/technical-repairs/repair-task-1/approve']);
      expect(find.text('Đã duyệt'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Duyệt quyền mở ô'),
        findsNothing,
      );
      expect(find.textContaining('Đã duyệt quyền mở ô đến'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'fault slot polls new repair requests without reloading slot form',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var repairReads = 0, slotReads = 0;
      final fault = {...slot, 'status': 'FAULT'};
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          Object body = [];
          if (request.url.path.endsWith('/active')) {
            return http.Response('', 204);
          }
          if (request.url.path.endsWith('/slots')) {
            slotReads++;
            body = [fault];
          }
          if (request.url.path.endsWith('/kiosks')) body = [kiosk];
          if (request.url.path == '/api/me/technical-repairs') {
            repairReads++;
            body = repairReads == 1
                ? []
                : [
                    {
                      'id': 'new-task',
                      'kioskId': 'kiosk',
                      'slotId': 'slot',
                      'kioskName': 'Kiosk Hà Nội',
                      'slotCode': 'S01',
                      'reason': 'Ca sửa mới xuất hiện',
                      'expiresAt': null,
                    },
                  ];
          }
          return http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      await render(tester, SlotDetail(api, seller, kiosk, fault));
      expect(repairReads, 1);
      expect(find.text('Ca sửa mới xuất hiện'), findsNothing);
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(repairReads, 2);
      expect(slotReads, 1);
      expect(find.text('Ca sửa mới xuất hiện'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
