import 'dart:convert';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/features/installation_sensors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final readOnly in [true, false]) {
    testWidgets('sensor review readOnly=$readOnly', (tester) async {
      const path = '/api/staff/kiosk-installations/job/sensors';
      bool saved = readOnly, retry = false;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((req) async {
          if (req.method == 'PUT') {
            if (req.url.path.endsWith('/manual-unlock-retry')) {
              expect(req.url.path, '$path/slot1/manual-unlock-retry');
              expect(jsonDecode(req.body), {
                'enabled': !retry,
                'firmwareVerified': !retry,
              });
              retry = !retry;
              return http.Response('{}', 200);
            }
            expect(req.url.path, '$path/slot1');
            expect(jsonDecode(req.body), {
              'doorVerified': true,
              'presenceVerified': true,
              'enabled': true,
            });
            saved = true;
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode([
              {
                'slotId': 'slot1',
                'slotCode': 'S01',
                'doorVerified': saved,
                'presenceVerified': saved,
                'enabled': saved,
                'supportsManualRetry': retry,
              },
            ]),
            200,
          );
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InstallationSensors(api, path, readOnly: readOnly),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cảm biến từng ô'));
      await tester.pumpAndSettle();
      expect(find.text('Kiểm tra'), readOnly ? findsNothing : findsOneWidget);
      if (readOnly) {
        expect(find.text('Quyền thử lại'), findsNothing);
        expect(find.textContaining('Thử mở lại cửa'), findsOneWidget);
        return;
      }
      await tester.tap(find.text('Kiểm tra'));
      await tester.pumpAndSettle();
      for (final label in [
        'Đã kiểm tra cảm biến cửa',
        'Đã kiểm tra cảm biến hoa',
        'Bật giám sát cho ô',
        'Lưu cấu hình',
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(saved, isTrue);
      for (final enable in [true, false]) {
        await tester.tap(find.text('Quyền thử lại'));
        await tester.pumpAndSettle();
        if (enable) {
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Bật quyền thử mở lại'),
                )
                .onPressed,
            isNull,
          );
          await tester.tap(find.byType(CheckboxListTile));
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.text(enable ? 'Bật quyền thử mở lại' : 'Tắt quyền thử mở lại'),
        );
        await tester.pumpAndSettle();
        expect(retry, enable);
      }
      expect(find.text('1/1 ô đã bật giám sát'), findsOneWidget);
    });
  }
}
