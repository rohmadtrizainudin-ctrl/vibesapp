import 'package:flutter/material.dart';

import 'main.dart';
import 'posts.dart';
import 'social.dart';
import 'theme.dart';
import 'util.dart';

/// Baris stories di atas beranda (gaya cincin Pixelfed).
class StoryRail extends StatefulWidget {
  const StoryRail({super.key});
  @override
  State<StoryRail> createState() => _StoryRailState();
}

class _StoryRailState extends State<StoryRail> {
  List<Row_> users = [];
  Row_? mine;
  Row_? self;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await db.rpc('story_rail');
      final all = [for (final e in data as List) Map<String, dynamic>.from(e as Map)];
      final profile = await db.from('profiles').select('name, avatar_url').eq('id', me).single();
      if (!mounted) return;
      setState(() {
        self = profile;
        mine = all.where((u) => u['user_id'] == me).firstOrNull;
        users = all.where((u) => u['user_id'] != me).toList();
        loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => loaded = true);
    }
  }

  Future<void> addStory() async {
    final file = await pickPhotoSource(context);
    if (file == null || !mounted) return;
    await act(context, () async {
      final url = await uploadPhoto(file, folder: 'stories/');
      await db.from('stories').insert({'user_id': me, 'image_url': url});
      if (mounted) showMessage(context, 'Story dibagikan');
      await load();
    });
  }

  Future<void> open(List<Row_> list, int index) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => StoryViewer(users: list, start: index)));
    if (mounted) load();
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const SizedBox(height: 96);
    final ownEntry = mine;
    // Daftar untuk penampil: milik sendiri (jika ada) lalu akun lain.
    final viewerList = [if (ownEntry != null) ownEntry, ...users];
    return Column(children: [
      SizedBox(
        height: 100,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          children: [
            _StoryBubble(
              name: 'Ceritamu',
              avatar: self?['avatar_url'] as String?,
              ring: ownEntry == null ? null : (ownEntry['seen'] == true ? _Ring.seen : _Ring.unseen),
              plus: true,
              onTap: ownEntry == null ? addStory : () => open(viewerList, 0),
              onPlus: addStory,
            ),
            for (var i = 0; i < users.length; i++)
              _StoryBubble(
                name: '${users[i]['name']}',
                avatar: users[i]['avatar_url'] as String?,
                ring: users[i]['seen'] == true ? _Ring.seen : _Ring.unseen,
                onTap: () => open(viewerList, i + (ownEntry != null ? 1 : 0)),
              ),
          ],
        ),
      ),
      const Divider(),
    ]);
  }
}

