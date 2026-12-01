import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:florabot_mobile/core/api.dart';
import 'package:florabot_mobile/core/models.dart';

void main() {
  for (final year in [2020, 2040]) {
    test(
      'sensor freshness uses HTTP server date despite device clock: $year',
      () async {
        final server = DateTime.utc(year, 1, 1, 10);
        final api = ApiClient(
          Uri.parse('https://example.test'),
          transport: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'isFresh': true,
                'observedAt': server
                    .subtract(const Duration(seconds: 2))
                    .toIso8601String(),
                'slots': [
                  {'slotCode': 'S01', 'hasFlowers': true},
                ],
              }),
              200,
              headers: {
                'date':
                    '${year == 2020 ? 'Wed' : 'Sun'}, 01 Jan $year 10:00:00 GMT',
              },
            ),
          ),
        );
        addTearDown(api.dispose);
        final data = objectOf(await api.get('/api/kiosks/k/flower-presence'));
        expect(api.telemetryIsFresh(data), isTrue);
        expect(api.telemetryIsFresh({...data, 'isFresh': false}), isFalse);
        expect(
          api.telemetryIsFresh({
            ...data,
            'observedAt': server
                .subtract(const Duration(seconds: 46))
                .toIso8601String(),
          }),
          isFalse,
        );
        expect(api.telemetryIsFresh({...data, 'observedAt': null}), isFalse);
      },
    );
  }
  test(
    'missing HTTP Date uses device time and still rejects old sensor samples',
    () async {
      final api = ApiClient(
        Uri.parse('https://example.test'),
        transport: MockClient((_) async => http.Response('{}', 200)),
      );
      addTearDown(api.dispose);
      await api.get('/api/kiosks/k/flower-presence');
      expect(
        api.telemetryIsFresh({
          'isFresh': true,
          'observedAt': DateTime.now().toUtc().toIso8601String(),
        }),
        isTrue,
      );
      expect(
        api.telemetryIsFresh({
          'isFresh': true,
          'observedAt': DateTime.now()
              .subtract(const Duration(minutes: 1))
              .toUtc()
              .toIso8601String(),
        }),
        isFalse,
      );
    },
  );
}
