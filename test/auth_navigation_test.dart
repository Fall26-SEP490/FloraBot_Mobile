import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:florabot_mobile/app.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/auth.dart';
import 'package:florabot_mobile/features/auth_screens.dart';
import 'package:florabot_mobile/ui/brand.dart';

void main() {
  testWidgets(
    'registration verifies a code then returns to the shared login tab',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var verified = false;
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((r) async {
          Object body = {'items': [], 'hasMore': false};
          if (r.url.path == '/api/auth/register') {
            body = {'challengeId': 'test-challenge', 'resendAfterSeconds': 60};
          } else if (r.url.path == '/api/auth/register/verify') {
            expect(jsonDecode(r.body)['code'], '123456');
            verified = true;
            body = {};
          }
          return http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final auth = AuthController(api, MemoryTokenVault())..loading = false;
      addTearDown(auth.dispose);
      addTearDown(api.dispose);
      await tester.pumpWidget(FloraBotApp(auth: auth));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Đăng nhập'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tạo tài khoản'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tạo tài khoản'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      for (var i = 0; i < 4; i++) {
        await tester.enterText(
          fields.at(i),
          [
            'Khách thử',
            'khach@example.test',
            'MatKhauAnToan123!',
            'MatKhauAnToan123!',
          ][i],
        );
      }
      await tester.ensureVisible(find.text('Đăng ký tài khoản'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đăng ký tài khoản'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('Xác thực email để hoàn tất đăng ký.'), findsNothing);
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.tap(find.text('Hoàn tất đăng ký'));
      await tester.pumpAndSettle();
      expect(verified, isTrue);
      expect(find.byType(RegistrationScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        'khach@example.test',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final entry in ['account', 'header', 'order-register', 'order-login']) {
    testWidgets(
      '$entry opens registration with form fields and returns to the originating page',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final calls = <String>[];
        final api = ApiClient(
          Uri.parse('https://example.test'),
          transport: MockClient((r) async {
            calls.add(r.method);
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'productId': 'rose',
                    'sellerId': 'shop',
                    'name': 'Hoa kiểm tra',
                    'shopName': 'Shop Hoa',
                    'price': 10000,
                    'preorderAvailable': true,
                  },
                ],
                'hasMore': false,
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        final auth = AuthController(api, MemoryTokenVault())..loading = false;
        addTearDown(auth.dispose);
        addTearDown(api.dispose);
        await tester.pumpWidget(FloraBotApp(auth: auth));
        await tester.pumpAndSettle();
        final viaLogin = entry != 'order-register';
        if (entry == 'account') {
          await tester.tap(find.text('Tài khoản'));
        } else if (entry == 'header') {
          await tester.tap(find.widgetWithText(TextButton, 'Đăng nhập'));
        } else {
          await tester.ensureVisible(
            find.widgetWithText(FilledButton, 'Đặt trước'),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Đặt trước'));
          await tester.pumpAndSettle();
          if (viaLogin) {
            await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
          }
        }
        await tester.pumpAndSettle();
        if (viaLogin) {
          expect(find.byType(LoginScreen), findsOneWidget);
          expect(find.byType(BackButton), findsNothing);
          expect(find.byType(LoginArtwork), findsOneWidget);
          await tester.enterText(
            find.byType(TextFormField).first,
            'khach@example.test',
          );
        }
        final register = find.widgetWithText(OutlinedButton, 'Tạo tài khoản');
        await tester.ensureVisible(register);
        await tester.pumpAndSettle();
        await tester.tap(register);
        await tester.pumpAndSettle();
        expect(find.byType(RegistrationScreen), findsOneWidget);
        expect(find.widgetWithText(AppBar, 'Đăng ký'), findsOneWidget);
        expect(find.byType(TextFormField), findsNWidgets(4));
        expect(find.text('Họ tên'), findsOneWidget);
        expect(find.text('Xác nhận mật khẩu'), findsOneWidget);
        if (viaLogin) {
          expect(
            tester
                .widget<TextFormField>(find.byType(TextFormField).at(1))
                .controller!
                .text,
            'khach@example.test',
          );
        }
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(RegistrationScreen), findsNothing);
        expect(
          find.byType(LoginScreen),
          viaLogin ? findsOneWidget : findsNothing,
        );
        expect(calls, everyElement('GET'));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
