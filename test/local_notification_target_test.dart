import 'package:flutter_test/flutter_test.dart';
import 'package:bookcycle/services/local_notification_service.dart';

void main() {
  test('Payload notifikasi diterjemahkan ke target navigasi', () {
    final order = LocalNotificationTarget.parse('order:14');
    expect(order?.type, 'order');
    expect(order?.id, 14);

    final payment = LocalNotificationTarget.parse('payment:21');
    expect(payment?.type, 'payment');
    expect(payment?.id, 21);

    final chat = LocalNotificationTarget.parse('chat:8');
    expect(chat?.type, 'chat');
    expect(chat?.id, 8);

    final withEvent = LocalNotificationTarget.parse(
      'payment:21#payment-Lunas:21',
    );
    expect(withEvent?.type, 'payment');
    expect(withEvent?.id, 21);
    expect(withEvent?.eventId, 'payment-Lunas:21');
  });

  test('Payload tidak valid tidak menghasilkan navigasi', () {
    expect(LocalNotificationTarget.parse(null), isNull);
    expect(LocalNotificationTarget.parse('order'), isNull);
    expect(LocalNotificationTarget.parse('order:abc'), isNull);
  });
}
