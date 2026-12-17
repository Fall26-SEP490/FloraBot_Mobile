import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';
import 'payment_qr.dart';
import 'rental_plans.dart';
import '../ui/vietnam_bank_picker.dart';
import 'personal_refund_profile.dart';
import 'subscriptions.dart' show rentalDate;

const applicationLabels = {
  'AWAITING_PAYMENT': 'Chờ thanh toán',
  'PAID_REVIEW': 'Chờ duyệt',
  'UNDER_REVIEW': 'Đang xem xét',
  'CONFIRMED': 'Chờ xếp lịch',
  'SCHEDULED': 'Đã xếp lịch',
  'INSTALLING': 'Đang lắp đặt',
  'AWAITING_HANDOVER': 'Chờ bàn giao',
  'ACTIVE': 'Đã bàn giao',
  'RETURNED': 'Đã trả tủ',
  'CANCELLED': 'Đã hủy',
  'REJECTED': 'Từ chối',
  'REFUND_PENDING': 'Chờ hoàn tiền',
  'REFUNDED': 'Đã hoàn tiền',
};

bool _inProgress(Json? app) =>
    app != null &&
    ![
      'RETURNED',
      'ACTIVE',
      'CANCELLED',
      'REJECTED',
      'REFUNDED',
    ].contains(app['status']);

class KioskApplicationPage extends StatefulWidget {
  const KioskApplicationPage(
    this.api,
    this.session, {
    this.onActivateShop,
    super.key,
  });
  final Future<void> Function()? onActivateShop;
  final ApiClient api;
  final Session session;
  @override
  State<KioskApplicationPage> createState() => _KioskApplicationPageState();
}

