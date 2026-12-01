import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/auth.dart';
import 'core/models.dart';
import 'features/orders.dart';
import 'features/workspace.dart';
import 'ui/common.dart';
import 'ui/brand.dart';

class FloraBotApp extends StatefulWidget {
  const FloraBotApp({required this.auth, super.key});
  final AuthController auth;
  @override
  State<FloraBotApp> createState() => _FloraBotAppState();
}

class _FloraBotAppState extends State<FloraBotApp> with WidgetsBindingObserver {
  bool hidden = false;
  PendingFlowerOrder? _pendingOrder;
  Json? _pendingChat;

  void _clearPending() {
    _pendingOrder = null;
    _pendingChat = null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.auth.loading) unawaited(widget.auth.restore());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() => hidden = state != AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed && widget.auth.session != null) {
      unawaited(widget.auth.revalidate());
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.auth,
    builder: (context, _) {
      final session = widget.auth.session;
      if (session != null && session.role != AppRole.customer) {
        _clearPending();
      }
      return MaterialApp(
        key: ValueKey('${session?.id}:${session?.role.code}'),
        title: 'FloraBot',
        debugShowCheckedModeBanner: false,
        locale: const Locale('vi', 'VN'),
        supportedLocales: const [Locale('vi', 'VN'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: forest,
          ).copyWith(surface: Colors.white),
          canvasColor: Colors.white,
          dropdownMenuTheme: const DropdownMenuThemeData(
            menuStyle: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(Colors.white),
              surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
              elevation: WidgetStatePropertyAll(3),
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(vertical: 4),
              ),
              side: WidgetStatePropertyAll(
                BorderSide(color: Color(0xFFDCE5DF)),
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                ),
              ),
            ),
          ),
          popupMenuTheme: const PopupMenuThemeData(
            color: Colors.white,
            surfaceTintColor: Colors.transparent,
          ),
          textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 14)),
          scaffoldBackgroundColor: const Color(0xFFF5F8F7),
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            foregroundColor: forest,
            elevation: 0,
            centerTitle: false,
          ),
          inputDecorationTheme: InputDecorationTheme(
            isDense: true,
            labelStyle: const TextStyle(fontSize: 13),
            hintStyle: const TextStyle(fontSize: 14),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 44,
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 44,
            ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFD4E0D4)),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
          ),
          cardTheme: CardThemeData(
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: Color(0xFFE0E8DC)),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: forest,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              foregroundColor: forest,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          navigationBarTheme: const NavigationBarThemeData(
            backgroundColor: Colors.white,
            indicatorColor: Color(0xFFDDEEE7),
            height: 68,
            labelTextStyle: WidgetStatePropertyAll(
              TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
            iconTheme: WidgetStatePropertyAll(IconThemeData(size: 23)),
          ),
        ),
        builder: (context, child) => ColoredBox(
          color: paper,
          child: FloralBackdrop(
            decorated: session == null,
            child: Stack(
              children: [
                ?child,
                if (hidden)
                  const Positioned.fill(
                    child: ColoredBox(
                      color: paper,
                      child: Center(
                        child: Icon(
                          Icons.local_florist,
                          color: forest,
                          size: 72,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        home: widget.auth.loading
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : widget.auth.waitingForConnection
            ? Scaffold(
                body: SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.wifi_off, size: 48, color: forest),
                          const SizedBox(height: 16),
                          Text(
                            widget.auth.error ??
                                'Đang chờ kết nối để khôi phục phiên.',
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: widget.auth.restore,
                            child: const Text('Thử kết nối lại'),
                          ),
                          TextButton(
                            onPressed: widget.auth.logout,
                            child: const Text('Đăng xuất trên thiết bị'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            : session == null
            ? GuestWorkspace(
                widget.auth,
                onPendingOrder: (order) {
                  _pendingOrder = order;
                  _pendingChat = null;
                },
                onPendingChat: (row) {
                  _pendingChat = row;
                  _pendingOrder = null;
                },
                onClearPending: _clearPending,
              )
            : Workspace(
                widget.auth,
                session,
                key: ValueKey('${session.id}:${session.role}'),
                pendingOrder: session.role == AppRole.customer
                    ? _pendingOrder
                    : null,
                pendingChat: session.role == AppRole.customer
                    ? _pendingChat
                    : null,
                onPendingConsumed: _clearPending,
              ),
      );
    },
  );
}
