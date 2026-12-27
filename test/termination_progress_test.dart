import 'package:florabot_mobile/features/seller_tools.dart';
import 'package:florabot_mobile/features/tasks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Phân biệt tháo dỡ với bàn giao và các công việc hoàn tất khác', () {
    expect(installationHistoryStatusLabel('ACTIVE'), 'Đã bàn giao');
    expect(installationHistoryStatusLabel('RETURNED'), 'Đã tháo dỡ');
    expect(
      dismantlingTaskStatusLabel({
        'kind': 'KIOSK_REMOVAL',
        'status': 'COMPLETED',
      }),
      'Đã tháo dỡ',
    );
    expect(
      dismantlingTaskStatusLabel({'kind': 'INCIDENT', 'status': 'COMPLETED'}),
      isNull,
    );
  });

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
