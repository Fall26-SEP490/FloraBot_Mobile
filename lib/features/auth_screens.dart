import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/auth.dart';
import '../core/config.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/brand.dart';

bool validPassword(String text) =>
    text.length >= 12 &&
    utf8.encode(text).length <= 72 &&
    !text.runes.any((c) => c < 32 || c == 127);
bool validEmail(String text) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text) && text.length <= 254;

Future<void> showGuestAuthPrompt(
  BuildContext context, {
  required AuthController auth,
  required String title,
  String? subtitle,
  VoidCallback? onCancelled,
  void Function(String? email, String? notice)? onLogin,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.paddingOf(sheetContext).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: forest,
            ),
          ),
          if (subtitle != null && subtitle.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, color: Color(0xFF476451)),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.pop(sheetContext, 'login'),
            child: const Text('Đăng nhập'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.pop(sheetContext, 'register'),
            child: const Text('Tạo tài khoản'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'login') {
    if (onLogin != null) {
      onLogin(null, title);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(auth, showBack: true, notice: title),
      ),
    );
    if (auth.session == null) onCancelled?.call();
    return;
  }
  if (choice == 'register') {
    final verifiedEmail = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(builder: (_) => RegistrationScreen(auth.api)),
    );
    if (!context.mounted) return;
    if (verifiedEmail != null && verifiedEmail.isNotEmpty) {
      if (onLogin != null) {
        onLogin(verifiedEmail, title);
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => LoginScreen(
            auth,
            showBack: true,
            initialEmail: verifiedEmail,
            notice: title,
          ),
        ),
      );
    }
    if (auth.session == null) onCancelled?.call();
    return;
  }
  onCancelled?.call();
}

InputDecoration _authInput(String label, IconData icon, {Widget? suffix}) =>
    InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 21),
      suffixIcon: suffix,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFD0DED6)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: forest, width: 1.5),
      ),
    );

