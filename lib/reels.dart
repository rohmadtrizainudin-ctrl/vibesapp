import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:video_compress_next/video_compress.dart';
import 'package:video_player/video_player.dart';

import 'main.dart';
import 'social.dart';

class ReelsPage extends StatefulWidget {
  const ReelsPage({super.key, required this.active});

  final bool active;

  @override
  State<ReelsPage> createState() => _ReelsPageState();
}

class _ReelsPageState extends State<ReelsPage> {
  List<Map<String, dynamic>>? reels;
  int current = 0;
  bool uploading = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await db
          .from('reels')
          .select('*, profiles(name, verified), reel_likes(user_id)')
          .order('created_at', ascending: false)
          .limit(50);
      if (mounted) setState(() => reels = data);
    } catch (_) {
      if (!mounted) return;
      setState(() => reels ??= []);
      showMessage(context, 'Gagal memuat reels');
    }
  }

  Future<void> upload() async {
    final video = await ImagePicker().pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(seconds: 60),
    );
    if (video == null || !mounted) return;
    final caption = await askCaption();
    if (caption == null || !mounted) return;
    setState(() => uploading = true);
    try {
      if (mounted) showMessage(context, 'Memproses video, tunggu sebentar...');
      final info = await VideoCompress.compressVideo(video.path, quality: VideoQuality.MediumQuality, deleteOrigin: false);
      final file = info?.file;
      if (file == null) throw Exception('compress');
      final me = db.auth.currentUser!.id;
      final path = '$me/${DateTime.now().millisecondsSinceEpoch}.mp4';
      await db.storage.from('reels').upload(path, file, fileOptions: const FileOptions(contentType: 'video/mp4'));
      await db.from('reels').insert({
        'user_id': me,
        'video_url': db.storage.from('reels').getPublicUrl(path),
        'caption': caption,
      });
      await load();
    } catch (_) {
      if (mounted) showMessage(context, 'Upload gagal (maksimal 50 MB)');
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<String?> askCaption() {
    var text = '';
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keterangan'),
        content: TextField(onChanged: (v) => text = v, maxLength: 150),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(context, text.trim()),
              child: const Text('Unggah')),
        ],
      ),
    );
  }

  Future<void> toggleLike(Map<String, dynamic> reel) async {
    final me = db.auth.currentUser!.id;
    final likes = reel['reel_likes'] as List;
    final liked = likes.any((l) => l['user_id'] == me);
    try {
      if (liked) {
        await db
            .from('reel_likes')
            .delete()
            .eq('reel_id', reel['id'] as int)
            .eq('user_id', me);
      } else {
        await db
            .from('reel_likes')
            .insert({'reel_id': reel['id'], 'user_id': me});
      }
      await load();
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal menyukai');
    }
  }

  Future<void> showComments(Map<String, dynamic> reel) async {
    final controller = TextEditingController();
    final reelId = reel['id'] as int;
    Future<List<Map<String, dynamic>>> fetch() => db.from('reel_comments').select('*, profiles(name)').eq('reel_id', reelId).order('created_at');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) => SafeArea(
        child: SizedBox(height: MediaQuery.of(context).size.height * .72,
          child: Column(children: [
            Padding(padding: const EdgeInsets.all(16), child: Text('Komentar', style: Theme.of(context).textTheme.titleLarge)),
            Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(future: fetch(), builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (snap.hasError) return const Center(child: Text('Komentar gagal dimuat'));
              final rows = snap.data ?? [];
              if (rows.isEmpty) return const Center(child: Text('Belum ada komentar'));
              return ListView.builder(itemCount: rows.length, itemBuilder: (_, i) => ListTile(leading: const CircleAvatar(child: Icon(Icons.person)), title: Text(rows[i]['profiles']?['name']?.toString() ?? 'Pengguna'), subtitle: Text(rows[i]['body']?.toString() ?? '')));
            })),
            Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + MediaQuery.of(context).viewInsets.bottom), child: Row(children: [
              Expanded(child: TextField(controller: controller, maxLength: 500, decoration: const InputDecoration(hintText: 'Tulis komentar...', counterText: ''))),
              IconButton(icon: const Icon(Icons.send), onPressed: () async {
                final body = controller.text.trim();
                if (body.isEmpty) return;
                try {
                  await db.from('reel_comments').insert({'reel_id': reelId, 'user_id': db.auth.currentUser!.id, 'body': body});
                  controller.clear();
                  setSheetState(() {});
                } catch (_) { if (mounted) showMessage(this.context, 'Komentar gagal dikirim'); }
              }),
            ])),
          ]),
        ),
      )),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = reels;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reels'),
        actions: [
          IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: uploading ? null : upload,
        child: uploading
            ? const CircularProgressIndicator()
            : const Icon(Icons.add),
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
              ? const Center(child: Text('Belum ada reels. Tekan + untuk unggah'))
              : PageView.builder(
                  scrollDirection: Axis.vertical,
                  itemCount: list.length,
                  onPageChanged: (i) => setState(() => current = i),
                  itemBuilder: (context, i) {
                    final reel = list[i];
                    final likes = reel['reel_likes'] as List;
                    final liked = likes
                        .any((l) => l['user_id'] == db.auth.currentUser!.id);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        ReelVideo(
                          key: ValueKey(reel['id']),
                          url: reel['video_url'] as String,
                          play: widget.active && i == current,
                        ),
                        Positioned(
                          left: 16,
                          right: 96,
                          bottom: 24,
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [userName(reel['profiles']), Text('${reel['caption']}')]),
                        ),
                        Positioned(
                          right: 16,
                          bottom: 96,
                          child: Column(
                            children: [
                              IconButton(
                                iconSize: 36,
                                onPressed: () => toggleLike(reel),
                                icon: Icon(
                                  liked
                                      ? Icons.favorite
                                      : Icons.favorite_border,
                                  color: liked ? Colors.red : Colors.white,
                                ),
                              ),
                              Text('${likes.length}'),
                              const SizedBox(height: 12),
                              IconButton(iconSize: 30, tooltip: 'Komentar', onPressed: () => showComments(reel), icon: const Icon(Icons.mode_comment_outlined, color: Colors.white)),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
    );
  }
}

class ReelVideo extends StatefulWidget {
  const ReelVideo({super.key, required this.url, required this.play});

  final String url;
  final bool play;

  @override
  State<ReelVideo> createState() => _ReelVideoState();
}

class _ReelVideoState extends State<ReelVideo> {
  late VideoPlayerController controller =
      VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool ready = false;
  bool failed = false;
  bool paused = false;
  bool started = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    if (widget.play) start();
  }

  Future<void> start() async {
    started = true;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted) return;
      setState(() => ready = true);
      sync();
    } catch (e) {
      error = '$e';
      if (mounted) setState(() => failed = true);
    }
  }

  void sync() {
    if (!ready) return;
    widget.play && !paused ? controller.play() : controller.pause();
  }

  @override
  void didUpdateWidget(ReelVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.play && !started) start();
    sync();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failed) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Video tidak bisa diputar\n$error', maxLines: 6),
      TextButton(onPressed: () {
        controller.dispose();
        controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
        setState(() => failed = false);
        start();
      }, child: const Text('Coba lagi')),
    ])));
    if (!ready) return const Center(child: CircularProgressIndicator());
    return GestureDetector(
      onTap: () {
        paused = !paused;
        sync();
      },
      child: Center(
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}
