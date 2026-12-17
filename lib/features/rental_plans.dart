import 'dart:async';

import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

const rentalBoardPath = '/api/kiosk-rentals';

class RentalPlans extends StatefulWidget {
  const RentalPlans(
    this.api,
    this.customer,
    this.legacy,
    this.refresh, {
    this.history,
    super.key,
  });
  final ApiClient api;
  final bool customer;
  final WidgetBuilder legacy;
  final Widget? history;
  final Future<void> Function() refresh;
  @override
  State<RentalPlans> createState() => _RentalPlansState();
}

class _RentalPlansState extends State<RentalPlans> {
  late final Future<dynamic> board = widget.api.get(rentalBoardPath);
  bool sending = false;
  String? error;
  Timer? pendingTimer;

  @override
  void initState() {
    super.initState();
    unawaited(watchPending());
  }

  Future<void> watchPending() async {
    try {
      final data = objectOf(await board);
      final pending = itemsOf(
        data['requests'] ?? [],
      ).where((row) => row['state'] == 'WAITING').firstOrNull;
      if (pending == null || !mounted) return;
      pendingTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
        if (sending ||
            !(ModalRoute.of(context)?.isCurrent ?? true) ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.paused) {
          return;
        }
        try {
          final latest = objectOf(await widget.api.get(rentalBoardPath));
          if (mounted &&
              !sending &&
              !itemsOf(latest['requests'] ?? []).any(
                (row) =>
                    row['id'] == pending['id'] && row['state'] == 'WAITING',
              )) {
            pendingTimer?.cancel();
            await widget.refresh();
          }
        } catch (_) {
          // Keep the last known request while the board is unavailable.
        }
      });
    } catch (_) {
      // The builder reports board errors and offers a retry.
    }
  }

  @override
  void dispose() {
    pendingTimer?.cancel();
    super.dispose();
  }

  Future<void> send(Json body) async {
    if (sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.api.post(rentalBoardPath, body);
      if (!mounted) return;
      message(
        context,
        body['action'] == 'request'
            ? 'Đã gửi hồ sơ chờ duyệt.'
            : 'Đã cập nhật.',
      );
      await widget.refresh();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Widget form(Json item, {bool rename = false}) {
    final fields = <String, String>{
      'name': rename ? 'Tên hiển thị' : 'Tên tủ mong muốn (tùy chọn)',
      if (!rename) ...{
        'phone': 'Số điện thoại',
        'address': 'Địa chỉ lắp đặt',
        if (widget.customer) ...{
          'shop': 'Tên shop',
          'email': 'Email',
          'bank': 'Ngân hàng',
          'holder': 'Chủ tài khoản',
          'account': 'Số tài khoản',
        },
        'note': 'Ghi chú (tùy chọn)',
      },
    };
    final slots = (item['slots'] as num?)?.toInt() ?? 0;
    final body = <String, dynamic>{
      'action': rename ? 'rename' : 'request',
      'id': item['id'],
    };
    return Form(
      child: Builder(
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final f in fields.entries)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  initialValue: rename ? item['name'] as String? : null,
                  decoration: InputDecoration(
                    labelText: f.value,
                    border: const OutlineInputBorder(),
                  ),
                  keyboardType: ['account', 'phone'].contains(f.key)
                      ? TextInputType.phone
                      : TextInputType.text,
                  validator: (v) {
                    final value = v?.trim() ?? '';
                    if (value.isEmpty &&
                        f.key != 'note' &&
                        (rename || f.key != 'name')) {
                      return 'Vui lòng nhập thông tin';
                    }
                    if (f.key == 'phone' &&
                        !RegExp(r'^0[35789][0-9]{8}$').hasMatch(value)) {
                      return 'Nhập số điện thoại gồm 10 chữ số';
                    }
                    return null;
                  },
                  onSaved: (v) => body[f.key] = v?.trim(),
                ),
              ),
            if (!rename)
              DropdownButtonFormField<int>(
                initialValue: slots ~/ 2,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Cách chia ô'),
                items: [
                  for (var i = 0; i <= slots; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text('$i tại chỗ · ${slots - i} đặt trước'),
                    ),
                ],
                onChanged: (_) {},
                onSaved: (v) => body['walk'] = v,
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      final state = Form.of(ctx);
                      if (!state.validate()) return;
                      state.save();
                      if (await confirm(
                            ctx,
                            rename ? 'Lưu tên mới?' : 'Gửi hồ sơ thuê?',
                            rename
                                ? body['name'].toString()
                                : '${item['name']} · ${money(item['fee'])}/năm. Bạn chỉ thanh toán khi quản lý duyệt.',
                          ) &&
                          mounted) {
                        await send(body);
                      }
                    },
              child: Text(rename ? 'Lưu tên' : 'Gửi hồ sơ chờ duyệt'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: board,
    builder: (ctx, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snapshot.error is ApiError &&
          (snapshot.error as ApiError).status == 404) {
        return widget.legacy(ctx);
      }
      if (snapshot.hasError) {
        return TextButton(
          onPressed: widget.refresh,
          child: const Text('Chưa tải được kho tủ. Thử lại'),
        );
      }
      final data = snapshot.data is Map
          ? objectOf(snapshot.data)
          : <String, dynamic>{};
      final rows = itemsOf(data['requests'] ?? []);
      final pending = rows.where((x) => x['state'] == 'WAITING').firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sending) const LinearProgressIndicator(),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!widget.customer)
            for (final k in itemsOf(data['units'] ?? []))
              ExpansionTile(
                key: ValueKey(k['id']),
                title: Text("${k['name']} · ${k['code']}"),
                subtitle: Text(
                  k['nextFee'] == null
                      ? 'Đổi tên tủ đang thuê'
                      : "Đổi tên tủ · Giá gia hạn hiện tại ${money(k['nextFee'])}/năm",
                ),
                children: [form(k, rename: true)],
              ),
          if (widget.history != null) widget.history!,
          if (rows.firstOrNull?['state'] == 'REJECTED')
            Text("Hồ sơ bị từ chối. ${rows.first['reason']}"),
          if (rows.firstOrNull?['state'] == 'EXPIRED')
            const Text('Đã hết thời gian giữ tủ. Hãy chọn lại loại tủ.'),
          if (pending != null) ...[
            Text(
              "Chờ duyệt · ${pending['typeName']}",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text("${pending['address']} · ${pending['phone']}"),
            OutlinedButton(
              onPressed: widget.refresh,
              child: const Text('Kiểm tra kết quả'),
            ),
            TextButton(
              onPressed: sending
                  ? null
                  : () async {
                      if (await confirm(
                            context,
                            'Hủy yêu cầu thuê?',
                            pending['typeName'].toString(),
                          ) &&
                          mounted) {
                        await send({'action': 'cancel', 'id': pending['id']});
                      }
                    },
              child: const Text('Hủy yêu cầu'),
            ),
          ] else if (data['configured'] != true)
            const InfoBox('Tạm ngừng nhận hồ sơ mới.')
          else ...[
            const Text(
              'Chọn loại tủ. Sau khi quản lý duyệt, bạn có 24 giờ để thanh toán theo giá đã chốt.',
            ),
            for (final t in itemsOf(data['types']))
              Card(
                child: ExpansionTile(
                  key: ValueKey(t['id']),
                  enabled:
                      t['enabled'] != false &&
                      (t['available'] as num? ?? 0) > 0,
                  title: Text("${t['name']} · ${t['slots']} ô"),
                  subtitle: Text(
                    "${money(t['fee'])}/năm · ${t['enabled'] == false
                        ? 'Tạm ngừng'
                        : (t['available'] as num? ?? 0) <= 0
                        ? 'Hết hàng'
                        : 'Còn ${t['available']} tủ'}",
                  ),
                  childrenPadding: const EdgeInsets.all(14),
                  children: [
                    if ((t['image'] ?? '').toString().startsWith('https://'))
                      Image.network(
                        t['image'].toString(),
                        height: 128,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    Text((t['description'] ?? '').toString()),
                    form(t),
                  ],
                ),
              ),
            if (itemsOf(data['types']).isEmpty)
              const Text('Tạm ngừng nhận hồ sơ mới.'),
          ],
        ],
      );
    },
  );
}
