import 'dart:async';
import 'lease_review.dart';

import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/location_picker.dart';
import 'personal_refund_profile.dart';

const rentalBoardPath = '/api/kiosk-rentals';

Future<Json> readRentalBoard(ApiClient api) async {
  const keys = ['types', 'requests', 'acceptances', 'units'];
  final result = <String, dynamic>{};
  for (var page = 1; page <= 1000; page++) {
    final data = objectOf(
      await api.get(
        page == 1 ? rentalBoardPath : '$rentalBoardPath?page=$page',
      ),
    );
    if (page == 1) result.addAll(data);
    for (final key in keys) {
      if (page == 1) {
        result[key] = <dynamic>[];
      }
      (result[key] as List).addAll(data[key] as List? ?? const []);
    }
    if (!keys.any((key) => data['${key}HasMore'] == true)) return result;
  }
  throw const ApiError(400, 'Chưa tải hết danh sách thuê tủ.');
}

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
  late final Future<dynamic> board = readRentalBoard(widget.api);
  String? areaId;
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
          final latest = objectOf(await readRentalBoard(widget.api));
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
        if (widget.customer) ...{'shop': 'Tên shop', 'email': 'Email'},
        'note': 'Ghi chú (tùy chọn)',
      },
    };
    final slots = (item['slots'] as num?)?.toInt() ?? 0;
    final body = <String, dynamic>{
      if (!rename && areaId != null) 'areaId': areaId,
      'action': rename ? 'rename' : 'request',
      'id': item['id'],
      if (!rename) 'walk': slots ~/ 2,
    };
    String fieldValue(String key, String? input) {
      final value = input?.trim() ?? '';
      return key == 'phone' ? value.replaceFirst(RegExp(r'^\+84'), '0') : value;
    }

    return Form(
      child: Builder(
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final f in fields.entries)
              if (f.key == 'address')
                _RentalAddressField(
                  enabled: !sending,
                  onSaved: (value) {
                    final text = value.address!.trim();
                    body['address'] = text;
                    body['lat'] = value.point.latitude;
                    body['lng'] = value.point.longitude;
                    final parts = text
                        .split(',')
                        .map((e) => e.trim())
                        .where(
                          (e) => ![
                            'việt nam',
                            'vietnam',
                            '',
                          ].contains(e.toLowerCase()),
                        );
                    final city = parts.lastOrNull ?? 'VN';
                    body['region'] = city.contains('Hồ Chí Minh')
                        ? 'HCM'
                        : city.contains('Hà Nội')
                        ? 'HN'
                        : city.contains('Đà Nẵng')
                        ? 'DN'
                        : city;
                  },
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextFormField(
                    initialValue: rename ? item['name'] as String? : null,
                    decoration: InputDecoration(
                      labelText: f.value,
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType: f.key == 'phone'
                        ? TextInputType.phone
                        : TextInputType.text,
                    validator: (v) {
                      final value = fieldValue(f.key, v);
                      if (value.isEmpty &&
                          f.key != 'note' &&
                          (rename || f.key != 'name')) {
                        return 'Vui lòng nhập thông tin';
                      }
                      if (f.key == 'phone' &&
                          !RegExp(r'^0[35789][0-9]{8}$').hasMatch(value)) {
                        return 'Nhập số điện thoại bắt đầu bằng 0 hoặc +84';
                      }
                      return null;
                    },
                    onSaved: (v) => body[f.key] = fieldValue(f.key, v),
                  ),
                ),
            if (!rename)
              Text(
                'Mặc định ${slots ~/ 2} ô bán tại chỗ · ${slots - slots ~/ 2} ô đặt trước. Sau khi nhận tủ, chủ shop có thể tự đổi loại ô trống.',
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      final state = Form.of(ctx);
                      if (!state.validate()) return;
                      state.save();
                      if (rename) {
                        if (await confirm(
                              ctx,
                              'Lưu tên mới?',
                              body['name'].toString(),
                            ) &&
                            mounted) {
                          await send(body);
                        }
                        return;
                      }
                      final accepted = await showLeaseReview(ctx, item, body);
                      if (accepted == true && mounted) {
                        await send({
                          ...body,
                          'contractAccepted': true,
                          'contractVersion': leaseV1['version'],
                          'fee': item['fee'],
                          'slots': slots,
                          'typeName': item['name'],
                        });
                      }
                    },
              child: Text(rename ? 'Lưu tên' : 'Xem hợp đồng và nộp hồ sơ'),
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
      final areas = itemsOf(data['areas'] ?? []);
      final regional = data['regional'] == true;
      final chosen = areas.where((a) => a['id'] == areaId).firstOrNull;
      final stock = objectOf(chosen?['stock'] ?? <String, dynamic>{});
      final types = itemsOf(data['types'] ?? [])
          .where((t) => !regional || chosen != null)
          .map(
            (t) => <String, dynamic>{
              ...t,
              if (regional) 'available': stock[t['id']] ?? 0,
            },
          );
      final remaining = types
          .where((t) => t['enabled'] != false)
          .fold<int>(
            0,
            (sum, t) => sum + (t['available'] as num? ?? 0).toInt(),
          );
      final rows = itemsOf(data['requests'] ?? []);
      final pending = rows.where((x) => x['state'] == 'WAITING').firstOrNull;
      final latest = rows.firstOrNull;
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
          RefundProfilePreview(widget.api),
          if (pending == null && latest?['state'] == 'REJECTED') ...[
            Text('Yêu cầu thuê ${latest!['typeName']} chưa được duyệt'),
            if (valueOf(latest, 'reason', '').isNotEmpty)
              Text('Lý do từ quản lý: ${latest['reason']}'),
          ],
          if (pending == null && latest?['state'] == 'EXPIRED')
            const Text('Đã hết thời gian giữ tủ. Hãy chọn lại loại tủ.'),
          if (pending != null) ...[
            Text(
              "Chờ duyệt · ${pending['typeName']}",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text("${pending['address']} · ${pending['phone']}"),
            if (pending['walk'] != null)
              Text("${pending['walk']} ô bán tại chỗ"),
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
            Text(
              regional
                  ? 'Chọn khu vực lắp đặt rồi chọn loại tủ. Sau khi được duyệt, bạn có 24 giờ để thanh toán.'
                  : 'Chọn loại tủ. Sau khi quản lý duyệt, bạn có 24 giờ để thanh toán theo giá đã chốt.',
            ),
            if (regional && areas.isEmpty)
              const InfoBox('Chưa có khu vực nhận hồ sơ.'),
            if (regional && areas.isNotEmpty)
              DropdownButtonFormField<String>(
                key: ValueKey(chosen?['id']),
                initialValue: chosen?['id'] as String?,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Khu vực lắp đặt'),
                items: [
                  for (final a in areas)
                    DropdownMenuItem(
                      value: a['id'] as String,
                      child: Text(a['name'].toString()),
                    ),
                ],
                onChanged: sending ? null : (v) => setState(() => areaId = v),
              ),
            if (regional && chosen != null)
              InfoBox(
                remaining > 0
                    ? "${chosen['name']} còn $remaining tủ. Quản lý sẽ chọn tủ cụ thể khi duyệt hồ sơ."
                    : 'Khu vực này đã hết tủ. Vui lòng chọn khu vực khác.',
              ),
            for (final t in types)
              Card(
                child: ExpansionTile(
                  key: ValueKey((areaId, t['id'])),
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
            if (types.isEmpty) const Text('Tạm ngừng nhận hồ sơ mới.'),
          ],
        ],
      );
    },
  );
}

