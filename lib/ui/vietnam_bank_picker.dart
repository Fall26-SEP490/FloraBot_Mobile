import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<String?> pickVietnamBank(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _BankPicker());

String _fold(String value) {
  var result = value.toLowerCase();
  const accents = {
    'àáạảãâầấậẩẫăằắặẳẵ': 'a',
    'èéẹẻẽêềếệểễ': 'e',
    'ìíịỉĩ': 'i',
    'òóọỏõôồốộổỗơờớợởỡ': 'o',
    'ùúụủũưừứựửữ': 'u',
    'ỳýỵỷỹ': 'y',
    'đ': 'd',
  };
  for (final entry in accents.entries) {
    result = result.replaceAll(RegExp('[${entry.key}]'), entry.value);
  }
  return result;
}

class _Bank {
  _Bank(this.name, this.code, String englishName)
    : search = _fold('$name $code $englishName');

  final String name, code, search;
}

List<_Bank>? _bankCache;

Future<List<_Bank>> _loadBanks() async {
  if (_bankCache != null) return _bankCache!;
  final json = await rootBundle.loadString(
    'assets/data/vietnam_bank_list.json',
  );
  return _bankCache = (jsonDecode(json) as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .map(
        (item) => _Bank(
          item['name'] as String,
          item['code'] as String? ?? '',
          item['nameEn'] as String? ?? '',
        ),
      )
      .toList(growable: false);
}

class _BankPicker extends StatefulWidget {
  const _BankPicker();

  @override
  State<_BankPicker> createState() => _BankPickerState();
}

class _BankPickerState extends State<_BankPicker> {
  late Future<List<_Bank>> _banks = _loadBanks();
  String _search = '';

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 420,
      height: 470,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Chọn ngân hàng',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Tìm theo tên hoặc mã ngân hàng',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => _search = _fold(value)),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<_Bank>>(
                future: _banks,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: () => setState(() => _banks = _loadBanks()),
                        child: const Text('Chưa tải được danh sách. Thử lại'),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final tokens = _search.trim().split(RegExp(r'\s+'));
                  final matches = snapshot.data!
                      .where((bank) => tokens.every(bank.search.contains))
                      .toList();
                  if (matches.isEmpty) {
                    return const Center(
                      child: Text('Không tìm thấy ngân hàng.'),
                    );
                  }
                  return ListView.builder(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final bank = matches[index];
                      return ListTile(
                        title: Text(bank.name),
                        subtitle: bank.code.isEmpty ? null : Text(bank.code),
                        onTap: () => Navigator.pop(context, bank.name),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Search directly in the bank field; suggestions expand below the input.
class VietnamBankField extends StatefulWidget {
  const VietnamBankField({
    required this.controller,
    this.enabled = true,
    super.key,
  });
  final TextEditingController controller;
  final bool enabled;
  @override
  State<VietnamBankField> createState() => _VietnamBankFieldState();
}

class _VietnamBankFieldState extends State<VietnamBankField> {
  late final Future<List<_Bank>> banks = _loadBanks();
  @override
  Widget build(BuildContext context) => FutureBuilder<List<_Bank>>(
    future: banks,
    builder: (context, snapshot) {
      final entries = snapshot.data ?? <_Bank>[];
      return FormField<String>(
        validator: (_) =>
            entries.any((bank) => bank.name == widget.controller.text.trim())
            ? null
            : 'Chọn ngân hàng trong danh sách.',
        builder: (field) => DropdownMenu<_Bank>(
          controller: widget.controller,
          inputDecorationTheme: Theme.of(context).inputDecorationTheme.copyWith(
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              ),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.error,
                width: 2,
              ),
            ),
          ),
          enabled: widget.enabled && snapshot.hasData,
          width: MediaQuery.sizeOf(context).width - 32,
          menuHeight: 180,
          menuStyle: MenuStyle(
            backgroundColor: const WidgetStatePropertyAll(Colors.white),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            fixedSize: WidgetStatePropertyAll(
              Size(MediaQuery.sizeOf(context).width - 32, 180),
            ),
            maximumSize: WidgetStatePropertyAll(
              Size(MediaQuery.sizeOf(context).width - 32, 180),
            ),
          ),
          enableFilter: true,
          enableSearch: false,
          requestFocusOnTap: true,
          label: const Text('Ngân hàng'),
          hintText: snapshot.hasError
              ? 'Chưa tải được ngân hàng'
              : 'Nhập tên hoặc mã ngân hàng',
          errorText: field.errorText,
          filterCallback: (items, query) {
            final tokens = _fold(query).trim().split(RegExp(r'\s+'));
            return items
                .where((item) => tokens.every(item.value.search.contains))
                .toList();
          },
          dropdownMenuEntries: [
            for (final bank in entries)
              DropdownMenuEntry<_Bank>(
                value: bank,
                label: bank.name,
                labelWidget: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bank.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: Color(0xFF213D33),
                      ),
                    ),
                    if (bank.code.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        bank.code,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF65776E),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
          onSelected: (bank) {
            if (bank == null) return;
            widget.controller.text = bank.name;
            field.didChange(bank.name);
            FocusScope.of(context).unfocus();
          },
        ),
      );
    },
  );
}