enum _Ring { unseen, seen }

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({required this.name, required this.avatar, required this.ring, required this.onTap, this.plus = false, this.onPlus});
  final String name;
  final String? avatar;
  final _Ring? ring;
  final bool plus;
  final VoidCallback onTap;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = ring == null ? Colors.transparent : (ring == _Ring.unseen ? accentColor : scheme.outlineVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: SizedBox(
        width: 64,
        child: Column(children: [
          GestureDetector(
            onTap: onTap,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 2.5)),
                child: Avatar(avatar, radius: 26),
              ),
              if (plus)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: GestureDetector(
                    onTap: onPlus,
                    child: CircleAvatar(
                      radius: 10,
                      backgroundColor: scheme.primary,
                      child: Icon(Icons.add, size: 14, color: scheme.onPrimary),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}

/// Penampil stories layar penuh: ketuk kiri/kanan, tahan untuk jeda.
class StoryViewer extends StatefulWidget {
  const StoryViewer({super.key, required this.users, required this.start});
  final List<Row_> users;
  final int start;
  @override
  State<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<StoryViewer> with SingleTickerProviderStateMixin {
  static const storyDuration = Duration(seconds: 5);
  late final AnimationController timer = AnimationController(vsync: this, duration: storyDuration);
  late int userIdx = widget.start;
  List<Row_> stories = [];
  int idx = 0;
  bool loading = true;

  Row_ get user => widget.users[userIdx];
  bool get ownStory => user['user_id'] == me;

  @override
  void initState() {
    super.initState();
    timer.addStatusListener((s) {
      if (s == AnimationStatus.completed) next();
    });
    loadUser();
  }

  @override
  void dispose() {
    timer.dispose();
    super.dispose();
  }

  Future<void> loadUser() async {
    timer.stop();
    setState(() {
      loading = true;
      stories = [];
      idx = 0;
    });
    try {
      final since = DateTime.now().toUtc().subtract(const Duration(hours: 24)).toIso8601String();
      final List data = await db.from('stories').select().eq('user_id', user['user_id']).gt('created_at', since).order('created_at');
      if (!mounted) return;
      if (data.isEmpty) return nextUser();
      setState(() {
        stories = List<Row_>.from(data);
        loading = false;
      });
      show();
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Story gagal dimuat');
        Navigator.pop(context);
      }
    }
  }

  void show() {
    timer.forward(from: 0);
    final id = stories[idx]['id'];
    if (!ownStory) {
      // Gagal/duplikat tidak masalah, hanya penanda sudah dilihat.
      db.from('story_views').insert({'story_id': id, 'user_id': me}).then((_) {}, onError: (_) {});
    }
  }

  void next() {
    if (!mounted || loading) return;
    if (idx < stories.length - 1) {
      setState(() => idx++);
      show();
    } else {
      nextUser();
    }
  }

  void nextUser() {
    if (userIdx < widget.users.length - 1) {
      userIdx++;
      loadUser();
    } else if (mounted) {
      Navigator.pop(context);
    }
  }

  void prev() {
    if (loading) return;
    if (idx > 0) {
      setState(() => idx--);
      show();
    } else if (userIdx > 0) {
      userIdx--;
      loadUser();
    } else {
      show();
    }
  }

  Future<void> deleteCurrent() async {
    timer.stop();
    final id = stories[idx]['id'];
    try {
      await db.from('stories').delete().eq('id', id);
      if (!mounted) return;
      setState(() => stories.removeAt(idx));
      if (stories.isEmpty) {
        Navigator.pop(context);
        return;
      }
      if (idx >= stories.length) idx = stories.length - 1;
      show();
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Gagal menghapus story');
        timer.forward();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final created = stories.isEmpty ? null : DateTime.tryParse('${stories[idx]['created_at']}')?.toLocal();
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : Stack(fit: StackFit.expand, children: [
                Image.network(
                  '${stories[idx]['image_url']}',
                  fit: BoxFit.contain,
                  errorBuilder: (c, e, s) => const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white, size: 48)),
                ),
                Row(children: [
                  Expanded(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: prev, onLongPressStart: (_) => timer.stop(), onLongPressEnd: (_) => timer.forward())),
                  Expanded(flex: 2, child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: next, onLongPressStart: (_) => timer.stop(), onLongPressEnd: (_) => timer.forward())),
                ]),
                Positioned(
                  top: 8,
                  left: 8,
                  right: 8,
                  child: Column(children: [
                    Row(children: [
                      for (var i = 0; i < stories.length; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: i == idx
                                ? AnimatedBuilder(
                                    animation: timer,
                                    builder: (_, __) => LinearProgressIndicator(value: timer.value, minHeight: 3, backgroundColor: Colors.white30, color: Colors.white),
                                  )
                                : LinearProgressIndicator(value: i < idx ? 1 : 0, minHeight: 3, backgroundColor: Colors.white30, color: Colors.white),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Avatar(user['avatar_url'] as String?, radius: 16),
                      const SizedBox(width: 8),
                      Text('${user['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      if (created != null) Text(timeAgo(created), style: const TextStyle(color: Colors.white70)),
                      const Spacer(),
                      if (ownStory) IconButton(tooltip: 'Hapus story', onPressed: deleteCurrent, icon: const Icon(Icons.delete_outline, color: Colors.white)),
                      IconButton(tooltip: 'Tutup', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
                    ]),
                  ]),
                ),
              ]),
      ),
    );
  }
}
