import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/vietnam_bank_picker.dart';

Future<void> openPersonalRefundProfile(BuildContext context, ApiClient api) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Hồ sơ cá nhân')),
          body: _PersonalRefundProfile(api),
        ),
      ),
    );

class _PersonalRefundProfile extends StatelessWidget {
  const _PersonalRefundProfile(this.api);

  final ApiClient api;

  @override
  Widget build(BuildContext context) => ResourceView(
    load: () async {
      final profile = objectOf(await api.get('/api/account/profile'));
      final bank = profile['bank'] as Json?;
      return {
        'fullName': profile['fullName'],
        'phone': profile['phone'],
        'address': profile['address'],
        'bankName': bank?['bankName'],
        'accountHolder': bank?['accountHolder'],
        'accountLast4': bank?['accountLast4'],
        'bankStatus': bank?['status'],
      };
    },
    builder: (context, data, state) {
      final profile = objectOf(data);
      final suffix = valueOf(profile, 'accountLast4', '');
      final needsUpdate = profile['bankStatus'] == 'NEEDS_UPDATE';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Thông tin nhận hoàn phí',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Quản lý vận hành dùng tài khoản này khi duyệt hoàn phí thuê kiosk.',
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Số điện thoại: ${valueOf(profile, 'phone', 'Chưa cập nhật')}',
                  ),
                  const SizedBox(height: 8),
                  if (suffix.isNotEmpty)
                    Text(
                      '${profile['bankName']} · ${profile['accountHolder']} · ••••$suffix',
                    )
                  else
                    const Text('Chưa có tài khoản ngân hàng cá nhân.'),
                  if (needsUpdate)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: InfoBox(
                        'Vui lòng nhập lại số tài khoản để dùng khi hoàn phí.',
                        warning: true,
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: state.busy
                        ? null
                        : () async {
                            final input = await askForm(
                              context,
                              'Cập nhật thông tin nhận hoàn',
                              [
                                InputSpec(
                                  'phone',
                                  'Số điện thoại',
                                  initial: valueOf(profile, 'phone', ''),
                                ),
                                InputSpec(
                                  'bankName',
                                  'Tên ngân hàng',
                                  initial: valueOf(profile, 'bankName', ''),
                                  picker: pickVietnamBank,
                                ),
                                InputSpec(
                                  'accountHolder',
                                  'Tên chủ tài khoản',
                                  initial: valueOf(
                                    profile,
                                    'accountHolder',
                                    '',
                                  ),
                                ),
                                const InputSpec(
                                  'accountNumber',
                                  'Số tài khoản ngân hàng',
                                  minLength: 4,
                                ),
                              ],
                              submitLabel: 'Lưu thông tin',
                            );
                            if (input == null || !context.mounted) return;
                            await state.run(() async {
                              await api.put('/api/account/profile', {
                                'fullName': profile['fullName'],
                                'address': profile['address'],
                                'phone': input['phone'],
                                'bank': {
                                  'bankName': input['bankName'],
                                  'accountHolder': input['accountHolder'],
                                  'accountNumber': input['accountNumber'],
                                },
                              });
                              if (context.mounted) {
                                message(context, 'Đã cập nhật hồ sơ cá nhân.');
                              }
                            });
                          },
                    child: const Text('Cập nhật thông tin'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class RefundProfilePreview extends StatefulWidget {
  const RefundProfilePreview(this.api, {super.key});
  final ApiClient api;
  @override
  State<RefundProfilePreview> createState() => _RefundProfilePreviewState();
}

class _RefundProfilePreviewState extends State<RefundProfilePreview> {
  late Future<String> preview = load();

  Future<String> load() async {
    final profile = objectOf(await widget.api.get('/api/account/profile'));
    final bank = profile['bank'] as Json?;
    final name = bank?['bankName']?.toString().trim() ?? '';
    final holder = bank?['accountHolder']?.toString().trim() ?? '';
    final suffix = bank?['accountLast4']?.toString().trim() ?? '';
    if (name.isEmpty || holder.isEmpty || suffix.length != 4) {
      return 'Chưa có đủ thông tin ngân hàng.';
    }
    return '$name · •••• $suffix\n$holder';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Tài khoản nhận hoàn phí',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      FutureBuilder<String>(
        future: preview,
        builder: (context, snapshot) => Text(
          snapshot.hasError
              ? 'Chưa tải được thông tin ngân hàng.'
              : snapshot.data ?? 'Đang tải thông tin ngân hàng…',
        ),
      ),
      const Text('Thông tin trong hồ sơ cá nhân được dùng khi duyệt hoàn phí.'),
      TextButton(
        onPressed: () async {
          await openPersonalRefundProfile(context, widget.api);
          if (mounted) setState(() => preview = load());
        },
        child: const Text('Mở hồ sơ cá nhân'),
      ),
    ],
  );
}
