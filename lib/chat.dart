import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'call.dart';
import 'main.dart';
import 'push.dart';
import 'util.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.friendId, required this.name});

  final String friendId;
  final String name;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final input = TextEditingController();
  late final String me = db.auth.currentUser!.id;
  late final String room = roomId(me, widget.friendId);
  late final Stream<List<Map<String, dynamic>>> messages = db
      .from('messages')
      .stream(primaryKey: ['id'])
      .eq('room', room)
      .order('created_at');

  @override
  void initState() {
    super.initState();
    openChatWith = widget.friendId;
  }

  @override
  void dispose() {
    if (openChatWith == widget.friendId) openChatWith = null;
    input.dispose();
    super.dispose();
  }

  Future<void> sendImage() async {
    final image = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 80, maxWidth: 1600);
    if (image == null) return;
    try {
      final path = '$me/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await db.storage.from('chat-images').upload(path, File(image.path));
      final url = db.storage.from('chat-images').getPublicUrl(path);
      await db.from('messages').insert({'room': room, 'sender': me, 'receiver': widget.friendId, 'body': '', 'image_url': url});
    } catch (_) {
      if (mounted) showMessage(context, 'Foto gagal dikirim');
    }
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty) return;
    input.clear();
    try {
      await db.from('messages').insert({
        'room': room,
        'sender': me,
        'receiver': widget.friendId,
        'body': text,
      });
    } catch (_) {
      if (!mounted) return;
      input.text = text;
      showMessage(context, 'Pesan gagal dikirim');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        actions: [
          IconButton(
            tooltip: 'Panggilan suara',
            icon: const Icon(Icons.call),
            onPressed: () => startCall(context, widget.friendId, widget.name),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<List<Map<String, dynamic>>>(
                stream: messages,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return const Center(child: Text('Koneksi chat terputus'));
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!;
                  return ListView.builder(
                    reverse: true,
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final mine = list[i]['sender'] == me;
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 280),
                          margin: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 4),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: mine
                                ? colors.primaryContainer
                                : colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if ((list[i]['image_url'] ?? '').toString().isNotEmpty)
                                ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(list[i]['image_url'] as String, width: 220, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Text('Foto tidak tersedia'))),
                              if ((list[i]['body'] ?? '').toString().isNotEmpty) Text(list[i]['body'] as String),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  IconButton(tooltip: 'Kirim foto', onPressed: sendImage, icon: const Icon(Icons.image)),
                  Expanded(
                    child: TextField(
                      controller: input,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 2000,
                      decoration: const InputDecoration(
                          hintText: 'Tulis pesan', counterText: ''),
                    ),
                  ),
                  IconButton(onPressed: send, icon: const Icon(Icons.send)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
