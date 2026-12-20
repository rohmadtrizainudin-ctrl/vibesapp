import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'chat.dart';
import 'coins.dart';
import 'explore.dart';
import 'main.dart';
import 'posts.dart';
import 'profile.dart';
import 'push.dart';
import 'reels.dart';
import 'safety.dart';
import 'shop.dart';
import 'theme.dart';
import 'updater.dart';
import 'util.dart';

typedef Row_ = Map<String, dynamic>;
String get me => db.auth.currentUser!.id;

Widget userName(dynamic p) => Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text('${p?['name'] ?? 'Pengguna'}', overflow: TextOverflow.ellipsis)),
      if (p?['verified'] == true)
        const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.verified, size: 16, color: Colors.blue)),
    ]);

/// Username huruf kecil tanpa @ (dipakai di beranda dan judul profil), lengkap dengan centang biru.
String handleText(dynamic p) {
  final u = '${p?['username'] ?? ''}'.trim().toLowerCase();
  return u.isNotEmpty ? u : '${p?['name'] ?? 'pengguna'}';
}

Widget handleName(dynamic p) => Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(handleText(p), overflow: TextOverflow.ellipsis)),
      if (p?['verified'] == true)
        const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.verified, size: 16, color: Colors.blue)),
    ]);

/// Teks error yang ramah: pesan dari server (raise exception) ditampilkan apa adanya,
/// error lain menampilkan kode agar penyebabnya mudah dilacak.
String errorText(Object e) {
  if (e is PostgrestException) {
    if (e.code == 'P0001' && e.message.isNotEmpty) return e.message;
    final m = e.message.trim();
    final detail = m.isEmpty ? '' : ': ${m.length > 90 ? '${m.substring(0, 90)}…' : m}';
    return 'Gagal (kode ${e.code ?? '-'})$detail';
  }
  return 'Gagal, coba lagi';
}

Future<void> act(BuildContext c, Future<dynamic> Function() f) async {
  try {
    await f();
  } catch (e) {
    if (c.mounted) showMessage(c, errorText(e));
  }
}

String _trialText(Row_ u) {
  final t = DateTime.tryParse('${u['verified_until'] ?? ''}');
  return t == null ? '' : ' • trial s.d. ${formatDateTime(t.toLocal())}';
}

/// mode: friends, requests, people, admin
class UserList extends StatefulWidget {
  const UserList(this.mode, {super.key, this.query = ''});
  final String mode;
  final String query;
  @override
  State<UserList> createState() => _UserListState();
}

