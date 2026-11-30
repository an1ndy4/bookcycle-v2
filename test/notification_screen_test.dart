import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookcycle/models/app_notification.dart';
import 'package:bookcycle/services/notification_history_service.dart';
import 'package:bookcycle/views/user/notification_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final history = NotificationHistoryService.instance;

  testWidgets('halaman menampilkan riwayat lokal dan status baca',
      (tester) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await history.resetForTesting();
      await history.add(
        AppNotification(
          id: 'order-created:12',
          title: 'Pesanan berhasil dibuat',
          body: 'Pesanan #12 tersimpan.',
          type: 'order',
          createdAt: DateTime(2026, 11, 30, 12),
          payload: 'order:12#order-created:12',
        ),
      );
    });

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: NotificationScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pesanan berhasil dibuat'), findsOneWidget);
    expect(find.text('Pesanan #12 tersimpan.'), findsOneWidget);
    expect(find.text('1 belum dibaca'), findsOneWidget);
    expect(find.text('Belum dibaca'), findsWidgets);

    await tester.runAsync(history.markAllAsRead);
    await tester.pumpAndSettle();

    expect(find.text('0 belum dibaca'), findsOneWidget);
    expect(history.items.single.isRead, isTrue);
  });

  testWidgets('notifikasi tanpa target arah menampilkan detail', (tester) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await history.resetForTesting();
      await history.add(
        AppNotification(
          id: 'chat:9',
          title: 'Pesan baru',
          body: 'Halo dari BookCycle',
          type: 'chat',
          createdAt: DateTime(2026, 11, 30, 13),
          payload: '',
        ),
      );
      await history.markAsRead('chat:9');
    });

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: NotificationScreen())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Halo dari BookCycle'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(history.items.single.isRead, isTrue);
  });
}
