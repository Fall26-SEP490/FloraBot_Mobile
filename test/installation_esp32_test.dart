import 'dart:convert';

import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/features/installation_esp32.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response response(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  testWidgets(
    'technician provisions and reauthenticates only after readiness',
    (tester) async {
      const config = '/api/staff/kiosk-installations/a/esp32-config';
      String? phase;
      var refreshes = 0;
      final api =
          ApiClient(
              Uri.parse('https://example.test'),
              transport: MockClient((request) async {
                switch (request.url.path) {
                  case config:
                    return response({
                      'status': 'OFFLINE',
                      'hardwareId': 'K-01',
                      'canDownload': true,
                      'provisioning': phase == null ? null : {'state': phase},
                    });
                  case '$config/provision':
                    expect(request.method, 'POST');
                    expect(request.body, isEmpty);
                    phase = 'PENDING';
                    return response({'state': phase}, 202);
                  case '$config/download':
                    expect(request.method, 'POST');
                    expect(jsonDecode(request.body), {'password': 'test pass'});
                    return response({
                      'code': 'ESP32_CONFIG_REAUTHENTICATION_FAILED',
                    }, 401);
                  default:
                    fail('Unexpected request ${request.url.path}');
                }
              }),
            )
            ..refreshSession = () async {
              refreshes++;
            };
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: InstallationEsp32(api, config)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cấu hình ESP32'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cấp cấu hình lần đầu'));
      await tester.pumpAndSettle();
      expect(find.text('Đang chờ cấp cấu hình'), findsOneWidget);
      expect(find.text('Tải cấu hình ESP32'), findsNothing);
      phase = 'READY';
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Cấu hình đã sẵn sàng'), findsOneWidget);
      await tester.tap(find.text('Tải cấu hình ESP32'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'test pass');
      await tester.tap(find.text('Tải cấu hình'));
      await tester.pumpAndSettle();
      expect(find.text('Mật khẩu xác nhận chưa đúng.'), findsOneWidget);
      expect(refreshes, 0);
    },
  );
}
