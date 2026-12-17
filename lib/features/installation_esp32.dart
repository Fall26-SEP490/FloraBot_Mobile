import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

class InstallationEsp32 extends StatefulWidget {
  const InstallationEsp32(this.api, this.path, {super.key});

  final ApiClient api;
  final String path;

  @override
  State<InstallationEsp32> createState() => _InstallationEsp32State();
}

class _InstallationEsp32State extends State<InstallationEsp32> {
  static const phases = {
    'PENDING': 'Đang chờ cấp cấu hình',
    'PROVISIONING': 'Đang cấp cấu hình',
    'READY': 'Cấu hình đã sẵn sàng',
    'FAILED': 'Cấp cấu hình thất bại',
  };
  Json? config;
  Timer? poll;
  bool loading = true;
  bool busy = false;
  bool askingPassword = false;
  bool downloadBlocked = false;
  bool provisionDisabled = false;
  String? error;

  String? get phase => (config?['provisioning'] as Map?)?['state'] as String?;
  bool get pending => phase == 'PENDING' || phase == 'PROVISIONING';

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  void schedulePoll() {
    poll?.cancel();
    if (pending) {
      poll = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        if (!busy &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.paused &&
            (ModalRoute.of(context)?.isCurrent ?? true)) {
          unawaited(load());
        } else {
          schedulePoll();
        }
      });
    }
  }

  Future<void> load({bool manual = false}) async {
    if (manual) {
      poll?.cancel();
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final data = objectOf(await widget.api.get(widget.path));
      if (!mounted) return;
      setState(() {
        config = data;
        if (manual) downloadBlocked = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        config = null;
        error = problem(e);
      });
    } finally {
      if (mounted) {
        setState(() => loading = false);
        schedulePoll();
      }
    }
  }

  String problem(Object error) => switch ((error is ApiError
      ? error.code
      : null)) {
    'ESP32_AUTO_PROVISIONING_DISABLED' =>
      'Máy chủ đang tắt cấp cấu hình tự động. Liên hệ vận hành.',
    'ESP32_CONFIG_REAUTHENTICATION_FAILED' => 'Mật khẩu xác nhận chưa đúng.',
    'ESP32_CONFIG_NOT_PROVISIONED' => 'Tủ chưa có bộ khóa thiết bị.',
    'ESP32_CONFIG_NOT_READY' =>
      'Cấu hình chưa sẵn sàng. Hãy tải lại trạng thái.',
    'ESP32_CONFIG_DEPLOYMENT_NOT_CONFIGURED' =>
      'Máy chủ chưa thiết lập kết nối ESP32.',
    'ESP32_CONFIG_HMAC_MISMATCH' =>
      'Bộ khóa của tủ không đồng bộ. Liên hệ vận hành.',
    _ =>
      error is ApiError
          ? error.message
          : 'Chưa hoàn tất thao tác. Hãy thử lại.',
  };

  Future<void> provision() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = objectOf(
        await widget.api.request('POST', '${widget.path}/provision'),
      );
      if (!mounted) return;
      setState(() {
        config = {...?config, 'provisioning': result};
        downloadBlocked = false;
      });
      await load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = problem(e);
        provisionDisabled =
            e is ApiError && e.code == 'ESP32_AUTO_PROVISIONING_DISABLED';
        if (e is ApiError && (e.status == 403 || e.status == 404)) {
          config = null;
        }
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> download() async {
    if (busy || askingPassword) return;
    askingPassword = true;
    try {
      final form = await askForm(
        context,
        'Tải cấu hình ESP32',
        [const InputSpec('password', 'Mật khẩu hiện tại', secret: true)],
        description: 'Xác nhận mật khẩu để lưu file cấu hình của tủ.',
        submitLabel: 'Tải cấu hình',
      );
      if (form == null || !mounted) return;
      setState(() {
        busy = true;
        error = null;
      });
      final file =
          await widget.api.request(
                'POST',
                '${widget.path}/download',
                body: {'password': form['password']},
                textResponse: true,
                refreshOnUnauthorized: false,
              )
              as String;
      if (!mounted) return;
      if (file.trim().isEmpty) throw const ApiError(0, 'File cấu hình trống.');
      final saved = await FilePicker.saveFile(
        fileName: 'config.local.h',
        bytes: Uint8List.fromList(utf8.encode(file)),
      );
      if (mounted && saved != null) message(context, 'Đã lưu config.local.h.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = problem(e);
        if (e is ApiError && (e.status == 403 || e.status == 404)) {
          config = null;
        }
        if (e is ApiError && e.status == 409) downloadBlocked = true;
      });
    } finally {
      askingPassword = false;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = config;
    final provisionable =
        !provisionDisabled &&
        (phase == 'FAILED' ||
            (phase == null &&
                data?['status'] == 'OFFLINE' &&
                data?['lastHeartbeatAt'] == null &&
                (data?['hardwareId'] as String? ?? '').isNotEmpty));
    final downloadable =
        data?['canDownload'] == true &&
        !downloadBlocked &&
        (phase == null || phase == 'READY');
    return Card(
      child: ExpansionTile(
        key: PageStorageKey(widget.path),
        leading: const Icon(Icons.memory_outlined),
        title: const Text('Cấu hình ESP32'),
        subtitle: Text(phases[phase] ?? 'Kết nối và cấu hình thiết bị'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loading || busy) const LinearProgressIndicator(),
          if (data != null) ...[
            Text('Mã tủ · ${valueOf(data, 'kioskCode')}'),
            Text('Thiết bị · ${valueOf(data, 'hardwareId')}'),
            Text('Kết nối · ${statusText(data['status'])}'),
            if (data['lastHeartbeatAt'] != null)
              Text('Heartbeat gần nhất · ${dateText(data['lastHeartbeatAt'])}'),
            Text(
              'MQTT · ${valueOf(data, 'mqttHost')}:${valueOf(data, 'mqttTlsPort')}',
            ),
            Text('Client ID đăng ký · ${valueOf(data, 'mqttClientId')}'),
            if (data['firmwareMqttClientId'] != null)
              Text(
                'Client ID firmware · ${valueOf(data, 'firmwareMqttClientId')}',
              ),
            if (data['mqttClientIdsMatch'] == false)
              const InfoBox(
                'Client ID đăng ký và firmware chưa khớp. Kiểm tra mã thiết bị trước khi nạp.',
                warning: true,
              ),
            if (data['caCertificatePem'] != null)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Chứng chỉ CA công khai'),
                children: [SelectableText(valueOf(data, 'caCertificatePem'))],
              ),
            if (phase == null)
              const Text('Chưa ghi nhận tiến trình cấp cấu hình.'),
            if (phase == 'FAILED' &&
                (data['provisioning'] as Map)['errorCode'] != null)
              Text('Mã lỗi · ${(data['provisioning'] as Map)['errorCode']}'),
            if (!downloadable &&
                !pending &&
                data['downloadUnavailableCode'] != null)
              InfoBox(
                problem(
                  ApiError(
                    409,
                    'Chưa thể tải cấu hình ESP32.',
                    code: data['downloadUnavailableCode'] as String,
                  ),
                ),
                warning: true,
              ),
            const SizedBox(height: 12),
          ],
          if (error != null) InfoBox(error!, warning: true),
          if (provisionable)
            FilledButton.icon(
              onPressed: busy || loading ? null : provision,
              icon: const Icon(Icons.key_outlined),
              label: Text(
                phase == 'FAILED'
                    ? 'Thử cấp lại cấu hình'
                    : 'Cấp cấu hình lần đầu',
              ),
            ),
          if (downloadable)
            FilledButton.icon(
              onPressed: busy || loading ? null : download,
              icon: const Icon(Icons.download_outlined),
              label: const Text('Tải cấu hình ESP32'),
            ),
          OutlinedButton.icon(
            onPressed: busy || loading ? null : () => load(manual: true),
            icon: const Icon(Icons.refresh),
            label: const Text('Làm mới cấu hình'),
          ),
          const Text('Để nạp ESP32 qua USB, mở hồ sơ lắp đặt trên máy tính.'),
        ],
      ),
    );
  }
}