class _RentalAddressField extends StatefulWidget {
  const _RentalAddressField({required this.enabled, required this.onSaved});

  final bool enabled;
  final ValueChanged<KioskLocation> onSaved;

  @override
  State<_RentalAddressField> createState() => _RentalAddressFieldState();
}

class _RentalAddressFieldState extends State<_RentalAddressField> {
  final address = TextEditingController();
  KioskLocation? selected;

  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  Future<void> chooseAddress() async {
    final location = await Navigator.of(context).push<KioskLocation>(
      MaterialPageRoute(
        builder: (_) =>
            KioskLocationPicker(initialAddress: address.text.trim()),
      ),
    );
    if (!mounted || location?.address == null) return;
    address.text = location!.address!;
    setState(() => selected = location);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: address,
          enabled: widget.enabled,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: 'Địa chỉ lắp đặt',
            border: OutlineInputBorder(),
            counterText: '',
          ),
          validator: (value) => (value ?? '').trim().isEmpty
              ? 'Vui lòng nhập địa chỉ lắp đặt'
              : selected == null
              ? 'Hãy chọn vị trí trên bản đồ'
              : null,
          onChanged: (_) => setState(() => selected = null),
          onSaved: (_) => widget.onSaved(selected!),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: widget.enabled ? chooseAddress : null,
          icon: const Icon(Icons.place_outlined),
          label: Text(
            selected == null
                ? 'Chọn trên bản đồ'
                : 'Đã chọn vị trí · Chỉnh lại',
          ),
        ),
      ],
    ),
  );
}