class _UserListState extends State<UserList> {
  late String q = widget.query;
  List<Row_>? rows;
  Set<String> following = {}, requested = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final List data = widget.mode == 'admin'
            ? await db.rpc('admin_users', params: {'q': q})
            : await db.rpc(widget.mode, params: widget.mode == 'people' ? {'q': q} : null);
        final f = await db.from('follows').select('following').eq('follower', me);
        final rq = await db.from('follow_requests').select('following').eq('follower', me);
        if (!mounted) return;
        setState(() {
          rows = List<Row_>.from(data);
          following = {for (final r in f) r['following'] as String};
          requested = {for (final r in rq) r['following'] as String};
        });
      });

  Widget action(Row_ u) {
    final id = u['id'] as String;
    if (widget.mode == 'admin') {
      if (u['is_admin'] == true) return const Text('Admin');
      Future<void> set(bool ban, bool ver) => act(context, () async {
            await db.rpc('admin_set', params: {'target': id, 'is_banned': ban, 'is_verified': ver});
            await load();
          });
      final ban = u['banned'] == true, ver = u['verified'] == true;
      final coins = (u['coins'] as num?)?.toInt() ?? 0;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Koin',
          onPressed: () async {
            if (await giveCoinsDialog(context, id, '${u['name'] ?? 'akun ini'}', coins)) await load();
          },
          icon: const Icon(Icons.monetization_on_outlined, color: Colors.amber),
        ),
        IconButton(tooltip: 'Centang biru', onPressed: () => set(ban, !ver), icon: Icon(Icons.verified, color: ver ? Colors.blue : Colors.grey)),
        IconButton(tooltip: 'Ban', onPressed: () => set(!ban, ver), icon: Icon(Icons.block, color: ban ? Colors.red : Colors.grey)),
      ]);
    }
    final state = following.contains(id) ? 'following' : requested.contains(id) ? 'requested' : 'none';
    return OutlinedButton(
      onPressed: () => act(context, () async {
        await followAction(id, isPrivate: u['private'] == true, state: state);
        await load();
      }),
      child: Text(state == 'following'
          ? 'Berhenti ikuti'
          : state == 'requested'
              ? 'Diminta'
              : widget.mode == 'requests'
                  ? 'Ikuti balik'
                  : u['private'] == true
                      ? 'Minta ikuti'
                      : 'Ikuti'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final search = widget.mode == 'admin';
    return Column(children: [
      if (search)
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            onSubmitted: (v) {
              q = v.trim();
              load();
            },
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Cari nama lalu tekan enter'),
          ),
        ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(children: [
            if (rows == null) const LinearProgressIndicator(),
            if (rows?.isEmpty == true) const ListTile(title: Text('Belum ada akun di sini')),
            for (final u in rows ?? <Row_>[])
              ListTile(
                leading: CircleAvatar(
                  backgroundImage: u['avatar_url'] != null ? NetworkImage(u['avatar_url'] as String) : null,
                  child: u['avatar_url'] == null ? const Icon(Icons.person) : null,
                ),
                title: userName(u),
                subtitle: u['username'] != null ? Text(widget.mode == 'admin' ? '@${u['username']} • ${u['coins'] ?? 0} koin${_trialText(u)}' : '@${u['username']}') : null,
                trailing: action(u),
                onTap: widget.mode == 'admin'
                    ? null
                    : () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(userId: u['id'] as String))),
              ),
          ]),
        ),
      ),
    ]);
  }
}

class ContactsPage extends StatelessWidget {
  const ContactsPage({super.key});
  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: _Bar(),
          body: TabBarView(children: [UserList('friends'), UserList('requests'), UserList('people')]),
        ),
      );
}

