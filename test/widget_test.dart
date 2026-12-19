import 'package:flutter_test/flutter_test.dart';
import 'package:vibesapp/util.dart';

void main() {
  test('nomor telepon dinormalkan', () {
    expect(toLoginEmail('0812-3456-7890'), '6281234567890@$phoneDomain');
    expect(toLoginEmail('+62 812 3456 7890'), '6281234567890@$phoneDomain');
  });

  test('nomor tanpa 0 atau +62 juga dikenali, akun lama tetap dicoba', () {
    expect(toLoginEmail('81234567890'), '6281234567890@$phoneDomain');
    expect(loginCandidates('0812 3456 7890'),
        ['6281234567890@$phoneDomain', '6281234567890@$legacyPhoneDomain']);
    expect(loginCandidates('a@b.com'), ['a@b.com']);
    expect(loginCandidates('abc'), isEmpty);
    expect(phoneDomain.endsWith('.example') || phoneDomain.endsWith('.test'), isFalse);
  });

  test('identitas akun: nomor asli dulu, lalu email-palsu lama', () {
    final ids = loginIds('0812 3456 7890');
    expect(ids.first.phone, '+6281234567890');
    expect(ids.first.email, isNull);
    expect(ids.skip(1).every((e) => e.email != null), isTrue);
    expect(parseAuthId('Budi@Mail.com')!.email, 'budi@mail.com');
    expect(parseAuthId('abc'), isNull);
    expect(accountLabel('6281234567890@$phoneDomain', null), '+6281234567890');
    expect(accountLabel(null, '6281234567890'), '+6281234567890');
    expect(accountLabel('a@b.com', null), 'a@b.com');
  });

  test('email dan input salah', () {
    expect(toLoginEmail(' Budi@Mail.com '), 'budi@mail.com');
    expect(toLoginEmail('abc'), isNull);
    expect(toLoginEmail('budi@'), isNull);
  });

  test('ruang chat sama dari dua arah', () {
    expect(roomId('a', 'b'), roomId('b', 'a'));
  });

  test('waktu relatif', () {
    final now = DateTime(2026, 12, 18, 12);
    expect(timeAgo(now.subtract(const Duration(seconds: 10)), now: now), 'baru saja');
    expect(timeAgo(now.subtract(const Duration(minutes: 5)), now: now), '5 mnt');
    expect(timeAgo(now.subtract(const Duration(hours: 3)), now: now), '3 j');
    expect(timeAgo(now.subtract(const Duration(days: 2)), now: now), '2 h');
    expect(timeAgo(now.subtract(const Duration(days: 21)), now: now), '3 mgg');
  });

  test('hashtag diambil unik dan huruf kecil', () {
    expect(extractTags('Senja #Bali #bali di #pantai_2 tanpa# tag'), ['bali', 'pantai_2']);
    expect(extractTags('tidak ada'), isEmpty);
  });

  test('mention diambil unik dan email diabaikan', () {
    expect(extractMentions('Hai @Budi_1 dan @ani, cek @budi_1 serta a@bob.com'), ['budi_1', 'ani']);
    expect(extractMentions('tanpa mention @ab'), isEmpty);
  });

  test('validasi username', () {
    expect(isValidUsername('budi_99'), isTrue);
    expect(isValidUsername('Budi'), isFalse);
    expect(isValidUsername('ab'), isFalse);
    expect(isValidUsername('a b c'), isFalse);
  });

  test('perbandingan versi rilis', () {
    expect(isNewerVersion('v1.4.1', '1.4.0'), isTrue);
    expect(isNewerVersion('1.4.1', '1.4.1+7'), isFalse);
    expect(isNewerVersion('1.10.0', '1.9.9'), isTrue);
    expect(isNewerVersion('1.4.0', '1.4.1'), isFalse);
    expect(isNewerVersion('2.0', '1.9.9'), isTrue);
  });

  test('format durasi dan tanggal', () {
    expect(formatHours(168), '7 hari');
    expect(formatHours(36), '36 jam');
    expect(formatDateTime(DateTime(2026, 12, 19, 14, 5)), '19/12/2026 14.05');
  });

  test('format rupiah', () {
    expect(formatRupiah(0), 'Rp 0');
    expect(formatRupiah(5000), 'Rp 5.000');
    expect(formatRupiah(1250000), 'Rp 1.250.000');
    expect(formatRupiah(999), 'Rp 999');
  });

  test('judul riwayat koin', () {
    expect(coinEntryTitle('admin', 10), 'Koin ditambahkan admin');
    expect(coinEntryTitle('admin', -5), 'Koin dikurangi admin');
    expect(coinEntryTitle('gift_sent', -2, note: '🌹 Mawar', refName: 'Budi'), 'Gift 🌹 Mawar ke Budi');
    expect(coinEntryTitle('gift_sent', -2), 'Gift ke akun lain');
    expect(coinEntryTitle('blue_trial', -10), 'Beli centang biru');
    expect(coinEntryTitle('pin_slot', -15, note: '+1'), 'Beli slot semat +1');
    expect(coinEntryTitle('lain', 1), 'Transaksi koin');
  });

  test('versi 1.4.2 lebih baru dari 1.4.1', () {
    expect(isNewerVersion('v1.4.2', '1.4.1'), isTrue);
    expect(isNewerVersion('v1.4.1', '1.4.1+8'), isFalse);
  });
}

