import 'dart:async';
import 'dart:convert';

import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/features/tasks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _base = '/api/staff/kiosk-installations/install-1';
const _key = 'synthetic-test-connection-key';

http.Response _json(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> _openInstallation(
  WidgetTester tester, {
  String status = 'AWAITING_HANDOVER',
  required FutureOr<http.Response> Function() onReveal,
}) async {
  final api = ApiClient(
    Uri.parse('https://example.test'),
    transport: MockClient((request) async {
      switch (request.url.path) {
        case _base:
          return _json({
            'id': 'install-1',
            'status': status,
            'shopName': 'Shop thử',
            'kioskId': 'kiosk-1',
            'kioskCode': 'FB-TEST-01',
          });
        case '$_base/sensors':
          return _json([]);
        case '$_base/esp32-config':
          return _json({'status': 'ONLINE', 'canDownload': false});
        case '$_base/connection-key':
          expect(request.method, 'POST');
          expect(request.body, isEmpty);
          return await onReveal();
        default:
          fail('Unexpected request ${request.url.path}');
      }
    }),
  );
  addTearDown(api.dispose);
  await tester.pumpWidget(
    MaterialApp(home: InstallationDetail(api, 'install-1')),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('technician can reveal and hide the assigned kiosk key', (
    tester,
  ) async {
    var reads = 0;
    await _openInstallation(
      tester,
      onReveal: () {
        reads++;
        return _json({'kioskId': 'kiosk-1', 'apiKey': _key});
      },
    );
    expect(reads, 0);
    expect(find.text(_key), findsNothing);
    await tester.tap(find.text('Xem khóa API'));
    await tester.pumpAndSettle();
    expect(find.text('Khóa API kết nối tủ'), findsOneWidget);
    expect(find.text('Mã tủ: FB-TEST-01'), findsOneWidget);
    expect(find.text(_key), findsOneWidget);
    await tester.tap(find.text('Ẩn khóa'));
    await tester.pumpAndSettle();
    expect(find.text(_key), findsNothing);
  });

  testWidgets('completed installation does not expose a key view', (
    tester,
  ) async {
    await _openInstallation(
      tester,
      status: 'ACTIVE',
      onReveal: () {
        fail('Closed installations must not request a key');
      },
    );
    expect(find.text('Xem khóa API'), findsNothing);
  });

  testWidgets('technician sees an error for a key that cannot be recovered', (
    tester,
  ) async {
    await _openInstallation(
      tester,
      onReveal: () => _json({'detail': 'Unavailable'}, 409),
    );
    await tester.tap(find.text('Xem khóa API'));
    await tester.pumpAndSettle();
    expect(
      find.text('Khóa hiện tại chưa xem lại được. Liên hệ quản lý vận hành.'),
      findsOneWidget,
    );
    expect(find.text(_key), findsNothing);
  });

  testWidgets('revoked access does not display a kiosk key', (tester) async {
    await _openInstallation(
      tester,
      onReveal: () => _json({'apiKey': _key}, 403),
    );
    await tester.tap(find.text('Xem khóa API'));
    await tester.pumpAndSettle();
    expect(
      find.text('Bạn không còn quyền xem khóa của tủ này.'),
      findsOneWidget,
    );
    expect(find.text(_key), findsNothing);
  });

  testWidgets('a key for another kiosk is never displayed', (tester) async {
    await _openInstallation(
      tester,
      onReveal: () => _json({'kioskId': 'kiosk-2', 'apiKey': _key}),
    );
    await tester.tap(find.text('Xem khóa API'));
    await tester.pumpAndSettle();
    expect(
      find.text('Chưa lấy được khóa của tủ này. Hãy tải lại hồ sơ.'),
      findsOneWidget,
    );
    expect(find.text(_key), findsNothing);
  });

  testWidgets('a response arriving after backgrounding is discarded', (
    tester,
  ) async {
    final reply = Completer<http.Response>();
    await _openInstallation(tester, onReveal: () => reply.future);
    await tester.tap(find.text('Xem khóa API'));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    reply.complete(_json({'kioskId': 'kiosk-1', 'apiKey': _key}));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_key), findsNothing);
    expect(find.text('Xem khóa API'), findsOneWidget);
  });
}
