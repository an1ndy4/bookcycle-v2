# BookCycle - Catatan Perbaikan Reset Password Flutter Web

## Perubahan kode
`lib/main.dart` diperbaiki pada penentuan halaman awal recovery. Sebelumnya,
Flutter Web hanya memeriksa `flow=recovery` pada query URL, sedangkan flag
`_initialPasswordRecovery` dan `_passwordRecoveryPending` yang berasal dari
`AuthChangeEvent.passwordRecovery` tidak ikut dipakai untuk menentukan route
awal. Sekarang ketiga penanda diperiksa, dengan syarat Supabase sudah memiliki
session aktif.

Tidak ada perubahan pada tabel database. `AuthService.updatePassword()` tetap
memakai `auth.updateUser(UserAttributes(password: ...))`, sehingga password
disimpan oleh Supabase Auth, bukan tabel `public.users`.

## Konfigurasi Supabase yang wajib diperiksa
1. Buka Supabase Dashboard > Authentication > URL Configuration.
2. Pastikan Site URL menunjuk ke URL aplikasi web yang benar.
3. Tambahkan URL yang dipakai saat menjalankan Flutter Web ke Redirect URLs.
   Contoh lokal:
   - `http://localhost:*/**`
   - `http://127.0.0.1:*/**`
4. Untuk hosting, tambahkan origin/domain produksi yang tepat, misalnya
   `https://domain-aplikasi.example/**` (ganti dengan domain sebenarnya).
5. Jangan mengandalkan wildcard untuk Site URL; Site URL harus alamat utama
   aplikasi yang benar.
6. Buka Authentication > Email Templates > Reset Password. Pastikan link
   mengarahkan ke `{{ .ConfirmationURL }}` atau template custom yang tetap
   meneruskan `{{ .RedirectTo }}`. Jangan hardcode ke halaman `/login`.

## Pengujian Chrome
1. Jalankan BookCycle dari origin yang sama, misalnya `http://localhost:7357`.
2. Dari tab/origin tersebut, lakukan Forgot Password.
3. Buka email reset pada Chrome yang sama. Pastikan tautan kembali ke origin
   yang sama. Jangan berganti antara `localhost` dan `127.0.0.1`, atau port.
4. Setelah callback, URL seharusnya kembali ke aplikasi dengan marker
   `flow=recovery` dan kode PKCE. Jangan bagikan URL callback/token kepada orang lain.
5. Halaman Atur Ulang Kata Sandi harus tampil.
6. Simpan password baru, lalu login dengan email yang sama dan password baru.

## Batas verifikasi
Perbaikan source dilakukan, tetapi `flutter analyze`, `flutter test`, dan
pengujian browser tidak dapat dijalankan pada lingkungan ini karena Flutter/Dart
SDK tidak tersedia. Konfigurasi Dashboard Supabase dan isi template email juga
tidak terdapat di dalam ZIP, sehingga perlu diperiksa pada project Supabase.
