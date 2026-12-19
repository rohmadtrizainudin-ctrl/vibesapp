import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';

import 'explore.dart';
import 'main.dart';
import 'notifications.dart';
import 'safety.dart';
import 'social.dart';
import 'stories.dart';
import 'theme.dart';
import 'util.dart';

const feedPageSize = 12;

/// Mengambil postingan lewat fungsi SQL `feed`.
/// mode: following, explore, tag, user, bookmarks, collection, one
Future<List<Row_>> loadFeed(String mode, {String q = '', int off = 0, int lim = feedPageSize}) async {
  final data = await db.rpc('feed', params: {'mode': mode, 'q': q, 'lim': lim, 'off': off});
  return [for (final e in data as List) Map<String, dynamic>.from(e as Map)];
}

int countOf(dynamic v) => v is num ? v.toInt() : 0;

String imageExt(String path) {
  final dot = path.lastIndexOf('.');
  final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return const {'jpg', 'jpeg', 'png', 'webp'}.contains(ext) ? ext : 'jpg';
}

/// Mengunggah foto ke bucket `posts` dan mengembalikan URL publiknya.
Future<String> uploadPhoto(XFile file, {String folder = ''}) async {
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final path = '$me/$folder${stamp}_${file.name.hashCode.abs()}.${imageExt(file.path)}';
  await db.storage.from('posts').upload(path, File(file.path));
  return db.storage.from('posts').getPublicUrl(path);
}

class Avatar extends StatelessWidget {
  const Avatar(this.url, {super.key, this.radius = 18});
  final String? url;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final has = url != null && url!.isNotEmpty;
    return CircleAvatar(
      radius: radius,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      backgroundImage: has ? NetworkImage(url!) : null,
      child: has ? null : Icon(Icons.person, size: radius, color: Theme.of(context).hintColor),
    );
  }
}

/// Caption dengan hashtag yang bisa diketuk.
class CaptionText extends StatelessWidget {
  const CaptionText(this.text, {super.key, this.author});
  final String text;
  final String? author;

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    if (author != null) {
      spans.add(TextSpan(text: '$author ', style: const TextStyle(fontWeight: FontWeight.w700)));
    }
    var last = 0;
    final pattern = RegExp(r'#[\p{L}\p{N}_]{1,50}|(?<![\p{L}\p{N}_])@[A-Za-z0-9_]{3,30}', unicode: true);
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      final token = m.group(0)!;
      final name = token.substring(1).toLowerCase();
      final isTag = token.startsWith('#');
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: GestureDetector(
          onTap: () => isTag
              ? Navigator.push(context, MaterialPageRoute(builder: (_) => TagPage(name)))
              : openUserByUsername(context, name),
          child: Text(token, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
        ),
      ));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return Text.rich(TextSpan(children: spans));
  }
}

/// Kartu postingan gaya Pixelfed: header, carousel foto, aksi, caption.
class PostCard extends StatefulWidget {
  const PostCard(this.post, {super.key, this.onDeleted, this.detail = false});
  final Row_ post;
  final VoidCallback? onDeleted;
  final bool detail;
  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  late Row_ p = Map<String, dynamic>.of(widget.post);
  final pager = PageController();
  int page = 0;
  bool burst = false;

