String paymentErrorMessage(Object? error, String fallback) {
  final text = error?.toString().toLowerCase() ?? '';

  if (text.contains('tidak tersedia') ||
      text.contains('terjual') ||
      text.contains('stok')) {
    return 'Salah satu buku sudah tidak tersedia atau sudah terjual.';
  }
  if (text.contains('reserv') ||
      text.contains('dipesan') ||
      text.contains('dibooking')) {
    return 'Salah satu buku sedang dipesan pengguna lain.';
  }
  if (text.contains('milik sendiri')) {
    return 'Kamu tidak dapat membeli buku milik sendiri.';
  }
  if (text.contains('login') ||
      text.contains('auth') ||
      text.contains('sesi') ||
      text.contains('401') ||
      text.contains('403')) {
    return 'Sesi login berakhir. Silakan login kembali.';
  }
  if (text.contains('koneksi') ||
      text.contains('network') ||
      text.contains('timeout') ||
      text.contains('socket') ||
      text.contains('internet')) {
    return 'Koneksi internet bermasalah. Periksa koneksi dan coba lagi.';
  }
  if (text.contains('url') || text.contains('browser')) {
    return 'Halaman pembayaran tidak dapat dibuka. Pesanan tetap tersimpan.';
  }

  return fallback;
}
