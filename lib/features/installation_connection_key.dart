import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/common.dart';

class InstallationConnectionKey extends StatefulWidget {
  const InstallationConnectionKey({
    super.key,
    required this.api,
    required this.path,
    required this.kioskId,
    required this.kioskCode,
  });

  final ApiClient api;
  final String path;
  final String kioskId;
  final String? kioskCode;

  @override
  State<InstallationConnectionKey> createState() =>
      _InstallationConnectionKeyState();
}

class _InstallationConnectionKeyState extends State<InstallationConnectionKey>
    with WidgetsBindingObserver {
  String? _apiKey;
  String? _error;
  bool _loading = false;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _hideKey();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _hideKey() {
    _requestId++;
    if (!_loading && _apiKey == null && _error == null) return;
    setState(() {
      _apiKey = null;
      _error = null;
      _loading = false;
    });
  }

  Future<void> _revealKey() async {
    if (_loading) return;
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = objectOf(await widget.api.request('POST', widget.path));
      if (!mounted || requestId != _requestId) return;
      final key = result['apiKey'];
      if (result['kioskId'] != widget.kioskId ||
          key is! String ||
          key.isEmpty) {
        setState(
          () => _error = 'Chưa lấy được khóa của tủ này. Hãy tải lại hồ sơ.',
        );
        return;
      }
      setState(() => _apiKey = key);
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = switch (error is ApiError ? error.status : null) {
          401 => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
          403 || 404 => 'Bạn không còn quyền xem khóa của tủ này.',
          409 => 'Khóa hiện tại chưa xem lại được. Liên hệ quản lý vận hành.',
          _ => 'Chưa lấy được khóa API. Vui lòng thử lại.',
        };
      });
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final apiKey = _apiKey;
    final error = _error;
    final code = widget.kioskCode?.trim();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Thiết bị và khóa kết nối',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (apiKey != null) ...[
              if (code != null && code.isNotEmpty) Text('Mã tủ: $code'),
              Text('Kiosk ID: ${widget.kioskId}'),
              const SizedBox(height: 12),
              Text('Khóa API kết nối tủ', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              SelectableText(
                apiKey,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: _hideKey, child: const Text('Ẩn khóa')),
            ] else
              OutlinedButton.icon(
                onPressed: _loading ? null : _revealKey,
                icon: const Icon(Icons.vpn_key_outlined),
                label: Text(_loading ? 'Đang tải…' : 'Xem khóa API'),
              ),
            if (error != null) InfoBox(error, warning: true),
          ],
        ),
      ),
    );
  }
}
