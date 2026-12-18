# VibesApp — proyek Flutter Android

## Fitur di versi ini
- **Baru di 1.2.0 (terinspirasi Pixelfed):** beranda feed foto (carousel sampai 10 foto, like dengan ketuk dua kali, komentar), stories 24 jam dengan cincin sudah/belum dilihat, bookmark, koleksi, hashtag otomatis dari caption, tab Jelajah (cari orang/#hashtag, hashtag populer, postingan terpopuler), profil dengan bio dan grid foto, serta tema terang/gelap (Pengaturan > Tema).
- Daftar dan masuk menggunakan email atau nomor telepon (nomor dinormalisasi menjadi email internal; tidak ada OTP SMS).
- Chat pribadi realtime berbasis teks dan foto.
- Reels video vertikal, unggah video, like, dan komentar.
- Profil: ubah nama dan foto profil.
- Kebijakan akses Supabase (RLS) untuk data pengguna dan file.

## 1. Siapkan Supabase
1. Buat proyek di https://supabase.com.
2. Buka SQL Editor, jalankan seluruh isi `supabase.sql` pada proyek baru.
3. Di Authentication → Sign In / Providers → Email, matikan Confirm email untuk uji coba tanpa verifikasi email.
4. Salin Project URL dan anon/publishable key dari Project Settings → API.
5. Jangan pernah masukkan `service_role` atau secret key ke aplikasi.

**Penting:** `supabase.sql` ini untuk instalasi baru. Jika proyek Supabase lama sudah memakai skema VibesApp sebelumnya, jangan jalankan ulang seluruh file karena tabel/trigger lama bisa bentrok. Buat backup dan siapkan migrasi skema terlebih dahulu.

### Upgrade dari versi lama ke 1.2.0
Jalankan berurutan di SQL Editor (lewati yang sudah pernah dijalankan): `update_1.1.0.sql`, `update_1.1.1.sql`, lalu `update_1.2.0.sql`. File 1.2.0 hanya boleh dijalankan sekali. Untuk instalasi baru: `supabase.sql`, lalu ketiga file update tersebut sesuai urutan.

## 2. Build APK melalui GitHub
1. Buat repository GitHub.
2. Ekstrak ZIP proyek ini, lalu unggah seluruh isi folder ke root repository (termasuk folder `.github`). Jangan mengunggah ZIP ini sebagai satu file.
3. Pastikan workflow berada di `.github/workflows/build.yml`.
4. Buka Settings → Secrets and variables → Actions → Variables, tambahkan:
   - `SUPABASE_URL` = Project URL
   - `SUPABASE_ANON_KEY` = anon/publishable key
5. Buka Actions → Build VibesApp APK → Run workflow.
6. Setelah proses berhasil, unduh artifact `VibesApp-APK`.

## 3. Pasang di Android
Ekstrak artifact, buka `app-release.apk`, lalu izinkan pemasangan aplikasi dari sumber yang diizinkan Android.

## Catatan dan batasan
- Nomor telepon/email tidak diverifikasi dengan OTP. Jangan gunakan untuk layanan publik sebelum menambahkan verifikasi identitas/kontak.
- Pesan belum dienkripsi end-to-end.
- Video dan gambar memakai bucket publik agar URL media dapat ditampilkan; siapa pun yang memiliki URL dapat mengakses media tersebut.
- Foto story yang sudah kedaluwarsa tidak tampil lagi, tetapi file-nya belum dihapus otomatis dari bucket `posts`.
- Belum ada notifikasi push, lupa kata sandi, blokir/lapor pengguna, moderasi konten, dan penghapusan akun.
- Build workflow menghasilkan APK release dengan konfigurasi signing default Flutter; siapkan upload keystore sendiri sebelum distribusi publik/Play Store.
- Kode telah diperbarui, tetapi perlu diuji build di GitHub Actions karena Flutter SDK tidak tersedia pada lingkungan penyuntingan ini.
