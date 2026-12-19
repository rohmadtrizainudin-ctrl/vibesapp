import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';
import 'posts.dart';
import 'social.dart';

/// Mengikuti, berhenti mengikuti, atau membatalkan permintaan ikuti.
/// state: none | following | requested
Future<void> followAction(String id, {required bool isPrivate, required String state}) async {
  if (state == 'following') {
    await db.from('follows').delete().eq('follower', me).eq('following', id);
  } else if (state == 'requested') {
    await db.from('follow_requests').delete().eq('follower', me).eq('following', id);
  } else if (isPrivate) {
    await db.from('follow_requests').insert({'follower': me, 'following': id});
  } else {
    await db.from('follows').insert({'follower': me, 'following': id});
  }
}

Future<bool> confirm(BuildContext context, String title, String body, String action) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

/// Memblokir akun setelah konfirmasi. Mengembalikan true jika berhasil.
Future<bool> blockUser(BuildContext context, String id, String name) async {
  final ok = await confirm(
    context,
    'Blokir $name?',
    'Kalian tidak akan saling melihat postingan dan stories, dan tidak bisa saling berkirim pesan. Hubungan ikuti dihapus.',
    'Blokir',
  );
  if (!ok || !context.mounted) return false;
  try {
    await db.from('user_filters').insert({'user_id': me, 'target_id': id, 'kind': 'block'});
    if (context.mounted) showMessage(context, '$name diblokir');
    return true;
  } catch (_) {
    if (context.mounted) showMessage(context, 'Gagal memblokir');
    return false;
  }
}

/// Membisukan (on = true) atau membuka bisukan akun. Mengembalikan true jika berhasil.
Future<bool> setMute(BuildContext context, String id, String name, bool on) async {
  try {
    if (on) {
      await db.from('user_filters').insert({'user_id': me, 'target_id': id, 'kind': 'mute'});
    } else {
      await unfilter(id, 'mute');
    }
    if (context.mounted) showMessage(context, on ? '$name dibisukan' : 'Bisukan $name dibuka');
    return true;
  } catch (_) {
    if (context.mounted) showMessage(context, 'Gagal, coba lagi');
    return false;
  }
}

Future<void> unfilter(String id, String kind) async {
  await db.from('user_filters').delete().eq('user_id', me).eq('target_id', id).eq('kind', kind);
}

const reportReasons = {
  'spam': 'Spam',
  'abuse': 'Pelecehan atau ujaran kebencian',
  'nsfw': 'Konten dewasa',
  'impersonation': 'Meniru orang lain',
  'other': 'Lainnya',
};

/// Menampilkan pilihan alasan lalu mengirim laporan. type: post | comment | user | reel
Future<void> showReportSheet(BuildContext context, String type, String id) async {
  final reason = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const ListTile(
          title: Text('Laporkan', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('Pilih alasan laporan'),
        ),
        for (final e in reportReasons.entries) ListTile(title: Text(e.value), onTap: () => Navigator.pop(c, e.key)),
      ]),
    ),
  );
  if (reason == null || !context.mounted) return;
  try {
    await db.from('reports').insert({'reporter': me, 'target_type': type, 'target_id': id, 'reason': reason});
    if (context.mounted) showMessage(context, 'Laporan terkirim. Terima kasih.');
  } on PostgrestException catch (e) {
    if (context.mounted) showMessage(context, e.code == '23505' ? 'Kamu sudah melaporkan ini' : 'Laporan gagal dikirim');
  } catch (_) {
    if (context.mounted) showMessage(context, 'Laporan gagal dikirim');
  }
}

/// Membuka profil dari @username.
Future<void> openUserByUsername(BuildContext context, String username) async {
  try {
    final r = await db.rpc('profile_by_username', params: {'u': username});
    if (!context.mounted) return;
    if (r is Map && r['id'] != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(userId: '${r['id']}')));
    } else {
      showMessage(context, 'Akun @$username tidak ditemukan');
    }
  } catch (_) {
    if (context.mounted) showMessage(context, 'Gagal membuka profil');
  }
}

/// Daftar akun yang diblokir (kind = block) atau dibisukan (kind = mute).
class FilteredUsersPage extends StatefulWidget {
  const FilteredUsersPage(this.kind, {super.key});
  final String kind;
  @override
  State<FilteredUsersPage> createState() => _FilteredUsersPageState();
}

