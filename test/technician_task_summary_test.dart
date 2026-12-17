import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';
import 'package:florabot_mobile/features/tasks.dart';

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('Technician removal summary and inactive sensors at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          expect(request.method, 'GET');
          final data = <String, dynamic>{
            'kioskStatus': 'DISABLED',
            'status': 'COMPLETED',
            'isFresh': false,
            'slots': [
              {'slotCode': 'S01'},
            ],
            'history': [
              for (int i = 1; i <= 4; i++)
                {
                  'action': 'STAFF_TASK_UPDATED',
                  'actorName': 'Kỹ thuật viên $i',
                  'toStatus': i == 3 ? 'SUBMITTED' : 'COMPLETED',
                  'report': 'Đã tháo dỡ và bàn giao',
                  'createdAt': '2026-12-17T14:2$i:00Z',
                },
            ],
          };
          return http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 740),
                textScaler: TextScaler.linear(width == 320 ? 1.35 : 1),
              ),
              child: TaskDetailPage(
                api,
                Session.fromJson({
                  'id': 'tech',
                  'name': 'Kỹ thuật',
                  'role': 'TECHNICIAN',
                }),
                {
                  'id': 'task',
                  'kind': 'KIOSK_REMOVAL',
                  'status': 'COMPLETED',
                  'address': 'Trong kho',
                  'kioskName': 'Kiosk Bình An',
                  'instructions': 'Tháo dỡ kiosk',
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Kết quả đã duyệt'), findsOneWidget);
      expect(find.byTooltip('Chỉ đường đến kiosk'), findsNothing);
      expect(find.text('Cập nhật công việc'), findsNWidgets(3));
      final more = find.text('Xem thêm 1 hoạt động');
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Cập nhật công việc'), findsNWidgets(4));
      final sensors = find.text('Tín hiệu thiết bị');
      await tester.ensureVisible(sensors);
      await tester.pumpAndSettle();
      await tester.tap(sensors);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tủ đã ngừng hoạt động'), findsOneWidget);
      expect(find.text('Đọc lại tín hiệu'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
