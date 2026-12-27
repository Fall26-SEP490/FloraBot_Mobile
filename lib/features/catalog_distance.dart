import 'package:geolocator/geolocator.dart';
import '../core/api.dart';
import '../core/models.dart';
import 'customer_kiosks.dart';

typedef KioskDistances = Map<String, double>;

// Reuse a pending lookup or a recent result across catalog and preorder.
final _recent = Expando<({DateTime at, Future<KioskDistances> result})>();

Future<KioskDistances> catalogDistances(ApiClient api) {
  final previous = _recent[api];
  final now = DateTime.now();
  if (previous != null &&
      now.difference(previous.at) < const Duration(minutes: 1)) {
    return previous.result;
  }
  final result = _loadDistances(api);
  _recent[api] = (at: now, result: result);
  return result;
}

Future<KioskDistances> _loadDistances(ApiClient api) async {
  try {
    final origin = await customerPosition();
    final kiosks = itemsOf(await api.get('/api/kiosks'));
    final distances = <String, double>{};
    for (final kiosk in kiosks) {
      final point = kioskPoint(kiosk);
      if (point == null || kiosk['id'] == null) continue;
      distances['${kiosk['id']}'] = Geolocator.distanceBetween(
        origin.latitude,
        origin.longitude,
        point.latitude,
        point.longitude,
      );
    }
    return distances;
  } catch (_) {
    // Location is optional. Keep the existing catalog order and manual picker.
    return const {};
  }
}

List<Json> nearestOffers(List<Json> rows, KioskDistances distances) {
  if (distances.isEmpty) return rows;
  double distance(Json row) => distances[row['kioskId']] ?? double.infinity;
  final entries = rows.indexed.toList()
    ..sort((a, b) {
      final comparison = distance(a.$2).compareTo(distance(b.$2));
      return comparison == 0 ? a.$1.compareTo(b.$1) : comparison;
    });
  return [for (final entry in entries) entry.$2];
}
