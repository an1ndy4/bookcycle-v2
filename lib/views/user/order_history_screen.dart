import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/payment_model.dart';
import '../../models/transaction_model.dart';
import '../../services/local_notification_service.dart';
import '../../services/payment_service.dart';
import '../../services/transaction_service.dart';
import '../../utils/payment_error_message.dart';
import '../../utils/payment_resume_policy.dart';

class OrderHistoryScreen extends StatefulWidget {
  final int? focusTransactionId;

  const OrderHistoryScreen({super.key, this.focusTransactionId});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderBookLine {
  final String title;
  final String? author;
  final int quantity;
  final int price;

  const _OrderBookLine({
    required this.title,
    required this.author,
    required this.quantity,
    required this.price,
  });
}

class _OrderEntry {
  final TransactionModel transaction;
  final PaymentModel? payment;
  final List<_OrderBookLine> books;

  const _OrderEntry({
    required this.transaction,
    required this.payment,
    required this.books,
  });
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen>
    with WidgetsBindingObserver {
  static const Color green = Color(0xFF087F3E);
  static const Color blue = Color(0xFF092B8F);
  static const Color lightGreen = Color(0xFFEFF8F3);

  final TransactionService _transactionService = TransactionService();
  final PaymentService _paymentService = PaymentService();
  final SupabaseClient _supabase = Supabase.instance.client;
  final NumberFormat _rupiah = NumberFormat.decimalPattern('id_ID');
  final DateFormat _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  final List<String> _tabs = ['Semua', 'Dibeli', 'Dijual', 'Ditukar'];
  int _selectedTab = 0;
  int? _payingTransactionId;
  bool _loading = true;
  String? _error;
  bool _focusOpened = false;
  bool _ordersLoadedOnce = false;
  List<_OrderEntry> _orders = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadOrders();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed && mounted && !_loading) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (mounted) await _loadOrders();
    }
  }

  Future<void> _loadOrders() async {
    if (!mounted) return;

    final previousStatuses = <int, String?>{
      for (final order in _orders)
        if (order.transaction.transaksiId != null)
          order.transaction.transaksiId!: order.payment?.statusPembayaran,
    };

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // Service yang sudah ada membatasi transaksi milik akun yang login.
      final transactions = await _transactionService.getMyTransactions();
      final payments = await _paymentService.getMyPayments();

      final paymentById = <int, PaymentModel>{};
      for (final payment in payments) {
        if (payment.transaksiId != null) {
          paymentById[payment.transaksiId!] = payment;
        }
      }

      final ids = transactions
          .map((tx) => tx.transaksiId)
          .whereType<int>()
          .toList();

      // Ambil detail buku secara batch, bukan satu request per transaksi.
      final details = <Map<String, dynamic>>[];
      final bookById = <int, Map<String, dynamic>>{};
      if (ids.isNotEmpty) {
        try {
          final detailRows = await _supabase
              .from('detail_transaksi')
              .select('transaksi_id, buku_id, jumlah, harga')
              .inFilter('transaksi_id', ids);
          details.addAll(detailRows);

          final bookIds = details
              .map((row) => (row['buku_id'] as num?)?.toInt())
              .whereType<int>()
              .toSet()
              .toList();
          if (bookIds.isNotEmpty) {
            final bookRows = await _supabase
                .from('buku')
                .select('buku_id, judul_buku, penulis')
                .inFilter('buku_id', bookIds);
            for (final book in bookRows) {
              final id = (book['buku_id'] as num).toInt();
              bookById[id] = book;
            }
          }
        } catch (error) {
          // Riwayat status pembayaran tetap ditampilkan walau metadata
          // buku tidak bisa diambil (misalnya akibat kebijakan RLS).
          debugPrint('Riwayat: metadata buku tidak tersedia: $error');
        }
      }

      final detailsByTransaction = <int, List<_OrderBookLine>>{};
      for (final detail in details) {
        final transactionId = (detail['transaksi_id'] as num).toInt();
        final bookId = (detail['buku_id'] as num).toInt();
        final book = bookById[bookId];
        final author = book?['penulis']?.toString();

        detailsByTransaction.putIfAbsent(transactionId, () => []).add(
          _OrderBookLine(
            title: book?['judul_buku']?.toString() ?? 'Buku #$bookId',
            author: author?.isNotEmpty == true ? author : null,
            quantity: (detail['jumlah'] as num).toInt(),
            price: (detail['harga'] as num).toInt(),
          ),
        );
      }

      final entries = transactions.map((tx) {
        return _OrderEntry(
          transaction: tx,
          payment: paymentById[tx.transaksiId],
          books: detailsByTransaction[tx.transaksiId] ?? const [],
        );
      }).toList();

      if (!mounted) return;
      setState(() {
        _orders = entries;
        _loading = false;
      });

      if (_ordersLoadedOnce) {
        for (final entry in entries) {
          final id = entry.transaction.transaksiId;
          final status = entry.payment?.statusPembayaran;
          if (id == null || status == null) continue;
          if (previousStatuses[id] == status) continue;

          unawaited(
            LocalNotificationService.instance.notifyPaymentStatus(id, status),
          );
        }
      }
      _ordersLoadedOnce = true;

      if (!_focusOpened && widget.focusTransactionId != null) {
        final focused = entries.where(
          (entry) => entry.transaction.transaksiId == widget.focusTransactionId,
        );
        if (focused.isNotEmpty) {
          _focusOpened = true;
          _showDetails(focused.first);
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = paymentErrorMessage(
          error,
          'Riwayat pesanan tidak dapat dimuat. Periksa koneksi lalu coba lagi.',
        );
        _loading = false;
      });
    }
  }

  String _money(int amount) => 'Rp${_rupiah.format(amount)}';

  String _statusLabel(_OrderEntry order) {
    final tx = order.transaction;
    final pay = order.payment;
    final paymentStatus = pay?.statusPembayaran;

    if (tx.status == 'Dibatalkan') {
      return paymentStatus == 'Gagal'
          ? 'Dibatalkan · Pembayaran Gagal'
          : 'Dibatalkan';
    }
    if (paymentStatus == 'Lunas') {
      return tx.status == 'Diproses' ? 'Diproses · Lunas' : 'Pembayaran Lunas';
    }
    if (paymentStatus == 'Menunggu_Verifikasi') {
      return 'Menunggu Verifikasi Pembayaran';
    }
    if (paymentStatus == 'Gagal') return 'Pembayaran Gagal';
    if (tx.metodePembayaran == 'COD') return 'COD · Menunggu Proses';
    if (tx.status == 'Menunggu' && paymentStatus == 'Belum_Bayar') {
      return 'Menunggu Pembayaran';
    }
    return tx.status;
  }

  Color _statusColor(_OrderEntry order) {
    final tx = order.transaction;
    final paymentStatus = order.payment?.statusPembayaran;

    if (tx.status == 'Dibatalkan' || paymentStatus == 'Gagal') {
      return Colors.red.shade700;
    }
    if (paymentStatus == 'Lunas') return green;
    if (tx.metodePembayaran == 'COD') return blue;
    return Colors.orange.shade800;
  }

  Future<void> _payNow(_OrderEntry order) async {
    final id = order.transaction.transaksiId;
    if (id == null || _payingTransactionId != null) return;
    setState(() => _payingTransactionId = id);

    try {
      final transaction = await _transactionService.getTransactionById(id);
      final payment = await _paymentService.getPaymentByTransactionId(id);

      if (transaction == null || transaction.status != 'Menunggu') {
        throw StateError('Pesanan tidak lagi menunggu pembayaran');
      }
      if (payment?.statusPembayaran == 'Lunas') {
        await _loadOrders();
        if (mounted) {
          _showMessage('Pembayaran transaksi #$id sudah Lunas.');
        }
        return;
      }
      if (payment?.statusPembayaran == 'Menunggu_Verifikasi') {
        throw StateError('Pembayaran masih menunggu verifikasi backend');
      }

      final method = transaction.metodePembayaran;
      if (method != 'Transfer_Bank' && method != 'E-Wallet') {
        throw StateError('Metode ini tidak menggunakan Midtrans');
      }

      Uri? url;
      if (PaymentResumePolicy.canResume(
        transaction: transaction,
        payment: payment,
      )) {
        url = PaymentResumePolicy.validSandboxUrl(
          payment?.midtransRedirectUrl,
        );
      } else {
        final midtransStatus = payment?.midtransStatus;
        if (midtransStatus == 'expire' || midtransStatus == 'cancel') {
          throw StateError('Sesi pembayaran sudah berakhir');
        }
        if (payment != null &&
            payment.statusPembayaran != 'Belum_Bayar') {
          throw StateError('Status pembayaran tidak memungkinkan');
        }

        final response = await _supabase.functions.invoke(
          'create-midtrans-payment',
          body: {'transaksi_id': id},
        );

        if (response.data is! Map) {
          throw StateError('Respons pembayaran tidak valid');
        }
        final data = Map<String, dynamic>.from(response.data as Map);
        if (data['success'] != true) {
          throw StateError(
            paymentErrorMessage(
              data['message'],
              'Sesi pembayaran gagal dibuat',
            ),
          );
        }

        final rawUrl = data['redirect_url'];
        url = PaymentResumePolicy.validSandboxUrl(
          rawUrl is String ? rawUrl : null,
        );
      }

      if (url == null) {
        throw StateError('URL Midtrans Sandbox tidak valid');
      }

      final opened = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) throw StateError('Browser pembayaran gagal dibuka');

      await _loadOrders();
      if (mounted) {
        _showMessage(
          'Transaksi #$id dibuka di Midtrans. Kembali ke halaman ini '
          'untuk memperbarui status setelah pembayaran.',
        );
      }
    } catch (error) {
      await _loadOrders();
      if (mounted) {
        _showMessage(
          paymentErrorMessage(
            error,
            'Pembayaran transaksi #$id tidak dapat dilanjutkan. '
            'Periksa detail pesanan.',
          ),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _payingTransactionId = null);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : null,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showPurchases = _selectedTab <= 1;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: blue),
        title: const Text(
          'Riwayat Pesanan',
          style: TextStyle(
            color: blue,
            fontSize: 19,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Segarkan riwayat',
            onPressed: _loading ? null : _loadOrders,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Row(
              children: List.generate(
                _tabs.length,
                (index) => _tabItem(_tabs[index], index),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _errorView()
                    : !showPurchases
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'Riwayat ${_tabs[_selectedTab].toLowerCase()} '
                                'belum dihubungkan ke database. '
                                'Saat ini tersedia riwayat pembelian.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: blue),
                              ),
                            ),
                          )
                        : _orders.isEmpty
                            ? const Center(
                                child: Text(
                                  'Belum ada pesanan pembelian.',
                                  style: TextStyle(color: blue),
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _loadOrders,
                                child: ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding:
                                      const EdgeInsets.fromLTRB(15, 4, 15, 20),
                                  itemCount: _orders.length,
                                  itemBuilder: (context, index) =>
                                      _orderCard(_orders[index]),
                                ),
                              ),
          ),
        ],
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 36),
            const SizedBox(height: 12),
            Text(
              'Gagal memuat riwayat: $_error',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _loadOrders,
              child: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabItem(String title, int index) {
    final selected = _selectedTab == index;
    return GestureDetector(
      onTap: () => setState(() => _selectedTab = index),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? green : lightGreen,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: selected ? Colors.white : green,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _orderCard(_OrderEntry order) {
    final tx = order.transaction;
    final id = tx.transaksiId;
    final bookTitle = order.books.isEmpty
        ? 'Pesanan #${id ?? '-'}'
        : order.books.length == 1
            ? order.books.first.title
            : '${order.books.first.title} + ${order.books.length - 1} buku';
    final author = order.books.isEmpty ? null : order.books.first.author;
    final color = _statusColor(order);
    final canPay = PaymentResumePolicy.canResume(
      transaction: tx,
      payment: order.payment,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 66,
                height: 84,
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.menu_book, color: green, size: 38),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bookTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: blue,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '#${id ?? '-'} · ${author ?? 'Pembelian buku'}',
                      style: const TextStyle(color: Colors.grey, fontSize: 11),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      _money(tx.totalHarga),
                      style: const TextStyle(
                        color: green,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (tx.tanggalDibuat != null) ...[
                      const SizedBox(height: 5),
                      Text(
                        _dateFormat.format(tx.tanggalDibuat!.toLocal()),
                        style: const TextStyle(
                          color: Color(0xFF8A9AB5),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.circle, color: color, size: 9),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _statusLabel(order),
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: () => _showDetails(order),
                style: OutlinedButton.styleFrom(
                  foregroundColor: green,
                  side: const BorderSide(color: green),
                ),
                child: const Text('Detail'),
              ),
            ],
          ),
          if (canPay) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _payingTransactionId == null
                    ? () => _payNow(order)
                    : null,
                icon: _payingTransactionId == id
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.payment),
                label: Text(
                  _payingTransactionId == id
                      ? 'Memeriksa pembayaran...'
                      : 'Bayar Sekarang',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: green,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showDetails(_OrderEntry order) {
    final tx = order.transaction;
    final pay = order.payment;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Detail Pesanan',
                style: TextStyle(
                  color: blue,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              _detailRow('Transaksi', '#${tx.transaksiId ?? '-'}'),
              _detailRow('Total', _money(tx.totalHarga)),
              _detailRow('Status', _statusLabel(order)),
              _detailRow('Status pesanan', tx.status),
              _detailRow('Pembayaran', pay?.statusPembayaran ?? 'Belum tersedia'),
              _detailRow('Metode', tx.metodePembayaran ?? '-'),
              if (tx.alamatPengiriman != null &&
                  tx.alamatPengiriman!.trim().isNotEmpty)
                _detailRow('Alamat', tx.alamatPengiriman!),
              if (pay?.midtransStatus != null)
                _detailRow('Midtrans', pay!.midtransStatus!),
              if (tx.tanggalDibuat != null)
                _detailRow(
                  'Tanggal',
                  _dateFormat.format(tx.tanggalDibuat!.toLocal()),
                ),
              if (order.books.isNotEmpty) ...[
                const Divider(height: 24),
                const Text(
                  'Daftar Buku',
                  style: TextStyle(color: blue, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                for (final book in order.books)
                  _detailRow(
                    book.title,
                    '${book.quantity} × ${_money(book.price)}',
                  ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _loadOrders();
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Perbarui Status'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),
          const Text(': '),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: blue,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
