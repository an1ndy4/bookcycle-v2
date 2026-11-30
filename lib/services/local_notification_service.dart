import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/app_notification.dart';
import 'notification_history_service.dart';

class LocalNotificationTarget {
  final String type;
  final int id;
  final String? eventId;

  const LocalNotificationTarget({
    required this.type,
    required this.id,
    this.eventId,
  });

  static LocalNotificationTarget? parse(String? payload) {
    if (payload == null) return null;

    final sections = payload.split('#');
    final parts = sections.first.split(':');
    if (parts.length != 2) return null;

    final id = int.tryParse(parts[1]);
    if (id == null) return null;

    final eventId = sections.length > 1 && sections[1].isNotEmpty
        ? sections.sublist(1).join('#')
        : null;

    return LocalNotificationTarget(
      type: parts.first,
      id: id,
      eventId: eventId,
    );
  }
}

class LocalNotificationService {
  LocalNotificationService._();

  static final LocalNotificationService instance =
      LocalNotificationService._();

  static const String channelId = 'bookcycle_notifications';
  static const String channelName = 'BookCycle Notifications';

  static final ValueNotifier<LocalNotificationTarget?> tapNotifier =
      ValueNotifier<LocalNotificationTarget?>(null);

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final Set<String> _pendingEvents = <String>{};

  bool _initialized = false;
  bool _permissionRequested = false;
  bool _permissionGranted = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      await NotificationHistoryService.instance.ensureInitialized();

      const androidSettings = AndroidInitializationSettings(
        '@drawable/ic_stat_bookcycle',
      );
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestSoundPermission: false,
        requestBadgePermission: false,
      );

      await _plugin.initialize(
        settings: const InitializationSettings(
          android: androidSettings,
          iOS: iosSettings,
        ),
        onDidReceiveNotificationResponse: (response) {
          tapNotifier.value = LocalNotificationTarget.parse(response.payload);
        },
      );

      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
          >();

      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            channelId,
            channelName,
            description: 'Pesanan, pembayaran, dan pesan masuk BookCycle',
            importance: Importance.high,
          ),
        );
      }

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final target = LocalNotificationTarget.parse(
          launchDetails?.notificationResponse?.payload,
        );
        if (target != null) tapNotifier.value = target;
      }
    } catch (error) {
      debugPrint('Inisialisasi notifikasi lokal gagal: $error');
    }
  }

  Future<bool> _requestPermissionIfNeeded() async {
    if (_permissionRequested) return _permissionGranted;
    _permissionRequested = true;

    if (kIsWeb) {
      _permissionGranted = false;
      return _permissionGranted;
    }

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
            >();
        _permissionGranted =
            (await androidPlugin?.requestNotificationsPermission()) ?? true;
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosPlugin = _plugin
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
            >();
        _permissionGranted =
            (await iosPlugin?.requestPermissions(
                  alert: true,
                  badge: true,
                  sound: true,
                )) ??
            false;
      }
    } catch (error) {
      debugPrint('Izin notifikasi lokal gagal: $error');
      _permissionGranted = false;
    }

    return _permissionGranted;
  }

  Future<void> show({
    required String eventId,
    required String type,
    required String title,
    required String body,
    required String payload,
  }) async {
    if (_pendingEvents.contains(eventId)) return;
    _pendingEvents.add(eventId);

    final storedPayload = '$payload#$eventId';

    try {
      final recorded = await NotificationHistoryService.instance.add(
        AppNotification(
          id: eventId,
          title: title,
          body: body,
          type: type,
          createdAt: DateTime.now(),
          payload: storedPayload,
        ),
      );
      if (!recorded) return;

      if (!_initialized) return;
      if (!await _requestPermissionIfNeeded()) return;

      await _plugin.show(
        id: _stableId(eventId),
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription:
                'Pesanan, pembayaran, dan pesan masuk BookCycle',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@drawable/ic_stat_bookcycle',
          ),
          iOS: DarwinNotificationDetails(),
        ),
        payload: storedPayload,
      );
    } catch (error) {
      debugPrint('Menampilkan notifikasi lokal gagal: $error');
    } finally {
      _pendingEvents.remove(eventId);
    }
  }

  Future<void> notifyOrderCreated(int transactionId) {
    return show(
      eventId: 'order-created:$transactionId',
      type: 'order',
      title: 'Pesanan berhasil dibuat',
      body: 'Pesanan #$transactionId tersimpan. Periksa detail pesanan '
          'untuk melihat statusnya.',
      payload: 'order:$transactionId',
    );
  }

  Future<void> notifyPaymentStatus(int transactionId, String status) async {
    if (status == 'Belum_Bayar') return;

    final title = switch (status) {
      'Lunas' => 'Pembayaran lunas',
      'Gagal' => 'Pembayaran gagal',
      'Menunggu_Verifikasi' => 'Menunggu verifikasi pembayaran',
      _ => 'Status pembayaran diperbarui',
    };
    final body = switch (status) {
      'Lunas' => 'Pembayaran pesanan #$transactionId dikonfirmasi backend.',
      'Gagal' => 'Pembayaran pesanan #$transactionId gagal. '
          'Periksa detail pesanan.',
      'Menunggu_Verifikasi' => 'Pembayaran pesanan #$transactionId '
          'sedang diverifikasi backend.',
      _ => 'Status pembayaran pesanan #$transactionId: $status.',
    };

    await show(
      eventId: 'payment-$status:$transactionId',
      type: 'payment',
      title: title,
      body: body,
      payload: 'payment:$transactionId',
    );
  }

  Future<void> notifyChatMessage({
    required int messageId,
    required int senderId,
    required String message,
  }) {
    final text = message.trim();
    final body = text.length > 120 ? '${text.substring(0, 120)}…' : text;

    return show(
      eventId: 'chat:$messageId',
      type: 'chat',
      title: 'Pesan baru di BookCycle',
      body: body.isEmpty ? 'Kamu menerima pesan baru.' : body,
      payload: 'chat:$senderId',
    );
  }

  int _stableId(String eventId) {
    var hash = 0;
    for (final unit in eventId.codeUnits) {
      hash = ((hash << 5) - hash + unit) & 0xffffffff;
    }
    return (hash.abs() % 900000) + 100000;
  }
}
