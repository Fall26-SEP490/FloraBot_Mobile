import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';
import 'package:florabot_mobile/features/seller_staff.dart';
import 'package:florabot_mobile/features/seller_tasks.dart';

void main() {
  final seller = Session.fromJson({
    'id': 'owner',
    'name': 'Shop',
    'role': 'SELLER',
    'sellerId': 'shop',
  });
  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  final staff = {
    'id': 'staff',
    'fullName': 'Nhân viên A',
    'email': 'staff@example.test',
    'phone': '0901234567',
    'status': 'ACTIVE',
  };
  final task = {
    'id': 'task',
    'kioskId': 'k',
    'kioskName': 'Kiosk 12',
    'address': 'Hà Nội',
    'kind': 'DELIVERY',
    'workType': 'FLOWER_QUALITY',
    'complaintId': 'c',
    'status': 'SUBMITTED',
    'version': 8,
    'assigneeId': 'staff',
    'assigneeName': 'Nhân viên A',
    'instructions': 'Kiểm tra chất lượng hoa',
    'report': 'Đã kiểm tra hoa',
  };

  test('quality reports must be reviewed through complaint workflow', () {
    expect(sellerTaskTransitions(task), isEmpty);
    expect(sellerTaskTransitions({...task, 'workType': null}), {
      'COMPLETED',
      'IN_PROGRESS',
      'CANCELLED',
    });
    expect(sellerTaskTransitions({...task, 'status': 'IN_PROGRESS'}), {
      'CANCELLED',
    });
    expect(sellerTaskTransitions({...task, 'status': 'COMPLETED'}), isEmpty);
  });

  testWidgets('staff temporary lock uses LOCKED rather than DISABLED', (
    tester,
  ) async {
    Json? payload;
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((request) async {
        if (request.method == 'PATCH') {
          payload = objectOf(jsonDecode(request.body));
          return json({...staff, 'status': 'LOCKED'});
        }
        return request.url.path.endsWith('/accounts')
            ? json([staff])
            : json(staff);
      }),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: StaffManagementPage(api, seller))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nhân viên shop'), findsNothing);
    await tester.tap(find.text('Nhân viên A'));
    await tester.pumpAndSettle();
    final lock = find.widgetWithText(OutlinedButton, 'Tạm khóa tài khoản');
    await tester.ensureVisible(lock);
    await tester.tap(lock);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(payload, {'status': 'LOCKED'});
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'new staff form supports backend six-character initial password',
    (tester) async {
      Json? payload;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          if (request.method == 'POST') {
            payload = objectOf(jsonDecode(request.body));
            return json(staff, 201);
          }
          return json([]);
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: StaffManagementPage(api, seller))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Thêm nhân viên'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      // Use keyboard types to locate email/phone independently of layout order.
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        final controller = field.controller;
        if (controller == null) continue;
        if (field.obscureText) {
          controller.text = 'abc123';
        } else if (field.keyboardType == TextInputType.emailAddress) {
          controller.text = 'new@example.test';
        } else if (field.keyboardType == TextInputType.phone) {
          controller.text = '0901234567';
        } else {
          controller.text = 'Nhân viên mới';
        }
      }
      final submit = find.widgetWithText(FilledButton, 'Tạo tài khoản');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(payload?['password'], 'abc123');
      expect(payload?['email'], 'new@example.test');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'seller tasks screen hides legacy generic task creation button',
    (tester) async {
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          expect(request.method, 'GET');
          return json({
            'items': [
              {
                'id': 'task-1',
                'kioskName': 'Kiosk 12',
                'assigneeName': 'Nhân viên A',
                'status': 'ASSIGNED',
                'workType': 'INVENTORY_MAINTENANCE',
                'instructions': 'Nạp bó hồng đỏ vào ô S01.',
              },
            ],
            'page': 1,
            'hasMore': false,
          });
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SellerTasksPage(api, seller))),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Giao việc mới'), findsNothing);
      expect(find.text('Kiosk 12'), findsOneWidget);
      expect(find.text('Phụ trách: Nhân viên A'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'seller quality task links to complaint review without generic approval',
    (tester) async {
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient(
          (request) async => request.url.path.endsWith('/task')
              ? json({
                  'version': 8,
                  'status': 'SUBMITTED',
                  'kioskStatus': 'OFFLINE',
                  'history': [],
                  'hasMore': false,
                })
              : json({
                  'items': [task],
                  'hasMore': false,
                }),
        ),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: SellerTaskDetailPage(api, seller, task)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Duyệt / trả báo cáo'), findsOneWidget);
      expect(find.text('Duyệt hoàn tất'), findsNothing);
      expect(find.text('Hủy công việc'), findsNothing);
      expect(find.text('Ảnh minh chứng'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'stale task versions disable transition instead of submitting old metadata',
    (tester) async {
      final delivery = {...task, 'workType': null};
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient(
          (request) async => request.url.path.endsWith('/task')
              ? json({
                  'version': 9,
                  'status': 'SUBMITTED',
                  'kioskStatus': 'OFFLINE',
                  'history': [],
                })
              : json({
                  'items': [delivery],
                  'hasMore': false,
                }),
        ),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: SellerTaskDetailPage(api, seller, delivery)),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Duyệt hoàn tất'),
            )
            .onPressed,
        isNull,
      );
      expect(find.text('Tải lại công việc'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
