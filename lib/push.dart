import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'call.dart';
import 'chat.dart';
import 'main.dart';
import 'notifications.dart';
import 'updater.dart';

/// Notifikasi pop up Android: chat masuk, panggilan masuk, gift/like/ikuti, dan update aplikasi.
///
/// Notifikasi dibuat dari Supabase Realtime (ditambah pengecekan berkala sebagai cadangan).
/// Agar tetap jalan saat aplikasi di latar belakang, aplikasi menampilkan satu notifikasi
/// "VibesApp aktif" (layanan latar depan). Bisa dimatikan di Pengaturan.

final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;

/// Teman yang obrolannya sedang terbuka (tidak perlu pop up untuk chat ini).
String? openChatWith;

/// Diperbarui oleh beranda lewat WidgetsBindingObserver.
bool appInForeground = true;

const _chMessages = 'vibes_messages';
const _chCalls = 'vibes_calls';
const _chActivity = 'vibes_activity';
const _chUpdates = 'vibes_updates';
const _chService = 'vibes_service';

const _idService = 7000;
const _idCall = 7001;
const _idUpdate = 7002;

Future<void> initLocalNotifications() async {
  if (_ready || !Platform.isAndroid) return;
  try {
    await _plugin.initialize(
      const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) => _onTap(r.payload),
    );
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      await android.createNotificationChannel(const AndroidNotificationChannel(
        _chMessages,
        'Pesan',
        description: 'Chat masuk',
        importance: Importance.high,
      ));
      await android.createNotificationChannel(const AndroidNotificationChannel(
        _chCalls,
        'Panggilan',
        description: 'Panggilan suara masuk',
        importance: Importance.max,
      ));
      await android.createNotificationChannel(const AndroidNotificationChannel(
        _chActivity,
        'Aktivitas',
        description: 'Gift, like, komentar, dan pengikut',
        importance: Importance.high,
      ));
      await android.createNotificationChannel(const AndroidNotificationChannel(
        _chUpdates,
        'Pembaruan',
        description: 'Pembaruan aplikasi',
        importance: Importance.defaultImportance,
      ));
      await android.createNotificationChannel(const AndroidNotificationChannel(
        _chService,
        'Layanan latar belakang',
        description: 'Menjaga notifikasi tetap diterima',
        importance: Importance.low,
      ));
      await android.requestNotificationsPermission();
    }
    _ready = true;
  } catch (_) {}
}

void _onTap(String? payload) {
  if (payload == null || payload.isEmpty) return;
  final nav = navKey.currentState;
  if (payload == 'call') {
    checkPendingCalls();
  } else if (payload == 'notif') {
    nav?.push(MaterialPageRoute(builder: (_) => const NotificationsPage()));
  } else if (payload == 'update') {
    final ctx = navKey.currentContext;
    if (ctx != null) checkForUpdate(ctx, manual: true);
  } else if (payload.startsWith('chat:')) {
    final rest = payload.substring(5);
    final i = rest.indexOf('|');
    final id = i < 0 ? rest : rest.substring(0, i);
    final name = i < 0 ? 'Chat' : rest.substring(i + 1);
    nav?.push(MaterialPageRoute(builder: (_) => ChatPage(friendId: id, name: name)));
  }
}

Future<void> _show(
  int id,
  String title,
  String body,
  String channel,
  String channelName, {
  String? payload,
  Importance importance = Importance.high,
  Priority priority = Priority.high,
  AndroidNotificationCategory? category,
  bool fullScreen = false,
  bool ongoing = false,
  int? timeoutMs,
  Int32List? flags,
}) async {
  if (!_ready) return;
  try {
    await _plugin.show(
      id,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channel,
          channelName,
          importance: importance,
          priority: priority,
          category: category,
          fullScreenIntent: fullScreen,
          ongoing: ongoing,
          autoCancel: !ongoing,
          timeoutAfter: timeoutMs,
          additionalFlags: flags,
        ),
      ),
      payload: payload,
    );
  } catch (_) {}
}

// ---------------------------------------------------------------- panggilan

Future<void> notifyIncomingCall(String name) => _show(
      _idCall,
      name,
      'Panggilan suara masuk',
      _chCalls,
      'Panggilan',
      payload: 'call',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.call,
      fullScreen: true,
      ongoing: true,
      timeoutMs: 50000,
      flags: Int32List.fromList(<int>[4]), // FLAG_INSISTENT: bunyi berulang selama berdering
    );