  @override
  void didUpdateWidget(PostCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.post, widget.post)) p = Map<String, dynamic>.of(widget.post);
  }

  @override
  void dispose() {
    pager.dispose();
    super.dispose();
  }

  bool get own => p['user_id'] == me;
  List<String> get media => [for (final u in (p['media'] as List? ?? const [])) '$u'];
  Row_ get author => Map<String, dynamic>.from((p['author'] as Map?) ?? const {});

  Future<void> toggleLike() async {
    final was = p['liked'] == true;
    setState(() {
      p['liked'] = !was;
      p['likes'] = countOf(p['likes']) + (was ? -1 : 1);
    });
    try {
      if (was) {
        await db.from('post_likes').delete().eq('post_id', p['id']).eq('user_id', me);
      } else {
        await db.from('post_likes').insert({'post_id': p['id'], 'user_id': me});
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        p['liked'] = was;
        p['likes'] = countOf(p['likes']) + (was ? 1 : -1);
      });
      showMessage(context, 'Gagal, coba lagi');
    }
  }

  Future<void> doubleTapLike() async {
    setState(() => burst = true);
    if (p['liked'] != true) await toggleLike();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (mounted) setState(() => burst = false);
  }

  Future<void> toggleSave() async {
    final was = p['saved'] == true;
    setState(() => p['saved'] = !was);
    try {
      if (was) {
        await db.from('bookmarks').delete().eq('post_id', p['id']).eq('user_id', me);
      } else {
        await db.from('bookmarks').insert({'post_id': p['id'], 'user_id': me});
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => p['saved'] = was);
      showMessage(context, 'Gagal, coba lagi');
    }
  }

  Future<void> delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hapus postingan?'),
        content: const Text('Postingan ini akan dihapus permanen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await act(context, () async {
      await db.from('posts').delete().eq('id', p['id']);
      widget.onDeleted?.call();
    });
  }

  Future<void> togglePin() async {
    final was = p['pinned'] == true;
    await act(context, () async {
      await db.rpc(was ? 'unpin_post' : 'pin_post', params: {'p_post': p['id']});
      if (!mounted) return;
      setState(() => p['pinned'] = !was);
      showMessage(context, was ? 'Sematan dilepas dari profilmu' : 'Postingan disematkan di profilmu');
    });
  }

  Future<void> muteAuthor() async {
    final ok = await setMute(context, '${p['user_id']}', '${author['name'] ?? 'Akun ini'}', true);
    if (ok && mounted) widget.onDeleted?.call();
  }

  Future<void> blockAuthor() async {
    final ok = await blockUser(context, '${p['user_id']}', '${author['name'] ?? 'akun ini'}');
    if (ok && mounted) widget.onDeleted?.call();
  }

  void openProfile() => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(userId: '${p['user_id']}')));

  void openDetail() {
    if (widget.detail) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => PostDetailPage(p))).then((_) {
      if (mounted) refresh();
    });
  }

  Future<void> refresh() async {
    try {
      final rows = await loadFeed('one', q: '${p['id']}');
      if (!mounted) return;
      if (rows.isEmpty) {
        widget.onDeleted?.call();
        return;
      }
      setState(() => p = rows.first);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final a = author;
    final scheme = Theme.of(context).colorScheme;
    final images = media;
    final liked = p['liked'] == true, saved = p['saved'] == true;
    final likes = countOf(p['likes']), comments = countOf(p['comments']);
    final created = DateTime.tryParse('${p['created_at']}')?.toLocal();
    final caption = '${p['caption'] ?? ''}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(children: [
          GestureDetector(onTap: openProfile, child: Avatar(a['avatar_url'] as String?)),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: openProfile,
              behavior: HitTestBehavior.opaque,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DefaultTextStyle.merge(style: const TextStyle(fontWeight: FontWeight.w700), child: handleName(a)),
                if (created != null || p['pinned'] == true)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (p['pinned'] == true)
                      Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 13, color: Theme.of(context).hintColor)),
                    if (p['pinned'] == true && created != null) Text('Disematkan • ', style: Theme.of(context).textTheme.bodySmall),
                    if (created != null) Text(timeAgo(created), style: Theme.of(context).textTheme.bodySmall),
                  ]),
              ]),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Opsi',
            onSelected: (v) {
              if (v == 'collection') showCollectionPicker(context, countOf(p['id']));
              if (v == 'pin') togglePin();
              if (v == 'delete') delete();
              if (v == 'report') showReportSheet(context, 'post', '${p['id']}');
              if (v == 'mute') muteAuthor();
              if (v == 'block') blockAuthor();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'collection', child: Text('Tambah ke koleksi')),
              if (own) PopupMenuItem(value: 'pin', child: Text(p['pinned'] == true ? 'Lepas sematan dari profil' : 'Semat di profil')),
              if (own) const PopupMenuItem(value: 'delete', child: Text('Hapus postingan')),
              if (!own) const PopupMenuItem(value: 'report', child: Text('Laporkan')),
              if (!own) const PopupMenuItem(value: 'mute', child: Text('Bisukan akun')),
              if (!own) const PopupMenuItem(value: 'block', child: Text('Blokir akun')),
            ],
          ),
        ]),
      ),
      if (images.isNotEmpty)
        AspectRatio(
          aspectRatio: 1,
          child: Stack(alignment: Alignment.center, children: [
            GestureDetector(
              onDoubleTap: doubleTapLike,
              child: PageView.builder(
                controller: pager,
                itemCount: images.length,
                onPageChanged: (i) => setState(() => page = i),
                itemBuilder: (_, i) => Image.network(
                  images[i],
                  fit: BoxFit.cover,
                  width: double.infinity,
                  loadingBuilder: (c, child, prog) => prog == null ? child : Container(color: scheme.surfaceContainerHighest),
                  errorBuilder: (c, e, s) => Container(color: scheme.surfaceContainerHighest, child: const Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: burst ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: const Icon(Icons.favorite, size: 96, color: Colors.white, shadows: [Shadow(blurRadius: 16, color: Colors.black54)]),
              ),
            ),
            if (images.length > 1)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                  child: Text('${page + 1}/${images.length}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(children: [
          IconButton(
            tooltip: 'Suka',
            onPressed: toggleLike,
            icon: Icon(liked ? Icons.favorite : Icons.favorite_border, color: liked ? likeColor : null),
          ),
          IconButton(tooltip: 'Komentar', onPressed: openDetail, icon: const Icon(Icons.mode_comment_outlined)),
          const Spacer(),
          if (images.length > 1)
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < images.length && i < 10; i++)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: i == page ? scheme.primary : scheme.outlineVariant),
                ),
            ]),
          const Spacer(),
          IconButton(
            tooltip: saved ? 'Batal simpan' : 'Simpan',
            onPressed: toggleSave,
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (likes > 0) Text('$likes suka', style: const TextStyle(fontWeight: FontWeight.w700)),
          if (caption.isNotEmpty) ...[const SizedBox(height: 4), CaptionText(caption, author: handleText(a))],
          if (!widget.detail && comments > 0)
            GestureDetector(
              onTap: openDetail,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Lihat $comments komentar', style: TextStyle(color: Theme.of(context).hintColor)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 12),
    ]);
  }
}

