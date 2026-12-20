import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'main.dart';
import 'push.dart';
import 'util.dart';

/// Repository GitHub tempat rilis APK, diisi otomatis oleh workflow (owner/nama-repo).
const githubRepo = String.fromEnvironment('GITHUB_REPO');

/// Info rilis terbaru dari GitHub Releases.
class AppRelease {
  AppRelease({required this.version, required this.notes, required this.url, this.sha256});
  final String version;
  final String notes;
  final String url;
  final String? sha256;
}

String? _shownFor;

/// Mengambil rilis terbaru. Null jika belum ada rilis atau tidak ada file APK.
Future<AppRelease?> fetchLatestRelease() async {
  final res = await http
      .get(Uri.https('api.github.com', '/repos/$githubRepo/releases/latest'), headers: {'Accept': 'application/vnd.github+json'})
      .timeout(const Duration(seconds: 15));
  if (res.statusCode == 404) return null;
  if (res.statusCode != 200) throw Exception('GitHub ${res.statusCode}');
  final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
  final tag = '${json['tag_name'] ?? ''}';
  for (final a in (json['assets'] as List? ?? const [])) {
    final m = a as Map;
    final url = '${m['browser_download_url'] ?? ''}';
    // Hanya terima unduhan dari repo yang dikonfigurasi, dan hanya APK.
    if (!'${m['name']}'.toLowerCase().endsWith('.apk')) continue;
    if (!url.startsWith('https://github.com/$githubRepo/')) continue;
    final digest = '${m['digest'] ?? ''}';
    return AppRelease(
      version: tag,
      notes: '${json['body'] ?? ''}'.trim(),
      url: url,
      sha256: digest.startsWith('sha256:') ? digest.substring(7) : null,
    );
  }
  return null;
}

String? _notifiedFor;

/// Cek diam-diam di latar belakang; bila ada versi baru, tampilkan notifikasi pop up sekali per versi.
Future<void> backgroundUpdateCheck() async {
  if (!Platform.isAndroid || githubRepo.isEmpty) return;
  try {
    final latest = await fetchLatestRelease();
    if (latest == null || _notifiedFor == latest.version) return;
    if (!isNewerVersion(latest.version, await currentAppVersion())) return;
    _notifiedFor = latest.version;
    await notifyUpdate(latest.version);
  } catch (_) {}
}

Future<String> currentAppVersion() async => (await PackageInfo.fromPlatform()).version;

/// Memeriksa pembaruan. [manual] true menampilkan hasil walau tidak ada pembaruan.
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  if (!Platform.isAndroid) return;
  if (githubRepo.isEmpty) {
    if (manual) showMessage(context, 'Pembaruan otomatis belum dikonfigurasi pada build ini');
    return;
  }
  try {
    final current = await currentAppVersion();
    final latest = await fetchLatestRelease();
    if (!context.mounted) return;
    if (latest == null || !isNewerVersion(latest.version, current)) {
      if (manual) showMessage(context, 'Aplikasimu sudah versi terbaru ($current)');
      return;
    }
    if (!manual && _shownFor == latest.version) return;
    _shownFor = latest.version;
    if (!manual && _notifiedFor != latest.version) {
      _notifiedFor = latest.version;
      notifyUpdate(latest.version);
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Pembaruan tersedia'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Versi ${latest.version.replaceFirst(RegExp(r'^[vV]'), '')} siap dipasang (versimu: $current).'),
            if (latest.notes.isNotEmpty) ...[const SizedBox(height: 12), Text(latest.notes)],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nanti')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Perbarui sekarang')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    await showDialog<void>(context: context, barrierDismissible: false, builder: (_) => _DownloadDialog(release: latest));
  } catch (_) {
    if (manual && context.mounted) showMessage(context, 'Gagal memeriksa pembaruan, periksa koneksi lalu coba lagi');
  }
}

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({required this.release});
  final AppRelease release;
  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  StreamSubscription<OtaEvent>? sub;
  double? progress;
  String status = 'Menyiapkan unduhan…';
  String? error;
  bool installing = false;

  @override
  void initState() {
    super.initState();
    start();
  }

  void start() {
    setState(() {
      error = null;
      progress = null;
      status = 'Menyiapkan unduhan…';
    });
    try {
      sub = OtaUpdate()
          .execute(
            widget.release.url,
            destinationFilename: 'VibesApp-${widget.release.version.replaceFirst(RegExp(r'^[vV]'), '')}.apk',
            sha256checksum: widget.release.sha256,
          )
          .listen(onEvent, onError: (Object e) => fail('Gagal mengunduh pembaruan'));
    } catch (_) {
      fail('Gagal memulai unduhan');
    }
  }

  void fail(String text) {
    if (mounted) setState(() => error = text);
  }

  void onEvent(OtaEvent e) {
    if (!mounted) return;
    final name = e.status.name;
    if (name == 'DOWNLOADING') {
      final pct = int.tryParse('${e.value}') ?? 0;
      setState(() {
        progress = pct / 100;
        status = 'Mengunduh… $pct%';
      });
    } else if (name == 'INSTALLING') {
      setState(() {
        installing = true;
        progress = 1;
        status = 'Unduhan selesai. Ketuk "Pasang" pada layar Android yang muncul.';
      });
    } else if (name.endsWith('ERROR') || name == 'CANCELED') {
      fail(switch (name) {
        'PERMISSION_NOT_GRANTED_ERROR' => 'Izinkan VibesApp memasang aplikasi di pengaturan Android, lalu coba lagi.',
        'CHECKSUM_ERROR' => 'File unduhan tidak cocok (checksum). Coba lagi.',
        'ALREADY_RUNNING_ERROR' => 'Unduhan sudah berjalan.',
        'INSTALLATION_ERROR' => 'Pemasangan gagal. Jika berkali-kali gagal, pasang APK terbaru secara manual sekali.',
        _ => 'Gagal memperbarui ($name).',
      });
    }
  }

  @override
  void dispose() {
    if (!installing) sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Memperbarui VibesApp'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (error == null) ...[
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 12),
            Text(status),
          ] else
            Text(error!),
        ]),
        actions: [
          if (error != null) TextButton(onPressed: () { sub?.cancel(); start(); }, child: const Text('Coba lagi')),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(installing ? 'Tutup' : 'Batal')),
        ],
      );
}
