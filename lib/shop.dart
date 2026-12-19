import 'package:flutter/material.dart';

import 'coins.dart';
import 'main.dart';
import 'safety.dart';
import 'social.dart';
import 'util.dart';

/// Mencabut centang trial yang sudah kedaluwarsa (dipanggil saat aplikasi dibuka). Gagal diam-diam.
Future<void> sweepExpiredBlue() async {
  try {
    await db.rpc('expire_verified');
  } catch (_) {}
}

/// Toko: saat ini menjual centang biru trial dengan koin.
class ShopPage extends StatefulWidget {
  const ShopPage({super.key});
  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  Row_? info;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final res = await db.rpc('shop_info');
        if (mounted) setState(() => info = Map<String, dynamic>.from(res as Map));
      });

  int get price => (info?['price'] as num?)?.toInt() ?? 0;
  int get hours => (info?['hours'] as num?)?.toInt() ?? 0;
  int get coins => (info?['coins'] as num?)?.toInt() ?? 0;
  DateTime? get until => DateTime.tryParse('${info?['verified_until'] ?? ''}')?.toLocal();
  bool get permanent => info?['verified'] == true && info?['verified_until'] == null;
  bool get trialActive => info?['verified'] == true && info?['verified_until'] != null;

  int get pin1 => (info?['pin1_price'] as num?)?.toInt() ?? 0;
  int get pin2 => (info?['pin2_price'] as num?)?.toInt() ?? 0;
  int get pinExtra => (info?['pin_extra'] as num?)?.toInt() ?? 0;
  int get pinTotal => (info?['pin_total'] as num?)?.toInt() ?? 1;
  int get pinUsed => (info?['pin_used'] as num?)?.toInt() ?? 0;

  /// Alasan tombol slot semat +[add] nonaktif, atau null bila boleh dibeli.
  String? pinBlocked(int add) {
    if (info?['pin_enabled'] != true) return 'Penjualan ditutup';
    if (pinExtra >= 2) return 'Sudah maksimal';
    if (pinExtra + add > 2) return 'Tidak tersedia';
    return null;
  }

  Future<void> buyPin(int add) async {
    if (busy) return;
    final price = add == 1 ? pin1 : pin2;
    if (coins < price) return showMessage(context, 'Koin tidak cukup, beli koin dulu');
    final ok = await confirm(
      context,
      'Beli slot semat +$add?',
      '$price koin akan dipotong dari saldomu. Slot semat postingan di profil menjadi ${pinTotal + add} dari maksimal 3.',
      'Beli',
    );
    if (!ok || !mounted) return;
    setState(() => busy = true);
    await act(context, () async {
      final res = await db.rpc('buy_pin_slots', params: {'p_add': add});
      if (!mounted) return;
      final left = res is Map && res['coins'] is num ? (res['coins'] as num).toInt() : coins - price;
      showMessage(context, 'Slot semat bertambah. Sisa koin: $left');
    });
    if (!mounted) return;
    setState(() => busy = false);
    await load();
  }

  /// Teks tombol beli, atau null bila tombol harus nonaktif (alasannya di [blockedReason]).
  String? get blockedReason {
    if (permanent) return 'Sudah permanen';
    if (info?['enabled'] != true) return 'Penjualan ditutup';
    if (info?['once'] == true && info?['bought_before'] == true) return 'Sudah pernah dibeli';
    return null;
  }

  Future<void> buy() async {
    if (busy) return;
    if (coins < price) return showMessage(context, 'Koin tidak cukup, beli koin dulu');
    final ok = await confirm(
      context,
      trialActive ? 'Perpanjang centang biru?' : 'Beli centang biru?',
      '$price koin akan dipotong dari saldomu. Centang biru aktif ${formatHours(hours)}'
          '${trialActive ? ' tambahan dari masa aktif saat ini' : ''} lalu hilang otomatis.',
      trialActive ? 'Perpanjang' : 'Beli',
    );
    if (!ok || !mounted) return;
    setState(() => busy = true);
    await act(context, () async {
      final res = await db.rpc('buy_blue_check');
      if (!mounted) return;
      final left = res is Map && res['coins'] is num ? (res['coins'] as num).toInt() : coins - price;
      showMessage(context, 'Centang biru aktif. Sisa koin: $left');
    });
    if (!mounted) return;
    setState(() => busy = false);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final reason = blockedReason;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Toko'), actions: [IconButton(tooltip: 'Riwayat koin', icon: const Icon(Icons.receipt_long_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoinHistoryPage())))]),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (info == null) const LinearProgressIndicator(),
          if (info != null) ...[
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Text('🪙', style: TextStyle(fontSize: 26)),
                title: Text('$coins koin'),
                subtitle: const Text('Saldo kamu'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoinHistoryPage())), child: const Text('Riwayat')),
                  TextButton(onPressed: () => buyCoins(context), child: const Text('Beli koin')),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.verified, color: Colors.blue, size: 34),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Centang biru (trial)', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                  ]),
                  const SizedBox(height: 10),
                  Text('Tampil di samping namamu di profil, postingan, komentar, dan chat selama ${formatHours(hours)}. Setelah masa aktif habis, centang hilang otomatis.'),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    Chip(visualDensity: VisualDensity.compact, label: Text('🪙 $price koin')),
                    Chip(visualDensity: VisualDensity.compact, label: Text(formatHours(hours))),
                  ]),
                  if (permanent) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Akunmu sudah memiliki centang biru permanen.')),
                  if (trialActive && until != null)
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text('Aktif sampai ${formatDateTime(until!)}', style: const TextStyle(fontWeight: FontWeight.w600))),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: reason != null || busy ? null : buy,
                      child: Text(reason ?? (trialActive ? 'Perpanjang • $price koin' : 'Beli • $price koin')),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.push_pin, color: Colors.deepOrange, size: 34),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Slot semat postingan', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                  ]),
                  const SizedBox(height: 10),
                  const Text('Semat postingan di bagian atas profilmu. Setiap akun punya 1 slot gratis; tambah +1 atau +2 slot dengan koin (maksimal 3 slot, berlaku permanen).'),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    Chip(visualDensity: VisualDensity.compact, label: Text('Slot: $pinTotal dari 3')),
                    Chip(visualDensity: VisualDensity.compact, label: Text('Terpakai: $pinUsed')),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    for (final add in const [1, 2]) ...[
                      if (add == 2) const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: pinBlocked(add) != null || busy ? null : () => buyPin(add),
                          child: Text(pinBlocked(add) ?? '+$add slot • ${add == 1 ? pin1 : pin2} koin', textAlign: TextAlign.center),
                        ),
                      ),
                    ],
                  ]),
                ]),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Panel admin: daftar akun + tombol pengaturan toko.
