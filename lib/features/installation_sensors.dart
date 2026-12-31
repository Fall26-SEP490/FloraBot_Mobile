import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';

class InstallationSensors extends StatefulWidget {
  const InstallationSensors(
    this.api,
    this.path, {
    required this.readOnly,
    super.key,
  });
  final ApiClient api;
  final String path;
  final bool readOnly;
  @override
  State<InstallationSensors> createState() => _InstallationSensorsState();
}

class _InstallationSensorsState extends State<InstallationSensors> {
  late Future<List<Json>> rows = load();
  bool saving = false;
  Future<List<Json>> load() async => itemsOf(await widget.api.get(widget.path));
  bool ready(Json s) =>
      s['doorVerified'] == true &&
      s['presenceVerified'] == true &&
      s['enabled'] == true;
  Future<void> verify(Json slot) async {
    bool door = false, flower = false, enabled = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text("Kiểm tra ô ${slot['slotCode']}"),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                title: const Text('Đã kiểm tra cảm biến cửa'),
                value: door,
                onChanged: (v) => update(() {
                  door = v == true;
                  enabled = false;
                }),
              ),
              CheckboxListTile(
                title: const Text('Đã kiểm tra cảm biến hoa'),
                value: flower,
                onChanged: (v) => update(() {
                  flower = v == true;
                  enabled = false;
                }),
              ),
              CheckboxListTile(
                title: const Text('Bật giám sát cho ô'),
                value: enabled,
                onChanged: door && flower
                    ? (v) => update(() => enabled = v == true)
                    : null,
              ),
              if (slot['supportsManualRetry'] == true)
                const Text(
                  'Lưu cấu hình mới sẽ tắt quyền thử lại lệnh mở cửa của ô này.',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: enabled ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Lưu cấu hình'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await save("/${slot['slotId']}", {
        'doorVerified': door,
        'presenceVerified': flower,
        'enabled': enabled,
      });
    }
  }

  Future<void> configureRetry(Json slot) async {
    final enable = slot['supportsManualRetry'] != true;
    bool verified = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: Text("Quyền thử mở lại cửa ô ${slot['slotCode']}"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Thay đổi quyền này không mở cửa tủ.'),
              if (enable)
                CheckboxListTile(
                  title: const Text(
                    'Đã kiểm tra đúng bộ điều khiển và firmware hỗ trợ thử mở lại',
                  ),
                  value: verified,
                  onChanged: (v) => update(() => verified = v == true),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: enable && !verified
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: Text(
                enable ? 'Bật quyền thử mở lại' : 'Tắt quyền thử mở lại',
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await save("/${slot['slotId']}/manual-unlock-retry", {
        'enabled': enable,
        'firmwareVerified': verified,
      });
    }
  }

  Future<void> save(String suffix, Json payload) async {
    if (!mounted || widget.readOnly || saving) return;
    setState(() => saving = true);
    try {
      await widget.api.put(widget.path + suffix, payload);
      if (mounted) setState(() => rows = load());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is ApiError
                  ? e.message
                  : 'Chưa lưu được cấu hình. Vui lòng tải lại.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: FutureBuilder<List<Json>>(
      future: rows,
      builder: (context, snapshot) {
        final data = snapshot.data ?? [];
        final busy =
            saving || snapshot.connectionState == ConnectionState.waiting;
        return ExpansionTile(
          title: const Text('Cảm biến từng ô'),
          subtitle: Text(
            snapshot.hasError
                ? 'Chưa tải được cấu hình'
                : busy
                ? 'Đang cập nhật…'
                : data.isEmpty
                ? 'Chưa tìm thấy ô tủ'
                : '${data.where(ready).length}/${data.length} ô đã bật giám sát',
          ),
          children: [
            if (!snapshot.hasError)
              for (final slot in data)
                ListTile(
                  title: Text(slot['slotCode'].toString()),
                  subtitle: Text(
                    ready(slot)
                        ? "Đã bật giám sát\nThử mở lại cửa · ${slot['supportsManualRetry'] == true ? 'Bật' : 'Tắt'}"
                        : 'Chưa xác minh đủ',
                  ),
                  trailing: widget.readOnly
                      ? null
                      : TextButton(
                          onPressed: busy
                              ? null
                              : () => ready(slot)
                                    ? configureRetry(slot)
                                    : verify(slot),
                          child: Text(
                            ready(slot) ? 'Quyền thử lại' : 'Kiểm tra',
                          ),
                        ),
                ),
            TextButton(
              onPressed: busy ? null : () => setState(() => rows = load()),
              child: const Text('Tải lại cảm biến'),
            ),
          ],
        );
      },
    ),
  );
}