class _KioskApplicationPageState extends State<KioskApplicationPage>
    with WidgetsBindingObserver {
  final customerFields = {
    for (final key in [
      'shopName',
      'phone',
      'contactEmail',
      'bankName',
      'bankHolder',
      'bankAccountNumber',
    ])
      key: TextEditingController(),
  };
  bool get showPrevious =>
      application != null && (customer || application?['status'] != 'REFUNDED');
  bool get customer => widget.session.role == AppRole.customer;
  final form = GlobalKey<FormState>();
  Json? application, shop, paymentBooking;
  List<Json> offers = [];
  String? selectedId;
  Object? loadError, setupError;
  String? error, notice;
  bool loading = true,
      busy = false,
      accepted = false,
      polling = false,
      resumed = true;
  int epoch = 0;
  DateTime? bookingCheckedAt;
  Timer? timer;
  ApiClient get api => widget.api;
  String get currentPath => '/api/member/kiosk-applications/current';
  Json? get selected => offerById(offers, selectedId);
  bool get ready => setupError == null && selected != null;

  Json? offerById(List<Json> available, String? id) {
    for (final offer in available) {
      if (offer['id'] == id) return offer;
    }
    return null;
  }

  bool sameTerms(Json before, Json? after) =>
      after != null &&
      [
        'annualRentalPrice',
        'address',
        'walkInSlots',
        'preorderSlots',
      ].every((key) => before[key] == after[key]);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh());
    timer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (!mounted ||
          busy ||
          loading ||
          polling ||
          !resumed ||
          !_inProgress(application) ||
          !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }
      polling = true;
      final generation = ++epoch;
      try {
        final next = await readCurrent();
        if (!mounted || generation != epoch) return;
        if (!_inProgress(next) && !(customer && next?['status'] == 'ACTIVE')) {
          await refresh();
          return;
        }
        setState(() => application = next);
        final lastChecked = bookingCheckedAt;
        if (next?['status'] == 'AWAITING_PAYMENT' &&
            (lastChecked == null ||
                api.serverNow.difference(lastChecked) >=
                    const Duration(seconds: 30))) {
          await refreshPaymentBooking(next!, generation);
        }
      } catch (_) {
        /* Keep the last known status; explicit refresh exposes errors. */
      } finally {
        polling = false;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    resumed = state == AppLifecycleState.resumed;
    if (resumed &&
        mounted &&
        !busy &&
        !loading &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    epoch++;
    timer?.cancel();
    for (final controller in customerFields.values) {
      controller.clear();
      controller.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<Json?> readCurrent() async {
    try {
      return objectOf(await api.get(currentPath));
    } on ApiError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  Future<Json?> readPaymentBooking(Json app) async {
    try {
      final board = objectOf(await api.get(rentalBoardPath));
      return itemsOf(
        board['requests'] ?? [],
      ).where((booking) => booking['applicationId'] == app['id']).firstOrNull;
    } catch (_) {
      return paymentBooking?['applicationId'] == app['id']
          ? paymentBooking
          : null;
    }
  }

  Future<void> refreshPaymentBooking(Json app, int generation) async {
    bookingCheckedAt = api.serverNow;
    final booking = await readPaymentBooking(app);
    if (mounted && generation == epoch && application?['id'] == app['id']) {
      setState(() => paymentBooking = booking);
    }
  }

  bool bookingExpired(Json? booking) {
    final deadline = DateTime.tryParse('${booking?['deadline']}');
    return booking?['state'] == 'EXPIRED' ||
        (deadline != null && !deadline.isAfter(api.serverNow));
  }

  Future<void> refresh() async {
    final generation = ++epoch;
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      final current = await readCurrent();
      if (!mounted || generation != epoch) return;
      setState(() => application = current);
      if (current?['status'] == 'AWAITING_PAYMENT') {
        await refreshPaymentBooking(current!, generation);
        if (!mounted || generation != epoch) return;
      }
      if (_inProgress(current) ||
          (customer && current?['status'] == 'ACTIVE')) {
        return;
      }
      try {
        final result = await Future.wait([
          api.get('/api/kiosk-rental-inventory'),
          if (!customer) api.get('/api/me/shop'),
        ]);
        if (!mounted || generation != epoch) return;
        setState(() {
          final available = itemsOf(result[0]);
          final previous = selected;
          final current = offerById(available, selectedId);
          if (previous != null && !sameTerms(previous, current)) {
            accepted = false;
          }
          offers = available;
          if (current == null) selectedId = null;
          if (!customer) shop = objectOf(result[1]);
          setupError = null;
        });
      } catch (e) {
        if (mounted && generation == epoch) setState(() => setupError = e);
      }
    } catch (e) {
      if (mounted && generation == epoch) setState(() => loadError = e);
    } finally {
      if (mounted && generation == epoch) setState(() => loading = false);
    }
  }

  Future<void> action(Future<void> Function() run) async {
    if (busy) return;
    epoch++;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await run();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = switch (e is ApiError ? e.message : '$e') {
            'Seller is not active' ||
            'Seller is not eligible to request a kiosk' =>
              'Shop chưa đủ điều kiện thuê thêm kiosk. Kiểm tra trạng thái shop và kỳ thuê.',
            'Contact, location or bank profile is incomplete' ||
            'Shop, kiosk location or required bank profile is incomplete' =>
              customer
                  ? 'Kiểm tra thông tin liên hệ, địa chỉ kiosk và tài khoản nhận hoàn phí.'
                  : 'Kiểm tra thông tin liên hệ của shop và địa chỉ kiosk.',
            final message => message,
          },
        );
      }
      if (e is ApiError && (e.ambiguous || e.status == 409)) {
        accepted = false;
        if (mounted) await refresh();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() => action(() async {
    final chosen = selected;
    if (!form.currentState!.validate() ||
        chosen == null ||
        !ready ||
        !accepted) {
      return;
    }
    final current = await readCurrent();
    if (_inProgress(current)) {
      if (mounted) setState(() => application = current);
      return;
    }
    final available = itemsOf(await api.get('/api/kiosk-rental-inventory'));
    final latest = offerById(available, selectedId);
    if (!sameTerms(chosen, latest)) {
      if (mounted) {
        setState(() {
          offers = available;
          if (latest == null) selectedId = null;
          accepted = false;
          error = latest == null
              ? 'Tủ đã chọn không còn khả dụng.'
              : 'Thông tin tủ đã thay đổi. Kiểm tra và xác nhận lại.';
        });
      }
      return;
    }
    final Json created;
    try {
      created = objectOf(
        await api.post(
          customer
              ? '/api/member/kiosk-applications'
              : '/api/me/kiosk-applications',
          {
            if (customer)
              for (final entry in customerFields.entries)
                entry.key: entry.value.text.trim(),
            'kioskId': chosen['id'],
          },
        ),
      );
    } on ApiError catch (cause) {
      if (cause.status == 409 || cause.status == 404) {
        if (mounted) setState(() => accepted = false);
        await refresh();
      }
      rethrow;
    }
    if (mounted) {
      setState(() {
        application = created;
        accepted = false;
        if (customer) {
          for (final controller in customerFields.values) {
            controller.clear();
          }
        }
      });
    }
  });

  Future<void> pay(Json app) => action(() async {
    final current = await readCurrent();
    if (current?['id'] != app['id'] ||
        current?['status'] != 'AWAITING_PAYMENT') {
      if (mounted) setState(() => application = current);
      throw const ApiError(
        409,
        'Hồ sơ không còn chờ thanh toán. Vui lòng xem trạng thái mới.',
      );
    }
    final booking = await readPaymentBooking(app);
    if (!mounted) return;
    setState(() => paymentBooking = booking);
    if (bookingExpired(booking)) {
      throw const ApiError(409, 'Đã hết thời gian giữ tủ. Kiểm tra lại hồ sơ.');
    }
    final payment = objectOf(
      await api.post(
        '/api/member/kiosk-applications/${app['id']}/payment-link',
      ),
    );
    if (!mounted) return;
    await showPaymentQr(
      context,
      payment,
      checkStatus: () async {
        final latest = await readCurrent();
        if (latest?['id'] != app['id'] ||
            [
              'CANCELLED',
              'REJECTED',
              'REFUND_PENDING',
              'REFUNDED',
            ].contains(latest?['status'])) {
          return QrPaymentStatus.closed;
        }
        if (latest?['paymentStatus'] == 'SUCCEEDED' ||
            [
              'PAID_REVIEW',
              'UNDER_REVIEW',
              'CONFIRMED',
              'SCHEDULED',
              'INSTALLING',
              'AWAITING_HANDOVER',
              'ACTIVE',
            ].contains(latest?['status'])) {
          return QrPaymentStatus.paid;
        }
        return latest?['status'] == 'AWAITING_PAYMENT'
            ? QrPaymentStatus.pending
            : QrPaymentStatus.closed;
      },
    );
    if (mounted) await refresh();
  });

  Future<void> reconcile(Json app) => action(() async {
    final updated = objectOf(
      await api.post('/api/member/kiosk-applications/${app['id']}/reconcile'),
    );
    if (mounted) {
      setState(() {
        application = updated;
        notice = 'Đã cập nhật kết quả từ PayOS.';
      });
    }
  });

  Future<void> cancel(Json app) async {
    final reason = await askForm(context, 'Hủy hồ sơ thuê kiosk', [
      const InputSpec('reason', 'Lý do hủy', minLength: 5, lines: 3),
    ], submitLabel: 'Tiếp tục');
    if (reason == null || !mounted) return;
    if (reason['reason']!.length > 500) {
      message(context, 'Lý do tối đa 500 ký tự.');
      return;
    }
    final confirmed = await confirm(
      context,
      'Xác nhận hủy hồ sơ?',
      app['status'] == 'AWAITING_PAYMENT'
          ? 'Hủy hồ sơ thuê kiosk chưa thanh toán.'
          : customer
          ? 'Hồ sơ đã thanh toán sẽ được xử lý hoàn phí theo quy định.'
          : 'Quản lý vận hành sẽ xử lý hoàn phí theo thông tin trong Hồ sơ cá nhân.',
    );
    if (!confirmed || !mounted) return;
    await action(() async {
      final updated = objectOf(
        await api.post('/api/member/kiosk-applications/${app['id']}/cancel', {
          'reason': reason['reason'],
        }),
      );
      if (!mounted) return;
      setState(() => application = updated);
      if (updated['status'] == 'CANCELLED') {
        accepted = false;
        await refresh();
      }
    });
  }

  Widget refundDestination(Json app) {
    final hasBank = [
      'bankName',
      'bankHolder',
      'bankAccountSuffix',
    ].every((key) => (app[key]?.toString().trim() ?? '').isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasBank)
          fact(
            'Tài khoản nhận hoàn',
            '${app['bankName']} · ${app['bankHolder']} · ••••${app['bankAccountSuffix']}',
          ),
        if (!customer && app['status'] == 'REFUND_PENDING' && !hasBank) ...[
          const SizedBox(height: 12),
          const InfoBox(
            'Kiểm tra số điện thoại và tài khoản ngân hàng trong Hồ sơ cá nhân để Quản lý vận hành có thể duyệt hoàn phí.',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () async {
                    await openPersonalRefundProfile(context, api);
                    if (mounted) await refresh();
                  },
            icon: const Icon(Icons.account_balance_outlined),
            label: const Text('Mở hồ sơ cá nhân'),
          ),
        ],
      ],
    );
  }

  Widget card(List<Widget> children) => Card(
    shape: const RoundedRectangleBorder(),
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget title(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: forest,
    ),
  );
  Widget fact(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF617568)),
        ),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 14, height: 1.45)),
      ],
    ),
  );

  Widget status(Json app) => Text(
    applicationLabels[app['status']] ?? '${app['status']}',
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: ['CANCELLED', 'REJECTED'].contains(app['status'])
          ? const Color(0xFFB42318)
          : ['ACTIVE', 'REFUNDED'].contains(app['status'])
          ? forest
          : const Color(0xFF925B0A),
    ),
  );

  Widget appView(Json app) {
    final booking = paymentBooking?['applicationId'] == app['id']
        ? paymentBooking
        : null;
    final expired = bookingExpired(booking);
    return card([
      StatusHeading(title: title('Hồ sơ thuê kiosk'), status: status(app)),
      if (customer &&
          app['status'] == 'ACTIVE' &&
          widget.onActivateShop != null)
        FilledButton(
          onPressed: busy ? null : widget.onActivateShop,
          child: const Text('Đăng nhập lại để vào shop'),
        ),
      const SizedBox(height: 12),
      Text(
        money(app['annualFee']),
        style: const TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: forest,
        ),
      ),
      fact(
        'Số ô',
        '${app['walkInSlots'] ?? 0} bán sẵn · ${app['preorderSlots'] ?? 0} đặt trước',
      ),
      if (app['assignedKioskCode'] != null)
        fact('Mã kiosk', valueOf(app, 'assignedKioskCode')),
      fact('Địa điểm lắp đặt', valueOf(app, 'installationAddress')),
      if (app['scheduledDate'] != null)
        fact(
          'Lịch lắp đặt',
          '${rentalDate(app['scheduledDate'])} · ${valueOf(app, 'timeWindow', '')}',
        ),
      if (app['assignedTechnicianName'] != null)
        fact('Kỹ thuật viên', valueOf(app, 'assignedTechnicianName')),
      if (app['reviewNote'] != null)
        fact('Phản hồi quản lý', valueOf(app, 'reviewNote')),
      if (app['reworkReason'] != null)
        fact('Yêu cầu kiểm tra lại', valueOf(app, 'reworkReason')),
      if (app['technicianReport'] != null)
        fact('Báo cáo lắp đặt', valueOf(app, 'technicianReport')),
      if (app['handoverAt'] != null)
        fact('Đã bàn giao', dateText(app['handoverAt'])),
      if (app['status'] == 'REFUND_PENDING' || app['status'] == 'REFUNDED')
        refundDestination(app),
      if (app['status'] == 'AWAITING_PAYMENT') ...[
        if (DateTime.tryParse('${booking?['deadline']}')
            case final DateTime deadline)
          fact(
            'Hạn thanh toán',
            "${DateFormat('dd/MM/yyyy HH:mm').format(deadline.toUtc().add(const Duration(hours: 7)))} (giờ Việt Nam)",
          ),
        if (expired)
          const InfoBox(
            'Đã hết thời gian giữ tủ. Kiểm tra lại trạng thái hồ sơ.',
            warning: true,
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy || expired ? null : () => pay(app),
          child: const Text('Thanh toán phí thuê'),
        ),
      ],
      if ([
            'AWAITING_PAYMENT',
            'CANCELLED',
            'REJECTED',
          ].contains(app['status']) &&
          (app['status'] == 'AWAITING_PAYMENT' ||
              app['paymentId'] != null)) ...[
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: busy ? null : () => reconcile(app),
          child: Text(
            app['status'] == 'AWAITING_PAYMENT'
                ? 'Kiểm tra thanh toán'
                : 'Kiểm tra thanh toán muộn',
          ),
        ),
      ],
      if (app['canVoluntaryCancel'] == true) ...[
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: busy ? null : () => cancel(app),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFB42318),
          ),
          child: const Text('Hủy hồ sơ'),
        ),
      ],
    ]);
  }

  Widget _offerCard() => card([
    title('Chọn kiosk cho thuê'),
    const SizedBox(height: 6),
    if (offers.isEmpty && setupError == null)
      const Text('Hiện chưa có tủ mở cho thuê.'),
    for (final offer in offers)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: OutlinedButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  selectedId = offer['id'] as String;
                  accepted = false;
                  error = null;
                }),
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.all(14),
            backgroundColor: offer['id'] == selectedId
                ? const Color(0xFFE8F3EB)
                : null,
          ),
          child: Row(
            children: [
              Icon(
                offer['id'] == selectedId
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${valueOf(offer, 'code')} · ${valueOf(offer, 'name')}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(valueOf(offer, 'address')),
                    Text(
                      '${offer['walkInSlots']} ô bán sẵn · ${offer['preorderSlots']} ô đặt trước',
                    ),
                    Text(
                      '${money(offer['annualRentalPrice'])} / năm',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
  ]);

  Widget _customerCard() => card([
    title('Thông tin shop'),
    for (final entry in const {
      'shopName': 'Tên shop',
      'phone': 'Số điện thoại',
      'contactEmail': 'Email liên hệ',
      'bankName': 'Ngân hàng',
      'bankHolder': 'Chủ tài khoản',
      'bankAccountNumber': 'Số tài khoản',
    }.entries)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: entry.key == 'bankName'
            ? VietnamBankField(
                controller: customerFields['bankName']!,
                enabled: !busy,
              )
            : TextFormField(
                controller: customerFields[entry.key],
                enabled: !busy,
                keyboardType: ['phone', 'bankAccountNumber'].contains(entry.key)
                    ? TextInputType.phone
                    : entry.key == 'contactEmail'
                    ? TextInputType.emailAddress
                    : TextInputType.text,
                decoration: InputDecoration(labelText: entry.value),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) return 'Nhập ${entry.value.toLowerCase()}.';
                  if (entry.key == 'shopName' &&
                      (text.length < 2 || text.length > 120)) {
                    return 'Tên shop từ 2 đến 120 ký tự.';
                  }
                  if (entry.key == 'contactEmail' &&
                      !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) {
                    return 'Email chưa hợp lệ.';
                  }
                  if (entry.key == 'phone' &&
                      !RegExp(r'^\+?[0-9]{9,15}$').hasMatch(text)) {
                    return 'Số điện thoại chưa hợp lệ.';
                  }
                  if (entry.key == 'bankAccountNumber' &&
                      !RegExp(r'^[0-9]{6,30}$').hasMatch(text)) {
                    return 'Số tài khoản từ 6 đến 30 chữ số.';
                  }
                  return null;
                },
              ),
      ),
  ]);

  Widget applicationForm() => Form(
    key: form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (setupError != null) ...[
          Text('$setupError', style: const TextStyle(color: Color(0xFFB42318))),
          OutlinedButton(
            onPressed: busy ? null : refresh,
            child: const Text('Tải lại thông tin thuê'),
          ),
        ],
        _offerCard(),
        if (customer)
          _customerCard()
        else
          card([
            title(valueOf(shop ?? {}, 'shopName', widget.session.name)),
            const SizedBox(height: 8),
            const Text(
              'Thông tin tài khoản nhận hoàn phí sẽ được yêu cầu nếu hồ sơ phát sinh hoàn tiền.',
            ),
          ]),
        card([
          const Text(
            'Phí thuê 12 tháng',
            style: TextStyle(fontSize: 12, color: Color(0xFF617568)),
          ),
          const SizedBox(height: 6),
          Text(
            selected == null ? '—' : money(selected!['annualRentalPrice']),
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: forest,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Kỳ thuê bắt đầu từ ngày bàn giao.',
            style: TextStyle(fontSize: 12, color: Color(0xFF617568)),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: accepted,
            onChanged: busy || !ready
                ? null
                : (v) => setState(() => accepted = v == true),
            title: const Text(
              'Tôi đã kiểm tra tủ và phí thuê.',
              style: TextStyle(fontSize: 13),
            ),
          ),
          FilledButton(
            onPressed: busy || !ready || !accepted ? null : submit,
            child: Text(busy ? 'Đang gửi…' : 'Gửi hồ sơ thuê kiosk'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Thanh toán sau khi gửi hồ sơ.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF617568)),
          ),
        ]),
        if (showPrevious)
          ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text(
              'Hồ sơ gần nhất',
              style: TextStyle(fontSize: 14, color: forest),
            ),
            children: [appView(application!)],
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: busy ? () async {} : refresh,
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 28),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (loadError != null) ...[
            Text(
              '$loadError',
              style: const TextStyle(color: Color(0xFFB42318)),
            ),
            OutlinedButton(onPressed: refresh, child: const Text('Tải lại')),
          ] else if (_inProgress(application) ||
              (customer && application?['status'] == 'ACTIVE'))
            appView(application!)
          else
            RentalPlans(
              api,
              customer,
              (_) => applicationForm(),
              refresh,
              history: !showPrevious
                  ? null
                  : ExpansionTile(
                      title: const Text('Hồ sơ gần nhất'),
                      children: [appView(application!)],
                    ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                error!,
                style: const TextStyle(color: Color(0xFFB42318)),
              ),
            ),
          if (notice != null)
            Text(notice!, style: const TextStyle(color: forest)),
        ],
      ),
    );
  }
}
