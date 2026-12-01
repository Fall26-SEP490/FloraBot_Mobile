import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:florabot_mobile/app.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/auth.dart';
import 'package:florabot_mobile/ui/customer_flower_card.dart';

void main() {
  testWidgets(
    'shop links from cards and details open only that seller across pages',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((request) async {
          final second = request.url.queryParameters['page'] == '2';
          return http.Response(
            jsonEncode({
              'items': [
                if (!second)
                  {
                    'productId': 'out',
                    'sellerId': 'seller-b',
                    'shopName': 'Shop B',
                    'name': 'Hoa hết hàng',
                    'price': 10000,
                    'preorderAvailable': false,
                    'kioskId': 'kiosk',
                  },
                {
                  'productId': second ? 'a' : 'b',
                  'sellerId': second ? 'seller-a' : 'seller-b',
                  'shopName': second ? 'Shop A' : 'Shop B',
                  'name': second ? 'Hoa A' : 'Hoa B',
                  'price': 10000,
                  'preorderAvailable': true,
                  'kioskId': 'kiosk',
                },
              ],
              'hasMore': !second,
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
      expect(find.text('Hoa hết hàng'), findsNothing);
      await tester.tap(find.text('Shop B'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Shop B'), findsOneWidget);
      expect(find.widgetWithText(CustomerFlowerCard, 'Hoa B'), findsOneWidget);
      expect(find.text('Hoa A'), findsNothing);
      final soldOut = find.widgetWithText(CustomerFlowerCard, 'Hoa hết hàng');
      expect(soldOut, findsOneWidget);
      final shopCards = tester
          .widgetList<CustomerFlowerCard>(find.byType(CustomerFlowerCard))
          .toList();
      expect(shopCards.map((card) => card.item['name']), [
        'Hoa B',
        'Hoa hết hàng',
      ]);
      final button = find.descendant(
        of: soldOut,
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      final soldOutCard = tester.widget<Card>(
        find.descendant(of: soldOut, matching: find.byType(Card)),
      );
      final availableCard = tester.widget<Card>(
        find.descendant(
          of: find.widgetWithText(CustomerFlowerCard, 'Hoa B'),
          matching: find.byType(Card),
        ),
      );
      expect(soldOutCard.color, isNot(availableCard.color));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hoa A'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerFlowerDetail), findsOneWidget);
      await tester.ensureVisible(find.text('Shop A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shop A'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Shop A'), findsOneWidget);
      expect(find.widgetWithText(CustomerFlowerCard, 'Hoa A'), findsOneWidget);
      expect(find.text('Hoa B'), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerFlowerDetail), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
