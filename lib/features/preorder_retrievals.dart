import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

class PreorderRetrievalsPage extends StatefulWidget {
  const PreorderRetrievalsPage(this.api, this.session, {super.key});
  final ApiClient api;
  final Session session;
  @override State<PreorderRetrievalsPage> createState() => _PreorderRetrievalsPageState();
}

class _PreorderRetrievalsPageState extends State<PreorderRetrievalsPage> {
  late Future<List<Json>> rows = load();
  Future<List<Json>> load() async => itemsOf(await widget.api.get('/api/sellers/${widget.session.sellerId}/preorder-retrievals'));
  Future<void> refresh() async => setState(() => rows = load());
  Future<void> assign(Json item) async {
    final staff = itemsOf(await widget.api.get('/api/sellers/${widget.session.sellerId}/staff'));
    if (!mounted) return;
    final form = await askForm(context, 'Giao việc thu hồi', [
      InputSpec('assigneeId', 'Nhân viên shop', choices: {for (final member in staff) '${member['id']}': '${member['name']}'}),
      const InputSpec('instructions', 'Hướng dẫn', initial: 'Thu hồi bó hoa quá hạn, đưa về shop và đóng cửa tủ.', minLength: 10, lines: 3),
    ], submitLabel: 'Giao việc');
    if (form == null) return;
    await widget.api.post('/api/sellers/${widget.session.sellerId}/preorder-retrievals/${item['requestId']}/assignment', {
      'id': const Uuid().v4(), 'assigneeId': form['assigneeId'], 'instructions': form['instructions'],
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã giao việc thu hồi cho nhân viên shop.')));
      await refresh();
    }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Thu hồi hoa quá hạn')),
    body: RefreshIndicator(onRefresh: refresh, child: FutureBuilder<List<Json>>(
      future: rows,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return ListView(children: [const Padding(padding: EdgeInsets.all(20), child: Text('Chưa tải được danh sách. Kéo xuống để thử lại.'))]);
        final data = snapshot.data ?? [];
        if (data.isEmpty) return ListView(children: const [Padding(padding: EdgeInsets.all(20), child: Text('Không có hoa quá hạn cần thu hồi.'))]);
        return ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Khách quá 24 giờ chưa nhận', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: forest)),
          const SizedBox(height: 6), const Text('Không hoàn tiền tự động. Hãy giao nhân viên shop thu hồi hoa về cửa hàng.'), const SizedBox(height: 14),
          for (final row in data) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(valueOf(row, 'productName'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 6), Text('Đơn ${valueOf(row, 'orderCode')} · ${valueOf(row, 'kioskName')} · Ô ${valueOf(row, 'slotCode')}'),
            Text('Khách: ${valueOf(row, 'customerName')}'), const SizedBox(height: 12),
            if (row['state'] == 'ASSIGNED') Text('Đã giao cho ${valueOf(row, 'assigneeName', 'nhân viên shop')}', style: const TextStyle(color: forest, fontWeight: FontWeight.w700))
            else FilledButton.icon(onPressed: () => assign(row), icon: const Icon(Icons.assignment_outlined), label: const Text('Giao việc thu hồi')),
          ]))),
        ]);
      },
    )),
  );
}
