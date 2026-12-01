import 'package:florabot_mobile/ui/common.dart';
import 'package:florabot_mobile/ui/vietnam_bank_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('bank field searches in a dropdown and saves the selected name', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final form = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: form,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: VietnamBankField(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(form.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'vcb');
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.text('Ngoại thương Việt Nam').last);
    await tester.pumpAndSettle();
    expect(controller.text, 'Ngoại thương Việt Nam');
    expect(form.currentState!.validate(), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Refund form sends the selected bank name', (tester) async {
    Map<String, String>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await askForm(context, 'Tài khoản nhận hoàn', [
                  const InputSpec(
                    'bank',
                    'Tên ngân hàng',
                    picker: pickVietnamBank,
                  ),
                ]);
              },
              child: const Text('Mở form'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở form'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextFormField, 'Tên ngân hàng'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Tìm theo tên hoặc mã ngân hàng'),
      'vcb',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ngoại thương Việt Nam'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(result, {'bank': 'Ngoại thương Việt Nam'});
  });
}
