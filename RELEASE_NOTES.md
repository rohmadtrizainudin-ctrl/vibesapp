Fitur baru:
- Panggilan tetap berjalan saat aplikasi ditinggalkan: selama telepon ada notifikasi "Panggilan suara" dan mikrofon tidak lagi dibisukan Android.

Perbaikan:
- Ikuti gagal dengan galat "recipient_id": trigger rusak di database dihapus lewat update_1.4.7.sql.
- Telepon tidak berdering: hak akses tabel panggilan ditambahkan, dan galat panggilan kini ditampilkan, tidak lagi disembunyikan.
- Wajib jalankan update_1.4.7.sql di Supabase.

Fitur baru:
- Notifikasi pop up Android: chat masuk, panggilan masuk (layar dering), gift, like, komentar, pengikut baru, dan pembaruan aplikasi.
- Pengaturan > Notifikasi di latar belakang: menjaga notifikasi tetap masuk saat aplikasi ditutup (menampilkan satu notifikasi "VibesApp aktif").

Perbaikan:
- Panggilan suara tidak tersambung ke lawan: sinyal dan status panggilan kini juga dicek langsung ke database (cadangan Realtime), panggilan yang menggantung tidak lagi membuat akun "sedang dalam panggilan lain", dan daftar server STUN ditambah.
- Ikuti selalu gagal: proses ikuti/berhenti ikuti kini lewat fungsi server yang menentukan sendiri akun publik atau privat. Pesan galat kini menyertakan penyebabnya.
- Wajib jalankan update_1.4.6.sql di Supabase.

Fitur baru:
- Daftar dan masuk dengan nomor WhatsApp. Kode verifikasi dikirim lewat WhatsApp.
- Panggilan suara dalam aplikasi. Ketuk ikon telepon di pojok kanan atas layar chat.

Fitur baru:
- Daftar dengan email kini memakai kode verifikasi (OTP) yang dikirim ke email. Masukkan kode di layar verifikasi, lalu langsung masuk. Ada tombol kirim ulang kode.
- Akun yang belum diverifikasi akan otomatis dikirimi kode baru saat mencoba masuk.

Perbaikan:
- Alur masuk dan daftar dirapikan: tombol lihat kata sandi, pesan galat berbahasa Indonesia, dan pesan jelas setelah mendaftar.
- Pendaftaran baru lewat nomor telepon ditutup (tanpa OTP tidak aman). Akun nomor lama tetap bisa masuk.

Fitur baru:
- Riwayat koin: lihat semua pembelian, gift, dan penyesuaian saldo (Pengaturan > Riwayat koin, atau dari kartu koin di profil dan Toko).
- Semat postingan di profil: 1 slot gratis. Beli slot tambahan +1 atau +2 di Toko (maksimal 3 sematan).
- Semat komentar: pemilik postingan bisa menyematkan 1 komentar di atas daftar komentar.
- Toko: pilihan pembelian slot semat +1 dan +2, selain centang biru.
- Admin: halaman Harga dan toko untuk mengatur harga centang biru, slot semat, gift, dan daftar harga koin (Rupiah).

Perubahan:
- Nama di atas foto profil kini memakai username; nama akun tetap tampil di bawah foto.
- Di beranda, nama akun diganti username huruf kecil tanpa @.
