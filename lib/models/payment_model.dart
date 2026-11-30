class PaymentModel {
  final int? pembayaranId;
  final int? transaksiId;
  final String metodePembayaran;
  final String statusPembayaran;
  final String? buktiPembayaran;
  final DateTime? tanggalBayar;

  // Metadata Midtrans hanya dibaca dari server.
  final String? midtransOrderId;
  final String? midtransRedirectUrl;
  final String? midtransStatus;
  final String? midtransPaymentType;
  final DateTime? midtransPaidAt;

  const PaymentModel({
    this.pembayaranId,
    this.transaksiId,
    required this.metodePembayaran,
    this.statusPembayaran = 'Belum_Bayar',
    this.buktiPembayaran,
    this.tanggalBayar,
    this.midtransOrderId,
    this.midtransRedirectUrl,
    this.midtransStatus,
    this.midtransPaymentType,
    this.midtransPaidAt,
  });

  factory PaymentModel.fromJson(Map<String, dynamic> json) {
    return PaymentModel(
      pembayaranId: (json['pembayaran_id'] as num?)?.toInt(),
      transaksiId: (json['transaksi_id'] as num?)?.toInt(),
      metodePembayaran: json['metode_pembayaran'] as String,
      statusPembayaran: json['status_pembayaran'] as String? ?? 'Belum_Bayar',
      buktiPembayaran: json['bukti_pembayaran'] as String?,
      tanggalBayar: _parseDate(json['tanggal_bayar']),
      midtransOrderId: json['midtrans_order_id'] as String?,
      midtransRedirectUrl: json['midtrans_redirect_url'] as String?,
      midtransStatus: json['midtrans_status'] as String?,
      midtransPaymentType: json['midtrans_payment_type'] as String?,
      midtransPaidAt: _parseDate(json['midtrans_paid_at']),
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  // Jangan memasukkan field midtrans_* ke payload insert/update dari klien.
  // Field tersebut dikelola hanya oleh Edge Function dan webhook.
  Map<String, dynamic> toJson() {
    return {
      if (transaksiId != null) 'transaksi_id': transaksiId,
      'metode_pembayaran': metodePembayaran,
      'status_pembayaran': statusPembayaran,
      'bukti_pembayaran': buktiPembayaran,
      if (tanggalBayar != null)
        'tanggal_bayar': tanggalBayar!.toIso8601String(),
    };
  }

  PaymentModel copyWith({
    int? pembayaranId,
    int? transaksiId,
    String? metodePembayaran,
    String? statusPembayaran,
    String? buktiPembayaran,
    DateTime? tanggalBayar,
    String? midtransOrderId,
    String? midtransRedirectUrl,
    String? midtransStatus,
    String? midtransPaymentType,
    DateTime? midtransPaidAt,
  }) {
    return PaymentModel(
      pembayaranId: pembayaranId ?? this.pembayaranId,
      transaksiId: transaksiId ?? this.transaksiId,
      metodePembayaran: metodePembayaran ?? this.metodePembayaran,
      statusPembayaran: statusPembayaran ?? this.statusPembayaran,
      buktiPembayaran: buktiPembayaran ?? this.buktiPembayaran,
      tanggalBayar: tanggalBayar ?? this.tanggalBayar,
      midtransOrderId: midtransOrderId ?? this.midtransOrderId,
      midtransRedirectUrl: midtransRedirectUrl ?? this.midtransRedirectUrl,
      midtransStatus: midtransStatus ?? this.midtransStatus,
      midtransPaymentType: midtransPaymentType ?? this.midtransPaymentType,
      midtransPaidAt: midtransPaidAt ?? this.midtransPaidAt,
    );
  }
}