Future<void> cancelCallNotification() async {
  if (!_ready) return;
  try {
    await _plugin.cancel(_idCall);
  } catch (_) {}
}

// -------------------------------------------------------------------- update

Future<void> notifyUpdate(String version) => _show(
      _idUpdate,
      'Pembaruan tersedia',
      'VibesApp ${version.replaceFirst(RegExp(r'^[vV]'), '')} siap dipasang. Ketuk untuk memperbarui.',
      _chUpdates,
      'Pembaruan',
      payload: 'update',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );

// -------------------------------------------------------------- layanan latar

Future<bool> backgroundEnabled() async {
  try {
    return (await SharedPreferences.getInstance()).getBool('bg_notif') ?? true;
  } catch (_) {
    return true;
  }
}

Future<void> setBackgroundEnabled(bool value) async {
  try {
    await (await SharedPreferences.getInstance()).setBool('bg_notif', value);
  } catch (_) {}
  if (value) {
    await startBackgroundService();
  } else {
    await stopBackgroundService();
  }
}

/// Jenis layanan latar depan dicari lewat nama agar tidak bergantung pada ejaan enum plugin.
Set<AndroidServiceForegroundType>? _fgTypes(String key) {
  for (final t in AndroidServiceForegroundType.values) {
    if (t.name.toLowerCase().contains(key)) return {t};
  }
  return null;
}

Future<void> _startService(String title, String body, Set<AndroidServiceForegroundType>? types) async {
  final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await android?.startForegroundService(
    _idService,
    title,
    body,
    notificationDetails: const AndroidNotificationDetails(
      _chService,
      'Layanan latar belakang',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      showWhen: false,
    ),
    foregroundServiceTypes: types,
  );
}

Future<void> startBackgroundService() async {
  if (!_ready || !await backgroundEnabled()) return;
  try {
    await _startService('VibesApp aktif', 'Menunggu pesan dan panggilan', _fgTypes('specialuse'));
  } catch (_) {}
}

/// Selama panggilan: layanan bertipe mikrofon agar suara tetap terkirim saat aplikasi di latar belakang.
/// Harus dipanggil setelah izin mikrofon diberikan dan saat aplikasi masih terlihat.
Future<void> startCallService(String name) async {
  if (!_ready) return;
  try {
    await _startService('Panggilan suara', 'Sedang berbicara dengan ${name.trim().isEmpty ? 'pengguna' : name.trim()}', _fgTypes('microphone'));
  } catch (_) {}
}

/// Panggilan selesai: kembali ke layanan notifikasi biasa (atau berhenti bila dimatikan di Pengaturan).
Future<void> stopCallService() async {
  if (!_ready) return;
  try {
    if (await backgroundEnabled()) {
      await startBackgroundService();
    } else {
      await stopBackgroundService();
    }
  } catch (_) {}
}

Future<void> stopBackgroundService() async {
  if (!_ready) return;
  try {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.stopForegroundService();
  } catch (_) {}
}

// ------------------------------------------------------------- pesan & aktivitas

RealtimeChannel? _msgChannel;
Timer? _pollTimer;
Timer? _updateTimer;
final Set<String> _seen = {};
final Map<String, String> _names = {};
DateTime _msgSince = DateTime.now().toUtc().subtract(const Duration(seconds: 20));
DateTime _ntfSince = DateTime.now().toUtc().subtract(const Duration(seconds: 20));

bool _markSeen(String key) {
  if (!_seen.add(key)) return false;
  if (_seen.length > 400) _seen.remove(_seen.first);
  return true;
}

Future<String> _nameOf(String id) async {
  final cached = _names[id];
  if (cached != null) return cached;
  var name = 'Seseorang';
  try {
    final p = await db.from('profiles').select('name, username').eq('id', id).maybeSingle();
    final n = '${p?['name'] ?? ''}'.trim();
    final u = '${p?['username'] ?? ''}'.trim();
    if (n.isNotEmpty) {
      name = n;
    } else if (u.isNotEmpty) {
      name = u;
    }
    _names[id] = name;
  } catch (_) {}
  return name;
}

Future<void> _onMessageRow(Map<String, dynamic> row) async {
  final uid = db.auth.currentUser?.id;
  if (uid == null) return;
  if ('${row['receiver']}' != uid || '${row['sender']}' == uid) return;
  if (!_markSeen('m:${row['id']}')) return;
  final sender = '${row['sender']}';
  if (appInForeground && openChatWith == sender) return;
  final name = await _nameOf(sender);
  final text = '${row['body'] ?? ''}'.trim();
  final hasImage = '${row['image_url'] ?? ''}'.isNotEmpty && '${row['image_url']}' != 'null';
  await _show(
    sender.hashCode & 0x3fffffff,
    name,
    text.isNotEmpty ? text : (hasImage ? 'Mengirim foto' : 'Pesan baru'),
    _chMessages,
    'Pesan',
    payload: 'chat:$sender|$name',
    category: AndroidNotificationCategory.message,
  );
}

