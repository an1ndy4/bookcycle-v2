import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_notification.dart';

class NotificationHistoryService {
  static const String storageKey = 'bookcycle_notification_history_v1';

  NotificationHistoryService._();

  static final NotificationHistoryService instance =
      NotificationHistoryService._();

  final ValueNotifier<List<AppNotification>> notifier =
      ValueNotifier<List<AppNotification>>(const <AppNotification>[]);

  bool _initialized = false;
  Future<void> _lastOperation = Future<void>.value();

  List<AppNotification> get items => List.unmodifiable(notifier.value);

  int get unreadCount =>
      notifier.value.where((notification) => !notification.isRead).length;

  bool get isInitialized => _initialized;

  Future<void> ensureInitialized() {
    return _enqueue(_ensureInitializedUnlocked);
  }

  Future<bool> add(AppNotification notification) {
    return _enqueue(() async {
      await _ensureInitializedUnlocked();

      if (notifier.value.any((item) => item.id == notification.id)) {
        return false;
      }

      final next = <AppNotification>[notification, ...notifier.value]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      notifier.value = List.unmodifiable(next);
      await _persistUnlocked(next);
      return true;
    });
  }

  Future<void> markAsRead(String id) {
    if (!_initialized) {
      return _enqueue(() async {
        await _ensureInitializedUnlocked();
        final next = _markedItems(id);
        if (next == null) return;
        notifier.value = List.unmodifiable(next);
        await _persistUnlocked(next);
      });
    }

    final next = _markedItems(id);
    if (next == null) return Future<void>.value();
    notifier.value = List.unmodifiable(next);
    return _enqueue(() => _persistUnlocked(next));
  }

  Future<void> markAllAsRead() {
    if (!_initialized) {
      return _enqueue(() async {
        await _ensureInitializedUnlocked();
        final next = _allMarkedItems();
        notifier.value = List.unmodifiable(next);
        await _persistUnlocked(next);
      });
    }

    final next = _allMarkedItems();
    notifier.value = List.unmodifiable(next);
    return _enqueue(() => _persistUnlocked(next));
  }

  List<AppNotification>? _markedItems(String id) {
    final current = notifier.value;
    final target = current.where((item) => item.id == id).firstOrNull;
    if (target == null || target.isRead) return null;

    return current.map((item) {
      return item.id == id ? item.markRead() : item;
    }).toList();
  }

  List<AppNotification> _allMarkedItems() {
    return notifier.value.map((item) => item.markRead()).toList();
  }

  @visibleForTesting
  Future<void> resetForTesting() {
    return _enqueue(() async {
      _initialized = false;
      notifier.value = const <AppNotification>[];
    });
  }

  Future<void> _ensureInitializedUnlocked() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return;

      final decoded = jsonDecode(raw) as List<dynamic>;
      final loaded = decoded
          .whereType<Map<String, dynamic>>()
          .map(AppNotification.fromJson)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      notifier.value = List.unmodifiable(loaded);
    } catch (error) {
      debugPrint('Gagal memuat riwayat notifikasi: $error');
    }
  }

  Future<void> _persistUnlocked(List<AppNotification> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode(items.map((item) => item.toJson()).toList()),
      );
    } catch (error) {
      debugPrint('Gagal menyimpan riwayat notifikasi: $error');
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() task) {
    final completer = Completer<T>();

    _lastOperation = _lastOperation.then((_) async {
      try {
        completer.complete(await task());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    }).catchError((_) {});

    return completer.future;
  }
}
