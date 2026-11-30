import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookcycle/models/app_notification.dart';
import 'package:bookcycle/services/local_notification_service.dart';
import 'package:bookcycle/services/notification_history_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = NotificationHistoryService.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await service.resetForTesting();
  });

  AppNotification buildNotification({
    required String id,
    required String type,
    required DateTime createdAt,
  }) {
    return AppNotification(
      id: id,
      title: 'Judul $id',
      body: 'Isi $id',
      type: type,
      createdAt: createdAt,
      payload: '$type:1#$id',
    );
  }

  test('riwayat tersimpan, diurutkan terbaru, dan dapat ditandai dibaca',
      () async {
    final older = buildNotification(
      id: 'order-created:1',
      type: 'order',
      createdAt: DateTime(2026, 11, 30, 8),
    );
    final newer = buildNotification(
      id: 'chat:2',
      type: 'chat',
      createdAt: DateTime(2026, 11, 30, 9),
    );

    expect(await service.add(older), isTrue);
    expect(await service.add(newer), isTrue);
    expect(service.items.map((item) => item.id), ['chat:2', 'order-created:1']);
    expect(service.unreadCount, 2);

    await service.markAsRead('chat:2');
    expect(service.unreadCount, 1);
    expect(service.items.first.isRead, isTrue);

    await service.markAllAsRead();
    expect(service.unreadCount, 0);
  });

  test('penyimpanan tetap terbaca setelah service dibuat ulang', () async {
    await service.add(
      buildNotification(
        id: 'payment-Lunas:3',
        type: 'payment',
        createdAt: DateTime(2026, 11, 30, 10),
      ),
    );
    await service.markAllAsRead();

    await service.resetForTesting();
    await service.ensureInitialized();

    expect(service.items, hasLength(1));
    expect(service.items.single.id, 'payment-Lunas:3');
    expect(service.items.single.isRead, isTrue);
  });

  test('event yang sama tidak menambah notifikasi duplikat', () async {
    final notification = buildNotification(
      id: 'chat:5',
      type: 'chat',
      createdAt: DateTime(2026, 11, 30, 11),
    );

    expect(await service.add(notification), isTrue);
    expect(await service.add(notification), isFalse);
    expect(service.items, hasLength(1));
  });

  test('notifikasi pesanan tercatat meski plugin belum diinisialisasi', () async {
    await LocalNotificationService.instance.notifyOrderCreated(31);

    final items = service.items;
    expect(items, hasLength(1));
    expect(items.single.type, 'order');
    expect(items.single.payload, 'order:31#order-created:31');
  });
}
