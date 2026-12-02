import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'services/local_notification_service.dart';
import 'services/notification_history_service.dart';
import 'services/supabase_service.dart';
import 'controllers/auth_controller.dart';
import 'controllers/book_controller.dart';
import 'controllers/category_controller.dart';
import 'controllers/chat_controller.dart';

// ✅ PERBAIKI: Tambahkan folder 'auth/' dan 'book/' sesuai struktur folder kamu
import 'views/auth/splash_screen.dart';
import 'views/auth/login_screen.dart';
import 'views/auth/register_screen.dart';
import 'views/auth/reset_password_screen.dart';
import 'views/user/home_screen.dart';
import 'views/user/order_history_screen.dart';
import 'views/user/profile_screen.dart';
import 'views/book/sell_book_screen.dart'; // ✅ Ganti upload_book_screen dengan sell_book_screen
import 'views/widgets/chat_screen.dart';

// Deep link auth ditangani manual pada Android/iOS.
// Supabase tetap menggunakan PKCE; hanya observer otomatis SDK yang dinonaktifkan.
final ValueNotifier<bool> _passwordRecoveryPending =
    ValueNotifier<bool>(false);
final ValueNotifier<String?> _authDeepLinkError =
    ValueNotifier<String?>(null);

StreamSubscription<AuthState>? _authStateSubscription;
StreamSubscription<Uri>? _appLinkSubscription;

final List<Uri> _queuedAuthLinks = <Uri>[];
final Set<String> _handledAuthLinks = <String>{};

bool _supabaseReadyForLinks = false;
bool _appHasStarted = false;
bool _initialPasswordRecovery = false;

Future<void> _handleIncomingAuthLink(Uri uri) async {
  // Hanya proses callback autentikasi milik BookCycle.
  if (uri.scheme != 'com.example.bookcycle' ||
      uri.host != 'auth-callback') {
    return;
  }

  final linkKey = uri.toString();
  if (!_handledAuthLinks.add(linkKey)) {
    debugPrint('[AUTH LINK] Callback duplikat diabaikan.');
    return;
  }

  final errorDescription =
      uri.queryParameters['error_description'] ??
      uri.queryParameters['error'];

  if (errorDescription != null && errorDescription.isNotEmpty) {
    debugPrint('[AUTH LINK] Supabase mengembalikan error callback.');
    _authDeepLinkError.value =
        'Tautan autentikasi tidak dapat digunakan. Silakan minta tautan baru.';
    return;
  }

  final hasCode = uri.queryParameters.containsKey('code');
  debugPrint(
    '[AUTH LINK] Callback diterima. host=${uri.host}, hasCode=$hasCode',
  );

  if (!hasCode) {
    _authDeepLinkError.value =
        'Tautan reset tidak membawa kode autentikasi. Periksa Redirect URLs pada Supabase.';
    return;
  }

  try {
    // Pertukaran PKCE dilakukan tepat satu kali setelah Supabase siap
    // dan listener onAuthStateChange sudah terpasang.
    await SupabaseService.client.auth.getSessionFromUrl(uri);

    if (SupabaseService.client.auth.currentSession == null) {
      _authDeepLinkError.value =
          'Sesi pemulihan belum berhasil dibuat. Silakan minta tautan reset baru.';
      return;
    }

    debugPrint('[AUTH LINK] Sesi callback berhasil dipulihkan.');
  } on AuthException catch (error) {
    debugPrint('[AUTH LINK] Gagal memproses callback: ${error.message}');

    if (error.message.toLowerCase().contains('code verifier')) {
      _authDeepLinkError.value =
          'Sesi verifikasi tidak ditemukan. Kirim tautan reset dari aplikasi BookCycle pada perangkat ini, lalu buka email di perangkat yang sama. Jangan hapus data aplikasi sebelum membuka tautan.';
    } else if (error.message.toLowerCase().contains('expired') ||
        error.message.toLowerCase().contains('invalid')) {
      _authDeepLinkError.value =
          'Tautan reset sudah kedaluwarsa atau pernah digunakan. Silakan minta tautan baru.';
    } else {
      _authDeepLinkError.value =
          'Tautan reset gagal diverifikasi. Silakan minta tautan baru.';
    }
  } catch (error) {
    debugPrint('[AUTH LINK] Kesalahan callback: $error');
    _authDeepLinkError.value =
        'Terjadi kendala saat membuka tautan reset. Silakan coba kembali.';
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Daftarkan stream lebih awal supaya tautan cold-start tidak terlewat.
  // Event yang datang sebelum Supabase siap akan ditampung sementara.
  if (!kIsWeb) {
    _appLinkSubscription = AppLinks().uriLinkStream.listen(
      (uri) {
        if (!_supabaseReadyForLinks) {
          _queuedAuthLinks.add(uri);
          return;
        }
        unawaited(_handleIncomingAuthLink(uri));
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('[AUTH LINK] Stream error: $error');
        _authDeepLinkError.value =
            'Aplikasi tidak dapat membaca tautan autentikasi.';
      },
    );
  }

  await SupabaseService.initialize();

  // Listener dipasang sebelum callback awal diproses. Ini mencegah event
  // PASSWORD_RECOVERY hilang saat aplikasi dibuka dari keadaan tertutup.
  _authStateSubscription =
      SupabaseService.client.auth.onAuthStateChange.listen(
    (state) {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        if (_appHasStarted) {
          _passwordRecoveryPending.value = true;
        } else {
          _initialPasswordRecovery = true;
        }
      }
    },
    onError: (Object error, StackTrace stackTrace) {
      debugPrint('[AUTH] Auth state stream error: $error');
    },
  );

  _supabaseReadyForLinks = true;

  // Proses callback yang diterima ketika Supabase masih diinisialisasi.
  if (_queuedAuthLinks.isNotEmpty) {
    final queuedLinks = List<Uri>.from(_queuedAuthLinks);
    _queuedAuthLinks.clear();
    for (final uri in queuedLinks) {
      await _handleIncomingAuthLink(uri);
    }
  }

  await LocalNotificationService.instance.initialize();
  _appHasStarted = true;
  runApp(const BookCycleApp());
}