class _Bar extends StatelessWidget implements PreferredSizeWidget {
  const _Bar();
  @override
  Size get preferredSize => const Size.fromHeight(104);
  @override
  Widget build(BuildContext context) => AppBar(
        title: const Text('VibesApp'),
        actions: [IconButton(tooltip: 'Cari', icon: const Icon(Icons.search_rounded), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchPage())))],
        bottom: const TabBar(tabs: [Tab(text: 'Teman'), Tab(text: 'Permintaan'), Tab(text: 'Disarankan')]),
      );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Row_? p;
  String? version;
  bool bgNotif = true;

  @override
  void initState() {
    super.initState();
    load();
    backgroundEnabled().then((v) {
      if (mounted) setState(() => bgNotif = v);
    });
    currentAppVersion().then((v) {
      if (mounted) setState(() => version = v);
    }, onError: (_) {});
  }

  Future<void> load() => act(context, () async {
        final row = await db.from('profiles').select().eq('id', me).single();
        if (mounted) setState(() => p = row);
      });

  Future<void> password() async {
    var text = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kata sandi baru'),
        content: TextField(obscureText: true, onChanged: (v) => text = v),
        actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan'))],
      ),
    );
    if (ok != true || !mounted) return;
    await act(context, () async {
      await db.auth.updateUser(UserAttributes(password: text));
      if (mounted) showMessage(context, 'Kata sandi diganti');
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Pengaturan')),
        body: ListView(children: [
          ListTile(
            leading: const Icon(Icons.storefront_outlined),
            title: const Text('Toko'),
            subtitle: const Text('Centang biru trial dan slot semat'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShopPage())),
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Riwayat koin'),
            subtitle: const Text('Pembelian, gift, dan penyesuaian saldo'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoinHistoryPage())),
          ),
          ListTile(leading: const Icon(Icons.lock), title: const Text('Ganti kata sandi'), onTap: password),
          const ListTile(leading: Icon(Icons.brightness_6_outlined), title: Text('Tema')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: themeMode,
              builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('Sistem')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Terang')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Gelap')),
                ],
                selected: {mode},
                onSelectionChanged: (v) => saveThemeMode(v.first),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: const Text('Notifikasi di latar belakang'),
            subtitle: const Text('Tetap menerima pop up chat, panggilan, gift, dan update saat aplikasi ditutup. Menampilkan satu notifikasi "VibesApp aktif".'),
            value: bgNotif,
            onChanged: (v) async {
              setState(() => bgNotif = v);
              await setBackgroundEnabled(v);
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline),
            title: const Text('Akun privat'),
            subtitle: const Text('Hanya pengikut yang kamu setujui bisa melihat postingan dan stories'),
            value: p?['private'] == true,
            onChanged: (v) => act(context, () async {
              await db.from('profiles').update({'private': v}).eq('id', me);
              if (mounted) setState(() => p = {...?p, 'private': v});
              await load();
            }),
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt_1_outlined),
            title: const Text('Permintaan mengikuti'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FollowRequestsPage())),
          ),
          ListTile(
            leading: const Icon(Icons.volume_off_outlined),
            title: const Text('Akun dibisukan'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FilteredUsersPage('mute'))),
          ),
          ListTile(
            leading: const Icon(Icons.block),
            title: const Text('Akun diblokir'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FilteredUsersPage('block'))),
          ),
          SwitchListTile(
            title: const Text('Sembunyikan dari rekomendasi'),
            value: p?['hidden'] == true,
            onChanged: (v) => act(context, () async {
              await db.from('profiles').update({'hidden': v}).eq('id', me);
              await load();
            }),
          ),
          if (p?['is_admin'] == true)
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Laporan masuk'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminReportsPage())),
            ),
          if (p?['is_admin'] == true)
            ListTile(
              leading: const Icon(Icons.admin_panel_settings),
              title: const Text('Panel admin'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminPanelPage())),
            ),
          ListTile(
            leading: const Icon(Icons.system_update_alt),
            title: const Text('Periksa pembaruan'),
            subtitle: Text(version == null ? 'VibesApp' : 'Versi $version'),
            onTap: () => checkForUpdate(context, manual: true),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Keluar'),
            onTap: () {
              Navigator.pop(context);
              db.auth.signOut();
            },
          ),
        ]),
      );
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String text = '';
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: TextField(
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) => setState(() => text = v.trim()),
            decoration: const InputDecoration(border: InputBorder.none, hintText: 'Cari orang'),
          ),
        ),
        body: text.isEmpty
            ? const Center(child: Text('Ketik nama lalu tekan enter'))
            : UserList('people', query: text, key: ValueKey(text)),
      );
}

class ClipPage extends StatelessWidget {
  const ClipPage(this.reel, {super.key});
  final Row_ reel;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: userName(reel['profiles'])),
        body: Stack(fit: StackFit.expand, children: [
          ReelVideo(url: reel['video_url'] as String, play: true),
          Positioned(left: 16, right: 16, bottom: 24, child: Text('${reel['caption']}')),
        ]),
      );
}

