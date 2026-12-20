# VibesApp — proyek Flutter Android

## Fitur di versi ini
- **Baru di 1.4.3:** daftar dengan email memakai kode verifikasi (OTP) lewat SMTP, layar verifikasi, kirim ulang kode, dan perbaikan alur masuk/daftar.
- **Baru di 1.4.2:** **Riwayat koin** (Pengaturan > Riwayat koin, juga dari kartu koin dan Toko). **Semat postingan** di profil: 1 slot gratis, tambah **+1** atau **+2** slot di Toko dengan koin (maksimal 3, permanen); menyematkan lewat menu titik tiga pada postingan sendiri. **Semat komentar**: pemilik postingan menyematkan 1 komentar lewat menu komentar. **Harga diatur admin:** Pengaturan > Panel admin > ikon toko membuka halaman *Harga dan toko* (centang biru, slot semat, harga tiap gift, dan daftar harga koin dalam Rupiah yang tampil di dialog Beli koin; daftar ini kosong sampai admin mengisinya). Tampilan: judul profil (di atas foto) memakai username, dan beranda menampilkan username huruf kecil tanpa @ (nama akun tetap tampil di bawah foto profil). Harga bawaan slot semat: +1 = 15 koin, +2 = 25 koin (bisa diubah admin).
- **Baru di 1.4.1:** **Toko** (Pengaturan > Toko) untuk membeli **centang biru trial** dengan koin. Harga (koin), durasi (jam), buka/tutup penjualan, dan batas 1x beli per akun diatur admin lewat Pengaturan > Panel admin > ikon toko. Centang trial hilang otomatis saat masa aktif habis; centang permanen dari admin tidak terpengaruh. **Update dalam aplikasi:** saat dibuka, aplikasi memeriksa rilis terbaru di GitHub Releases dan memasangnya langsung (Android tetap meminta satu ketukan "Pasang"); juga ada Pengaturan > Periksa pembaruan.
- **Baru di 1.4.0:** like profil (tombol Suka di profil orang lain, hitungan "Disukai" di statistik) dan gift profil (Love 2 koin, Mawar 2 koin, Cincin 5 koin, Kado 5 koin) yang tampil di profil penerima. Koin dipakai khusus untuk mengirim gift; saldo hanya terlihat oleh pemiliknya di profil sendiri. Pembelian koin diarahkan ke akun resmi **@vibes**, lalu admin menambahkan koin lewat Pengaturan > Panel admin (ikon koin di tiap akun; angka negatif untuk mengurangi). Harga gift ada di tabel `gift_catalog` dan bisa diubah lewat SQL Editor. Perbaikan: menonaktifkan akun privat dan menerima permintaan ikuti lebih tahan error, dan pesan gagal sekarang menampilkan penyebabnya.
- **Baru di 1.3.0:** notifikasi (like, komentar, ikuti, mention) dengan lencana realtime di ikon lonceng; blokir dan bisukan akun; laporan postingan/komentar/akun beserta panel laporan untuk admin; akun privat dengan permintaan mengikuti; `@username` yang bisa diketuk dan memicu notifikasi mention; username bisa diubah di Edit profil. Nama aplikasi di layar HP adalah **VibesApp** dan ikon aplikasi sudah dipasang (ikon adaptive + ikon di halaman masuk).
- **Baru di 1.2.0 (terinspirasi Pixelfed):** beranda feed foto (carousel sampai 10 foto, like dengan ketuk dua kali, komentar), stories 24 jam dengan cincin sudah/belum dilihat, bookmark, koleksi, hashtag otomatis dari caption, tab Jelajah (cari orang/#hashtag, hashtag populer, postingan terpopuler), profil dengan bio dan grid foto, serta tema terang/gelap (Pengaturan > Tema).
- Daftar dan masuk dengan **email** atau **nomor WhatsApp**. Kode verifikasi (OTP) dikirim lewat email (SMTP) atau lewat WhatsApp (gateway Fonnte). Akun yang belum diverifikasi tidak bisa masuk; saat mencoba masuk, aplikasi otomatis mengirim kode baru. Akun lama berbasis nomor tanpa OTP tetap bisa masuk.
- Chat pribadi realtime berbasis teks dan foto.
- Reels video vertikal, unggah video, like, dan komentar.
- Profil: ubah nama dan foto profil.
- Kebijakan akses Supabase (RLS) untuk data pengguna dan file.

## Aktifkan verifikasi email (SMTP)
1. **Confirm email:** Authentication → Sign In / Providers → Email → nyalakan **Confirm email**.
2. **SMTP sendiri:** Authentication → Emails → SMTP Settings → nyalakan **Enable Custom SMTP**. Email bawaan Supabase sangat dibatasi (hanya beberapa email per jam dan hanya ke anggota tim), jadi tidak cukup untuk pengguna umum. Pilih salah satu penyedia:
   - **Resend** (host `smtp.resend.com`, port 465, username `resend`, password = API key). Perlu verifikasi domain milikmu untuk mengirim ke semua orang.
   - **Brevo** (host `smtp-relay.brevo.com`, port 587, username dan password dari menu SMTP & API). Paket gratis ada batas harian.
   - **Gmail** (host `smtp.gmail.com`, port 465, password = App Password; butuh verifikasi 2 langkah). Cukup untuk uji coba, batas kirim kecil.
   Isi juga *Sender email* dan *Sender name* (contoh: VibesApp).
3. **Template kode:** Authentication → Emails → **Confirm sign up**, ganti isinya agar memuat kode, bukan tautan:
   `<h2>Kode verifikasi VibesApp</h2><p>Kode kamu: <b>{{ .Token }}</b></p><p>Berlaku sementara. Abaikan email ini jika bukan kamu.</p>`
4. Authentication → Rate Limits: atur batas email per jam sesuai kebutuhan setelah SMTP aktif.
5. Uji: daftar dengan email asli, cek kotak masuk dan folder spam, masukkan kode di aplikasi.

## Login nomor WhatsApp (kode OTP lewat Fonnte)
Supabase tidak mengirim WhatsApp sendiri, jadi kode dikirim oleh fungsi kecil (Edge Function) yang memanggil Fonnte.
1. **Fonnte:** daftar di fonnte.com, tambahkan *device* memakai nomor WhatsApp khusus (jangan nomor pribadi), pindai QR, lalu salin **token** device. Fonnte memakai koneksi WhatsApp Web tidak resmi, jadi nomornya bisa diblokir WhatsApp bila dipakai berlebihan. Gunakan nomor cadangan dan jangan kirim pesan massal.
2. **Edge Function:** Supabase → Edge Functions → *Deploy a new function* → *Via Editor*. Beri nama `send-sms`, hapus isi contoh, tempel isi file `supabase/functions/send-sms/index.ts`, lalu Deploy. Setelah itu buka pengaturan fungsi `send-sms` dan **matikan "Verify JWT"** (hook Supabase tidak membawa JWT, keamanannya dijaga tanda tangan hook).
3. **Hook:** Authentication → Hooks → **Send SMS** → aktifkan → pilih tipe *Edge Function* → pilih `send-sms` → klik *Generate secret* dan salin hasilnya (berbentuk `v1,whsec_...`) → simpan.
4. **Secrets:** Edge Functions → Secrets → tambahkan dua secret: `SEND_SMS_HOOK_SECRETS` (isi dengan secret dari langkah 3, lengkap dengan `v1,whsec_`) dan `FONNTE_TOKEN` (token dari langkah 1).
5. **Phone provider:** Authentication → Sign In / Providers → **Phone** → aktifkan Phone provider dan **Enable phone confirmations**. Karena hook aktif, penyedia SMS bawaan tidak dipakai. Kalau dashboard tetap meminta memilih penyedia, isi data apa saja.
6. **Batas kirim:** Authentication → Rate Limits → atur jumlah SMS per jam supaya tidak ada yang menyalahgunakan pendaftaran untuk menghabiskan kuota Fonnte (bawaan 30 per jam).
7. Jalankan `update_1.4.5.sql` (untuk fitur panggilan) di SQL Editor.
8. Uji: Daftar memakai nomor WhatsApp, kode harus masuk ke WhatsApp dalam beberapa detik. Bila tidak, lihat Edge Functions → send-sms → Logs.

## Panggilan suara
- Tombol telepon ada di pojok kanan atas layar chat. Panggilan memakai WebRTC, sinyalnya lewat Supabase Realtime (tabel `calls` dan `call_signals`, dibuat oleh `update_1.4.5.sql`).
- **Batasan:** mulai 1.4.6 panggilan masuk muncul sebagai notifikasi dering selama aplikasi terbuka atau berjalan di latar belakang (lihat bagian Notifikasi pop up). Jika aplikasi benar-benar dimatikan paksa oleh Android atau HP menghemat baterai agresif, notifikasi tidak masuk; push penuh membutuhkan Firebase (FCM) yang belum dipasang.
- **Server TURN (disarankan):** tanpa TURN, panggilan bisa gagal di sebagian jaringan seluler. Daftar ke penyedia TURN (misalnya Metered atau Cloudflare), lalu di GitHub: Settings → Secrets and variables → Actions → tambahkan *Variables* `TURN_URL` (contoh `turn:alamat:3478,turns:alamat:443?transport=tcp`), `TURN_USER`, dan *Secret* `TURN_PASS`. Kredensial ini ikut tertanam di APK, jadi pakai kredensial khusus aplikasi.
- Saat pertama menelepon, Android akan meminta izin mikrofon.

## Notifikasi pop up (1.4.6)
- Menampilkan pop up untuk chat masuk, panggilan masuk, gift, like, komentar, pengikut baru, dan update aplikasi. Saat pertama dibuka di Android 13+, izinkan notifikasi.
- Agar tetap jalan saat aplikasi ditutup dari daftar aplikasi terbaru, aplikasi menampilkan satu notifikasi tetap "VibesApp aktif" (bisa dimatikan di Pengaturan > Notifikasi di latar belakang).
- Di HP dengan penghemat baterai agresif (Xiaomi, Oppo, Vivo, Samsung), atur baterai VibesApp ke "Tanpa batasan" dan izinkan "Mulai otomatis".
- Perlu `update_1.4.6.sql`. Setelah build baru terpasang, cek log langkah "Siapkan Android dan dependensi" memuat baris `ForegroundService`.

## 1. Siapkan Supabase
1. Buat proyek di https://supabase.com.
2. Buka SQL Editor, jalankan seluruh isi `supabase.sql` pada proyek baru.
3. Untuk uji coba tanpa OTP, matikan Confirm email (daftar via email akan langsung masuk). Untuk produksi, nyalakan dan ikuti bagian *Aktifkan verifikasi email (SMTP)* di atas.
4. Salin Project URL dan anon/publishable key dari Project Settings → API.
5. Jangan pernah masukkan `service_role` atau secret key ke aplikasi.

**Penting:** `supabase.sql` ini untuk instalasi baru. Jika proyek Supabase lama sudah memakai skema VibesApp sebelumnya, jangan jalankan ulang seluruh file karena tabel/trigger lama bisa bentrok. Buat backup dan siapkan migrasi skema terlebih dahulu.

### Upgrade ke 1.4.6
Jalankan `update_1.4.6.sql` di SQL Editor setelah `update_1.4.5.sql` (aman diulang). File ini memperbaiki panggilan yang menggantung, membuat fungsi `follow_user` / `unfollow_user` untuk fitur ikuti, dan memastikan Realtime aktif untuk pesan dan notifikasi.

### Upgrade ke 1.4.2
Jalankan `update_1.4.2.sql` di SQL Editor setelah `update_1.4.1.sql` (sekali saja). Tanpa file ini, Toko (slot semat), riwayat koin, dan semat komentar/postingan akan menampilkan error.

### Upgrade ke 1.4.1
Jalankan `update_1.4.1.sql` di SQL Editor setelah `update_1.4.0.sql` (sekali saja). Pembersihan centang trial yang kedaluwarsa berjalan lewat pg_cron bila aktif di proyekmu, dan juga setiap kali ada pengguna membuka aplikasi.

### Upgrade dari versi lama ke 1.4.0
Jalankan berurutan di SQL Editor (lewati yang sudah pernah dijalankan): `update_1.1.0.sql`, `update_1.1.1.sql`, `update_1.2.0.sql`, `update_1.3.0.sql`, lalu `update_1.4.0.sql`. Setiap file hanya boleh dijalankan sekali. Untuk instalasi baru: `supabase.sql`, lalu semua file update (sampai `update_1.4.2.sql`) sesuai urutan.

Catatan 1.4.0: `update_1.4.0.sql` membuat dompet koin untuk semua akun (saldo awal 0) dan mengubah username akun admin login `vibes` menjadi `vibes` bila belum dipakai akun lain, supaya tombol "Buka @vibes" berfungsi. Jika akun resmi memakai username lain, ubah di Edit profil menjadi `vibes`.

Catatan 1.3.0: akun lama otomatis mendapat username dari nama + 5 karakter id (contoh `budi_a1b2c`); pengguna bisa menggantinya di Edit profil. Postingan dan reels akun privat, akun yang diblokir, atau akun yang dibanned tidak lagi bisa dibaca lewat query langsung ke tabel.

## 2. Build APK melalui GitHub
1. Buat repository GitHub.
2. Ekstrak ZIP proyek ini, lalu unggah seluruh isi folder ke root repository (termasuk folder `.github`). Jangan mengunggah ZIP ini sebagai satu file.
3. Pastikan workflow berada di `.github/workflows/build.yml`.
4. Buka Settings → Secrets and variables → Actions → Variables, tambahkan:
   - `SUPABASE_URL` = Project URL
   - `SUPABASE_ANON_KEY` = anon/publishable key
5. Buka Actions → Build VibesApp APK → Run workflow.
6. Setelah proses berhasil, unduh artifact `VibesApp-APK`.

### Update dalam aplikasi (mulai 1.4.1)
Agar APK baru bisa menimpa versi lama, setiap build harus ditandatangani dengan **kunci yang sama**. Build lama memakai kunci acak milik tiap runner GitHub, jadi siapkan satu kunci tetap (sekali saja):
1. Di komputer yang punya Java, jalankan:
   `keytool -genkey -v -keystore debug.keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"`
2. Ubah ke base64 satu baris: `base64 -w0 debug.keystore` (Mac: `base64 -i debug.keystore`).
3. Di GitHub: Settings > Secrets and variables > Actions > **Secrets** > New secret, nama `DEBUG_KEYSTORE_BASE64`, isi hasil base64 tadi.
4. Simpan file `debug.keystore` di tempat aman (jangan diunggah ke repo). Jika hilang, pengguna harus memasang ulang manual.

Alur rilis berikutnya: naikkan `version:` di `pubspec.yaml` (mis. `1.4.3+9`), ubah `RELEASE_NOTES.md`, lalu jalankan workflow. Workflow menerbitkan GitHub Release `v1.4.3` berisi APK; aplikasi pengguna mendeteksinya saat dibuka dan memasangnya.

**Peralihan ke 1.4.1:** karena kunci tanda tangan berubah, pengguna 1.4.0 harus **uninstall lalu pasang APK 1.4.1 sekali secara manual** (data akun aman di Supabase; cukup masuk lagi). Mulai 1.4.2 semuanya bisa lewat update dalam aplikasi.

Syarat: repository harus **publik** (aplikasi membaca GitHub Releases tanpa login). Android akan meminta izin "pasang aplikasi dari sumber ini" pada pembaruan pertama dan satu ketukan "Pasang" tiap update; Android tidak mengizinkan pemasangan benar-benar senyap.

## 3. Pasang di Android
Ekstrak artifact, buka `app-release.apk`, lalu izinkan pemasangan aplikasi dari sumber yang diizinkan Android.

## Catatan dan batasan
- Verifikasi OTP bergantung pada SMTP yang sudah diatur di Supabase. Tanpa itu kode tidak terkirim.
- Pesan belum dienkripsi end-to-end.
- Video dan gambar memakai bucket publik agar URL media dapat ditampilkan; siapa pun yang memiliki URL dapat mengakses media tersebut.
- Foto story yang sudah kedaluwarsa tidak tampil lagi, tetapi file-nya belum dihapus otomatis dari bucket `posts`.
- Belum ada notifikasi push (notifikasi hanya di dalam aplikasi), lupa kata sandi, dan penghapusan akun. Laporan hanya ditinjau manual lewat Pengaturan > Laporan masuk (admin).
- Jumlah like/komentar reels dan postingan masih bisa terbaca walau kontennya privat; hanya isi dan medianya yang dibatasi.
- Hubungan blokir tidak menyembunyikan komentar reels.
- Build workflow menghasilkan APK release dengan konfigurasi signing default Flutter; siapkan upload keystore sendiri sebelum distribusi publik/Play Store.
- Kode telah diperbarui, tetapi perlu diuji build di GitHub Actions karena Flutter SDK tidak tersedia pada lingkungan penyuntingan ini.
