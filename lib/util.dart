/// Domain internal untuk akun nomor telepon (tidak ada email yang dikirim).
/// Supabase menolak domain contoh/tes (.example, example.com, .test) dengan
/// error "email_address_invalid", jadi gunakan domain biasa. Idealnya domain
/// milikmu sendiri. Pastikan "Confirm email" dimatikan di Supabase.
const phoneDomain = 'phone.vibesapp.app';

/// Domain lama (versi <= 1.4.2). Hanya dipakai agar akun lama tetap bisa masuk.
const legacyPhoneDomain = 'phone.vibesapp.example';

const _adminLogin = 'vibes@admin.vibesapp.example';

/// Nomor telepon (62...) dari input, atau null jika bukan nomor valid.
String? normalizePhone(String input) {
  var digits = input.trim().replaceAll(RegExp(r'[\s\-().]'), '');
  final international = digits.startsWith('+');
  if (international) digits = digits.substring(1);
  if (digits.startsWith('00')) {
    digits = digits.substring(2);
  } else if (!international) {
    if (digits.startsWith('0')) {
      digits = '62${digits.substring(1)}';
    } else if (digits.startsWith('8')) {
      digits = '62$digits';
    }
  }
  if (!RegExp(r'^[1-9]\d{8,14}$').hasMatch(digits)) return null;
  return digits;
}

/// Mengubah email atau nomor telepon menjadi ID login.
/// Mengembalikan null jika format tidak valid.
String? toLoginEmail(String input) {
  final text = input.trim();
  if (text.toLowerCase() == 'vibes') return _adminLogin;
  if (text.contains('@')) {
    final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text);
    return ok ? text.toLowerCase() : null;
  }
  final phone = normalizePhone(text);
  return phone == null ? null : '$phone@$phoneDomain';
}

/// Semua ID login yang dicoba saat masuk (yang baru dulu, lalu domain lama).
List<String> loginCandidates(String input) {
  final main = toLoginEmail(input);
  if (main == null) return const [];
  if (main.endsWith('@$phoneDomain')) {
    final phone = main.substring(0, main.length - phoneDomain.length - 1);
    return [main, '$phone@$legacyPhoneDomain'];
  }
  return [main];
}

/// Identitas akun: email ATAU nomor telepon (format E.164, contoh +62812...).
class AuthId {
  final String? email;
  final String? phone;
  const AuthId.email(String this.email) : phone = null;
  const AuthId.phone(String this.phone) : email = null;
  bool get isPhone => phone != null;

  /// Teks untuk ditampilkan ke pengguna.
  String get label => phone ?? email!;
}

/// Mengubah input menjadi identitas akun, atau null jika tidak valid.
AuthId? parseAuthId(String input) {
  final text = input.trim();
  if (text.contains('@')) {
    final e = toLoginEmail(text);
    return e == null ? null : AuthId.email(e);
  }
  final phone = normalizePhone(text);
  return phone == null ? null : AuthId.phone('+$phone');
}

/// Semua identitas yang dicoba saat masuk: nomor asli lebih dulu, lalu
/// email-palsu lama (akun yang dibuat sebelum ada verifikasi OTP).
List<AuthId> loginIds(String input) {
  final text = input.trim();
  if (text.toLowerCase() == 'vibes') return const [AuthId.email(_adminLogin)];
  final id = parseAuthId(text);
  if (id == null) return const [];
  if (!id.isPhone) return [id];
  final digits = id.phone!.substring(1);
  return [id, AuthId.email('$digits@$phoneDomain'), AuthId.email('$digits@$legacyPhoneDomain')];
}

/// Label akun untuk layar pengaturan/profil (menyembunyikan email-palsu).
String accountLabel(String? email, String? phone) {
  if (phone != null && phone.isNotEmpty) return phone.startsWith('+') ? phone : '+$phone';
  final e = email ?? '';
  for (final d in [phoneDomain, legacyPhoneDomain]) {
    if (e.endsWith('@$d')) return '+${e.substring(0, e.length - d.length - 1)}';
  }
  return e.isEmpty ? '-' : e;
}