class AdminPanelPage extends StatelessWidget {
  const AdminPanelPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Panel admin'), actions: [
          IconButton(
            tooltip: 'Harga dan toko',
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminPricesPage())),
          ),
        ]),
        body: const UserList('admin'),
      );
}

/// Dialog admin untuk mengatur harga, durasi, dan buka/tutup penjualan centang biru.
Future<bool> showShopSettings(BuildContext context) async {
  Row_? info;
  await act(context, () async {
    info = Map<String, dynamic>.from(await db.rpc('shop_info') as Map);
  });
  final current = info;
  if (current == null || !context.mounted) return false;
  final price = TextEditingController(text: '${current['price']}');
  final hours = TextEditingController(text: '${current['hours']}');
  var enabled = current['enabled'] == true;
  var once = current['once'] == true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: const Text('Pengaturan centang biru'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Penjualan dibuka'), value: enabled, onChanged: (v) => setS(() => enabled = v)),
            TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga (koin)')),
            const SizedBox(height: 8),
            TextField(
              controller: hours,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Durasi (jam)', helperText: '24 = 1 hari, 168 = 7 hari, 720 = 30 hari'),
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Batasi 1x beli per akun'), value: once, onChanged: (v) => setS(() => once = v)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
        ],
      ),
    ),
  );
  final p = int.tryParse(price.text.trim()), h = int.tryParse(hours.text.trim());
  price.dispose();
  hours.dispose();
  if (ok != true || !context.mounted) return false;
  if (p == null || p < 1 || h == null || h < 1) {
    showMessage(context, 'Harga dan durasi harus angka lebih dari 0');
    return false;
  }
  var success = false;
  await act(context, () async {
    await db.rpc('admin_shop_set', params: {'p_enabled': enabled, 'p_price': p, 'p_hours': h, 'p_once': once});
    success = true;
    if (context.mounted) showMessage(context, 'Tersimpan: $p koin untuk ${formatHours(h)}');
  });
  return success;
}

/// Dialog berisi satu atau lebih kolom angka. Mengembalikan null bila dibatalkan atau tidak valid.
Future<List<int>?> askNumbers(BuildContext context, String title, List<(String, int)> fields) async {
  // Controller sengaja tidak di-dispose manual: dialog masih beranimasi saat menutup.
  final ctrls = [for (final f in fields) TextEditingController(text: '${f.$2}')];
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < fields.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
              child: TextField(controller: ctrls[i], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: fields[i].$1)),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
      ],
    ),
  );
  if (ok != true) return null;
  final values = [for (final c in ctrls) int.tryParse(c.text.trim())];
  if (values.any((v) => v == null || v < 0)) {
    if (context.mounted) showMessage(context, 'Isi dengan angka yang benar');
    return null;
  }
  return [for (final v in values) v!];
}

/// Halaman admin: semua harga di satu tempat (centang biru, slot semat, gift, dan daftar harga koin).
class AdminPricesPage extends StatefulWidget {
  const AdminPricesPage({super.key});
  @override
  State<AdminPricesPage> createState() => _AdminPricesPageState();
}

class _AdminPricesPageState extends State<AdminPricesPage> {
  Row_? info;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => act(context, () async {
        final res = await db.rpc('shop_info');
        if (mounted) setState(() => info = Map<String, dynamic>.from(res as Map));
      });

