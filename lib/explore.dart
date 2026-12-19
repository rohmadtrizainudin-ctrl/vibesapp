import 'package:flutter/material.dart';

import 'main.dart';
import 'posts.dart';
import 'social.dart';

/// Jelajah: cari orang atau #hashtag, hashtag populer, dan postingan terpopuler.
class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});
  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final search = TextEditingController();
  List<Row_> tags = [];
  final posts = <Row_>[];
  bool loading = true, more = true, failed = false;
  String query = '';
  static const pageSize = 30;

  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool reset = false}) async {
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final rows = await loadFeed('explore', off: reset ? 0 : posts.length, lim: pageSize);
      if (reset) {
        final t = await db.rpc('trending_tags');
        tags = [for (final e in t as List) Map<String, dynamic>.from(e as Map)];
      }
      if (!mounted) return;
      setState(() {
        if (reset) posts.clear();
        posts.addAll(rows);
        more = rows.length == pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void submit(String value) {
    final text = value.trim();
    if (text.startsWith('#') && text.length > 1) {
      search.clear();
      Navigator.push(context, MaterialPageRoute(builder: (_) => TagPage(text.substring(1).toLowerCase())));
      return;
    }
    setState(() => query = text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: search,
          textInputAction: TextInputAction.search,
          onSubmitted: submit,
          decoration: InputDecoration(
            hintText: 'Cari orang atau #hashtag',
            prefixIcon: const Icon(Icons.search),
            contentPadding: EdgeInsets.zero,
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      search.clear();
                      setState(() => query = '');
                    },
                  ),
          ),
        ),
      ),
      body: query.isNotEmpty
          ? UserList('people', query: query, key: ValueKey(query))
          : RefreshIndicator(
              onRefresh: () => load(reset: true),
              child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
                if (tags.isNotEmpty) ...[
                  const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 4), child: Text('Hashtag populer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Wrap(spacing: 8, children: [
                      for (final t in tags)
                        ActionChip(
                          label: Text('#${t['tag']}  ${t['n']}'),
                          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TagPage('${t['tag']}'))),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                ],
                if (posts.isNotEmpty) PostGrid(posts, shrink: true, onChanged: () => load(reset: true)),
                if (loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                if (failed) Padding(padding: const EdgeInsets.all(24), child: Center(child: OutlinedButton(onPressed: () => load(reset: posts.isEmpty), child: const Text('Gagal memuat, coba lagi')))),
                if (!loading && !failed && posts.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Belum ada postingan untuk dijelajahi'))),
                if (!loading && more && posts.isNotEmpty) Padding(padding: const EdgeInsets.all(16), child: Center(child: OutlinedButton(onPressed: load, child: const Text('Muat lebih banyak')))),
              ]),
            ),
    );
  }
}

/// Daftar postingan berbentuk grid dengan pemuatan bertahap.
class PostListPage extends StatefulWidget {
  const PostListPage({super.key, required this.title, required this.mode, this.q = '', this.actions = const [], this.emptyText = 'Belum ada postingan'});
  final String title, mode, q, emptyText;
  final List<Widget> actions;
  @override
  State<PostListPage> createState() => _PostListPageState();
}

class _PostListPageState extends State<PostListPage> {
  final posts = <Row_>[];
  final scroll = ScrollController();
  bool loading = false, done = false, started = false;
  static const pageSize = 30;

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 500) load();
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
      final rows = await loadFeed(widget.mode, q: widget.q, off: reset ? 0 : posts.length, lim: pageSize);
      if (!mounted) return;
      setState(() {
        if (reset) posts.clear();
        posts.addAll(rows);
        done = rows.length < pageSize;
      });
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal memuat postingan');
    } finally {
      if (mounted) setState(() {
        loading = false;
        started = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: widget.actions),
      body: !started
          ? const Center(child: CircularProgressIndicator())
          : posts.isEmpty
              ? Center(child: Text(widget.emptyText))
              : RefreshIndicator(
                  onRefresh: () {
                    done = false;
                    return load(reset: true);
                  },
                  child: PostGrid(posts, controller: scroll, onChanged: () => load(reset: true)),
                ),
    );
  }
}

class TagPage extends StatelessWidget {
  const TagPage(this.tag, {super.key});
  final String tag;
  @override
  Widget build(BuildContext context) => PostListPage(title: '#$tag', mode: 'tag', q: tag, emptyText: 'Belum ada postingan dengan #$tag');
}

/// Postingan tersimpan dan koleksi milik sendiri.
class BookmarksPage extends StatelessWidget {
  const BookmarksPage({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(title: const Text('Tersimpan'), bottom: const TabBar(tabs: [Tab(text: 'Disimpan'), Tab(text: 'Koleksi')])),
          body: const TabBarView(children: [_SavedGrid(), CollectionsList()]),
        ),
      );
}

class _SavedGrid extends StatefulWidget {
  const _SavedGrid();
  @override
  State<_SavedGrid> createState() => _SavedGridState();
}

