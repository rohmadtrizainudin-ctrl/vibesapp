import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';
import 'posts.dart';
import 'push.dart';
import 'safety.dart';
import 'social.dart';
import 'util.dart';

/// Jumlah notifikasi yang belum dibaca (untuk lencana di ikon lonceng).
final ValueNotifier<int> unreadCount = ValueNotifier(0);
RealtimeChannel? _channel;

Future<void> refreshUnread() async {
  try {
    final n = await db.rpc('unread_notifications');
    unreadCount.value = n is num ? n.toInt() : 0;
  } catch (_) {}
}

/// Memuat jumlah awal dan memperbarui otomatis saat ada notifikasi baru.
void startNotificationListener() {
  refreshUnread();
  if (_channel != null) return;
  try {
    _channel = db
        .channel('notifications_$me')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: me),
          callback: (payload) {
            refreshUnread();
            showNotificationRow(payload.newRecord);
          },
        )
        .subscribe();
  } catch (_) {}
}

void stopNotificationListener() {
  final channel = _channel;
  _channel = null;
  if (channel != null) db.removeChannel(channel);
  unreadCount.value = 0;
}

class NotifBell extends StatelessWidget {
  const NotifBell({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: unreadCount,
        builder: (context, n, _) => IconButton(
          tooltip: 'Notifikasi',
          icon: Badge(
            isLabelVisible: n > 0,
            label: Text(n > 99 ? '99+' : '$n'),
            child: const Icon(Icons.notifications_none_rounded),
          ),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsPage()));
            refreshUnread();
          },
        ),
      );
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  List<Row_>? rows;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final data = await db.rpc('notifications_feed', params: {'lim': 50, 'off': 0});
        if (!mounted) return;
        setState(() => rows = [for (final e in data as List) Map<String, dynamic>.from(e as Map)]);
        await db.from('notifications').update({'read_at': DateTime.now().toUtc().toIso8601String()}).isFilter('read_at', null);
        refreshUnread();
      });

  String describe(Row_ n) {
    final comment = '${n['comment'] ?? ''}'.trim();
    final gift = '${n['gift'] ?? ''}'.trim();
    switch (n['action']) {
      case 'like':
        return 'menyukai postingan kamu';
      case 'comment':
        return comment.isEmpty ? 'mengomentari postingan kamu' : 'mengomentari: $comment';
      case 'follow':
        return 'mulai mengikuti kamu';
      case 'follow_request':
        return 'meminta untuk mengikuti kamu';
      case 'follow_accept':
        return 'menyetujui permintaan ikutimu';
      case 'mention':
        return comment.isEmpty ? 'menyebut kamu di postingan' : 'menyebut kamu di komentar: $comment';
      case 'profile_like':
        return 'menyukai profil kamu';
      case 'gift':
        return 'mengirim ${gift.isEmpty ? 'gift' : gift} ke profil kamu';
      default:
        return 'mengirim notifikasi';
    }
  }

  Future<void> open(Row_ n) async {
    final postId = n['post_id'];
    if (postId == null) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(userId: '${n['actor_id']}')));
      return;
    }
    try {
      final posts = await loadFeed('one', q: '$postId');
      if (!mounted) return;
      if (posts.isEmpty) return showMessage(context, 'Postingan tidak tersedia');
      await Navigator.push(context, MaterialPageRoute(builder: (_) => PostDetailPage(posts.first)));
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal membuka postingan');
    }
  }

  Future<void> answer(Row_ n, bool accept) => act(context, () async {
        final id = '${n['actor_id']}';
        if (accept) {
          await db.rpc('accept_follow', params: {'req': id});
          if (mounted) showMessage(context, 'Permintaan diterima');
        } else {
          await db.from('follow_requests').delete().eq('follower', id).eq('following', me);
        }
        await load();
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Notifikasi')),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(children: [
          if (rows == null) const LinearProgressIndicator(),
          if (rows?.isEmpty == true)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('Belum ada notifikasi'))),
          for (final n in rows ?? <Row_>[])
            ListTile(
              tileColor: n['read'] == true ? null : scheme.primaryContainer.withAlpha(60),
              leading: Avatar((n['actor'] as Map?)?['avatar_url'] as String?, radius: 22),
              title: Text.rich(TextSpan(children: [
                TextSpan(text: '${(n['actor'] as Map?)?['name'] ?? 'Pengguna'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: ' ${describe(n)}'),
              ])),
              subtitle: DateTime.tryParse('${n['created_at']}') == null
                  ? null
                  : Text(timeAgo(DateTime.parse('${n['created_at']}').toLocal())),
              trailing: n['pending'] == true
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton.filled(tooltip: 'Terima', onPressed: () => answer(n, true), icon: const Icon(Icons.check)),
                      IconButton.outlined(tooltip: 'Tolak', onPressed: () => answer(n, false), icon: const Icon(Icons.close)),
                    ])
                  : n['thumb'] != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.network('${n['thumb']}', width: 44, height: 44, fit: BoxFit.cover),
                        )
                      : null,
              onTap: () => open(n),
            ),
        ]),
      ),
    );
  }
}
