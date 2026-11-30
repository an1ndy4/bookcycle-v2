import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/transaction_model.dart';
import '../../services/cart_service.dart';
import '../../services/local_notification_service.dart';
import '../../services/transaction_service.dart';
import '../../utils/payment_error_message.dart';
import '../../utils/payment_resume_policy.dart';
import '../user/order_history_screen.dart';

/// Checkout BookCycle.
///
/// Pembuatan transaksi, detail transaksi, pembayaran, dan reservasi dilakukan
/// oleh Edge Function `create-checkout` melalui RPC PostgreSQL
/// `buat_checkout_bereservasi`. Flutter tidak melakukan INSERT langsung
/// ke tabel transaksi, detail_transaksi, pembayaran, atau reservasi_buku.
class CheckoutScreen extends StatefulWidget {
  final List<Map<String, dynamic>> cartItems;
  final double totalPrice;
  final bool isBuyNow;

  const CheckoutScreen({
    super.key,
    required this.cartItems,
    required this.totalPrice,
    this.isBuyNow = false,
  });

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen>
    with WidgetsBindingObserver {
  static const Color primaryGreen = Color(0xFF2E7D32);

  final _formKey = GlobalKey<FormState>();
  final _addressController = TextEditingController();
  final _cartService = CartService();
  final _transactionService = TransactionService();

  String _selectedPayment = 'Transfer_Bank';
  bool _isProcessing = false;
  int _currentStep = 0;

  // Menahan ID transaksi selama halaman checkout masih terbuka.
  // Jika sesi Midtrans gagal dibuka, pengguna dapat melanjutkan transaksi
  // yang sama tanpa membuat transaksi baru.
  int? _createdTransactionId;
  bool _orderPrepared = false;
  String _paymentStatus = 'Belum_Bayar';
  String? _snapUrl;

  // Jika request checkout terputus sebelum respons dapat dipastikan,
  // jangan izinkan pengiriman checkout kedua dari halaman ini.
  // Pengguna harus memeriksa Riwayat Pesanan terlebih dahulu.
  bool _checkoutOutcomeUnknown = false;

  bool get _isOnlinePayment => _selectedPayment != 'COD';

  final List<Map<String, dynamic>> _paymentMethods = [
    {
      'id': 'Transfer_Bank',
      'name': 'Transfer Bank (Midtrans)',
      'icon': Icons.account_balance,
    },
    {
      'id': 'E-Wallet',
      'name': 'E-Wallet (GoPay / ShopeePay)',
      'icon': Icons.account_balance_wallet,
    },
    {
      'id': 'COD',
      'name': 'COD (Bayar di Tempat)',
      'icon': Icons.payments_outlined,
    },
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _addressController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state != AppLifecycleState.resumed ||
        !mounted ||
        _createdTransactionId == null ||
        !_orderPrepared ||
        !_isOnlinePayment ||
        _isProcessing) {
      return;
    }

    // Issued by the webhook after Midtrans confirms the payment.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) await _checkPaymentStatus(silent: true);
  }

  int _toInt(dynamic value, String fieldName) {
    if (value is int) return value;

    if (value is num &&
        value.isFinite &&
        value == value.toInt()) {
      return value.toInt();
    }

    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }

