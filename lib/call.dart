import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';
import 'push.dart';

/// Kunci navigator global agar panggilan masuk bisa membuka layar dari mana saja.
final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

// Server TURN opsional (diisi lewat GitHub Variables TURN_URL, TURN_USER, TURN_PASS).
// Tanpa TURN, panggilan bisa gagal di beberapa jaringan seluler.
const _turnUrl = String.fromEnvironment('TURN_URL');
const _turnUser = String.fromEnvironment('TURN_USER');
const _turnPass = String.fromEnvironment('TURN_PASS');

Map<String, dynamic> _iceConfig() {
  final servers = <Map<String, dynamic>>[
    {
      'urls': [
        'stun:stun.l.google.com:19302',
        'stun:stun1.l.google.com:19302',
        'stun:stun2.l.google.com:19302',
        'stun:stun.cloudflare.com:3478',
      ],
    },
  ];
  if (_turnUrl.isNotEmpty) {
    servers.add({
      'urls': _turnUrl.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
      'username': _turnUser,
      'credential': _turnPass,
    });
  }
  return {'iceServers': servers, 'sdpSemantics': 'unified-plan', 'iceCandidatePoolSize': 2};
}

RealtimeChannel? _callChannel;
Timer? _callPoll;
String? _activeCallId;

/// Mulai mendengarkan panggilan masuk (dipanggil saat beranda dibuka).
void startCallListener() {
  if (_callChannel != null) return;
  final uid = db.auth.currentUser?.id;
  if (uid == null) return;
  try {
    _callChannel = db
        .channel('incoming_calls_$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'calls',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'callee', value: uid),
          callback: (payload) => _onIncoming(payload.newRecord),
        )
        .subscribe();
  } catch (_) {}
  _checkPending(uid);
  // Cadangan bila Realtime terlambat/terputus: cek panggilan masuk tiap 3 detik.
  _callPoll ??= Timer.periodic(const Duration(seconds: 3), (_) {
    final id = db.auth.currentUser?.id;
    if (id != null && _activeCallId == null) _checkPending(id);
  });
}

void stopCallListener() {
  final channel = _callChannel;
  _callChannel = null;
  _callPoll?.cancel();
  _callPoll = null;
  if (channel != null) db.removeChannel(channel);
}

/// Cek panggilan yang sedang berdering (dipanggil saat aplikasi dibuka kembali / notifikasi diketuk).
Future<void> checkPendingCalls() async {
  final uid = db.auth.currentUser?.id;
  if (uid != null && _activeCallId == null) await _checkPending(uid);
}

/// Panggilan yang masuk saat aplikasi baru dibuka.
bool _reported = false;

/// Tampilkan galat panggilan sekali saja agar penyebabnya (mis. izin tabel) terlihat, bukan hilang diam-diam.
void _reportCallError(Object e) {
  if (_reported) return;
  _reported = true;
  final ctx = navKey.currentContext;
  if (ctx == null) return;
  final msg = e is PostgrestException ? '${e.code ?? ''} ${e.message}'.trim() : '$e';
  showMessage(ctx, 'Panggilan: $msg');
}

Future<void> _checkPending(String uid) async {
  try {
    final rows = await db
        .from('calls')
        .select()
        .eq('callee', uid)
        .eq('status', 'ringing')
        .order('created_at', ascending: false)
        .limit(1);
    if (rows.isEmpty) return;
    final row = Map<String, dynamic>.from(rows.first);
    final created = DateTime.tryParse('${row['created_at']}');
    if (created != null && DateTime.now().toUtc().difference(created.toUtc()).inSeconds > 55) return;
    _onIncoming(row);
  } catch (e) {
    _reportCallError(e);
  }
}

Future<void> _onIncoming(Map<String, dynamic> row) async {
  final id = '${row['id']}';
  if ('${row['status']}' != 'ringing' || _activeCallId != null) return;
  _activeCallId = id;
  final callerId = '${row['caller']}';
  var name = 'Seseorang';
  try {
    final p = await db.from('profiles').select('name').eq('id', callerId).maybeSingle();
    final n = '${p?['name'] ?? ''}'.trim();
    if (n.isNotEmpty) name = n;
  } catch (_) {}
  final nav = navKey.currentState;
  if (nav == null) {
    _activeCallId = null;
    return;
  }
  notifyIncomingCall(name);
  nav.push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => CallPage(callId: id, peerId: callerId, peerName: name, incoming: true),
  ));
}

