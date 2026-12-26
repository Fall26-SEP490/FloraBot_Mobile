import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'models.dart';

class ApiError implements Exception {
  const ApiError(
    this.status,
    this.message, {
    this.ambiguous = false,
    this.code,
  });
  final int status;
  final String message;
  final bool ambiguous;
  final String? code;
  @override
  String toString() => message;
}

class ApiClient {
  ApiClient(this.base, {http.Client? transport})
    : _transport = transport ?? http.Client();
  final Uri base;
  final http.Client _transport;
  String? accessToken;
  DateTime? _serverTime;
  final Stopwatch _serverElapsed = Stopwatch();

  // Sensor timestamps belong to the server clock, not the phone's wall clock.
  DateTime get serverNow => _serverTime == null
      ? DateTime.now().toUtc()
      : _serverTime!.add(_serverElapsed.elapsed);

  void _observeServerTime(http.Response response) {
    final date = response.headers['date'];
    if (date == null ||
        response.statusCode < 200 ||
        response.statusCode >= 300) {
      return;
    }
    try {
      _serverTime = DateFormat(
        "EEE, dd MMM yyyy HH:mm:ss 'GMT'",
        'en_US',
      ).parseStrict(date, true);
      _serverElapsed
        ..reset()
        ..start();
    } on FormatException {
      // Some local test servers omit a standard HTTP Date header.
    }
  }

  bool telemetryIsFresh(Json? data) {
    final observed = DateTime.tryParse('${data?['observedAt']}');
    return data?['isFresh'] == true &&
        observed != null &&
        serverNow.difference(observed).inMilliseconds <= 45000;
  }

  Future<void> Function()? refreshSession;
  int _generation = 0;
  void clearSession() {
    accessToken = null;
    _generation++;
  }

  Uri endpoint(String path) {
    if (!path.startsWith('/api/') ||
        path.contains('://') ||
        path.startsWith('//')) {
      throw ArgumentError('Chỉ gọi API cùng máy chủ.');
    }
    final uri = base.resolve(path);
    if (uri.origin != base.origin) {
      throw ArgumentError('Máy chủ API không hợp lệ.');
    }
    return uri;
  }

  static final _directoryRoutes = [
    'kiosks',
    'me/(?:products|technical-repairs|kiosks(?:/[^/]+/(?:slots|layout-requests))?)',
    'sellers/[^/]+/(?:kiosks|staff(?:/accounts)?|staff-delivery-scopes|accessories|preorder-retrievals|kiosks/[^/]+/location-requests)',
    'operations/(?:kiosks/rental-inventory|eligible-kiosks|technicians|staff|sellers/[^/]+/(?:accounts|kiosks)|kiosk-applications/refunds|kiosk-location-requests)',
    'admin/(?:kiosks|slots|managers|staff|staff-delivery-scopes)',
    '(?:member/)?kiosks/[^/]+/catalog/accessories',
    'member/sellers/[^/]+/catalog/accessories',
    'staff/(?:kiosk-health|kiosk-installations(?:/[^/]+/evidence)?)',
    'kiosk-locations|kiosk-leases|kiosk-rental-inventory|member/kiosk-applications/current',
  ].join('|');
  static final _directories = RegExp('^/api/(?:$_directoryRoutes)\$');

  Future<dynamic> get(String path) async {
    final uri = Uri.parse(path);
    if (!_directories.hasMatch(uri.path) ||
        ['page', 'pageSize', 'limit'].any(uri.queryParameters.containsKey)) {
      return request('GET', path);
    }
    final rows = <Json>[];
    for (var page = 1; page <= 1000; page++) {
      final url = uri.replace(
        queryParameters: {
          ...uri.queryParameters,
          'page': '$page',
          'pageSize': '100',
        },
      );
      final result = await request('GET', url.toString());
      if (result is! Map || result['items'] is! List) return result;
      rows.addAll(itemsOf(result));
      if (result['hasMore'] != true) return rows;
    }
    throw const ApiError(500, 'Chưa tải hết danh sách. Vui lòng thử lại.');
  }

  Future<dynamic> post(String path, [Json? body]) =>
      request('POST', path, body: body ?? {});
  Future<dynamic> put(String path, Json body) =>
      request('PUT', path, body: body);

  Future<Uint8List> imageBytes(String path) async {
    final generation = _generation;
    Future<http.Response> send() => _transport
        .get(
          endpoint(path),
          headers: {
            if (accessToken != null) 'Authorization': 'Bearer $accessToken',
            'Accept': 'image/*',
          },
        )
        .timeout(const Duration(seconds: 25));
    var response = await send();
    if (generation != _generation) {
      throw const ApiError(401, 'Phiên đã thay đổi.');
    }
    if (response.statusCode == 401 && refreshSession != null) {
      await refreshSession!();
      if (generation != _generation) {
        throw const ApiError(401, 'Phiên đã thay đổi.');
      }
      response = await send();
    }
    if (generation != _generation) {
      throw const ApiError(401, 'Phiên đã thay đổi.');
    }
    if (response.statusCode != 200) decode(response);
    if (!(response.headers['content-type'] ?? '').startsWith('image/') ||
        response.bodyBytes.length > 10 * 1024 * 1024) {
      throw const ApiError(400, 'Không đọc được ảnh an toàn từ máy chủ.');
    }
    return response.bodyBytes;
  }

