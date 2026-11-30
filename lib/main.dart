import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseService.initialize();
  await LocalNotificationService.instance.initialize();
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

    final pending = LocalNotificationService.tapNotifier.value;
    if (pending != null) {
      _handleNotificationTap();
    }
  }

  @override
  void dispose() {
    LocalNotificationService.tapNotifier.removeListener(_handleNotificationTap);
    super.dispose();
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
    final isPasswordRecovery =
        Uri.base.queryParameters['flow'] == 'recovery' &&
        SupabaseService.client.auth.currentSession != null;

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