/// Grid 3 kolom berisi foto pertama setiap postingan.
class PostGrid extends StatelessWidget {
  const PostGrid(this.posts, {super.key, this.controller, this.shrink = false, this.onChanged});
  final List<Row_> posts;
  final ScrollController? controller;
  final bool shrink;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;
    return GridView.builder(
      controller: controller,
      shrinkWrap: shrink,
      physics: shrink ? const NeverScrollableScrollPhysics() : null,
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
      itemCount: posts.length,
      itemBuilder: (_, i) {
        final post = posts[i];
        final media = (post['media'] as List? ?? const []);
        return InkWell(
          onTap: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => PostDetailPage(post)));
            onChanged?.call();
          },
          child: Stack(fit: StackFit.expand, children: [
            media.isEmpty
                ? Container(color: fill)
                : Image.network('${media.first}', fit: BoxFit.cover, errorBuilder: (c, e, s) => Container(color: fill)),
            if (media.length > 1)
              const Positioned(top: 6, right: 6, child: Icon(Icons.collections, size: 18, color: Colors.white, shadows: [Shadow(blurRadius: 6, color: Colors.black54)])),
            if (post['pinned'] == true)
              const Positioned(top: 6, left: 6, child: Icon(Icons.push_pin, size: 18, color: Colors.white, shadows: [Shadow(blurRadius: 6, color: Colors.black54)])),
          ]),
        );
      },
    );
  }
}