class _FilteredUsersPageState extends State<FilteredUsersPage> {
  List<Row_>? rows;
  bool get block => widget.kind == 'block';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final data = await db.rpc('filtered_users', params: {'k': widget.kind});
        if (mounted) setState(() => rows = [for (final e in data as List) Map<String, dynamic>.from(e as Map)]);
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(block ? 'Akun diblokir' : 'Akun dibisukan')),
        body: RefreshIndicator(
          onRefresh: load,
          child: ListView(children: [
            if (rows == null) const LinearProgressIndicator(),
            if (rows?.isEmpty == true) ListTile(title: Text(block ? 'Tidak ada akun yang diblokir' : 'Tidak ada akun yang dibisukan')),
            for (final u in rows ?? <Row_>[])
              ListTile(
                leading: Avatar(u['avatar_url'] as String?),
                title: userName(u),
                subtitle: Text('@${u['username']}'),
                trailing: OutlinedButton(
                  onPressed: () => act(context, () async {
                    await unfilter(u['id'] as String, widget.kind);
                    await load();
                  }),
                  child: Text(block ? 'Buka blokir' : 'Buka bisukan'),
                ),
              ),
          ]),
        ),
      );
}

/// Permintaan mengikuti yang masuk ke akun privat.
class FollowRequestsPage extends StatefulWidget {
  const FollowRequestsPage({super.key});
  @override
  State<FollowRequestsPage> createState() => _FollowRequestsPageState();
}

class _FollowRequestsPageState extends State<FollowRequestsPage> {
  List<Row_>? rows;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final data = await db.rpc('follow_requests_in');
        if (mounted) setState(() => rows = [for (final e in data as List) Map<String, dynamic>.from(e as Map)]);
      });

  Future<void> accept(String id) => act(context, () async {
        await db.rpc('accept_follow', params: {'req': id});
        if (mounted) {
          setState(() => rows?.removeWhere((u) => u['id'] == id));
          showMessage(context, 'Permintaan diterima');
        }
        await load();
      });

  Future<void> reject(String id) => act(context, () async {
        await db.from('follow_requests').delete().eq('follower', id).eq('following', me);
        await load();
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Permintaan mengikuti')),
        body: RefreshIndicator(
          onRefresh: load,
          child: ListView(children: [
            if (rows == null) const LinearProgressIndicator(),
            if (rows?.isEmpty == true) const ListTile(title: Text('Tidak ada permintaan')),
            for (final u in rows ?? <Row_>[])
              ListTile(
                leading: Avatar(u['avatar_url'] as String?),
                title: userName(u),
                subtitle: Text('@${u['username']}'),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(userId: u['id'] as String))),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton.filled(tooltip: 'Terima', onPressed: () => accept(u['id'] as String), icon: const Icon(Icons.check)),
                  IconButton.outlined(tooltip: 'Tolak', onPressed: () => reject(u['id'] as String), icon: const Icon(Icons.close)),
                ]),
              ),
          ]),
        ),
      );
}

/// Panel laporan untuk admin.
class AdminReportsPage extends StatefulWidget {
  const AdminReportsPage({super.key});
  @override
  State<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends State<AdminReportsPage> {
  List<Row_>? rows;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final data = await db.rpc('admin_reports', params: {'only_open': true});
        if (mounted) setState(() => rows = [for (final e in data as List) Map<String, dynamic>.from(e as Map)]);
      });

  Future<void> resolve(Row_ r, String action) async {
    if (action == 'ban') {
      final ok = await confirm(context, 'Ban akun?', 'Akun yang dilaporkan akan diblokir dari aplikasi.', 'Ban');
      if (!ok || !mounted) return;
    }
    await act(context, () async {
      await db.rpc('admin_resolve', params: {'rid': r['id'], 'act': action});
      await load();
    });
  }

  static const typeLabel = {'post': 'Postingan', 'comment': 'Komentar', 'user': 'Akun', 'reel': 'Reels'};

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Laporan masuk')),
        body: RefreshIndicator(
          onRefresh: load,
          child: ListView(children: [
            if (rows == null) const LinearProgressIndicator(),
            if (rows?.isEmpty == true) const ListTile(title: Text('Tidak ada laporan baru')),
            for (final r in rows ?? <Row_>[])
              Card(
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${typeLabel[r['target_type']] ?? r['target_type']} · ${reportReasons[r['reason']] ?? r['reason']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('Dilaporkan: @${(r['reported'] as Map?)?['username'] ?? '-'}  ·  oleh @${(r['reporter'] as Map?)?['username'] ?? '-'}',
                        style: Theme.of(context).textTheme.bodySmall),
                    if (r['thumb'] != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network('${r['thumb']}', height: 120, fit: BoxFit.cover)),
                      ),
                    if ('${r['preview'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${r['preview']}')),
                    if ('${r['message'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Catatan: ${r['message']}')),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, children: [
                      OutlinedButton(onPressed: () => resolve(r, 'dismiss'), child: const Text('Abaikan')),
                      if (r['target_type'] != 'user') OutlinedButton(onPressed: () => resolve(r, 'delete'), child: const Text('Hapus konten')),
                      FilledButton(onPressed: () => resolve(r, 'ban'), child: const Text('Ban akun')),
                    ]),
                  ]),
                ),
              ),
            const SizedBox(height: 24),
          ]),
        ),
      );
}
