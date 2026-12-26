import 'dart:async';
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/workspace_style.dart';

class KioskOverviewPage extends StatelessWidget {
  const KioskOverviewPage(this.api, this.session, this.kiosk, {super.key});
  final ApiClient api;
  final Session session;
  final Json kiosk;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      centerTitle: true,
      title: Text(
        kioskName(kiosk),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      ),
    ),
    body: ResourceView(
      load: () async {
        final rows = itemsOf(
          await api.get('/api/sellers/${session.sellerId}/kiosks'),
        );
        return rows.where((row) => row['id'] == kiosk['id']).firstOrNull ??
            (throw const ApiError(404, 'Không tìm thấy kiosk.'));
      },
      builder: (context, data, state) {
        final current = objectOf(data);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkspaceHero(
              title: kioskName(current),
              subtitle: 'Tủ hoa FloraBot',
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDDE6DF)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Thông tin kiosk',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: forest,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusChip(current['status']),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: Color(0xFFDDE6DF)),
                  const SizedBox(height: 14),
                  _KioskInfoLine(
                    icon: Icons.tag_rounded,
                    label: 'Mã kiosk',
                    value: valueOf(current, 'code', 'Chưa có mã'),
                  ),
                  const SizedBox(height: 14),
                  _KioskInfoLine(
                    icon: Icons.place_outlined,
                    label: 'Địa chỉ',
                    value: valueOf(current, 'address', 'Chưa có địa chỉ'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _FlowerPresencePanel(api, '${current['id']}'),
          ],
        );
      },
    ),
  );
}

class _KioskInfoLine extends StatelessWidget {
  const _KioskInfoLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFEDF5EF),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 18, color: forest),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF617267)),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: forest,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _FlowerPresencePanel extends StatefulWidget {
  const _FlowerPresencePanel(this.api, this.kioskId);
  final ApiClient api;
  final String kioskId;
  @override
  State<_FlowerPresencePanel> createState() => _FlowerPresencePanelState();
}

class _FlowerPresencePanelState extends State<_FlowerPresencePanel>
    with WidgetsBindingObserver {
  Timer? timer;
  Json? data;
  Object? error;
  bool reading = false;
  int tick = 0;
  bool get visible =>
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed) &&
      (ModalRoute.of(context)?.isCurrent ?? true);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(read());
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !visible) return;
      setState(() {});
      if (++tick % 5 == 0) unawaited(read());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && visible) {
      unawaited(read());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> read() async {
    if (reading) return;
    setState(() => reading = true);
    try {
      final result = objectOf(
        await widget.api.get('/api/kiosks/${widget.kioskId}/flower-presence'),
      );
      if (!mounted) return;
      setState(() {
        data = result;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = e);
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final observed = DateTime.tryParse('${data?['observedAt']}');
    final fresh = error == null && widget.api.telemetryIsFresh(data);
    final slots = data == null ? <Json>[] : itemsOf(data!['slots']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Cảm biến ô tủ',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: forest,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Đọc lại cảm biến',
              onPressed: reading ? null : read,
              icon: const Icon(Icons.refresh_rounded, size: 21),
            ),
          ],
        ),
        if (fresh)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(Icons.sensors_rounded, size: 16, color: forest),
                SizedBox(width: 6),
                Text(
                  'Đang nhận tín hiệu',
                  style: TextStyle(fontSize: 12, color: forest),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Text(
          observed == null
              ? 'Tự cập nhật mỗi 5 giây'
              : 'Lần đo: ${dateText(observed.toIso8601String())}',
          style: const TextStyle(
            fontSize: 12,
            height: 1.5,
            color: Color(0xFF617267),
          ),
        ),
        const SizedBox(height: 12),
        if (data == null && reading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        if (error != null)
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Chưa đọc được cảm biến.',
                  style: TextStyle(fontSize: 13, color: Color(0xFFB42318)),
                ),
              ),
              TextButton(
                onPressed: reading ? null : read,
                child: const Text('Thử lại'),
              ),
            ],
          ),
        if (data != null && slots.isEmpty)
          const Text(
            'Chưa có dữ liệu cảm biến cho các ô tủ.',
            style: TextStyle(fontSize: 13, color: Color(0xFF617267)),
          ),
        for (final slot in slots)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFDDE6DF)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Ô ${slot['slotCode']}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                ),
                Text(
                  !fresh || slot['hasFlowers'] == null
                      ? 'Chưa xác định'
                      : slot['hasFlowers'] == true
                      ? 'Có hoa'
                      : 'Không có hoa',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: !fresh || slot['hasFlowers'] == null
                        ? const Color(0xFF617267)
                        : slot['hasFlowers'] == true
                        ? forest
                        : const Color(0xFF925B0A),
                  ),
                ),
              ],
            ),
          ),
        if (data != null && !fresh && error == null)
          const Text(
            'Chờ tín hiệu cảm biến mới.',
            style: TextStyle(fontSize: 12, color: Color(0xFF925B0A)),
          ),
      ],
    );
  }
}
