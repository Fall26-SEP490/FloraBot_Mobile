import 'package:florabot_mobile/features/seller_tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Hiển thị tiến độ tháo dỡ theo hồ sơ và báo cáo', () {
    for (final fields in [
      {'removalTaskStatus': 'SUBMITTED'},
      {'lifecycleStatus': 'AWAITING_MANAGER_CONFIRMATION'},
    ]) {
      expect(
        terminationProgress({'status': 'ACCEPTED', ...fields}),
        'Chờ duyệt báo cáo',
      );
      expect(
        terminationProgress({'status': 'COMPLETED', ...fields}),
        'Đã tháo dỡ',
      );
    }
    expect(
      terminationProgress({
        'status': 'ACCEPTED',
        'removalTaskStatus': 'CANCELLED',
      }),
      'Chờ phân công kỹ thuật viên',
    );
  });
}
