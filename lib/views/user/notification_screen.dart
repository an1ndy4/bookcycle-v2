import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/app_notification.dart';
import '../../services/local_notification_service.dart';
import '../../services/notification_history_service.dart';
import '../widgets/chat_screen.dart';
import 'order_history_screen.dart';

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  String selectedFilter = 'Semua';
  bool _loading = !NotificationHistoryService.instance.isInitialized;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!_loading) return;

    NotificationHistoryService.instance.ensureInitialized().then((_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
      });
    }).catchError((error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat notifikasi: $error';
      });
    });
  }

  List<AppNotification> get allNotifications =>
      NotificationHistoryService.instance.notifier.value;

  List<AppNotification> get filteredNotifications {
    if (selectedFilter == 'Belum dibaca') {
      return allNotifications
          .where((notification) => !notification.isRead)
          .toList();
    }

    return allNotifications;
  }

  int get unreadCount => NotificationHistoryService.instance.unreadCount;

  void markAllAsRead() {
    NotificationHistoryService.instance.markAllAsRead();
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Semua notifikasi telah dibaca.')),
    );
  }

  void openNotification(AppNotification notification) {
    NotificationHistoryService.instance.markAsRead(notification.id);

    final target = LocalNotificationTarget.parse(notification.payload);
    if (!mounted) return;

    if (target == null) {
      _showDetail(notification);
      return;
    }

    final navigator = Navigator.of(context);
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

  void _showDetail(AppNotification notification) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              Icon(
                _iconFor(notification.type),
                color: _colorFor(notification.type),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  notification.title,
                  style: const TextStyle(fontSize: 17),
                ),
              ),
            ],
          ),
          content: Text(notification.body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(
                'Tutup',
                style: TextStyle(color: Color(0xFF087F3E)),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<AppNotification>>(
      valueListenable: NotificationHistoryService.instance.notifier,
      builder: (context, items, _) {
        final visible = selectedFilter == 'Belum dibaca'
            ? items.where((item) => !item.isRead).toList()
            : items;

        return SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Notifikasi',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF092B8F),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE1F5E8),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '$unreadCount belum dibaca',
                        style: const TextStyle(
                          color: Color(0xFF087F3E),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'Informasi terbaru tentang aktivitas bukumu.',
                  style: TextStyle(color: Colors.grey, fontSize: 14),
                ),
              ),

              const SizedBox(height: 20),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildFilter('Semua'),
                            const SizedBox(width: 8),
                            _buildFilter('Belum dibaca'),
                          ],
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: unreadCount > 0 ? markAllAsRead : null,
                      child: const Text(
                        'Baca semua',
                        style: TextStyle(
                          color: Color(0xFF087F3E),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              Expanded(
                child: _buildList(visible),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildList(List<AppNotification> items) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF087F3E)),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey, fontSize: 13),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  NotificationHistoryService.instance.ensureInitialized().then(
                    (_) {
                      if (!mounted) return;
                      setState(() => _loading = false);
                    },
                  ).catchError((error) {
                    if (!mounted) return;
                    setState(() {
                      _loading = false;
                      _error = 'Gagal memuat notifikasi: $error';
                    });
                  });
                },
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (items.isEmpty) {
      return _buildEmptyState();
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = items[index];
        final isUnread = !item.isRead;
        final color = _colorFor(item.type);

        return Material(
          color: isUnread ? const Color(0xFFF0F8F3) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => openNotification(item),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isUnread
                      ? const Color(0xFFD3EBDD)
                      : const Color(0xFFEEEEEE),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      _iconFor(item.type),
                      color: color,
                      size: 25,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                item.title,
                                style: TextStyle(
                                  color: const Color(0xFF092B8F),
                                  fontSize: 14,
                                  fontWeight: isUnread
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isUnread)
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(
                                  left: 6,
                                  top: 5,
                                ),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF087F3E),
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.body,
                          style: const TextStyle(
                            color: Color(0xFF737373),
                            fontSize: 12,
                            height: 1.5,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            Icon(
                              Icons.access_time,
                              size: 13,
                              color: Colors.grey.shade500,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _formatTime(item.createdAt),
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontSize: 11,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _categoryFor(item.type),
                              style: TextStyle(
                                color: color,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            isUnread ? 'Belum dibaca' : 'Sudah dibaca',
                            style: TextStyle(
                              color: isUnread
                                  ? const Color(0xFF087F3E)
                                  : Colors.grey,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFilter(String label) {
    final isSelected = selectedFilter == label;

    return GestureDetector(
      onTap: () {
        setState(() {
          selectedFilter = label;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF087F3E)
              : const Color(0xFFF2F4F7),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : const Color(0xFF555555),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final isFiltered = selectedFilter == 'Belum dibaca';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 100,
              height: 100,
              decoration: const BoxDecoration(
                color: Color(0xFFEAF6EE),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.notifications_none,
                size: 52,
                color: Color(0xFF087F3E),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              isFiltered ? 'Tidak ada notifikasi belum dibaca' : 'Tidak ada notifikasi',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF092B8F),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isFiltered
                  ? 'Semua notifikasi sudah kamu baca.'
                  : 'Notifikasi pesanan, pembayaran, dan chat akan muncul di sini.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  String _categoryFor(String type) {
    return switch (type) {
      'order' => 'Pesanan',
      'payment' => 'Pembayaran',
      'chat' => 'Chat',
      _ => 'Notifikasi',
    };
  }

  IconData _iconFor(String type) {
    return switch (type) {
      'order' => Icons.shopping_bag_outlined,
      'payment' => Icons.check_circle_outline,
      'chat' => Icons.chat_bubble_outline,
      _ => Icons.notifications_none,
    };
  }

  Color _colorFor(String type) {
    return switch (type) {
      'order' => const Color(0xFF087F3E),
      'payment' => const Color(0xFF1599E8),
      'chat' => const Color(0xFF8E63CE),
      _ => const Color(0xFFE69A00),
    };
  }

  String _formatTime(DateTime value) {
    return DateFormat('dd/MM/yyyy HH:mm').format(value.toLocal());
  }
}
