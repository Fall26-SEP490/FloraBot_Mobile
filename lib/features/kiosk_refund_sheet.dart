import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/vietnam_bank_picker.dart';

Future<bool?> showKioskRefundSheet(
  BuildContext context, {
  required Json application,
  required bool cancelling,
  required Future<void> Function(Map<String, String>) submit,
}) => showModalBottomSheet<bool>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  isDismissible: false,
  enableDrag: false,
  showDragHandle: false,
  builder: (_) => _KioskRefundSheet(application, cancelling, submit),
);

class _KioskRefundSheet extends StatefulWidget {
  const _KioskRefundSheet(this.application, this.cancelling, this.submit);

  final Json application;
  final bool cancelling;
  final Future<void> Function(Map<String, String>) submit;

  @override
  State<_KioskRefundSheet> createState() => _KioskRefundSheetState();
}

class _KioskRefundSheetState extends State<_KioskRefundSheet> {
  final form = GlobalKey<FormState>();
  late final fields = {
    if (widget.cancelling) 'reason': TextEditingController(),
    'bankName': TextEditingController(
      text: widget.application['bankName']?.toString(),
    ),
    'bankHolder': TextEditingController(
      text: widget.application['bankHolder']?.toString(),
    ),
    'bankAccountNumber': TextEditingController(),
    'contactPhone': TextEditingController(
      text: widget.application['phone']?.toString(),
    ),
  };
  bool pending = false;
  String? error;

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (pending || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      error = null;
      pending = true;
    });
    try {
      await widget.submit({
        for (final field in fields.entries) field.key: field.value.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        pending = false;
        error = failure is ApiError && failure.status == 409
            ? 'Hồ sơ đã đổi trạng thái hoặc đã được phê duyệt. Đóng bảng này và tải lại hồ sơ.'
            : 'Chưa lưu được yêu cầu. Kiểm tra thông tin và thử lại.';
      });
    }
  }

  Widget input(
    String key,
    String label, {
    int? maxLength,
    TextInputType? keyboard,
    String? Function(String)? validate,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      controller: fields[key],
      enabled: !pending,
      readOnly: key == 'bankName',
      onTap: key == 'bankName'
          ? () async {
              final bank = await pickVietnamBank(context);
              if (mounted && bank != null) fields[key]!.text = bank;
            }
          : null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: key == 'bankName' ? const Icon(Icons.expand_more) : null,
        counterText: '',
      ),
      maxLength: maxLength,
      maxLines: key == 'reason' ? 2 : 1,
      keyboardType: keyboard,
      validator: (value) {
        final text = (value ?? '').trim();
        return text.isEmpty
            ? 'Vui lòng nhập thông tin này.'
            : validate?.call(text);
      },
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !pending,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.cancelling
                            ? 'Hủy hồ sơ và yêu cầu hoàn phí'
                            : 'Tài khoản nhận hoàn phí',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Đóng',
                      onPressed: pending ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  widget.cancelling
                      ? 'Hồ sơ đã thanh toán. Nhập tài khoản để Quản trị viên có thể xử lý hoàn phí.'
                      : 'Thông tin có thể được cập nhật trước khi Quản trị viên phê duyệt.',
                ),
                if (widget.cancelling)
                  input(
                    'reason',
                    'Lý do hủy',
                    maxLength: 500,
                    validate: (v) =>
                        v.length < 5 ? 'Nhập ít nhất 5 ký tự.' : null,
                  ),
                input('bankName', 'Tên ngân hàng'),
                input('bankHolder', 'Tên chủ tài khoản', maxLength: 120),
                input(
                  'bankAccountNumber',
                  'Số tài khoản ngân hàng',
                  maxLength: 34,
                  validate: (v) => RegExp(r'^[a-zA-Z0-9]{4,34}$').hasMatch(v)
                      ? null
                      : 'Nhập 4 đến 34 ký tự chữ hoặc số.',
                ),
                input(
                  'contactPhone',
                  'Số điện thoại liên hệ',
                  keyboard: TextInputType.phone,
                  validate: (v) =>
                      RegExp(r'^(0|\+84)[35789][0-9]{8}$').hasMatch(v)
                      ? null
                      : 'Nhập số di động bắt đầu bằng 0 hoặc +84.',
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  InfoBox(error!, warning: true),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: pending ? null : save,
                  child: Text(
                    pending
                        ? 'Đang gửi…'
                        : widget.cancelling
                        ? 'Xác nhận hủy'
                        : 'Lưu thông tin',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