  Future<dynamic> request(
    String method,
    String path, {
    Json? body,
    bool authenticated = true,
    String? idempotencyKey,
    bool textResponse = false,
    bool refreshOnUnauthorized = true,
  }) async {
    final generation = _generation;
    Future<http.Response> send() => _transport
        .send(
          http.Request(method, endpoint(path))
            ..headers.addAll({
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Idempotency-Key': ?idempotencyKey,
              if (authenticated && accessToken != null)
                'Authorization': 'Bearer $accessToken',
            })
            ..body = body == null ? '' : jsonEncode(body),
        )
        .then(http.Response.fromStream);
    try {
      var response = await send().timeout(const Duration(seconds: 25));
      if (generation != _generation) {
        throw const ApiError(401, 'Phiên đã thay đổi.');
      }
      if (response.statusCode == 401 &&
          refreshOnUnauthorized &&
          authenticated &&
          refreshSession != null) {
        await refreshSession!();
        if (generation != _generation) {
          throw const ApiError(401, 'Vui lòng đăng nhập lại.');
        }
        response = await send().timeout(const Duration(seconds: 25));
      }
      if (generation != _generation) {
        throw const ApiError(401, 'Phiên đã thay đổi.');
      }
      _observeServerTime(response);
      if (textResponse &&
          response.statusCode >= 200 &&
          response.statusCode < 300) {
        return utf8.decode(response.bodyBytes);
      }
      return decode(response);
    } on TimeoutException {
      throw ApiError(
        0,
        method == 'GET'
            ? 'Kết nối chậm. Thử tải lại.'
            : 'Chưa xác nhận được kết quả. Tải lại trạng thái trước khi gửi lại.',
        ambiguous: method != 'GET',
      );
    } on http.ClientException {
      throw ApiError(
        0,
        'Không kết nối được máy chủ. Kiểm tra mạng và tải lại trạng thái.',
        ambiguous: method != 'GET',
      );
    }
  }

  static dynamic decode(http.Response response) {
    dynamic data;
    if (response.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        data = null;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = data is Map ? data['detail'] ?? data['message'] : null;
      final code = data is Map
          ? (data['code'] is String
                ? data['code'] as String
                : data['error'] is String
                ? data['error'] as String
                : null)
          : null;
      final message = detail is String
          ? detail
          : switch (response.statusCode) {
              401 =>
                'Phiên đăng nhập không hợp lệ hoặc thông tin đăng nhập chưa đúng.',
              403 => 'Bạn chưa có quyền thực hiện thao tác này.',
              404 => 'Không tìm thấy dữ liệu hoặc API chưa được triển khai.',
              409 => 'Trạng thái đã thay đổi. Tải lại trước khi thao tác.',
              429 => 'Thao tác quá nhanh. Vui lòng chờ rồi thử lại.',
              _ => 'Máy chủ chưa xử lý được yêu cầu (${response.statusCode}).',
            };
      throw ApiError(response.statusCode, message, code: code);
    }
    if (response.statusCode != 204 && data == null) {
      throw const ApiError(0, 'Máy chủ trả dữ liệu không hợp lệ.');
    }
    return data;
  }

  Future<Json> upload(String path, XFile file, {String? receiptToken}) async {
    if (await file.length() > 5 * 1024 * 1024) {
      throw const ApiError(400, 'Ảnh phải nhỏ hơn 5 MB.');
    }
    final bytes = await file.readAsBytes();
    final isPng =
        bytes.length > 4 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71;
    final isJpeg =
        bytes.length > 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255;
    if (!isPng && !isJpeg) throw const ApiError(400, 'Chọn ảnh JPEG hoặc PNG.');
    final generation = _generation;
    // Uploads are not automatically replayed: the server may have stored the image.
    try {
      final request = http.Request('POST', endpoint(path))
        ..headers.addAll({
          if (accessToken != null) 'Authorization': 'Bearer $accessToken',
          'X-Receipt-Token': ?receiptToken,
          'Content-Type': isPng ? 'image/png' : 'image/jpeg',
          'Accept': 'application/json',
        })
        ..bodyBytes = bytes;
      final response = await http.Response.fromStream(
        await _transport.send(request).timeout(const Duration(seconds: 40)),
      );
      if (generation != _generation) {
        throw const ApiError(401, 'Phiên đã thay đổi.');
      }
      return objectOf(decode(response));
    } on TimeoutException {
      throw const ApiError(
        0,
        'Chưa xác nhận kết quả tải ảnh. Kiểm tra hồ sơ trước khi tải lại.',
        ambiguous: true,
      );
    } on http.ClientException {
      throw const ApiError(
        0,
        'Mất kết nối khi tải ảnh. Kiểm tra hồ sơ trước khi thử lại.',
        ambiguous: true,
      );
    }
  }

  void dispose() => _transport.close();
}
