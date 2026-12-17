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
