# Perbaikan Reset Password BookCycle (Android/iOS)

## Apa yang diperbaiki

- Supabase tetap memakai PKCE.
- Observer deep link otomatis Supabase dimatikan pada Android/iOS (`detectSessionInUri: false`).
- `app_links` menangkap tautan awal (cold start) dan tautan saat aplikasi berjalan.
- Listener `onAuthStateChange` dipasang sebelum pertukaran kode PKCE.
- Callback diproses satu kali dengan `getSessionFromUrl(uri)`.
- Callback Google OAuth native juga memakai URL Scheme yang sama.
- Flutter Web tetap menggunakan penanganan URL otomatis dari Supabase.

## Redirect URLs Supabase

Di Authentication > URL Configuration > Redirect URLs, tambahkan:

```text
com.example.bookcycle://**
```

Jika menguji Flutter Web lokal, tambahkan juga alamat lokal yang digunakan, misalnya:

```text
http://localhost:*/**
http://127.0.0.1:*/**
```

Jangan hapus URL produksi/web yang sudah ada.

## Pengujian Android

1. Pasang/build aplikasi BookCycle pada perangkat Android yang sama.
2. Buka aplikasi dan pilih Lupa Password.
3. Kirim tautan reset dari aplikasi tersebut.
4. Buka Gmail pada perangkat yang sama tanpa menghapus data aplikasi.
5. Klik tautan. Android harus membuka BookCycle dan menampilkan Atur Ulang Kata Sandi.
6. Simpan password baru, lalu login menggunakan password baru.

Jangan meminta reset dari Flutter Web/Chrome lalu membuka tautannya di aplikasi Android. PKCE mengikat kode verifikasi ke penyimpanan lokal tempat permintaan reset dibuat.

## Perintah build

```bash
flutter clean
flutter pub get
flutter analyze
flutter run
```

Tidak ada perubahan database atau migration. `ios/lib/` yang merupakan salinan lama tidak diubah; entry point Flutter proyek ini menggunakan `lib/`.