/// Memulai panggilan suara ke teman dari layar chat.
Future<void> startCall(BuildContext context, String peerId, String peerName) async {
  if (_activeCallId != null) {
    showMessage(context, 'Sedang dalam panggilan');
    return;
  }
  try {
    final id = '${await db.rpc('start_call', params: {'p_callee': peerId})}';
    if (!context.mounted) return;
    _activeCallId = id;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CallPage(callId: id, peerId: peerId, peerName: peerName, incoming: false),
    ));
  } on PostgrestException catch (e) {
    if (context.mounted) showMessage(context, e.message);
  } catch (_) {
    if (context.mounted) showMessage(context, 'Panggilan gagal dimulai');
  }
}

class CallPage extends StatefulWidget {
  const CallPage({
    super.key,
    required this.callId,
    required this.peerId,
    required this.peerName,
    required this.incoming,
  });

  final String callId;
  final String peerId;
  final String peerName;
  final bool incoming;

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  late final String uid = db.auth.currentUser!.id;
  RTCPeerConnection? pc;
  MediaStream? local;
  RealtimeChannel? channel;
  final Set<int> handled = {};
  final List<RTCIceCandidate> pending = [];
  bool remoteSet = false;
  bool closing = false;
  bool muted = false;
  bool speaker = false;
  int seconds = 0;
  Timer? ticker;
  Timer? ringTimer;
  Timer? timeout;
  Timer? poller;
  Timer? heartbeat;
  bool polling = false;
  bool serviceOn = false;

  /// calling (menunggu dijawab), incoming (berdering), connecting, connected.
  late String phase = widget.incoming ? 'incoming' : 'calling';

  @override
  void initState() {
    super.initState();
    _subscribe();
    // Cadangan Realtime: ambil sinyal dan status panggilan langsung dari database.
    poller = Timer.periodic(const Duration(milliseconds: 1500), (_) => _poll());
    if (widget.incoming) {
      _startRing();
    } else {
      _prepareCaller();
    }
  }

  @override
  void dispose() {
    _cleanup();
    if (_activeCallId == widget.callId) _activeCallId = null;
    super.dispose();
  }

