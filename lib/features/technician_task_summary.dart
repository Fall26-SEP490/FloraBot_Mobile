import 'package:flutter/material.dart';
import '../core/models.dart';
import '../ui/common.dart';

class TechnicianTaskSummary extends StatelessWidget {
  const TechnicianTaskSummary({
    super.key,
    required this.task,
    required this.detail,
    required this.history,
    required this.onNavigate,
  });
  final Json task, detail;
  final List<Json> history;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) {
    final address = valueOf(task, 'address', '').trim();
    final canNavigate =
        address.isNotEmpty &&
        ![
          'trong kho',
          'chưa có',
          'chưa cập nhật',
          '—',
          '-',
        ].contains(address.toLowerCase());
    final instructions = valueOf(task, 'instructions', '').trim();
    final submitted = history
        .where((e) => e['toStatus'] == 'SUBMITTED')
        .firstOrNull;
    final approved = task['status'] == 'COMPLETED';
    final report = valueOf(
      detail,
      'report',
      valueOf(submitted ?? {}, 'report', valueOf(task, 'report', '')),
    ).trim();
    final kiosk = detail['kioskStatus'] == 'DISABLED'
        ? 'Ngừng hoạt động'
        : statusText(detail['kioskStatus']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.location_on_outlined, size: 19, color: forest),
            const SizedBox(width: 6),
            Expanded(
              child: Text(address.isEmpty ? 'Chưa cập nhật địa chỉ' : address),
            ),
            if (canNavigate)
              IconButton(
                tooltip: 'Chỉ đường đến kiosk',
                onPressed: onNavigate,
                icon: const Icon(Icons.directions_outlined, color: forest),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          [
            kiosk,
            if (detail['lastHeartbeatAt'] != null)
              'Tín hiệu: ${dateText(detail['lastHeartbeatAt'])}',
          ].join(' · '),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (instructions.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(
            'Hướng dẫn từ quản lý',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(instructions),
        ],
        if (approved || task['status'] == 'SUBMITTED')
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: approved
                  ? const Color(0xffedf7f0)
                  : const Color(0xfff4f1fb),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  approved ? 'Kết quả đã duyệt' : 'Báo cáo chờ duyệt',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: forest,
                  ),
                ),
                const SizedBox(height: 4),
                Text(report.isEmpty ? 'Chưa có nội dung báo cáo.' : report),
                if (submitted?['createdAt'] != null &&
                    report == valueOf(submitted!, 'report', '').trim())
                  Text(
                    'Gửi lúc ${dateText(submitted['createdAt'])}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
      ],
    );
  }
}

List<Json> technicianHistory(Json detail) {
  return newestFirst(itemsOf(detail['history'] ?? []));
}

class TechnicianEvent extends StatelessWidget {
  const TechnicianEvent(this.event, {super.key});
  final Json event;
  @override
  Widget build(BuildContext context) {
    final action = switch (event['action']) {
      'STAFF_TASK_ASSIGNED' => 'Phân công công việc',
      'KIOSK_REMOVAL_TASK_ASSIGNED' => 'Phân công tháo dỡ kiosk',
      'STAFF_TASK_UPDATED' => 'Cập nhật công việc',
      'STAFF_TASK_EVIDENCE_ADDED' => 'Thêm ảnh minh chứng',
      'STAFF_TASK_INSTRUCTIONS_EDITED' => 'Cập nhật hướng dẫn',
      'STAFF_TASK_REASSIGNED' => 'Đổi người phụ trách',
      'STAFF_TASK_STOCKED' => 'Ghi nhận nạp hoa',
      _ => valueOf(event, 'action', 'Cập nhật công việc'),
    };
    final note = valueOf(event, 'report', '').trim();
    final status = [
      if (event['fromStatus'] != null) statusText(event['fromStatus']),
      if (event['toStatus'] != null) statusText(event['toStatus']),
    ].join(' → ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6, right: 10),
            child: Icon(Icons.circle, size: 9, color: forest),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  action,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  [
                    if (event['actorName'] != null) event['actorName'],
                    if (event['createdAt'] != null)
                      dateText(event['createdAt']),
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (status.isNotEmpty)
                  Text(
                    status,
                    style: const TextStyle(
                      color: forest,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (note.isNotEmpty) Text(note),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
