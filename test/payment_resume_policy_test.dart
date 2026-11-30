import 'package:flutter_test/flutter_test.dart';
import 'package:bookcycle/models/payment_model.dart';
import 'package:bookcycle/models/transaction_model.dart';
import 'package:bookcycle/utils/payment_error_message.dart';
import 'package:bookcycle/utils/payment_resume_policy.dart';

void main() {
  const validUrl = 'https://app.sandbox.midtrans.com/snap/v2/vtweb/example';

  TransactionModel transaction({
    int id = 8,
    String status = 'Menunggu',
    String method = 'Transfer_Bank',
  }) => TransactionModel(
    transaksiId: id,
    totalHarga: 80000,
    status: status,
    metodePembayaran: method,
  );

  PaymentModel payment({
    int id = 8,
    String status = 'Belum_Bayar',
    String midtransStatus = 'pending',
    String? url = validUrl,
  }) => PaymentModel(
    transaksiId: id,
    metodePembayaran: 'Transfer_Bank',
    statusPembayaran: status,
    midtransStatus: midtransStatus,
    midtransRedirectUrl: url,
  );

  test('Transaksi menunggu dengan Snap Sandbox aktif boleh lanjut', () {
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(),
        payment: payment(),
      ),
      isTrue,
    );
  });

  test('Transaksi sudah lunas tidak boleh bayar lagi', () {
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(status: 'Diproses'),
        payment: payment(status: 'Lunas', midtransStatus: 'settlement'),
      ),
      isFalse,
    );
  });

  test('Transaksi COD dan transaksi dibatalkan tidak boleh lanjut Snap', () {
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(method: 'COD'),
        payment: payment(),
      ),
      isFalse,
    );
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(status: 'Dibatalkan'),
        payment: payment(),
      ),
      isFalse,
    );
  });

  test('Transaksi expired dan order berbeda tidak boleh lanjut', () {
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(),
        payment: payment(midtransStatus: 'expire'),
      ),
      isFalse,
    );
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(),
        payment: payment(id: 9),
      ),
      isFalse,
    );
  });

  test('Pesan error backend disaring sebelum ditampilkan', () {
    expect(
      paymentErrorMessage(
        'FunctionsException: server_key=abc service_role=xyz',
        'Pesan aman',
      ),
      'Pesan aman',
    );
    expect(
      paymentErrorMessage('buku sedang direservasi', 'Pesan aman'),
      'Salah satu buku sedang dipesan pengguna lain.',
    );
  });

  test('URL yang bukan Midtrans Sandbox ditolak', () {
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(),
        payment: payment(url: 'https://app.sandbox.midtrans.com.evil.test/'),
      ),
      isFalse,
    );
    expect(
      PaymentResumePolicy.canResume(
        transaction: transaction(),
        payment: payment(url: null),
      ),
      isFalse,
    );
    expect(
      PaymentResumePolicy.validSandboxUrl('http://app.sandbox.midtrans.com/'),
      isNull,
    );
  });
}