  void _subscribe() {
    try {
      channel = db
          .channel('call_${widget.callId}')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'call_signals',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'call_id', value: widget.callId),
            callback: (payload) => _onSignal(payload.newRecord),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'calls',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: widget.callId),
            callback: (payload) => _onStatus('${payload.newRecord['status']}'),
          )
          .subscribe();
    } catch (_) {}
  }

  Future<void> _poll() async {
    if (closing || polling) return;
    polling = true;
    try {
      final call = await db.from('calls').select('status').eq('id', widget.callId).maybeSingle();
      if (call != null) _onStatus('${call['status']}');
      if (!closing && pc != null && phase != 'connected') {
        final rows = await db.from('call_signals').select().eq('call_id', widget.callId).order('id');
        for (final r in rows) {
          if (closing) break;
          await _onSignal(Map<String, dynamic>.from(r));
        }
      }
    } catch (_) {
    } finally {
      polling = false;
    }
  }

  /// Memberi tahu server bahwa panggilan masih aktif agar tidak dianggap menggantung.
  void _startHeartbeat() {
    if (heartbeat != null) return;
    Future<void> ping() async {
      try {
        await db.rpc('call_ping', params: {'p_call': widget.callId});
      } catch (_) {}
    }

    ping();
    heartbeat = Timer.periodic(const Duration(seconds: 15), (_) => ping());
  }

  void _startRing() {
    HapticFeedback.vibrate();
    ringTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      HapticFeedback.vibrate();
      SystemSound.play(SystemSoundType.alert);
    });
    timeout = Timer(const Duration(seconds: 50), () {
      if (phase == 'incoming') _finish('Panggilan tidak terjawab');
    });
  }

  Future<void> _setupPeer() async {
    final stream = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
    local = stream;
    if (!serviceOn) {
      serviceOn = true;
      startCallService(widget.peerName); // jaga mikrofon tetap aktif saat aplikasi di latar belakang
    }
    final peer = await createPeerConnection(_iceConfig());
    pc = peer;
    for (final track in stream.getAudioTracks()) {
      await peer.addTrack(track, stream);
    }
    peer.onIceCandidate = (RTCIceCandidate c) {
      final text = c.candidate;
      if (text == null || text.isEmpty) return;
      _sendSignal('candidate', {'candidate': text, 'sdpMid': c.sdpMid, 'sdpMLineIndex': c.sdpMLineIndex});
    };
    peer.onConnectionState = (RTCPeerConnectionState s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _markConnected();
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _hangup('Koneksi panggilan gagal');
      }
    };
    peer.onIceConnectionState = (RTCIceConnectionState s) {
      if (s == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          s == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _markConnected();
      } else if (s == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        _hangup('Koneksi panggilan gagal');
      }
    };
  }

  Future<void> _prepareCaller() async {
    try {
      await _setupPeer();
      final peer = pc;
      if (peer == null) return;
      final offer = await peer.createOffer({'offerToReceiveAudio': true});
      await peer.setLocalDescription(offer);
      await _sendSignal('offer', {'sdp': offer.sdp, 'type': offer.type});
      timeout = Timer(const Duration(seconds: 45), () {
        if (phase == 'calling') _hangup('Panggilan tidak dijawab');
      });
    } catch (_) {
      _hangup('Mikrofon tidak bisa dipakai. Periksa izin mikrofon');
    }
  }

  Future<void> _accept() async {
    if (phase != 'incoming') return;
    ringTimer?.cancel();
    timeout?.cancel();
    cancelCallNotification();
    setState(() => phase = 'connecting');
    try {
      await _setupPeer();
      await db.rpc('set_call_status', params: {'p_call': widget.callId, 'p_status': 'accepted'});
      _startHeartbeat();
      final rows = await db.from('call_signals').select().eq('call_id', widget.callId).order('id');
      for (final r in rows) {
        await _onSignal(Map<String, dynamic>.from(r));
      }
    } catch (_) {
      _hangup('Gagal menjawab. Periksa izin mikrofon');
    }
  }

  Future<void> _sendSignal(String kind, Map<String, dynamic> payload) async {
    try {
      await db.from('call_signals').insert({
        'call_id': widget.callId,
        'sender': uid,
        'kind': kind,
        'payload': payload,
      });
    } catch (e) {
      _reportCallError(e);
    }
  }

  Future<void> _onSignal(Map<String, dynamic> row) async {
    final peer = pc;
    if (peer == null || closing) return; // penerima memuat ulang sinyal setelah menjawab
    final id = (row['id'] as num?)?.toInt() ?? -1;
    if (id >= 0 && !handled.add(id)) return;
    if ('${row['sender']}' == uid) return;
    final raw = row['payload'];
    final data = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    try {
      switch ('${row['kind']}') {
        case 'offer':
          if (!widget.incoming) return;
          await peer.setRemoteDescription(RTCSessionDescription('${data['sdp']}', '${data['type']}'));
          remoteSet = true;
          final answer = await peer.createAnswer();
          await peer.setLocalDescription(answer);
          await _sendSignal('answer', {'sdp': answer.sdp, 'type': answer.type});
          await _flushCandidates(peer);
          break;
        case 'answer':
          if (widget.incoming) return;
          await peer.setRemoteDescription(RTCSessionDescription('${data['sdp']}', '${data['type']}'));
          remoteSet = true;
          await _flushCandidates(peer);
          break;
        case 'candidate':
          final c = RTCIceCandidate(
            '${data['candidate']}',
            data['sdpMid'] == null ? null : '${data['sdpMid']}',
            (data['sdpMLineIndex'] as num?)?.toInt(),
          );
          if (remoteSet) {
            await peer.addCandidate(c);
          } else {
            pending.add(c);
          }
          break;
      }
    } catch (_) {}
  }

  Future<void> _flushCandidates(RTCPeerConnection peer) async {
    final list = List<RTCIceCandidate>.from(pending);
    pending.clear();
    for (final c in list) {
      try {
        await peer.addCandidate(c);
      } catch (_) {}
    }
  }

  void _onStatus(String status) {
    if (closing) return;
    switch (status) {
      case 'accepted':
        timeout?.cancel();
        _startHeartbeat();
        if (!widget.incoming && phase == 'calling' && mounted) setState(() => phase = 'connecting');
        break;
      case 'declined':
        _finish('Panggilan ditolak');
        break;
      case 'missed':
        _finish(widget.incoming ? 'Panggilan tidak terjawab' : 'Panggilan tidak dijawab');
        break;
      case 'busy':
        _finish('Pengguna sedang sibuk');
        break;
      case 'ended':
        _finish('Panggilan berakhir');
        break;
    }
  }

  void _markConnected() {
    if (closing || phase == 'connected') return;
    timeout?.cancel();
    ringTimer?.cancel();
    ticker?.cancel();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => seconds++);
    });
    if (mounted) setState(() => phase = 'connected');
  }

  String _endStatus() {
    if (phase == 'connected' || phase == 'connecting') return 'ended';
    return widget.incoming ? 'declined' : 'missed';
  }

  /// Akhiri panggilan atas keinginan sendiri (atau karena galat) dan beri tahu lawan bicara.
  Future<void> _hangup([String? message]) async {
    if (closing) return;
    final status = _endStatus();
    _finish(message ?? (status == 'ended' ? 'Panggilan berakhir' : 'Panggilan dibatalkan'));
    try {
      await db.rpc('set_call_status', params: {'p_call': widget.callId, 'p_status': status});
    } catch (_) {}
  }

  void _finish(String message) {
    if (closing) return;
    closing = true;
    _cleanup();
    if (mounted) Navigator.of(context).pop();
    final ctx = navKey.currentContext;
    if (ctx != null) showMessage(ctx, message);
  }

  void _cleanup() {
    ticker?.cancel();
    ringTimer?.cancel();
    timeout?.cancel();
    poller?.cancel();
    poller = null;
    heartbeat?.cancel();
    heartbeat = null;
    cancelCallNotification();
    if (serviceOn) {
      serviceOn = false;
      stopCallService();
    }
    final ch = channel;
    channel = null;
    if (ch != null) db.removeChannel(ch);
    final stream = local;
    local = null;
    if (stream != null) {
      for (final t in stream.getTracks()) {
        t.stop();
      }
      stream.dispose();
    }
    final peer = pc;
    pc = null;
    peer?.close();
    if (speaker) Helper.setSpeakerphoneOn(false);
  }

  void _toggleMute() {
    muted = !muted;
    for (final t in local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
    setState(() {});
  }

  void _toggleSpeaker() {
    speaker = !speaker;
    Helper.setSpeakerphoneOn(speaker);
    setState(() {});
  }

  String get _statusText {
    switch (phase) {
      case 'calling':
        return 'Memanggil...';
      case 'incoming':
        return 'Panggilan suara masuk';
      case 'connecting':
        return 'Menghubungkan...';
      default:
        final m = (seconds ~/ 60).toString().padLeft(2, '0');
        final s = (seconds % 60).toString().padLeft(2, '0');
        return '$m:$s';
    }
  }

  Widget _round(IconData icon, Color bg, VoidCallback onTap, {String? label, Color fg = Colors.white}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 68, height: 68, child: Icon(icon, color: fg, size: 30)),
          ),
        ),
        if (label != null) ...[
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.peerName.trim();
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final inCall = phase == 'connecting' || phase == 'connected';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _hangup();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF070523),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              children: [
                const Spacer(flex: 2),
                CircleAvatar(
                  radius: 56,
                  backgroundColor: Colors.white12,
                  child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 24),
                Text(name.isEmpty ? 'Pengguna' : name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(_statusText, style: const TextStyle(color: Colors.white70, fontSize: 16)),
                const Spacer(flex: 3),
                if (phase == 'incoming')
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _round(Icons.call_end, Colors.red, _hangup, label: 'Tolak'),
                      _round(Icons.call, Colors.green, _accept, label: 'Jawab'),
                    ],
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      if (inCall)
                        _round(muted ? Icons.mic_off : Icons.mic, muted ? Colors.white : Colors.white24, _toggleMute,
                            label: muted ? 'Bisukan' : 'Mikrofon', fg: muted ? Colors.black : Colors.white),
                      _round(Icons.call_end, Colors.red, _hangup, label: 'Akhiri'),
                      if (inCall)
                        _round(speaker ? Icons.volume_up : Icons.volume_down, speaker ? Colors.white : Colors.white24,
                            _toggleSpeaker, label: 'Speaker', fg: speaker ? Colors.black : Colors.white),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