class ProfileView extends StatefulWidget {
  const ProfileView({super.key, required this.userId});
  final String userId;
  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _TabsHeader extends SliverPersistentHeaderDelegate {
  _TabsHeader(this.bar, this.color);
  final TabBar bar;
  final Color color;
  @override
  double get minExtent => bar.preferredSize.height;
  @override
  double get maxExtent => bar.preferredSize.height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(color: color, child: bar);
  @override
  bool shouldRebuild(_TabsHeader old) => old.bar != bar || old.color != color;
}

class _ProfileViewState extends State<ProfileView> {
  Row_? p;
  Map stats = {};
  bool following = false;
  Map rel = {};
  Map gifts = {};
  int coins = 0;
  List<Row_> photos = [], reels = [], liked = [];
  bool get own => widget.userId == me;
  bool get blockedMe => !own && rel['blocked_me'] == true;
  bool get iBlocked => !own && rel['blocked'] == true;
  bool get locked => !own && p?['private'] == true && !following;
  static const sel = '*, profiles(name, verified)';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final row = await db.from('profiles').select().eq('id', widget.userId).single();
        final s = await db.rpc('profile_stats', params: {'uid': widget.userId});
        final f = await db.from('follows').select().eq('follower', me).eq('following', widget.userId).maybeSingle();
        final rl = own ? <String, dynamic>{} : await db.rpc('relation', params: {'uid': widget.userId});
        final List rs = await db.from('reels').select(sel).eq('user_id', widget.userId).order('created_at', ascending: false);
        final ph = await loadFeed('user', q: widget.userId, lim: 90);
        Map gf = {};
        var cn = 0;
        try {
          gf = Map.from(await db.rpc('gifts_of', params: {'p_uid': widget.userId}) as Map);
          if (own) {
            final c = await db.rpc('my_coins');
            cn = c is num ? c.toInt() : 0;
          }
        } catch (_) {}
        List ls = [];
        if (own) {
          final r = await db.from('reel_likes').select('reels($sel)').eq('user_id', me);
          ls = [for (final x in r) if (x['reels'] != null) x['reels']];
        }
        if (!mounted) return;
        setState(() {
          p = row;
          stats = s as Map;
          following = f != null;
          rel = rl as Map;
          gifts = gf;
          coins = cn;
          photos = ph;
          reels = List<Row_>.from(rs);
          liked = List<Row_>.from(ls);
        });
      });

  Widget stat(String key, String label) => Column(children: [
        Text('${stats[key] ?? 0}', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]);

  Widget lockedView() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(blockedMe || iBlocked ? Icons.block : Icons.lock_outline, size: 48),
          const SizedBox(height: 12),
          Text(
            blockedMe
                ? 'Konten tidak tersedia'
                : iBlocked
                    ? 'Kamu memblokir akun ini'
                    : 'Akun ini privat',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          if (!blockedMe && !iBlocked) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Ikuti untuk melihat postingan dan reels-nya')),
        ]),
      );

  Widget photoGrid() => blockedMe || iBlocked || locked ? lockedView() : photos.isEmpty
      ? Center(child: Text(own ? 'Belum ada foto. Bagikan dari tab Beranda.' : 'Belum ada foto'))
      : PostGrid(photos, onChanged: load);

  Widget reelGrid(List<Row_> list) => blockedMe || iBlocked || locked ? lockedView() : list.isEmpty
      ? const Center(child: Text('Belum ada reels'))
      : GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          padding: EdgeInsets.zero,
          children: [
            for (final r in list)
              InkWell(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ClipPage(r))),
                child: Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  padding: const EdgeInsets.all(8),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.play_circle_outline, size: 32),
                    Text('${r['caption']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ),
          ],
        );

  Widget header() {
    final bio = '${p?['bio'] ?? ''}'.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(p?['avatar_url'] as String?, radius: 42),
          const SizedBox(width: 20),
          Expanded(
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [stat('posts', 'Postingan'), stat('followers', 'Pengikut'), stat('following', 'Mengikuti'), stat('profile_likes', 'Disukai')]),
          ),
        ]),
        const SizedBox(height: 12),
        DefaultTextStyle.merge(style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16), child: userName(p)),
        if (p?['username'] != null) Text('@${p?['username']}', style: Theme.of(context).textTheme.bodySmall),
        if (bio.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: CaptionText(bio)),
        giftStrip(),
        if (own) coinCard(),
        const SizedBox(height: 12),
        Row(children: [
          if (own)
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfilePage()));
                  load();
                },
                child: const Text('Edit profil'),
              ),
            )
          else if (blockedMe)
            const Expanded(child: Text('Profil ini tidak tersedia untukmu'))
          else if (iBlocked)
            Expanded(
              child: OutlinedButton(
                onPressed: () => act(context, () async {
                  await unfilter(widget.userId, 'block');
                  await load();
                }),
                child: const Text('Buka blokir'),
              ),
            )
          else ...[
            Expanded(
              child: following
                  ? OutlinedButton(onPressed: toggleFollow, child: const Text('Berhenti ikuti'))
                  : rel['requested'] == true
                      ? OutlinedButton(onPressed: toggleFollow, child: const Text('Batalkan permintaan'))
                      : FilledButton(onPressed: toggleFollow, child: Text(p?['private'] == true ? 'Minta ikuti' : 'Ikuti')),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(friendId: widget.userId, name: '${p!['name']}'))),
                child: const Text('Kirim pesan'),
              ),
            ),
          ],
        ]),
        if (!own && !blockedMe && !iBlocked)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: toggleProfileLike,
                  icon: Icon(rel['liked_profile'] == true ? Icons.favorite : Icons.favorite_border, color: Colors.red),
                  label: Text(rel['liked_profile'] == true ? 'Disukai' : 'Suka'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: sendGift,
                  icon: const Icon(Icons.card_giftcard),
                  label: const Text('Kirim gift'),
                ),
              ),
            ]),
          ),
      ]),
    );
  }

  /// Ringkasan gift yang diterima; ketuk untuk melihat pengirimnya.
  Widget giftStrip() {
    final items = (gifts['items'] as List?) ?? const [];
    if (items.isEmpty || blockedMe || iBlocked) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: InkWell(
        onTap: () => showReceivedGifts(context, gifts),
        child: Wrap(spacing: 8, runSpacing: 4, children: [
          for (final g in items) Chip(visualDensity: VisualDensity.compact, label: Text('${(g as Map)['emoji']} ${g['count']}')),
        ]),
      ),
    );
  }

  /// Saldo koin milik sendiri (hanya terlihat di profil sendiri).
  Widget coinCard() => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            dense: true,
            leading: const Text('🪙', style: TextStyle(fontSize: 24)),
            title: Text('$coins koin'),
            subtitle: const Text('Gift, centang biru, dan slot semat'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoinHistoryPage())), child: const Text('Riwayat')),
              TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShopPage())).then((_) => load()), child: const Text('Toko')),
            ]),
          ),
        ),
      );

  Future<void> toggleProfileLike() => act(context, () async {
        if (rel['liked_profile'] == true) {
          await db.from('profile_likes').delete().eq('liker', me).eq('target', widget.userId);
        } else {
          await db.from('profile_likes').insert({'liker': me, 'target': widget.userId});
        }
        await load();
      });

  Future<void> sendGift() async {
    final sent = await showGiftSheet(context, widget.userId, '${p?['name'] ?? 'akun ini'}');
    if (sent && mounted) await load();
  }

  Future<void> toggleFollow() => act(context, () async {
        final state = following ? 'following' : rel['requested'] == true ? 'requested' : 'none';
        await followAction(widget.userId, isPrivate: p?['private'] == true, state: state);
        await load();
      });

  Future<void> profileMenu(String v) async {
    final name = '${p?['name'] ?? 'akun ini'}';
    if (v == 'report') return showReportSheet(context, 'user', widget.userId);
    if (v == 'block') {
      if (await blockUser(context, widget.userId, name)) await load();
    } else if (v == 'mute' || v == 'unmute') {
      if (await setMute(context, widget.userId, name, v == 'mute')) await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = TabBar(tabs: [
      const Tab(icon: Icon(Icons.grid_on)),
      const Tab(icon: Icon(Icons.movie_outlined)),
      if (own) const Tab(icon: Icon(Icons.favorite_border)),
    ]);
    return DefaultTabController(
      length: own ? 3 : 2,
      child: Scaffold(
        appBar: AppBar(
          title: handleName(p),
          actions: [
            if (!own && p != null)
              PopupMenuButton<String>(
                tooltip: 'Opsi',
                onSelected: profileMenu,
                itemBuilder: (_) => [
                  if (!iBlocked) PopupMenuItem(value: rel['muted'] == true ? 'unmute' : 'mute', child: Text(rel['muted'] == true ? 'Buka bisukan' : 'Bisukan akun')),
                  if (!iBlocked) const PopupMenuItem(value: 'block', child: Text('Blokir akun')),
                  const PopupMenuItem(value: 'report', child: Text('Laporkan akun')),
                ],
              ),
            if (own)
              IconButton(
                tooltip: 'Tersimpan',
                icon: const Icon(Icons.bookmark_border),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BookmarksPage())),
              ),
            if (own)
              IconButton(
                tooltip: 'Pengaturan',
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())),
              ),
          ],
        ),
        body: p == null
            ? const Center(child: CircularProgressIndicator())
            : NestedScrollView(
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(child: header()),
                  SliverPersistentHeader(pinned: true, delegate: _TabsHeader(tabs, Theme.of(context).scaffoldBackgroundColor)),
                ],
                body: TabBarView(children: [photoGrid(), reelGrid(reels), if (own) reelGrid(liked)]),
              ),
      ),
    );
  }
}