class BookCycleApp extends StatefulWidget {
  const BookCycleApp({super.key});

  @override
  State<BookCycleApp> createState() => _BookCycleAppState();
}

class _BookCycleAppState extends State<BookCycleApp> {
  static final GlobalKey<NavigatorState> _navigatorKey =
      GlobalKey<NavigatorState>();

  int _navigationAttempts = 0;

  @override
  void initState() {
    super.initState();
    LocalNotificationService.tapNotifier.addListener(_handleNotificationTap);
    _passwordRecoveryPending.addListener(_handlePasswordRecovery);
    _authDeepLinkError.addListener(_handleAuthDeepLinkError);

    final pendingNotification = LocalNotificationService.tapNotifier.value;
    if (pendingNotification != null) {
      _handleNotificationTap();
    }

    // Event recovery mungkin sudah diterima sebelum runApp dipanggil.
    if (_passwordRecoveryPending.value) {
      _handlePasswordRecovery();
    }
    if (_authDeepLinkError.value != null) {
      _handleAuthDeepLinkError();
    }
  }

  @override
  void dispose() {
    LocalNotificationService.tapNotifier.removeListener(_handleNotificationTap);
    _passwordRecoveryPending.removeListener(_handlePasswordRecovery);
    _authDeepLinkError.removeListener(_handleAuthDeepLinkError);
    unawaited(_authStateSubscription?.cancel());
    unawaited(_appLinkSubscription?.cancel());
    super.dispose();
  }