int _activityId = 8000;

Future<void> showNotificationRow(Map<String, dynamic> row) async {
  final uid = db.auth.currentUser?.id;
  if (uid == null || '${row['user_id']}' != uid) return;
  if (!_markSeen('n:${row['id']}')) return;
  final name = await _nameOf('${row['actor_id']}');
  var title = name;
  var body = 'mengirim notifikasi';
  switch ('${row['action']}') {
    case 'like':
      body = 'menyukai postingan kamu';
      break;
    case 'comment':
      body = 'mengomentari postingan kamu';
      break;
    case 'follow':
      body = 'mulai mengikuti kamu';
      break;
    case 'follow_request':
      body = 'meminta untuk mengikuti kamu';
      break;
    case 'follow_accept':
      body = 'menyetujui permintaan ikutimu';
      break;
    case 'mention':
      body = 'menyebut kamu';
      break;
    case 'profile_like':
      body = 'menyukai profil kamu';
      break;
    case 'gift':
      var gift = 'sebuah gift';
      try {
        final g = await db.from('gift_catalog').select('emoji, name').eq('code', '${row['gift_code']}').maybeSingle();
        if (g != null) gift = '${g['emoji'] ?? ''} ${g['name'] ?? 'gift'}'.trim();
      } catch (_) {}
      title = 'Gift masuk';
      body = '$name mengirim $gift ke profil kamu';
      break;
  }
  _activityId = _activityId >= 8999 ? 8000 : _activityId + 1;
  await _show(_activityId, title, body, _chActivity, 'Aktivitas', payload: 'notif');
}

Future<void> _pollOnce() async {
  final uid = db.auth.currentUser?.id;
  if (uid == null) return;
  try {
    final rows = await db
        .from('messages')
        .select()
        .eq('receiver', uid)
        .gt('created_at', _msgSince.toIso8601String())
        .order('created_at')
        .limit(20);
    for (final r in rows) {
      final m = Map<String, dynamic>.from(r);
      await _onMessageRow(m);
      final t = DateTime.tryParse('${m['created_at']}')?.toUtc();
      if (t != null && t.isAfter(_msgSince)) _msgSince = t;
    }
  } catch (_) {}
  try {
    final rows = await db
        .from('notifications')
        .select()
        .eq('user_id', uid)
        .gt('created_at', _ntfSince.toIso8601String())
        .order('created_at')
        .limit(20);
    for (final r in rows) {
      final n = Map<String, dynamic>.from(r);
      await showNotificationRow(n);
      final t = DateTime.tryParse('${n['created_at']}')?.toUtc();
      if (t != null && t.isAfter(_ntfSince)) _ntfSince = t;
    }
    if (rows.isNotEmpty) refreshUnread();
  } catch (_) {}
}

/// Mulai mendengarkan pesan/notifikasi baru. Dipanggil saat beranda dibuka.
void startPushHub() {
  if (!Platform.isAndroid) return;
  final uid = db.auth.currentUser?.id;
  if (uid == null) return;
  _msgSince = DateTime.now().toUtc().subtract(const Duration(seconds: 20));
  _ntfSince = _msgSince;
  initLocalNotifications().then((_) => startBackgroundService());
  if (_msgChannel == null) {
    try {
      _msgChannel = db
          .channel('push_messages_$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'messages',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'receiver', value: uid),
            callback: (payload) => _onMessageRow(payload.newRecord),
          )
          .subscribe();
    } catch (_) {}
  }
  _pollTimer ??= Timer.periodic(const Duration(seconds: 8), (_) => _pollOnce());
  _updateTimer ??= Timer.periodic(const Duration(hours: 6), (_) => backgroundUpdateCheck());
  Future.delayed(const Duration(seconds: 20), backgroundUpdateCheck);
}

void stopPushHub() {
  final ch = _msgChannel;
  _msgChannel = null;
  if (ch != null) db.removeChannel(ch);
  _pollTimer?.cancel();
  _pollTimer = null;
  _updateTimer?.cancel();
  _updateTimer = null;
  _names.clear();
  stopBackgroundService();
}
