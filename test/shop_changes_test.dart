import 'dart:convert';

import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/features/account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('renaming a shop only patches the changed name', () async {
    var calls = 0;
    final api = ApiClient(
      Uri.parse('https://example.test'),
      transport: MockClient((r) async {
        calls++;
        expect(r.method, 'PATCH');
        expect(r.url.path, '/api/me/shop');
        expect(jsonDecode(r.body), {'shopName': 'Hoa Mai'});
        return http.Response('{}', 200);
      }),
    );
    addTearDown(api.dispose);
    final original = {'shopName': 'Hoa', 'phone': '+84900000000'};
    await saveShopChanges(api, original, original);
    await saveShopChanges(api, original, {...original, 'shopName': 'Hoa Mai'});
    expect(calls, 1);
  });
}