  void _handleAuthDeepLinkError() {
    final message = _authDeepLinkError.value;
    if (message == null || message.isEmpty) return;

    _authDeepLinkError.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = _navigatorKey.currentContext;
      if (context == null) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
    });
  }

  int _recoveryNavigationAttempts = 0;

  void _handlePasswordRecovery() {
    if (!_passwordRecoveryPending.value) return;

    // Konsumsi event satu kali agar tidak membuka halaman reset berulang.
    _passwordRecoveryPending.value = false;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // Jangan tampilkan form reset jika pertukaran token tidak menghasilkan sesi.
      if (SupabaseService.client.auth.currentSession == null) {
        _authDeepLinkError.value =
            'Sesi pemulihan tidak ditemukan. Silakan minta tautan reset baru.';
        return;
      }

      final navigator = _navigatorKey.currentState;
      if (navigator == null) {
        if (_recoveryNavigationAttempts++ < 30) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openResetPasswordRoute();
          });
        }
        return;
      }

      _recoveryNavigationAttempts = 0;
      navigator.pushNamedAndRemoveUntil(
        '/reset-password',
        (route) => false,
      );
    });
  }

  void _openResetPasswordRoute() {
    if (!mounted) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      if (_recoveryNavigationAttempts++ < 30) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _openResetPasswordRoute();
        });
      }
      return;
    }

    _recoveryNavigationAttempts = 0;
    navigator.pushNamedAndRemoveUntil(
      '/reset-password',
      (route) => false,
    );
  }

  void _handleNotificationTap() {
    final target = LocalNotificationService.tapNotifier.value;
    if (target == null) return;

    LocalNotificationService.tapNotifier.value = null;
    _navigationAttempts = 0;

    if (target.eventId != null) {
      unawaited(
        NotificationHistoryService.instance.markAsRead(target.eventId!),
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotificationTarget(target);
    });
  }

  void _openNotificationTarget(LocalNotificationTarget target) {
    final navigator = _navigatorKey.currentState;

    if (navigator == null) {
      if (_navigationAttempts++ < 30) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openNotificationTarget(target);
        });
      }
      return;
    }

    if (target.type == 'order' || target.type == 'payment') {
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => OrderHistoryScreen(
            focusTransactionId: target.id,
          ),
        ),
      );
      return;
    }

    if (target.type == 'chat') {
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ChatScreen(
            sellerId: target.id,
            sellerName: 'Pengguna BookCycle',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasRecoverySession =
        SupabaseService.client.auth.currentSession != null;
    // Pada Flutter Web, Supabase dapat menyelesaikan pertukaran PKCE ketika
    // initialize() berjalan, sebelum listener onAuthStateChange dipasang.
    // Karena itu, jangan hanya bergantung pada event listener atau query URL.
    // Gunakan marker URL DAN event recovery yang sudah tertangkap sebagai
    // penanda alur. Session tetap wajib ada sebelum form reset ditampilkan.
    final uri = Uri.base;
    final hasWebRecoveryMarker = kIsWeb &&
        (uri.queryParameters['flow'] == 'recovery' ||
            uri.queryParameters['type'] == 'recovery');

    final isPasswordRecovery = hasRecoverySession &&
        (hasWebRecoveryMarker ||
            _initialPasswordRecovery ||
            _passwordRecoveryPending.value);

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthController()),
        ChangeNotifierProvider(create: (_) => BookController()),
        ChangeNotifierProvider(create: (_) => CategoryController()),
        ChangeNotifierProvider(create: (_) => ChatController()),
      ],
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        debugShowCheckedModeBanner: false,
        title: 'BookCycle',
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: Colors.white,
          fontFamily: 'Arial',
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF087F3E),
            primary: const Color(0xFF087F3E),
            secondary: const Color(0xFF092B8F),
          ),
        ),
        initialRoute: isPasswordRecovery ? '/reset-password' : '/',
        onGenerateInitialRoutes: (initialRoute) {
          // Untuk callback reset password, buat hanya satu route awal.
          // Ini mencegah SplashScreen berjalan di belakang halaman reset.
          if (isPasswordRecovery) {
            return [
              MaterialPageRoute<void>(
                settings: const RouteSettings(name: '/reset-password'),
                builder: (_) => ResetPasswordScreen(
                  email: SupabaseService.client.auth.currentUser?.email ?? '',
                ),
              ),
            ];
          }

          return [
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/'),
              builder: (_) => const SplashScreen(),
            ),
          ];
        },
        routes: {
          '/': (context) => const SplashScreen(),
          '/login': (context) => const LoginScreen(),
          '/register': (context) => const RegisterScreen(),
          '/reset-password': (context) => ResetPasswordScreen(
                email: SupabaseService.client.auth.currentUser?.email ?? '',
              ),
          '/home': (context) => const HomeScreen(),
          // ✅ DIHAPUS: '/book-detail' tidak bisa ada di routes karena butuh parameter 'book'
          '/upload-book': (context) =>
              SellBookScreen(), // ✅ Gunakan SellBookScreen
          '/profile': (context) => const ProfileScreen(),
        },
      ),
    );
  }
}