/// Beranda: baris stories lalu postingan dari akun yang diikuti.
class FeedPage extends StatefulWidget {
  const FeedPage({super.key});
  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  final posts = <Row_>[];
  final scroll = ScrollController();
  bool loading = false, done = false, failed = false;
  int railVersion = 0;

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 600) load();
    });
    load(reset: true);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({bool reset = false}) async {
    if (loading || (done && !reset)) return;
    setState(() => loading = true);
    try {
      final rows = await loadFeed('following', off: reset ? 0 : posts.length);
      if (!mounted) return;
      setState(() {
        if (reset) {
          posts.clear();
          railVersion++;
        }
        posts.addAll(rows);
        done = rows.length < feedPageSize;
        failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> compose() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const ComposePage()));
    if (ok == true) {
      if (scroll.hasClients) scroll.jumpTo(0);
      await load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('VibesApp'),
        actions: [
          IconButton(tooltip: 'Buat postingan', icon: const Icon(Icons.add_box_outlined), onPressed: compose),
          const NotifBell(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          done = false;
          await load(reset: true);
        },
        child: ListView.builder(
          controller: scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: posts.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return StoryRail(key: ValueKey(railVersion));
            if (i == posts.length + 1) {
              if (loading) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
              if (failed) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: OutlinedButton(onPressed: load, child: const Text('Gagal memuat, coba lagi'))),
                );
              }
              if (posts.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(children: [
                    const Icon(Icons.photo_camera_outlined, size: 56),
                    const SizedBox(height: 12),
                    const Text('Beranda masih kosong', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                    const SizedBox(height: 4),
                    const Text('Ikuti orang di tab Jelajah atau bagikan foto pertamamu.', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: compose, child: const Text('Buat postingan')),
                  ]),
                );
              }
              return const SizedBox(height: 24);
            }
            final post = posts[i - 1];
            return PostCard(
              post,
              key: ValueKey('post_${post['id']}'),
              onDeleted: () => setState(() => posts.removeWhere((x) => x['id'] == post['id'])),
            );
          },
        ),
      ),
    );
  }
}

