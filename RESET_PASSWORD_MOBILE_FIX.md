# BookCycle v2 - Perbaikan Reset Password Mobile

## Diagnosis

Alur lupa password dan halaman reset sudah ada. Masalahnya ada pada callback email ke aplikasi mobile:

1. `AuthService.forgotPassword()` sebelumnya mengirim `redirectTo: null` untuk Android/iOS.
2. Android belum mendaftarkan intent filter untuk custom URL scheme.
3. iOS belum mendaftarkan `CFBundleURLTypes`.
4. `main.dart` sebelumnya hanya mendeteksi `flow=recovery` dari URL web dan tidak menangani event `AuthChangeEvent.passwordRecovery` pada aplikasi native.

## Perubahan pada patch ini

- `lib/services/auth_service.dart`
  - Web tetap memakai `${Uri.base.origin}/?flow=recovery`.
  - Android/iOS menggunakan `com.example.bookcycle://auth-callback`.

- `lib/main.dart`
  - Memasang listener `onAuthStateChange` segera setelah Supabase selesai diinisialisasi.
  - Mendeteksi `AuthChangeEvent.passwordRecovery`.
  - Membuka `/reset-password` setelah sesi recovery valid.
  - Menyediakan halaman `/login` di belakang form reset agar tombol kembali berfungsi.

- `android/app/src/main/AndroidManifest.xml`
  - Mendaftarkan VIEW intent filter untuk `com.example.bookcycle://auth-callback`.

- `ios/Runner/Info.plist`
  - Mendaftarkan URL scheme `com.example.bookcycle`.

## WAJIB dilakukan di Supabase Dashboard

Buka:

Authentication > URL Configuration > Redirect URLs

Tambahkan URL berikut persis:

`com.example.bookcycle://auth-callback`

Simpan perubahan. Jangan menghapus URL redirect web yang sudah digunakan aplikasi.

Jika email template reset password pernah diubah, pastikan tombol/link menggunakan `{{ .ConfirmationURL }}` agar Supabase memproses token dan meneruskan pengguna ke `redirectTo` yang dikirim aplikasi. Jangan mengganti tautan dengan URL login yang di-hardcode.

## Cara menerapkan

1. Ekstrak ZIP hasil perbaikan ke folder proyek yang berisi `pubspec.yaml`.
2. Pilih Merge/Replace jika diminta.
3. Pastikan empat file pada daftar perubahan benar-benar tertimpa.
4. Tambahkan redirect URL di Supabase Dashboard seperti instruksi di atas.
5. Jalankan dari root proyek:

   ```bash
   flutter clean
   flutter pub get
   flutter analyze
   flutter run
   ```

6. Untuk Android, build ulang dan pasang ulang aplikasi agar intent filter baru terdaftar di perangkat.

## Skenario pengujian

1. Buka BookCycle dan pilih Lupa Password.
2. Masukkan email akun yang valid.
3. Pastikan email reset masuk.
4. Tutup aplikasi sepenuhnya.
5. Buka tautan reset dari Gmail.
6. Pastikan Android/iOS membuka BookCycle, bukan halaman login.
7. Pastikan halaman Atur Ulang Kata Sandi muncul.
8. Masukkan password baru dan konfirmasi.
9. Pastikan aplikasi kembali ke Login.
10. Login dengan password baru.
11. Pastikan login berhasil dan halaman Home terbuka.

Ulangi pengujian dengan aplikasi masih berjalan untuk memeriksa deep link saat aplikasi berada di background.

## Catatan teknis

- `ResetPasswordScreen` yang sudah ada tetap digunakan.
- `AuthService.updatePassword()` tetap menggunakan `auth.updateUser(UserAttributes(password: ...))`.
- Password dikelola Supabase Auth pada `auth.users`; tidak perlu menulis password ke tabel `public.users`.
- Setelah password berhasil diubah, aplikasi melakukan sign out dan mengarahkan pengguna ke halaman Login.
- Tidak ada perubahan tabel, migration, RLS, atau data pengguna.
- Folder `ios/lib/` bukan sumber utama Flutter pada proyek ini. Sumber aplikasi yang aktif adalah root `lib/` di sebelah `pubspec.yaml`.
- ZIP asli memuat `.dart_tool/chrome-device/Default` yang berisi data profil browser lokal. Folder cache tersebut tidak disertakan pada ZIP hasil perbaikan.

## Batas verifikasi

XML Android Manifest dan iOS Info.plist telah divalidasi. Flutter/Dart SDK tidak tersedia pada lingkungan pemeriksaan ini, sehingga `flutter analyze`, build APK/IPA, dan pengujian pada perangkat fisik belum dapat dijalankan di sini.
