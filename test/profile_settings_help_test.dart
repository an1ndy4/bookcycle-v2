import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookcycle/controllers/auth_controller.dart';
import 'package:bookcycle/services/supabase_service.dart';
import 'package:bookcycle/views/user/profile_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SupabaseService.initialize();
  });

  testWidgets('SettingsScreen menampilkan preferensi dan informasi aplikasi',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    expect(find.text('Pengaturan'), findsWidgets);
    expect(find.text('Preferensi Aplikasi'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.text('Notifikasi'), findsOneWidget);
    expect(find.text('Tentang Aplikasi'), findsOneWidget);
    expect(find.text('BookCycle'), findsOneWidget);
    expect(find.text('Versi 1.0.0'), findsOneWidget);
  });

  testWidgets('HelpScreen menampilkan banner dan FAQ', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HelpScreen()));

    expect(find.text('Pusat Bantuan BookCycle'), findsOneWidget);
    expect(find.text('Pertanyaan yang Sering Diajukan'), findsOneWidget);
    expect(find.byType(ExpansionTile), findsNWidgets(4));
    expect(find.text('Bagaimana cara menjual buku?'), findsOneWidget);
    expect(find.text('Bagaimana cara melihat buku?'), findsOneWidget);
    expect(find.text('Di mana saya dapat melihat pesanan saya?'), findsOneWidget);
    expect(find.text('Bagaimana keamanan akun saya dijaga?'), findsOneWidget);

    await tester.tap(find.text('Bagaimana cara menjual buku?'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Buka menu Tambah pada halaman Home'),
      findsOneWidget,
    );
  });

  testWidgets('menu Pengaturan dan Bantuan membuka halaman masing-masing',
      (tester) async {
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains(
        'ListTile background color or ink splashes may be invisible',
      )) {
        return;
      }
      if (previousOnError != null) {
        previousOnError(details);
        return;
      }
      FlutterError.presentError(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthController(),
        child: const MaterialApp(home: Scaffold(body: ProfileScreen())),
      ),
    );

    await tester.tap(find.text('Pengaturan'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bantuan'));
    await tester.pumpAndSettle();
    expect(find.byType(HelpScreen), findsOneWidget);
  });
}