  int num_(String k) => (info?[k] as num?)?.toInt() ?? 0;
  List<Row_> list(String k) => [for (final e in (info?[k] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];

  Future<void> editBlue() async {
    if (await showShopSettings(context)) await load();
  }

  Future<void> editPin() async {
    final cur = info;
    if (cur == null) return;
    final p1 = TextEditingController(text: '${cur['pin1_price']}');
    final p2 = TextEditingController(text: '${cur['pin2_price']}');
    var enabled = cur['pin_enabled'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Pengaturan slot semat'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Penjualan dibuka'), value: enabled, onChanged: (v) => setS(() => enabled = v)),
              TextField(controller: p1, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga +1 slot (koin)')),
              const SizedBox(height: 8),
              TextField(controller: p2, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga +2 slot (koin)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final a = int.tryParse(p1.text.trim()), b = int.tryParse(p2.text.trim());
    if (a == null || a < 1 || b == null || b < 1) return showMessage(context, 'Harga harus angka lebih dari 0');
    await act(context, () async {
      await db.rpc('admin_pin_set', params: {'p_enabled': enabled, 'p_price1': a, 'p_price2': b});
      if (mounted) showMessage(context, 'Tersimpan: +1 slot $a koin, +2 slot $b koin');
      await load();
    });
  }

  Future<void> editGift(Row_ g) async {
    final v = await askNumbers(context, 'Harga ${g['emoji']} ${g['name']}', [('Harga (koin)', (g['price'] as num).toInt())]);
    if (v == null || !mounted) return;
    if (v.first < 1) return showMessage(context, 'Harga minimal 1 koin');
    await act(context, () async {
      await db.rpc('admin_gift_price', params: {'p_code': g['code'], 'p_price': v.first});
      await load();
    });
  }

  Future<void> savePacks(List<Row_> packs) => act(context, () async {
        await db.rpc('admin_coin_packs_set', params: {
          'p_packs': [for (final k in packs) {'coins': k['coins'], 'price_idr': k['price_idr']}],
        });
        await load();
      });

  Future<void> editPack(List<Row_> packs, int? index) async {
    final cur = index == null ? null : packs[index];
    final v = await askNumbers(context, index == null ? 'Tambah paket koin' : 'Ubah paket koin', [
      ('Jumlah koin', cur == null ? 10 : (cur['coins'] as num).toInt()),
      ('Harga (Rupiah)', cur == null ? 5000 : (cur['price_idr'] as num).toInt()),
    ]);
    if (v == null || !mounted) return;
    if (v[0] < 1) return showMessage(context, 'Jumlah koin minimal 1');
    final next = [...packs];
    final row = <String, dynamic>{'coins': v[0], 'price_idr': v[1]};
    if (index == null) {
      next.add(row);
    } else {
      next[index] = row;
    }
    await savePacks(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gifts = list('gifts'), packs = list('packs');
    Widget header(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(t, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Harga dan toko')),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(children: [
          if (info == null) const LinearProgressIndicator(),
          if (info != null) ...[
            header('Toko'),
            ListTile(
              leading: const Icon(Icons.verified, color: Colors.blue),
              title: const Text('Centang biru (trial)'),
              subtitle: Text('${num_('price')} koin • ${formatHours(num_('hours'))} • ${info!['enabled'] == true ? 'dibuka' : 'ditutup'}${info!['once'] == true ? ' • 1x per akun' : ''}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: editBlue,
            ),
            ListTile(
              leading: const Icon(Icons.push_pin, color: Colors.deepOrange),
              title: const Text('Slot semat postingan'),
              subtitle: Text('+1 slot ${num_('pin1_price')} koin • +2 slot ${num_('pin2_price')} koin • ${info!['pin_enabled'] == true ? 'dibuka' : 'ditutup'}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: editPin,
            ),
            header('Harga gift (koin)'),
            for (final g in gifts)
              ListTile(
                leading: Text('${g['emoji']}', style: const TextStyle(fontSize: 26)),
                title: Text('${g['name']}'),
                trailing: Text('${g['price']} koin', style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => editGift(g),
              ),
            header('Daftar harga koin (Rupiah)'),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('Tampil di dialog "Beli koin" milik pengguna.'),
            ),
            if (packs.isEmpty) const ListTile(title: Text('Belum ada paket')),
            for (var i = 0; i < packs.length; i++)
              ListTile(
                leading: const Text('🪙', style: TextStyle(fontSize: 24)),
                title: Text('${packs[i]['coins']} koin'),
                subtitle: Text(formatRupiah((packs[i]['price_idr'] as num).toInt())),
                trailing: IconButton(
                  tooltip: 'Hapus paket',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => savePacks([...packs]..removeAt(i)),
                ),
                onTap: () => editPack(packs, i),
              ),
            ListTile(
              leading: const Icon(Icons.add_circle_outline),
              title: const Text('Tambah paket'),
              onTap: packs.length >= 20 ? null : () => editPack(packs, null),
            ),
            const SizedBox(height: 24),
          ],
        ]),
      ),
    );
  }
}