    throw Exception('Data $fieldName tidak valid');
  }

  Map<String, dynamic> _getBook(Map<String, dynamic> item) {
    final rawBook = item['books'] ?? item['book'];

    if (rawBook is! Map) {
      throw Exception('Data buku dalam keranjang tidak ditemukan');
    }

    return Map<String, dynamic>.from(rawBook);
  }

  int _getBookId(Map<String, dynamic> book) {
    return _toInt(book['buku_id'] ?? book['id'], 'ID buku');
  }

  int _getBookPrice(Map<String, dynamic> book) {
    return _toInt(book['price'] ?? book['harga'], 'harga buku');
  }

  int _getQuantity(Map<String, dynamic> item) {
    return _toInt(
      item['quantity'] ?? item['jumlah'] ?? 1,
      'jumlah buku',
    );
  }

  /// Validasi awal di Flutter.
  ///
  /// Validasi kepemilikan, ketersediaan, harga resmi, reservasi, dan total
  /// tetap wajib dilakukan oleh RPC/backend. Flutter hanya mengirim ID buku.
  List<int> _buildBookIds() {
    if (widget.cartItems.isEmpty) {
      throw Exception('Tidak ada buku yang akan dibeli');
    }

    if (widget.cartItems.length > 20) {
      throw Exception('Maksimal 20 buku dalam satu pesanan');
    }

    final bookIds = <int>[];
    final usedBookIds = <int>{};

    for (final item in widget.cartItems) {
      final book = _getBook(item);
      final bookId = _getBookId(book);
      final quantity = _getQuantity(item);

      if (bookId <= 0) {
        throw Exception('ID buku tidak valid');
      }

      if (quantity != 1) {
        throw Exception(
          'Satu listing buku bekas hanya dapat dibeli 1 eksemplar',
        );
      }

      if (!usedBookIds.add(bookId)) {
        throw Exception('Buku yang sama muncul lebih dari sekali');
      }

      bookIds.add(bookId);
    }

    return bookIds;
  }

  Future<void> _cleanCartAfterOrder() async {
    if (widget.isBuyNow) return;

    for (final item in widget.cartItems) {
      final cartId = item['keranjang_id'] ?? item['id'];

      if (cartId is num) {
        try {
          await _cartService.removeFromCart(cartId.toInt());
        } catch (error) {
          // Kegagalan membersihkan keranjang tidak membatalkan pesanan.
          debugPrint('Gagal membersihkan keranjang: $error');
        }
      }
    }
  }

  Future<void> _processOrder() async {
    if (_isProcessing) return;

    // Jika hasil request sebelumnya tidak diketahui, jangan membuat pesanan
    // baru secara membabi buta. Periksa Riwayat Pesanan terlebih dahulu.
    if (_checkoutOutcomeUnknown) {
      _showError(
        'Hasil checkout sebelumnya belum dapat dipastikan. '
        'Periksa Riwayat Pesanan sebelum mencoba checkout kembali.',
      );
      if (mounted) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const OrderHistoryScreen(),
          ),
        );
      }
      return;
    }

    // Jika transaksi sudah dibuat, lanjutkan transaksi yang sama.
    if (_createdTransactionId != null) {
      if (!_orderPrepared) {
        _showError(
          'Pesanan #$_createdTransactionId sudah tercatat tetapi '
          'belum lengkap. Periksa Riwayat Pesanan.',
        );
        return;
      }

      if (_paymentStatus == 'Lunas') {
        Navigator.of(context).pop(true);
        return;
      }

      if (_paymentStatus == 'Gagal') {
        _showError(
          'Pembayaran tercatat gagal. Periksa Riwayat Pesanan '
          'sebelum mengambil tindakan berikutnya.',
        );
        return;
      }

      if (_isOnlinePayment) {
        await _openMidtrans(_createdTransactionId!);
      } else {
        await _showSuccessDialog(_createdTransactionId!);
      }

      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) return;

    List<int> bookIds;

    try {
      bookIds = _buildBookIds();
    } catch (error) {
      _showError('Pesanan tidak valid: $error');
      return;
    }

    if (Supabase.instance.client.auth.currentSession == null) {
      _showError('Silakan login terlebih dahulu');
      return;
    }

    setState(() => _isProcessing = true);

    int? newTransactionId;
    bool orderCreated = false;

    try {
      // 1. Panggil Edge Function.
      // Edge Function mengambil identitas dari JWT dan memanggil RPC
      // buat_checkout_bereservasi menggunakan service/admin client.
      dynamic response;

      try {
        response = await Supabase.instance.client.functions.invoke(
          'create-checkout',
          body: {
            'buku_ids': bookIds,
            'alamat_pengiriman': _addressController.text.trim(),
            'metode_pembayaran': _selectedPayment,
          },
        );
      } catch (error) {
        // Koneksi dapat terputus setelah server berhasil melakukan commit.
        // Karena itu, hasilnya dianggap belum diketahui sampai riwayat
        // pesanan diperiksa.
        if (mounted) {
          setState(() => _checkoutOutcomeUnknown = true);
        }

        throw Exception(
          paymentErrorMessage(
            error,
            'Tidak dapat memastikan hasil checkout. '
            'Periksa Riwayat Pesanan sebelum mencoba lagi.',
          ),
        );
      }

      // 2. Validasi struktur respons.
      if (response.data is! Map) {
        if (mounted) {
          setState(() => _checkoutOutcomeUnknown = true);
        }
        throw Exception('Respons create-checkout tidak valid');
      }

      final data = Map<String, dynamic>.from(response.data as Map);

      if (data['success'] != true) {
        throw Exception(
          paymentErrorMessage(
            data['message'],
            'Pesanan gagal dibuat. Periksa ketersediaan buku lalu coba lagi.',
          ),
        );
      }

      // 3. Ambil ID transaksi dari respons Edge Function.
      final rawTransactionId = data['transaksi_id'];
      int? transactionId;

      if (rawTransactionId is num &&
          rawTransactionId.isFinite &&
          rawTransactionId == rawTransactionId.toInt()) {
        transactionId = rawTransactionId.toInt();
      } else if (rawTransactionId is String) {
        transactionId = int.tryParse(rawTransactionId);
      }

      if (transactionId == null || transactionId <= 0) {
        if (mounted) {
          setState(() => _checkoutOutcomeUnknown = true);
        }
        throw Exception(
          'ID transaksi tidak ditemukan pada respons backend. '
          'Periksa Riwayat Pesanan.',
        );
      }

      newTransactionId = transactionId;
      orderCreated = true;

      if (mounted) {
        setState(() {
          _createdTransactionId = transactionId;
          _orderPrepared = true;
          _paymentStatus = 'Belum_Bayar';
          _currentStep = _isOnlinePayment ? 1 : 2;
        });
      }

      unawaited(
        LocalNotificationService.instance.notifyOrderCreated(transactionId),
      );

      // 4. Hapus item keranjang setelah backend mengonfirmasi pesanan dibuat.
      await _cleanCartAfterOrder();

      debugPrint(
        'Checkout berhasil. transaksi_id: $transactionId, '
        'metode: $_selectedPayment',
      );
    } catch (error) {
      debugPrint('Checkout BookCycle gagal: $error');

      if (mounted) {
        _showError(
          paymentErrorMessage(error, 'Gagal memproses pesanan. Coba lagi.'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }

    if (!mounted || !orderCreated || newTransactionId == null) return;

    // 5. Lanjutkan sesuai metode pembayaran.
    if (_isOnlinePayment) {
      await _openMidtrans(newTransactionId);
    } else {
      await _showSuccessDialog(newTransactionId);
    }
  }

  /// Membuat atau menggunakan kembali Snap URL untuk transaksi yang sama.
  Future<void> _openMidtrans(int transactionId) async {
    if (_isProcessing || !mounted) return;

    setState(() => _isProcessing = true);

    try {
      if (Supabase.instance.client.auth.currentSession == null) {
        throw Exception('Silakan login terlebih dahulu');
      }

      Uri? uri = PaymentResumePolicy.validSandboxUrl(_snapUrl);

      if (uri == null) {
        final existing = await Supabase.instance.client
            .from('pembayaran')
            .select(
              'status_pembayaran, midtrans_status, midtrans_redirect_url',
            )
            .eq('transaksi_id', transactionId)
            .maybeSingle();

        final midtransStatus = existing?['midtrans_status']?.toString();
        if (midtransStatus == 'expire' || midtransStatus == 'cancel') {
          throw Exception('Sesi pembayaran sudah berakhir');
        }

        if (existing?['status_pembayaran'] == 'Belum_Bayar' &&
            (midtransStatus == 'created' || midtransStatus == 'pending')) {
          uri = PaymentResumePolicy.validSandboxUrl(
            existing?['midtrans_redirect_url'] as String?,
          );
        }
      }

      if (uri == null) {
        final current = await Supabase.instance.client
            .from('pembayaran')
            .select('status_pembayaran')
            .eq('transaksi_id', transactionId)
            .maybeSingle();

        final currentStatus = current?['status_pembayaran']?.toString();

        if (currentStatus == 'Lunas') {
          unawaited(
            LocalNotificationService.instance
                .notifyPaymentStatus(transactionId, 'Lunas'),
          );
          if (mounted) {
            setState(() {
              _paymentStatus = 'Lunas';
              _currentStep = 2;
            });
            _showInfo(
              'Pembayaran #$transactionId sudah Lunas sesuai database.',
            );
          }
          return;
        }

        if (currentStatus == 'Menunggu_Verifikasi' ||
            currentStatus == 'Gagal') {
          throw Exception('Status pembayaran tidak memungkinkan');
        }

        final response = await Supabase.instance.client.functions.invoke(
          'create-midtrans-payment',
          body: {
            'transaksi_id': transactionId,
          },
        );

        if (response.data is! Map) {
          throw Exception('Respons backend pembayaran tidak valid');
        }

        final data = Map<String, dynamic>.from(response.data as Map);

        if (data['success'] != true) {
          throw Exception(
            paymentErrorMessage(
              data['message'],
              'Gagal membuat sesi pembayaran',
            ),
          );
        }

        final redirectUrl = data['redirect_url'];
        uri = PaymentResumePolicy.validSandboxUrl(
          redirectUrl is String ? redirectUrl : null,
        );

        if (uri == null) {
          throw Exception('URL pembayaran Midtrans Sandbox tidak valid');
        }

        _snapUrl = redirectUrl as String?;
      }

      final opened = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!opened) {
        throw Exception('Browser pembayaran tidak dapat dibuka');
      }

      if (mounted) {
        _showInfo(
          'Pesanan #$transactionId tersimpan. Selesaikan pembayaran '
          'di Midtrans, lalu kembali; status akan diperiksa otomatis.',
        );
      }
    } catch (error) {
      debugPrint('Midtrans BookCycle error: $error');

      if (mounted) {
        _showError(
          paymentErrorMessage(
            error,
            'Pesanan #$transactionId tetap tersimpan, tetapi halaman '
            'pembayaran belum berhasil dibuka. Gunakan Lanjutkan '
            'Pembayaran untuk mencoba lagi.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  /// Membaca status pembayaran yang sudah diperbarui backend/webhook.
  /// Flutter tidak boleh mengubah status menjadi Lunas atau Gagal.
  Future<void> _checkPaymentStatus({bool silent = false}) async {
    final transactionId = _createdTransactionId;

    if (transactionId == null ||
        !_orderPrepared ||
        _isProcessing) {
      return;
    }

    setState(() => _isProcessing = true);

    try {
      final payment = await Supabase.instance.client
          .from('pembayaran')
          .select('status_pembayaran, midtrans_status')
          .eq('transaksi_id', transactionId)
          .maybeSingle();

      if (payment == null) {
        throw Exception('Catatan pembayaran belum ditemukan');
      }

      final status =
          payment['status_pembayaran']?.toString() ?? 'Belum_Bayar';
      final previousStatus = _paymentStatus;
      final statusChanged = previousStatus != status;

      if (statusChanged) {
        unawaited(
          LocalNotificationService.instance
              .notifyPaymentStatus(transactionId, status),
        );
      }

      if (mounted) {
        setState(() {
          _paymentStatus = status;
          if (status == 'Lunas') {
            _currentStep = 2;
          }
        });

        if (silent && !statusChanged) return;

        if (status == 'Lunas') {
          _showInfo(
            'Pembayaran #$transactionId sudah Lunas '
            'dan diverifikasi oleh backend.',
          );
        } else if (status == 'Gagal') {
          _showError(
            'Pembayaran #$transactionId gagal. '
            'Periksa Riwayat Pesanan.',
          );
        } else if (status == 'Menunggu_Verifikasi') {
          _showInfo(
            'Pembayaran #$transactionId menunggu verifikasi backend.',
          );
        } else {
          final midtrans =
              payment['midtrans_status']?.toString() ?? 'belum dibuat';

          _showInfo(
            'Pembayaran #$transactionId masih $status '
            '(Midtrans: $midtrans).',
          );
        }
      }
    } catch (error) {
      debugPrint('Gagal mengecek pembayaran: $error');

      if (mounted && !silent) {
        _showError(
          paymentErrorMessage(
            error,
            'Gagal memeriksa pembayaran. Coba lagi beberapa saat.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _showSuccessDialog(int transactionId) async {
    TransactionModel? transaction;

    try {
      transaction = await _transactionService.getTransactionById(transactionId);
    } catch (error) {
      debugPrint('Gagal memuat detail COD: $error');
    }

    if (!mounted) return;

    final total = transaction?.totalHarga ?? widget.totalPrice.round();
    final address = transaction?.alamatPengiriman?.trim().isNotEmpty == true
        ? transaction!.alamatPengiriman!
        : _addressController.text.trim();
    final bookLabels = widget.cartItems.map((item) {
      try {
        final book = _getBook(item);
        final title =
            book['title'] ?? book['judul_buku'] ?? 'Buku';
        return '$title (x${_getQuantity(item)})';
      } catch (_) {
        return 'Buku';
      }
    }).toList();

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: primaryGreen,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check,
                    color: Colors.white,
                    size: 40,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Center(
                child: Text(
                  'Pesanan Berhasil Dibuat!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _codDetailRow('Transaksi', '#$transactionId'),
              _codDetailRow(
                'Total',
                'Rp${NumberFormat('#,##0').format(total)}',
              ),
              _codDetailRow(
                'Metode',
                transaction?.metodePembayaran ?? 'COD',
              ),
              _codDetailRow(
                'Status pesanan',
                transaction?.status ?? 'Menunggu',
              ),
              _codDetailRow('Alamat', address),
              _codDetailRow('Buku', bookLabels.join(', ')),
              const SizedBox(height: 10),
              const Text(
                'Pesanan COD menunggu proses penyerahan. Pembayaran '
                'tidak ditandai lunas oleh aplikasi.',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              if (mounted) {
                Navigator.of(context).pop(true);
              }
            },
            child: const Text(
              'Selesai',
              style: TextStyle(
                color: primaryGreen,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _codDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 7),
      ),
    );
  }

  void _showInfo(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: primaryGreen,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  String get _mainButtonLabel {
    if (_checkoutOutcomeUnknown) {
      return 'Periksa Riwayat Pesanan';
    }

    if (_createdTransactionId == null) {
      return 'Buat Pesanan';
    }

    if (!_orderPrepared) {
      return 'Pesanan Perlu Diperiksa';
    }

    if (_selectedPayment == 'COD') {
      return 'Lihat Pesanan #$_createdTransactionId';
    }

    if (_paymentStatus == 'Lunas') {
      return 'Selesai';
    }

    if (_paymentStatus == 'Menunggu_Verifikasi') {
      return 'Menunggu Verifikasi';
    }

    if (_paymentStatus == 'Gagal') {
      return 'Pembayaran Gagal';
    }

    return 'Lanjutkan Pembayaran #$_createdTransactionId';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back,
            color: Colors.black87,
          ),
          onPressed: _isProcessing
              ? null
              : () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Checkout',
          style: TextStyle(
            color: Colors.black87,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: _isProcessing
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildStepIndicator(1, 'Alamat'),
                        const Expanded(child: Divider()),
                        _buildStepIndicator(2, 'Pembayaran'),
                        const Expanded(child: Divider()),
                        _buildStepIndicator(3, 'Selesai'),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Alamat Pengiriman',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _addressController,
                      enabled: _createdTransactionId == null &&
                          !_checkoutOutcomeUnknown,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Masukkan alamat lengkap pengiriman',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: primaryGreen,
                            width: 2,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().length < 5) {
                          return 'Alamat minimal 5 karakter';
                        }
                        if (value.length > 2000) {
                          return 'Alamat maksimal 2000 karakter';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Metode Pembayaran',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ..._paymentMethods.map((method) {
                      final isSelected =
                          _selectedPayment == method['id'];

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? primaryGreen
                                : Colors.grey[300]!,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: RadioListTile<String>(
                          value: method['id'] as String,
                          groupValue: _selectedPayment,
                          onChanged: _createdTransactionId != null ||
                                  _checkoutOutcomeUnknown
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() {
                                      _selectedPayment = value;
                                    });
                                  }
                                },
                          activeColor: primaryGreen,
                          title: Text(method['name'] as String),
                          secondary: Icon(
                            method['icon'] as IconData,
                            color: primaryGreen,
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 24),
                    _buildOrderSummary(),
                    if (_createdTransactionId != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Pesanan #$_createdTransactionId tersimpan. '
                          'Status pembayaran: $_paymentStatus. '
                          'Pembayaran dianggap berhasil hanya setelah '
                          'diverifikasi backend.',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      if (_isOnlinePayment && _orderPrepared) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _checkPaymentStatus,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Cek Status Pembayaran'),
                          ),
                        ),
                      ],
                    ],
                    if (_checkoutOutcomeUnknown) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Hasil checkout belum dapat dipastikan. '
                          'Jangan membuat pesanan baru sebelum memeriksa '
                          'Riwayat Pesanan.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _isProcessing ||
                                _paymentStatus == 'Menunggu_Verifikasi' ||
                                _paymentStatus == 'Gagal'
                            ? null
                            : _processOrder,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        child: Text(_mainButtonLabel),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildOrderSummary() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ringkasan Pesanan',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Divider(),
          ...widget.cartItems.map((item) {
            final book = _getBook(item);
            final quantity = _getQuantity(item);
            final subtotal = _getBookPrice(book) * quantity;

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${book['title'] ?? book['judul_buku'] ?? 'Buku'} '
                      'x$quantity',
                      style: const TextStyle(fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Rp${NumberFormat('#,##0').format(subtotal)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            );
          }),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Total',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                'Rp${NumberFormat('#,##0').format(widget.totalPrice)}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: primaryGreen,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStepIndicator(int step, String label) {
    final isActive = _currentStep >= step - 1;

    return Column(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: isActive ? primaryGreen : Colors.grey[300],
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              '$step',
              style: TextStyle(
                color: isActive ? Colors.white : Colors.grey[600],
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: isActive ? primaryGreen : Colors.grey,
          ),
        ),
      ],
    );
  }
}
