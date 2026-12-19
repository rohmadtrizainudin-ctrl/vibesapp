import 'package:flutter/material.dart';

import 'main.dart';
import 'posts.dart';
import 'safety.dart';
import 'social.dart';
import 'util.dart';

/// Username akun resmi VibesApp tempat membeli koin.
const officialUsername = 'vibes';

/// Dialog cara membeli koin: menampilkan daftar harga (diatur admin) dan mengarahkan ke akun resmi @vibes.
Future<void> buyCoins(BuildContext context) async {
  var packs = <Row_>[];
  try {
    final List data = await db.from('coin_packs').select().order('sort');
    packs = [for (final e in data) Map<String, dynamic>.from(e as Map)];
  } catch (_) {}
  if (!context.mounted) return;
  final open = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Beli koin'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (packs.isNotEmpty) ...[
            const Text('Daftar harga', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final k in packs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(child: Text('🪙 ${k['coins']} koin')),
                  Text(formatRupiah((k['price_idr'] as num).toInt()), style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
              ),
            const SizedBox(height: 12),
          ],
          const Text('Koin dibeli lewat akun resmi VibesApp (@vibes). Kirim pesan ke @vibes, lalu admin akan menambahkan koin ke akunmu.'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Tutup')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Buka @vibes')),
      ],
    ),
  );
  if (open != true || !context.mounted) return;
  await act(context, () async {
    final res = await db.rpc('profile_by_username', params: {'u': officialUsername});
    if (!context.mounted) return;
    if (res == null) return showMessage(context, 'Akun @vibes belum tersedia');
    final id = '${(res as Map)['id']}';
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(userId: id)));
  });
}

/// Riwayat transaksi koin milik pengguna.
class CoinHistoryPage extends StatefulWidget {
  const CoinHistoryPage({super.key});
  @override
  State<CoinHistoryPage> createState() => _CoinHistoryPageState();
}

class _CoinHistoryPageState extends State<CoinHistoryPage> {
  static const pageSize = 50;
  final items = <Row_>[];
  int coins = 0;
  bool loading = true, more = false;

  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  Future<void> load({bool reset = false}) => act(context, () async {
        try {
          final data = await db.rpc('coin_history', params: {'lim': pageSize, 'off': reset ? 0 : items.length});
          final c = await db.rpc('my_coins');
          if (!mounted) return;
          final rows = [for (final e in data as List) Map<String, dynamic>.from(e as Map)];
          setState(() {
            if (reset) items.clear();
            items.addAll(rows);
            more = rows.length == pageSize;
            coins = c is num ? c.toInt() : 0;
          });
        } finally {
          if (mounted) setState(() => loading = false);
        }
      });

  IconData iconFor(String reason) => switch (reason) {
        'admin' => Icons.admin_panel_settings_outlined,
        'gift_sent' => Icons.card_giftcard,
        'blue_trial' => Icons.verified_outlined,
        'pin_slot' => Icons.push_pin_outlined,
        _ => Icons.receipt_long_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Riwayat koin')),
      body: RefreshIndicator(
        onRefresh: () => load(reset: true),
        child: ListView(children: [
          ListTile(
            leading: const Text('🪙', style: TextStyle(fontSize: 26)),
            title: Text('$coins koin'),
            subtitle: const Text('Saldo saat ini'),
          ),
          const Divider(height: 1),
          if (loading) const LinearProgressIndicator(),
          if (!loading && items.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Belum ada transaksi koin'))),
          for (final e in items)
            Builder(builder: (_) {
              final delta = (e['delta'] as num).toInt();
              final ref = e['ref'] is Map ? e['ref'] as Map : null;
              final refName = ref == null ? null : '${ref['name'] ?? ref['username'] ?? ''}';
              final t = DateTime.tryParse('${e['created_at']}');
              return ListTile(
                leading: CircleAvatar(child: Icon(iconFor('${e['reason']}'))),
                title: Text(coinEntryTitle('${e['reason']}', delta, note: e['note'] as String?, refName: (refName == null || refName.isEmpty) ? null : refName)),
                subtitle: t == null ? null : Text(formatDateTime(t.toLocal())),
                trailing: Text(
                  delta > 0 ? '+$delta' : '$delta',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: delta > 0 ? Colors.green : theme.colorScheme.error),
                ),
              );
            }),
          if (more)
            Padding(padding: const EdgeInsets.all(16), child: OutlinedButton(onPressed: () => load(), child: const Text('Muat lebih banyak'))),
        ]),
      ),
    );
  }
}

/// Lembar pilihan gift. Mengembalikan true jika gift berhasil dikirim.
Future<bool> showGiftSheet(BuildContext context, String userId, String name) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _GiftSheet(userId: userId, name: name),
  );
  return sent == true;
}