/// Pesan galat autentikasi dalam bahasa Indonesia.
String authErrorText(Object e, {required bool register}) {
  String raw = '', code = '';
  try {
    raw = (e as dynamic).message?.toString() ?? '';
  } catch (_) {}
  try {
    code = (e as dynamic).code?.toString() ?? '';
  } catch (_) {}
  final m = raw.toLowerCase();
  if (m.contains('invalid login credentials') || code == 'invalid_credentials') {
    return 'Email/nomor telepon atau kata sandi salah';
  }
  if (m.contains('already registered') || code == 'user_already_exists' || code == 'email_exists') {
    return 'Akun ini sudah terdaftar. Silakan masuk';
  }
  if (code == 'email_address_invalid' || m.contains('is invalid')) {
    return 'Email/nomor ditolak server. Gunakan email asli, atau periksa pengaturan domain nomor telepon';
  }
  if (m.contains('not confirmed') || code == 'email_not_confirmed' || code == 'phone_not_confirmed') {
    return 'Akun belum diverifikasi';
  }
  if (m.contains('otp') || m.contains('token has expired') || code == 'otp_expired') {
    return 'Kode salah atau sudah kedaluwarsa. Minta kode baru';
  }
  if (code == 'sms_send_failed' || m.contains('sms')) {
    return 'Gagal mengirim SMS. Periksa pengaturan penyedia SMS di Supabase';
  }
  if (m.contains('rate limit') || code.contains('rate_limit') || m.contains('too many')) {
    return 'Terlalu banyak percobaan. Coba lagi beberapa menit lagi';
  }
  if (m.contains('password') && (m.contains('weak') || m.contains('least'))) {
    return 'Kata sandi terlalu lemah. Gunakan minimal 6 karakter';
  }
  if (m.contains('signups not allowed') || code == 'signup_disabled') {
    return 'Pendaftaran sedang ditutup';
  }
  return raw.isEmpty ? (register ? 'Gagal mendaftar' : 'Gagal masuk') : raw;
}

/// ID ruang chat yang sama untuk kedua pihak.
String roomId(String a, String b) => a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';

/// Waktu relatif singkat dalam bahasa Indonesia, misalnya "5 mnt" atau "2 j".
String timeAgo(DateTime time, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.inSeconds < 60) return 'baru saja';
  if (diff.inMinutes < 60) return '${diff.inMinutes} mnt';
  if (diff.inHours < 24) return '${diff.inHours} j';
  if (diff.inDays < 7) return '${diff.inDays} h';
  if (diff.inDays < 365) return '${diff.inDays ~/ 7} mgg';
  return '${diff.inDays ~/ 365} th';
}

/// Mengambil hashtag unik (huruf kecil, tanpa #) dari teks.
List<String> extractTags(String text) => {
      for (final m in RegExp(r'#([\p{L}\p{N}_]{1,50})', unicode: true).allMatches(text)) m.group(1)!.toLowerCase()
    }.toList();

final _mentionPattern = RegExp(r'(?<![\p{L}\p{N}_])@([A-Za-z0-9_]{3,30})', unicode: true);

/// Mengambil @username unik (huruf kecil, tanpa @) dari teks.
List<String> extractMentions(String text) => {
      for (final m in _mentionPattern.allMatches(text)) m.group(1)!.toLowerCase()
    }.toList();

/// Username: huruf kecil, angka, dan garis bawah, 3-30 karakter.
bool isValidUsername(String value) => RegExp(r'^[a-z0-9_]{3,30}$').hasMatch(value);

List<int> _versionParts(String v) {
  var s = v.trim();
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  s = s.split('+').first.split('-').first;
  return [for (final e in s.split('.')) int.tryParse(e) ?? 0];
}

/// True jika [latest] lebih baru dari [current] (contoh: "v1.4.1" > "1.4.0+6").
bool isNewerVersion(String latest, String current) {
  final a = _versionParts(latest), b = _versionParts(current);
  final n = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Durasi dalam jam menjadi teks: 168 -> "7 hari", 36 -> "36 jam".
String formatHours(int h) => h >= 24 && h % 24 == 0 ? '${h ~/ 24} hari' : '$h jam';

/// Tanggal dan jam singkat, contoh "19/12/2026 14.05".
String formatDateTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}.${two(t.minute)}';
}

/// Rupiah dengan pemisah ribuan titik: 5000 -> "Rp 5.000".
String formatRupiah(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}Rp $b';
}

/// Judul satu baris riwayat koin.
String coinEntryTitle(String reason, int delta, {String? note, String? refName}) {
  final extra = (note == null || note.isEmpty) ? '' : ' $note';
  switch (reason) {
    case 'admin':
      return delta > 0 ? 'Koin ditambahkan admin' : 'Koin dikurangi admin';
    case 'gift_sent':
      return 'Gift$extra ke ${refName ?? 'akun lain'}';
    case 'blue_trial':
      return 'Beli centang biru';
    case 'pin_slot':
      return 'Beli slot semat$extra';
    default:
      return 'Transaksi koin';
  }
}

