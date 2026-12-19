import 'dart:async';
import 'dart:typed_data';
import 'package:share_plus/share_plus.dart';
import 'seasonal_export.dart';
import 'seasonal_advice.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

DateTime _today() {
  final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
  return DateTime(vn.year, vn.month, vn.day);
}

String _date(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
String _display(DateTime date) => DateFormat('dd/MM/yyyy').format(date);
String _quantity(num value) => NumberFormat('#,##0.##', 'vi').format(value);

DateTime _responseDate(Object? value, DateTime fallback) =>
    (value is String ? DateTime.tryParse(value) : null) ?? fallback;

class _SalesMonth {
  _SalesMonth(this.month, DateTime historyStart, DateTime historyEnd)
    : start = month.isBefore(historyStart) ? historyStart : month,
      end = _lastDay(month).isAfter(historyEnd) ? historyEnd : _lastDay(month);

  static DateTime _lastDay(DateTime month) =>
      DateTime(month.year, month.month + 1, 0);

  final DateTime month, start, end;
  bool get covered => !start.isAfter(end);
  bool get partial => start != month || end != _lastDay(month);
  Map<Object, Json>? products;
  bool failed = false;
}

String forecastWarning(String message) {
  if (message.startsWith(
    'Forecasts represent observed sales/invoice frequency',
  )) {
    return 'Dự báo chỉ để tham khảo, có thể thấp hơn nhu cầu thực tế nếu từng hết hàng.';
  }
  if (message.startsWith('Annual seasonality is not validated')) {
    return 'Các dịp lễ và nhu cầu từng năm có thể thay đổi, nên số bán thực tế có thể khác dự báo.';
  }
  if (message.startsWith('Some products have insufficient history')) {
    return 'Cần ít nhất 70 ngày dữ liệu và 10 ngày có đơn để dự báo.';
  }
  if (message.startsWith('Poisson regression')) {
    return 'Một số mẫu hoa đang dùng cách ước tính theo ngày trong tuần.';
  }
  return message;
}

class InsightsPage extends StatefulWidget {
  const InsightsPage(this.api, this.session, {super.key});
  final ApiClient api;
  final Session session;
  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  late DateTime to = _today();
  late DateTime from = DateTime(to.year - 2, to.month + 1);
  late DateTime target = DateTime(to.year, to.month + 1);
  Json? sales, forecast;
  List<_SalesMonth> comparisonMonths = [];
  Object? salesError, forecastError;
  bool salesLoading = true, forecastLoading = false, exporting = false;
  int salesEpoch = 0, forecastEpoch = 0, tab = 0;
  String get base => '/api/sellers/${widget.session.sellerId}/ai';

  DateTime get minMonth => DateTime(to.year, to.month + 1);
  DateTime get maxMonth {
    final end = to.add(const Duration(days: 366));
    return DateTime(
      end.year > 2100 ? 2100 : end.year,
      end.year > 2100 ? 12 : end.month,
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(loadSales());
  }

  Future<void> loadSales() async {
    final epoch = ++salesEpoch;
    setState(() {
      salesLoading = true;
      salesError = null;
    });
    try {
      final result = objectOf(
        await widget.api.get(
          '$base/seasonal-sales?from=${_date(from)}&to=${_date(to)}',
        ),
      );
      if (mounted && epoch == salesEpoch) setState(() => sales = result);
    } catch (e) {
      if (mounted && epoch == salesEpoch) setState(() => salesError = e);
    } finally {
      if (mounted && epoch == salesEpoch) setState(() => salesLoading = false);
    }
  }

  Future<void> loadForecast() async {
    if (forecastLoading) return;
    final epoch = ++forecastEpoch;
    setState(() {
      forecastLoading = true;
      forecastError = null;
      forecast = null;
      comparisonMonths = [];
    });
    try {
      final result = objectOf(
        await widget.api.post('$base/seasonal-forecast', {
          'year': target.year,
          'month': target.month,
          'historyFrom': _date(from),
          'historyTo': _date(to),
        }),
      );
      if (!mounted || epoch != forecastEpoch) return;
      final start = _responseDate(result['historyStart'], from);
      final end = _responseDate(result['historyEnd'], to);
      final month = _responseDate(result['forecastStart'], target);
      final comparisons = [
        for (final yearsAgo in [2, 1])
          _SalesMonth(DateTime(month.year - yearsAgo, month.month), start, end),
      ];
      setState(() {
        forecast = result;
        comparisonMonths = comparisons;
      });
      if (itemsOf(result['products'] ?? []).isNotEmpty) {
        for (final comparison in comparisons.where((item) => item.covered)) {
          unawaited(loadComparison(comparison, epoch));
        }
      }
    } catch (e) {
      if (mounted && epoch == forecastEpoch) setState(() => forecastError = e);
    } finally {
      if (mounted && epoch == forecastEpoch) {
        setState(() => forecastLoading = false);
      }
    }
  }

  Future<void> loadComparison(_SalesMonth month, int epoch) async {
    try {
      final result = objectOf(
        await widget.api.get(
          '$base/seasonal-sales?from=${_date(month.start)}&to=${_date(month.end)}',
        ),
      );
      final products = {
        for (final item in itemsOf(result['products']))
          if (item['productId'] != null) item['productId'] as Object: item,
      };
      if (mounted && epoch == forecastEpoch) {
        setState(() => month.products = products);
      }
    } catch (_) {
      if (mounted && epoch == forecastEpoch) {
        setState(() => month.failed = true);
      }
    }
  }

  void clearForecast() {
    forecastEpoch++;
    forecast = null;
    comparisonMonths = [];
    forecastError = null;
    forecastLoading = false;
  }

  Future<void> pickRange() async {
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: from, end: to),
      firstDate: DateTime(2000),
      lastDate: _today(),
      helpText: 'Khoảng ngày thống kê',
      saveText: 'Áp dụng',
    );
    if (range == null || !mounted) return;
    if (range.end.difference(range.start).inDays + 1 > 1096) {
      message(context, 'Chọn khoảng ngày không quá 3 năm.');
      return;
    }
    if (range.start == from && range.end == to) return;
    setState(() {
      from = range.start;
      to = range.end;
      clearForecast();
      if (target.isBefore(minMonth) || target.isAfter(maxMonth)) {
        target = minMonth;
      }
    });
    await loadSales();
  }

  Future<void> pickMonth() async {
    var chosen = target;
    final result = await showModalBottomSheet<DateTime>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final months =
              [for (var m = 1; m <= 12; m++) DateTime(chosen.year, m)]
                  .where((m) => !m.isBefore(minMonth) && !m.isAfter(maxMonth))
                  .toList();
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Tháng dự báo',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: forest,
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  dropdownColor: Colors.white,
                  key: ValueKey(chosen.year),
                  initialValue: chosen.year,
                  decoration: const InputDecoration(labelText: 'Năm'),
                  items: [
                    for (var y = minMonth.year; y <= maxMonth.year; y++)
                      DropdownMenuItem(value: y, child: Text('$y')),
                  ],
                  onChanged: (year) {
                    if (year == null) return;
                    update(() {
                      chosen = DateTime(year, chosen.month);
                      if (chosen.isBefore(minMonth)) chosen = minMonth;
                      if (chosen.isAfter(maxMonth)) chosen = maxMonth;
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  dropdownColor: Colors.white,
                  key: ValueKey(chosen),
                  initialValue: chosen.month,
                  decoration: const InputDecoration(labelText: 'Tháng'),
                  items: [
                    for (final m in months)
                      DropdownMenuItem(
                        value: m.month,
                        child: Text('Tháng ${m.month}'),
                      ),
                  ],
                  onChanged: (month) {
                    if (month != null) {
                      update(() => chosen = DateTime(chosen.year, month));
                    }
                  },
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.pop(context, chosen),
                  child: const Text('Chọn tháng'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (result == null || !mounted || result == target) return;
    setState(() {
      target = result;
      clearForecast();
    });
  }

  Widget card(List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget loading() => const SizedBox(
    height: 180,
    child: Center(child: CircularProgressIndicator()),
  );

  Widget failure(Object error, VoidCallback retry) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      children: [
        Text('$error', style: const TextStyle(color: Color(0xFFB42318))),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: retry, child: const Text('Thử lại')),
      ],
    ),
  );

  Widget metric(String label, dynamic value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF617568)),
        ),
        const SizedBox(height: 5),
        Text(
          '$value',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: forest,
          ),
        ),
      ],
    ),
  );

  Future<void> exportSales() async {
    if (exporting) return;
    final start = _date(from), end = _date(to);
    setState(() => exporting = true);
    try {
      final csv =
          await widget.api.request(
                'GET',
                '$base/sales.csv?from=$start&to=$end',
                textResponse: true,
              )
              as String;
      final Uint8List bytes = seasonalExcel(csv);
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType:
                  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ),
          ],
          fileNameOverrides: ['doanh-so-$start-$end.xlsx'],
          sharePositionOrigin: box == null
              ? const Rect.fromLTWH(0, 0, 1, 1)
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (e) {
      if (mounted) message(context, '$e');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Widget salesView() {
    if (salesLoading) return loading();
    if (salesError != null) return failure(salesError!, loadSales);
    final products = itemsOf(sales?['products'] ?? []);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card([
          Row(
            children: [
              metric('Hóa đơn', sales?['totalInvoices'] ?? 0),
              metric('Số bó đã bán', sales?['totalUnits'] ?? 0),
            ],
          ),
        ]),
        if (products.isEmpty)
          card([const Text('Chưa có giao dịch trong khoảng ngày này.')]),
        if (products.isNotEmpty)
          card([
            const Text(
              'Theo mẫu hoa',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: forest,
              ),
            ),
            for (final product in products)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      valueOf(product, 'name'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${product['totalInvoices'] ?? 0} hóa đơn · ${product['totalUnits'] ?? 0} bó',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF617568),
                      ),
                    ),
                  ],
                ),
              ),
          ]),
      ],
    );
  }

  Widget forecastView() {
    final warnings = (forecast?['warnings'] as List? ?? [])
        .map((w) => forecastWarning('$w'))
        .toSet();
    final products = itemsOf(forecast?['products'] ?? []);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card([
          const Text(
            'Tháng dự báo',
            style: TextStyle(fontSize: 12, color: Color(0xFF617568)),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: pickMonth,
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: Text(DateFormat('MM/yyyy').format(target)),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: forecastLoading ? null : loadForecast,
                child: const Text('Xem dự báo'),
              ),
            ],
          ),
        ]),
        if (forecastLoading)
          loading()
        else if (forecastError != null)
          failure(forecastError!, loadForecast)
        else if (forecast == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Chọn tháng rồi bấm Xem dự báo để ước tính số bó bán trong cả tháng.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF617568)),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(
              'Kỳ dự báo: tháng ${DateFormat('MM/yyyy').format(target)}',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: forest,
              ),
            ),
          ),
          if (warnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final warning in warnings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        warning,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: Color(0xFF925B0A),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (products.isEmpty)
            card([const Text('Chưa có mẫu hoa để dự báo.')]),
          for (final product in products)
            card([
              StatusHeading(
                title: Text(
                  valueOf(product, 'name'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                    color: forest,
                  ),
                ),
                status: Text(
                  product['forecastUnits'] == null
                      ? (_serviceDown(product)
                            ? 'Tạm ngưng dự báo'
                            : 'Chưa đủ dữ liệu')
                      : 'Dự kiến bán trong tháng',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF925B0A),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (product['forecastUnits'] != null)
                Text(
                  '≈ ${NumberFormat.decimalPattern('vi').format((product['forecastUnits'] as num).round())} bó',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: forest,
                  ),
                ),
              if (_reference(product) case final String reference)
                Text(reference),
              Text(
                'Lịch sử · ${product['observedUnits'] ?? 0} bó đã bán · ${product['observedInvoiceCount'] ?? 0} hóa đơn',
                style: const TextStyle(fontSize: 12, color: Color(0xFF617568)),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                shape: const Border(),
                collapsedShape: const Border(),
                title: const Text(
                  'Vì sao có kết quả này?',
                  style: TextStyle(fontSize: 13, color: forest),
                ),
                children: [forecastExplanation(product)],
              ),
            ]),
        ],
      ],
    );
  }

  bool _serviceDown(Json product) =>
      product['modelStatus'] == 'SERVICE_UNAVAILABLE' ||
      (product['explanation']?.toString().startsWith(
            'Dịch vụ dự báo tạm thời không khả dụng',
          ) ??
          false);

  String? _reference(Json product) {
    if (product['forecastUnits'] != null) return null;
    final units = <num>[];
    final since = DateTime.tryParse(
      product['availableSince']?.toString() ?? '',
    );
    for (final m in comparisonMonths) {
      if (!m.covered ||
          m.partial ||
          m.failed ||
          (since != null && since.isAfter(m.start))) {
        continue;
      }
      final value = m.products?[product['productId']]?['totalUnits'];
      if (value is num && value.isFinite && value >= 0) units.add(value);
    }
    if (units.isEmpty) {
      return null;
    }
    final avg = units.reduce((a, b) => a + b) / units.length;
    final label = units.length == 1
        ? 'Đã bán cùng tháng'
        : 'Trung bình cùng tháng';
    return '$label · ${_quantity(avg)} bó (lịch sử bán hàng). Kiểm tra tồn kho và đơn đã nhận trước khi làm thêm.';
  }

  Widget forecastExplanation(Json product) {
    final historyStart = _responseDate(forecast?['historyStart'], from);
    final historyEnd = _responseDate(forecast?['historyEnd'], to);
    final units = product['observedUnits'] as num? ?? 0;
    final orders = product['observedInvoiceCount'] as num? ?? 0;
    final estimatedOrders = product['forecastInvoiceCount'] as num?;
    final estimatedUnits = product['forecastUnits'] as num?;
    const detailStyle = TextStyle(fontSize: 13, height: 1.5);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Dữ liệu dùng để dự báo: ${_display(historyStart)} – ${_display(historyEnd)}.',
            style: detailStyle,
          ),
          Text(
            'Mẫu này đã bán ${_quantity(units)} bó qua ${_quantity(orders)} đơn trong kỳ.',
            style: detailStyle,
          ),
          const SizedBox(height: 8),
          const Text(
            'Số bán cùng tháng của hai năm trước',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          for (final month in comparisonMonths)
            Text(
              _comparisonText(month, product['productId']),
              style: detailStyle,
            ),
          const SizedBox(height: 8),
          if (estimatedUnits == null)
            Text(
              _serviceDown(product)
                  ? 'Tạm thời chưa kết nối được dịch vụ dự báo. Hãy thử lại sau.'
                  : 'Nếu mẫu có ít lịch sử bán, hãy chọn khoảng ngày dài hơn hoặc xem gợi ý bán theo dịp.',
              style: detailStyle,
            )
          else ...[
            const Text(
              'Hệ thống ước tính số đơn trong tháng từ lịch sử bán, rồi nhân với số bó trung bình mỗi đơn.',
              style: detailStyle,
            ),
            const Text(
              'Số bó dự kiến = số đơn dự kiến × (số bó đã bán ÷ số đơn trong kỳ)',
              style: detailStyle,
            ),
            if (estimatedOrders != null && orders > 0)
              Text(
                '${_quantity(estimatedOrders)} đơn × (${_quantity(units)} bó ÷ ${_quantity(orders)} đơn) ≈ ${_quantity(estimatedUnits)} bó',
                style: detailStyle.copyWith(fontWeight: FontWeight.w700),
              ),
            const Text(
              'Thẻ dự báo làm tròn đến số bó nguyên. Dùng con số này để tham khảo khi chuẩn bị hàng.',
              style: detailStyle,
            ),
          ],
        ],
      ),
    );
  }

  String _comparisonText(_SalesMonth month, Object? productId) {
    final label = 'Tháng ${month.month.month}/${month.month.year}';
    if (!month.covered) return '$label · Ngoài kỳ dữ liệu';
    if (month.failed) return '$label · Chưa tải được số bán';
    final products = month.products;
    if (products == null) return '$label · Đang tải số bán…';
    if (productId == null) return '$label · Không có số bán theo mẫu';
    final sale = products[productId];
    final units = sale?['totalUnits'] as num? ?? 0;
    final orders = sale?['totalInvoices'] as num? ?? 0;
    final dates = month.partial
        ? ' (${_display(month.start)} – ${_display(month.end)})'
        : '';
    return '$label$dates · ${_quantity(units)} bó · ${_quantity(orders)} đơn';
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: tab == 0
        ? loadSales
        : () async {
            if (forecast != null || forecastError != null) await loadForecast();
          },
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        card([
          const Text(
            'Khoảng ngày thống kê',
            style: TextStyle(fontSize: 12, color: Color(0xFF617568)),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: pickRange,
            icon: const Icon(Icons.date_range_outlined, size: 18),
            label: Text(
              '${_display(from)} – ${_display(to)}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ]),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('Doanh số')),
            ButtonSegment(value: 1, label: Text('Dự báo')),
          ],
          selected: {tab},
          showSelectedIcon: false,
          onSelectionChanged: (values) => setState(() => tab = values.first),
        ),
        const SizedBox(height: 14),
        if (tab == 0) ...[
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: exporting ? null : exportSales,
              icon: const Icon(Icons.download_outlined),
              label: Text(exporting ? 'Đang tạo Excel…' : 'Xuất Excel'),
            ),
          ),
          salesView(),
        ] else ...[
          forecastView(),
          SeasonalAdvicePanel(
            widget.api,
            '$base/seasonal-advice?year=${target.year}&month=${target.month}&historyFrom=${_date(from)}&historyTo=${_date(to)}',
          ),
        ],
      ],
    ),
  );
}
