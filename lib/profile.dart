import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';
import 'social.dart';
import 'util.dart';

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<EditProfilePage> {
  final name = TextEditingController();
  final username = TextEditingController();
  final bio = TextEditingController();
  Map<String, dynamic>? profile;
  bool loading = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    username.dispose();
    bio.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final row = await db.from('profiles').select().eq('id', db.auth.currentUser!.id).single();
      if (!mounted) return;
      profile = row;
      name.text = (row['name'] ?? '').toString();
      username.text = (row['username'] ?? '').toString();
      bio.text = (row['bio'] ?? '').toString();
    } catch (_) {
      if (mounted) showMessage(context, 'Profil gagal dimuat');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> pickAvatar() async {
    final image = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 82, maxWidth: 1000);
    if (image == null) return;
    setState(() => saving = true);
    try {
      final id = db.auth.currentUser!.id;
      final path = '$id/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await db.storage.from('avatars').upload(path, File(image.path));
      final url = db.storage.from('avatars').getPublicUrl(path);
      await db.from('profiles').update({'avatar_url': url}).eq('id', id);
      await load();
      if (mounted) showMessage(context, 'Foto profil diperbarui');
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal mengunggah foto profil');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> save() async {
    final value = name.text.trim();
    if (value.isEmpty) return showMessage(context, 'Nama tidak boleh kosong');
    final handle = username.text.trim().toLowerCase();
    if (!isValidUsername(handle)) {
      return showMessage(context, 'Username 3-30 karakter: huruf kecil, angka, dan _');
    }
    setState(() => saving = true);
    try {
      await db.from('profiles').update({'name': value, 'username': handle, 'bio': bio.text.trim()}).eq('id', db.auth.currentUser!.id);
      await load();
      if (mounted) showMessage(context, 'Profil disimpan');
    } on PostgrestException catch (e) {
      if (mounted) showMessage(context, e.code == '23505' ? 'Username sudah dipakai' : 'Gagal menyimpan profil');
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal menyimpan profil');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatar = profile?['avatar_url']?.toString();
    return Scaffold(
      appBar: AppBar(title: const Text('Profil'), actions: [IconButton(tooltip: 'Pengaturan', onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())), icon: const Icon(Icons.settings))]),
      body: loading ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(child: Stack(children: [
            CircleAvatar(radius: 58, backgroundImage: avatar != null && avatar.isNotEmpty ? NetworkImage(avatar) : null, child: avatar == null || avatar.isEmpty ? const Icon(Icons.person, size: 58) : null),
            Positioned(right: 0, bottom: 0, child: IconButton.filled(onPressed: saving ? null : pickAvatar, icon: const Icon(Icons.camera_alt))),
          ])),
          const SizedBox(height: 28),
          TextField(controller: name, maxLength: 40, decoration: const InputDecoration(labelText: 'Nama pengguna', prefixIcon: Icon(Icons.person))),
          const SizedBox(height: 12),
          TextField(
            controller: username,
            maxLength: 30,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_]'))],
            decoration: const InputDecoration(labelText: 'Username', prefixText: '@', prefixIcon: Icon(Icons.alternate_email), helperText: 'Dipakai untuk @mention'),
          ),
          const SizedBox(height: 12),
          TextField(controller: bio, maxLength: 160, maxLines: 3, minLines: 2, decoration: const InputDecoration(labelText: 'Bio', prefixIcon: Icon(Icons.edit_note))),
          const SizedBox(height: 12),
          FilledButton(onPressed: saving ? null : save, child: Text(saving ? 'Menyimpan...' : 'Simpan perubahan')),
          const SizedBox(height: 20),
          const Text('Email akun'),
          Text(accountLabel(db.auth.currentUser?.email, db.auth.currentUser?.phone), style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