class LoginScreen extends StatefulWidget {
  const LoginScreen(
    this.auth, {
    this.showBack = false,
    this.notice,
    this.initialEmail,
    super.key,
  });
  final AuthController auth;
  final bool showBack;
  final String? notice;
  final String? initialEmail;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final formKey = GlobalKey<FormState>();
  late final email = TextEditingController(text: widget.initialEmail ?? '');
  final password = TextEditingController();
  bool busy = false, obscure = true;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.clear();
    password.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (busy || !formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.auth.login(email.text, password.text);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiError && e.status == 404
              ? 'Máy chủ chưa có API đăng nhập Mobile. Cần triển khai bản Backend đi kèm ứng dụng.'
              : '$e',
        );
      }
    } finally {
      if (mounted) {
        password.clear();
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.showBack ? AppBar(title: const Text('Đăng nhập')) : null,
    body: SizedBox.expand(
      child: SafeArea(
        top: !widget.showBack,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(0, widget.showBack ? 12 : 16, 0, 24),
              child: AutofillGroup(
                child: Form(
                  key: formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          children: [
                            BrandWordmark(height: 42),
                            SizedBox(width: 10),
                            Text(
                              'FloraBot',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: forest,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const LoginArtwork(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!widget.showBack)
                              const Text(
                                'Đăng nhập',
                                style: TextStyle(
                                  fontSize: 28,
                                  height: 1.15,
                                  color: forest,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -.8,
                                ),
                              ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: email,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.username],
                              textInputAction: TextInputAction.next,
                              autocorrect: false,
                              decoration: _authInput(
                                'Email',
                                Icons.alternate_email,
                              ),
                              validator: (v) => validEmail((v ?? '').trim())
                                  ? null
                                  : 'Nhập email hợp lệ.',
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: password,
                              obscureText: obscure,
                              autofillHints: const [AutofillHints.password],
                              enableSuggestions: false,
                              autocorrect: false,
                              onFieldSubmitted: (_) => login(),
                              decoration: _authInput(
                                'Mật khẩu',
                                Icons.lock_outline,
                                suffix: IconButton(
                                  tooltip: obscure
                                      ? 'Hiện mật khẩu'
                                      : 'Ẩn mật khẩu',
                                  onPressed: () =>
                                      setState(() => obscure = !obscure),
                                  icon: Icon(
                                    obscure
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (v) =>
                                  (v ?? '').isEmpty ||
                                      utf8.encode(v!).length > 72
                                  ? 'Nhập mật khẩu hợp lệ.'
                                  : null,
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: busy
                                    ? null
                                    : () => Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              _PasswordRecoveryScreen(
                                                widget.auth.api,
                                                initialEmail: email.text.trim(),
                                              ),
                                        ),
                                      ),
                                child: const Text('Quên mật khẩu?'),
                              ),
                            ),
                            if (error != null || widget.auth.error != null)
                              InfoBox(
                                error ?? widget.auth.error!,
                                warning: true,
                              ),
                            const SizedBox(height: 8),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 52),
                              ),
                              onPressed: busy ? null : login,
                              child: busy
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Đăng nhập'),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 48),
                                backgroundColor: Colors.white,
                                side: const BorderSide(
                                  color: Color(0xFF94A99E),
                                ),
                              ),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final verified =
                                          await Navigator.push<String>(
                                            context,
                                            MaterialPageRoute<String>(
                                              builder: (_) =>
                                                  RegistrationScreen(
                                                    widget.auth.api,
                                                    initialEmail: email.text
                                                        .trim(),
                                                  ),
                                            ),
                                          );
                                      if (verified != null &&
                                          verified.isNotEmpty &&
                                          mounted) {
                                        email.text = verified;
                                      }
                                    },
                              child: const Text('Tạo tài khoản'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _PasswordRecoveryScreen extends StatefulWidget {
  const _PasswordRecoveryScreen(this.api, {required this.initialEmail});

  final ApiClient api;
  final String initialEmail;

  @override
  State<_PasswordRecoveryScreen> createState() =>
      _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<_PasswordRecoveryScreen> {
  final formKey = GlobalKey<FormState>();
  late final email = TextEditingController(text: widget.initialEmail);
  bool busy = false;
  String? notice, error;

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  Future<void> sendLink() async {
    if (busy || !formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final result = objectOf(
        await widget.api.request(
          'POST',
          '/api/auth/forgot-password',
          authenticated: false,
          body: {'email': email.text.trim()},
        ),
      );
      if (mounted) setState(() => notice = valueOf(result, 'message'));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFE3EEDC),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(Icons.lock_reset_rounded, color: forest),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Quên mật khẩu?',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: forest,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Nhập email đăng nhập để nhận liên kết đặt lại mật khẩu.',
                    style: TextStyle(color: Color(0xFF53685D), height: 1.5),
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: email,
                    enabled: !busy,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email đăng nhập',
                      prefixIcon: Icon(Icons.alternate_email),
                    ),
                    validator: (value) => validEmail((value ?? '').trim())
                        ? null
                        : 'Nhập email hợp lệ.',
                    onFieldSubmitted: (_) => sendLink(),
                  ),
                  if (notice != null || error != null) ...[
                    const SizedBox(height: 12),
                    InfoBox(error ?? notice!, warning: error != null),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    onPressed: busy ? null : sendLink,
                    child: Text(busy ? 'Đang gửi…' : 'Gửi liên kết'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => resetPassword(context, widget.api),
                    child: const Text('Đã nhận liên kết? Đặt lại mật khẩu'),
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFFD4E0D4)),
                  const SizedBox(height: 8),
                  Text(
                    'Tài khoản được cấp',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: forest,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Nhân viên liên hệ chủ shop. Kỹ thuật viên liên hệ Quản lý vận hành.',
                    style: TextStyle(color: Color(0xFF53685D), height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> resetPassword(BuildContext context, ApiClient api) async {
  final form = await askForm(context, 'Đặt mật khẩu mới', [
    const InputSpec('link', 'Liên kết đặt lại nhận qua email', secret: true),
    const InputSpec('password', 'Mật khẩu mới', secret: true, minLength: 12),
  ]);
  if (form == null) return;
  try {
    final link = Uri.tryParse(form['link']!),
        portal = Uri.parse(AppConfig.portalUrl);
    if (link == null ||
        link.scheme != 'https' ||
        link.host != portal.host ||
        link.path != '/dat-lai-mat-khau') {
      throw const ApiError(
        400,
        'Sử dụng liên kết đặt lại mật khẩu từ email FloraBot.',
      );
    }
    final token = Uri.splitQueryString(link.fragment)['token'];
    if (token == null || !validPassword(form['password']!)) {
      throw const ApiError(
        400,
        'Liên kết hoặc mật khẩu chưa hợp lệ. Mật khẩu cần ít nhất 12 ký tự và tối đa 72 byte UTF-8.',
      );
    }
    await api.request(
      'POST',
      '/api/auth/reset-password',
      authenticated: false,
      body: {'token': token, 'newPassword': form['password']},
    );
    if (context.mounted) {
      message(context, 'Đã đổi mật khẩu. Đăng nhập bằng mật khẩu mới.');
    }
  } catch (e) {
    if (context.mounted) message(context, '$e');
  }
}

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen(this.api, {this.initialEmail, super.key});
  final ApiClient api;
  final String? initialEmail;
  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final formKey = GlobalKey<FormState>();
  late final email = TextEditingController(text: widget.initialEmail ?? '');
  final name = TextEditingController(),
      password = TextEditingController(),
      confirmPassword = TextEditingController(),
      code = TextEditingController();
  String? challenge, error;
  int cooldown = 0;
  bool busy = false;
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    for (final c in [name, email, password, confirmPassword, code]) {
      c.clear();
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit({bool resend = false}) async {
    if (busy || (!resend && !formKey.currentState!.validate())) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (challenge == null || resend) {
        final result = objectOf(
          await widget.api.request(
            'POST',
            '/api/auth/register',
            authenticated: false,
            body: {
              'fullName': name.text.trim(),
              'email': email.text.trim(),
              'password': password.text,
            },
          ),
        );
        if (!mounted) return;
        setState(() {
          challenge = result['challengeId'] as String;
          cooldown = (result['resendAfterSeconds'] as num).toInt();
        });
        timer?.cancel();
        timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted && cooldown > 0) setState(() => cooldown--);
        });
      } else {
        await widget.api.request(
          'POST',
          '/api/auth/register/verify',
          authenticated: false,
          body: {'challengeId': challenge, 'code': code.text.trim()},
        );
        if (mounted) {
          message(context, 'Tài khoản đã xác thực. Vui lòng đăng nhập.');
          Navigator.pop(context, email.text.trim());
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Đăng ký')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                BrandWordmark(height: 42),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Tạo tài khoản FloraBot',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            if (challenge == null) ...[
              TextFormField(
                controller: name,
                readOnly: challenge != null,
                decoration: _authInput('Họ tên', Icons.person_outline),
                validator: (v) =>
                    (v ?? '').trim().length < 2 ? 'Nhập họ tên.' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: email,
                readOnly: challenge != null,
                keyboardType: TextInputType.emailAddress,
                decoration: _authInput(
                  'Email đăng nhập',
                  Icons.alternate_email,
                ),
                validator: (v) =>
                    validEmail((v ?? '').trim()) ? null : 'Email chưa hợp lệ.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: password,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                readOnly: challenge != null,
                decoration: _authInput(
                  'Mật khẩu (ít nhất 12 ký tự)',
                  Icons.lock_outline,
                ),
                validator: (v) => validPassword(v ?? '')
                    ? null
                    : 'Tối thiểu 12 ký tự, tối đa 72 byte UTF-8.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: confirmPassword,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: _authInput('Xác nhận mật khẩu', Icons.lock_outline),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Nhập lại mật khẩu.';
                  }
                  return value == password.text ? null : 'Mật khẩu không khớp.';
                },
              ),
            ] else ...[
              Text(
                'Nhập mã 6 số đã gửi đến ${email.text.trim()}.',
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: forest,
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: code,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                maxLength: 6,
                decoration: _authInput(
                  'Mã xác thực',
                  Icons.verified_user_outlined,
                ),
                validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim())
                    ? null
                    : 'Nhập đủ 6 số.',
              ),
              TextButton(
                onPressed: cooldown == 0 && !busy
                    ? () => submit(resend: true)
                    : null,
                child: Text(
                  cooldown > 0 ? 'Gửi lại sau ${cooldown}s' : 'Gửi lại mã',
                ),
              ),
            ],
            if (error != null) InfoBox(error!, warning: true),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: busy ? null : submit,
              child: Text(
                busy
                    ? 'Đang xử lý...'
                    : challenge == null
                    ? 'Đăng ký tài khoản'
                    : 'Hoàn tất đăng ký',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