/// Detail postingan dengan daftar komentar.
class PostDetailPage extends StatefulWidget {
  const PostDetailPage(this.post, {super.key});
  final Row_ post;
  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage> {
  List<Row_>? comments;
  int? pinnedId;
  final input = TextEditingController();
  bool sending = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final List data = await db
          .from('post_comments')
          .select('*, profiles(name, avatar_url, verified)')
          .eq('post_id', widget.post['id'])
          .order('created_at');
      int? pin;
      try {
        final r = await db.from('comment_pins').select('comment_id').eq('post_id', widget.post['id']).maybeSingle();
        pin = r == null ? null : countOf(r['comment_id']);
      } catch (_) {}
      final list = List<Row_>.from(data);
      if (pin != null) {
        final i = list.indexWhere((c) => countOf(c['id']) == pin);
        if (i > 0) list.insert(0, list.removeAt(i));
      }
      if (mounted) {
        setState(() {
          comments = list;
          pinnedId = pin;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => comments ??= []);
        showMessage(context, 'Komentar gagal dimuat');
      }
    }
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      await db.from('post_comments').insert({'post_id': widget.post['id'], 'user_id': me, 'body': text});
      input.clear();
      await load();
    } catch (_) {
      if (mounted) showMessage(context, 'Komentar gagal dikirim');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> commentMenu(Row_ c, bool postOwner) async {
    final canDelete = c['user_id'] == me || postOwner;
    final canReport = c['user_id'] != me;
    final isPinned = countOf(c['id']) == pinnedId;
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (d) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (postOwner)
            ListTile(
              leading: Icon(isPinned ? Icons.push_pin_outlined : Icons.push_pin),
              title: Text(isPinned ? 'Lepas sematan komentar' : 'Semat komentar'),
              onTap: () => Navigator.pop(d, 'pin'),
            ),
          if (canDelete)
            ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Hapus komentar'), onTap: () => Navigator.pop(d, 'delete')),
          if (canReport)
            ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Laporkan komentar'), onTap: () => Navigator.pop(d, 'report')),
        ]),
      ),
    );
    if (!mounted) return;
    if (pick == 'pin') {
      await pinComment(c, isPinned);
    } else if (pick == 'delete') {
      final ok = await confirm(context, 'Hapus komentar?', 'Komentar ini akan dihapus.', 'Hapus');
      if (ok) await remove(c);
    } else if (pick == 'report') {
      await showReportSheet(context, 'comment', '${c['id']}');
    }
  }

  Future<void> pinComment(Row_ c, bool unpin) => act(context, () async {
        await db.rpc('pin_comment', params: {'p_post': widget.post['id'], 'p_comment': unpin ? null : c['id']});
        await load();
        if (mounted) showMessage(context, unpin ? 'Sematan komentar dilepas' : 'Komentar disematkan');
      });

  Future<void> remove(Row_ c) => act(context, () async {
        await db.from('post_comments').delete().eq('id', c['id']);
        await load();
      });

  @override
  Widget build(BuildContext context) {
    final postOwner = widget.post['user_id'] == me;
    return Scaffold(
      appBar: AppBar(title: const Text('Postingan')),
      body: Column(children: [
        Expanded(
          child: ListView(children: [
            PostCard(widget.post, detail: true, onDeleted: () => Navigator.pop(context)),
            const Divider(),
            if (comments == null) const LinearProgressIndicator(),
            if (comments?.isEmpty == true)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada komentar'))),
            for (final c in comments ?? <Row_>[])
              ListTile(
                leading: Avatar((c['profiles'] as Map?)?['avatar_url'] as String?),
                title: userName(c['profiles']),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (countOf(c['id']) == pinnedId)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.push_pin, size: 13, color: Theme.of(context).hintColor),
                        const SizedBox(width: 4),
                        Text('Disematkan oleh pemilik postingan', style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                  CaptionText('${c['body']}'),
                ]),
                trailing: IconButton(
                  tooltip: 'Opsi komentar',
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => commentMenu(c, postOwner),
                ),
                onLongPress: () => commentMenu(c, postOwner),
              ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: input,
                  maxLength: 500,
                  maxLines: 3,
                  minLines: 1,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => send(),
                  decoration: const InputDecoration(hintText: 'Tulis komentar...', counterText: '', contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                ),
              ),
              IconButton(onPressed: sending ? null : send, icon: const Icon(Icons.send_rounded)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Membuat postingan: pilih sampai 10 foto lalu tulis caption.
class ComposePage extends StatefulWidget {
  const ComposePage({super.key});
  @override
  State<ComposePage> createState() => _ComposePageState();
}

class _ComposePageState extends State<ComposePage> {
  final caption = TextEditingController();
  final photos = <XFile>[];
  bool sending = false;
  static const maxPhotos = 10;

  @override
  void dispose() {
    caption.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    try {
      final room = maxPhotos - photos.length;
      if (room <= 0) return;
      final List<XFile> picked;
      if (room == 1) {
        final one = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
        picked = one == null ? [] : [one];
      } else {
        picked = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 1600, limit: room);
      }
      if (picked.isEmpty || !mounted) return;
      setState(() => photos.addAll(picked.take(room)));
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal memilih foto');
    }
  }

  Future<void> share() async {
    if (photos.isEmpty) return showMessage(context, 'Pilih minimal satu foto');
    setState(() => sending = true);
    int? postId;
    try {
      final row = await db.from('posts').insert({'user_id': me, 'caption': caption.text.trim()}).select('id').single();
      postId = countOf(row['id']);
      final urls = <String>[];
      for (final x in photos) {
        urls.add(await uploadPhoto(x));
      }
      await db.from('post_media').insert([
        for (var i = 0; i < urls.length; i++) {'post_id': postId, 'url': urls[i], 'position': i}
      ]);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (postId != null) {
        try {
          await db.from('posts').delete().eq('id', postId);
        } catch (_) {}
      }
      if (mounted) showMessage(context, 'Gagal membagikan postingan');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Postingan baru'),
        actions: [
          TextButton(onPressed: sending ? null : share, child: Text(sending ? 'Mengirim...' : 'Bagikan')),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SizedBox(
          height: 110,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (var i = 0; i < photos.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Stack(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(photos[i].path), width: 110, height: 110, fit: BoxFit.cover)),
                  Positioned(
                    top: 2,
                    right: 2,
                    child: InkWell(
                      onTap: sending ? null : () => setState(() => photos.removeAt(i)),
                      child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
                    ),
                  ),
                ]),
              ),
            if (photos.length < maxPhotos)
              InkWell(
                onTap: sending ? null : pick,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
                  child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.add_photo_alternate_outlined, size: 32), SizedBox(height: 4), Text('Tambah foto')]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        Text('${photos.length}/$maxPhotos foto', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        TextField(
          controller: caption,
          maxLength: 2200,
          maxLines: 6,
          minLines: 3,
          decoration: const InputDecoration(hintText: 'Tulis caption... gunakan #hashtag'),
        ),
      ]),
    );
  }
}

/// Dipakai juga oleh stories untuk memilih sumber foto.
Future<XFile?> pickPhotoSource(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Galeri'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Kamera'), onTap: () => Navigator.pop(c, ImageSource.camera)),
      ]),
    ),
  );
  if (source == null) return null;
  try {
    return await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 1600);
  } on PlatformException {
    return null;
  }
}