class _GiftSheet extends StatefulWidget {
  const _GiftSheet({required this.userId, required this.name});
  final String userId;
  final String name;
  @override
  State<_GiftSheet> createState() => _GiftSheetState();
}

class _GiftSheetState extends State<_GiftSheet> {
  List<Row_>? gifts;
  int coins = 0;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final List g = await db.from('gift_catalog').select().order('sort');
        final c = await db.rpc('my_coins');
        if (!mounted) return;
        setState(() {
          gifts = [for (final e in g) Map<String, dynamic>.from(e as Map)];
          coins = c is num ? c.toInt() : 0;
        });
      });

  Future<void> send(Row_ g) async {
    if (busy) return;
    final price = (g['price'] as num).toInt();
    final ok = await confirm(context, 'Kirim ${g['emoji']} ${g['name']}?', '$price koin akan dipotong dari saldomu dan gift dikirim ke ${widget.name}.', 'Kirim');
    if (!ok || !mounted) return;
    setState(() => busy = true);
    var success = false;
    await act(context, () async {
      final res = await db.rpc('send_gift', params: {'p_target': widget.userId, 'p_gift': g['code']});
      success = true;
      if (!mounted) return;
      final left = res is Map && res['coins'] is num ? (res['coins'] as num).toInt() : coins - price;
      showMessage(context, 'Gift terkirim ke ${widget.name}. Sisa koin: $left');
    });
    if (!mounted) return;
    if (success) {
      Navigator.pop(context, true);
    } else {
      setState(() => busy = false);
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Kirim gift ke ${widget.name}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          const SizedBox(height: 4),
          Row(children: [
            Text('Koinmu: $coins 🪙'),
            const Spacer(),
            TextButton(onPressed: () => buyCoins(context), child: const Text('Beli koin')),
          ]),
          if (gifts == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (gifts?.isEmpty == true) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada gift'))),
          if (gifts != null && gifts!.isNotEmpty)
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.5,
              children: [
                for (final g in gifts!)
                  Opacity(
                    opacity: coins >= (g['price'] as num).toInt() ? 1 : 0.45,
                    child: Material(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: busy
                            ? null
                            : coins >= (g['price'] as num).toInt()
                                ? () => send(g)
                                : () => showMessage(context, 'Koin tidak cukup, beli koin dulu'),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text('${g['emoji']}', style: const TextStyle(fontSize: 34)),
                          Text('${g['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${g['price']} koin', style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
        ]),
      ),
    );
  }
}

/// Daftar gift terbaru pada satu profil.
void showReceivedGifts(BuildContext context, Map gifts) {
  final recent = (gifts['recent'] as List?) ?? const [];
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.7),
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Gift diterima (${gifts['total'] ?? 0})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          ),
          if (recent.isEmpty) const ListTile(title: Text('Belum ada gift')),
          for (final e in recent)
            Builder(builder: (_) {
              final g = Map<String, dynamic>.from(e as Map);
              final s = Map<String, dynamic>.from((g['sender'] ?? {}) as Map);
              final t = DateTime.tryParse('${g['created_at']}');
              return ListTile(
                leading: Avatar(s['avatar_url'] as String?),
                title: userName(s),
                subtitle: Text('${g['emoji']} ${g['name']}${t == null ? '' : ' • ${timeAgo(t.toLocal())}'}'),
                onTap: s['id'] == null
                    ? null
                    : () => Navigator.push(c, MaterialPageRoute(builder: (_) => ProfileView(userId: '${s['id']}'))),
              );
            }),
        ]),
      ),
    ),
  );
}

/// Dialog admin untuk menambah atau mengurangi koin. Mengembalikan true jika berhasil.
Future<bool> giveCoinsDialog(BuildContext context, String userId, String name, int current) async {
  var text = '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Koin untuk $name'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Saldo saat ini: $current koin'),
        const SizedBox(height: 8),
        TextField(
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          onChanged: (v) => text = v.trim(),
          decoration: const InputDecoration(hintText: 'Jumlah, contoh 10 atau -5', helperText: 'Angka negatif untuk mengurangi'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final amount = int.tryParse(text);
  if (amount == null || amount == 0) {
    showMessage(context, 'Jumlah koin tidak valid');
    return false;
  }
  var success = false;
  await act(context, () async {
    await db.rpc('admin_give_coins', params: {'p_target': userId, 'p_amount': amount});
    success = true;
    if (context.mounted) showMessage(context, amount > 0 ? '$amount koin ditambahkan ke $name' : '${-amount} koin dikurangi dari $name');
  });
  return success;
}