class _SavedGridState extends State<_SavedGrid> {
  List<Row_>? posts;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final rows = await loadFeed('bookmarks', lim: 90);
      if (mounted) setState(() => posts = rows);
    } catch (_) {
      if (mounted) {
        setState(() => posts ??= []);
        showMessage(context, 'Gagal memuat postingan tersimpan');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = posts;
    if (list == null) return const Center(child: CircularProgressIndicator());
    if (list.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Ketuk ikon simpan pada postingan untuk menyimpannya di sini', textAlign: TextAlign.center)));
    return RefreshIndicator(onRefresh: load, child: PostGrid(list, onChanged: load));
  }
}

class CollectionsList extends StatefulWidget {
  const CollectionsList({super.key});
  @override
  State<CollectionsList> createState() => _CollectionsListState();
}

class _CollectionsListState extends State<CollectionsList> {
  List<Row_>? items;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final List data = await db.from('collections').select('*, collection_items(count)').eq('user_id', me).order('created_at', ascending: false);
      if (mounted) setState(() => items = List<Row_>.from(data));
    } catch (_) {
      if (mounted) {
        setState(() => items ??= []);
        showMessage(context, 'Gagal memuat koleksi');
      }
    }
  }

  int countFor(Row_ c) {
    final list = c['collection_items'];
    if (list is List && list.isNotEmpty && list.first is Map) return countOf((list.first as Map)['count']);
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final list = items;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final id = await createCollection(context);
          if (id != null) load();
        },
        icon: const Icon(Icons.add),
        label: const Text('Koleksi baru'),
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
              ? const Center(child: Text('Belum ada koleksi'))
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(padding: const EdgeInsets.only(bottom: 88), children: [
                    for (final c in list)
                      ListTile(
                        leading: const Icon(Icons.collections_bookmark_outlined),
                        title: Text('${c['name']}'),
                        subtitle: Text('${countFor(c)} postingan'),
                        onTap: () async {
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionPage(c)));
                          load();
                        },
                      ),
                  ]),
                ),
    );
  }
}

class CollectionPage extends StatelessWidget {
  const CollectionPage(this.collection, {super.key});
  final Row_ collection;

  @override
  Widget build(BuildContext context) {
    final own = collection['user_id'] == me;
    return PostListPage(
      title: '${collection['name']}',
      mode: 'collection',
      q: '${collection['id']}',
      emptyText: 'Koleksi ini masih kosong. Tambahkan lewat menu ⋮ pada postingan.',
      actions: [
        if (own)
          IconButton(
            tooltip: 'Hapus koleksi',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Hapus koleksi?'),
                  content: const Text('Postingan di dalamnya tidak ikut terhapus.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hapus')),
                  ],
                ),
              );
              if (ok != true || !context.mounted) return;
              await act(context, () async {
                await db.from('collections').delete().eq('id', collection['id']);
                if (context.mounted) Navigator.pop(context);
              });
            },
          ),
      ],
    );
  }
}

/// Membuat koleksi baru; mengembalikan id-nya, atau null jika dibatalkan/gagal.
Future<int?> createCollection(BuildContext context) async {
  final name = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Koleksi baru'),
      content: TextField(controller: name, autofocus: true, maxLength: 60, decoration: const InputDecoration(hintText: 'Nama koleksi')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Buat')),
      ],
    ),
  );
  final text = name.text.trim();
  name.dispose();
  if (ok != true || text.isEmpty || !context.mounted) return null;
  try {
    final row = await db.from('collections').insert({'user_id': me, 'name': text}).select('id').single();
    return countOf(row['id']);
  } catch (_) {
    if (context.mounted) showMessage(context, 'Gagal membuat koleksi');
    return null;
  }
}

/// Lembar bawah untuk menambah/mengeluarkan postingan dari koleksi.
Future<void> showCollectionPicker(BuildContext context, int postId) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CollectionPicker(postId),
  );
}

class _CollectionPicker extends StatefulWidget {
  const _CollectionPicker(this.postId);
  final int postId;
  @override
  State<_CollectionPicker> createState() => _CollectionPickerState();
}

class _CollectionPickerState extends State<_CollectionPicker> {
  List<Row_>? collections;
  Set<int> member = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final List data = await db.from('collections').select().eq('user_id', me).order('created_at', ascending: false);
      final List inside = await db.from('collection_items').select('collection_id').eq('post_id', widget.postId);
      if (!mounted) return;
      setState(() {
        collections = List<Row_>.from(data);
        member = {for (final r in inside) countOf(r['collection_id'])};
      });
    } catch (_) {
      if (mounted) {
        setState(() => collections ??= []);
        showMessage(context, 'Gagal memuat koleksi');
      }
    }
  }

  Future<void> toggle(int collectionId) async {
    final has = member.contains(collectionId);
    try {
      if (has) {
        await db.from('collection_items').delete().eq('collection_id', collectionId).eq('post_id', widget.postId);
      } else {
        await db.from('collection_items').insert({'collection_id': collectionId, 'post_id': widget.postId});
      }
      if (mounted) setState(() => has ? member.remove(collectionId) : member.add(collectionId));
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal, coba lagi');
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = collections;
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(16), child: Text('Tambah ke koleksi', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        if (list == null) const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
        if (list != null)
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('Koleksi baru'),
                onTap: () async {
                  final id = await createCollection(context);
                  if (id != null) {
                    await toggle(id);
                    await load();
                  }
                },
              ),
              for (final c in list)
                CheckboxListTile(
                  value: member.contains(countOf(c['id'])),
                  title: Text('${c['name']}'),
                  onChanged: (_) => toggle(countOf(c['id'])),
                ),
            ]),
          ),
      ]),
    );
  }
}
