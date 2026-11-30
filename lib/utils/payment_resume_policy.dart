import '../models/payment_model.dart';
import '../models/transaction_model.dart';

/// Aturan tampilan untuk melanjutkan sesi Snap *yang sudah ada*.
/// Bukan sumber otorisasi pembayaran: backend tetap harus memverifikasi status.
class PaymentResumePolicy {
  static Uri? validSandboxUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.isEmpty) return null;

    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'app.sandbox.midtrans.com' ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  static bool canResume({
    required TransactionModel transaction,
    required PaymentModel? payment,
  }) {
    if (transaction.status != 'Menunggu' || payment == null) return false;
    if (payment.transaksiId != transaction.transaksiId) return false;
    if (payment.statusPembayaran != 'Belum_Bayar') return false;
    if (transaction.metodePembayaran != 'Transfer_Bank' &&
        transaction.metodePembayaran != 'E-Wallet') {
      return false;
    }
    if (payment.midtransStatus != 'created' &&
        payment.midtransStatus != 'pending') {
      return false;
    }
    return validSandboxUrl(payment.midtransRedirectUrl) != null;
  }
}
