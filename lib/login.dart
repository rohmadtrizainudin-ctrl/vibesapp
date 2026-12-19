import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';
import 'util.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final name = TextEditingController();
  final account = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  bool register = false;
  bool busy = false;
  bool hidePassword = true;

  /// Jika tidak null, layar menampilkan kolom kode OTP untuk akun ini.
  AuthId? otpTarget;
  int cooldown = 0;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    name.dispose();
    account.dispose();
    password.dispose();
    code.dispose();
    super.dispose();
  }

  void startCooldown() {
    timer?.cancel();
    setState(() => cooldown = 60);
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => cooldown--);
      if (cooldown <= 0) t.cancel();
    });
  }

  bool _isUnconfirmed(AuthException e) {
    final m = e.message.toLowerCase();
    return m.contains('not confirmed') || e.code == 'email_not_confirmed' || e.code == 'phone_not_confirmed';
  }

  Future<void> submit() async {
    if (busy) return;
    final ids = loginIds(account.text);
    if (register && (ids.isEmpty || ids.first.isPhone)) {
      return showMessage(context, 'Daftar memakai email yang valid');
    }
    if (ids.isEmpty) {
      return showMessage(context, 'Email atau nomor telepon tidak valid');
    }
    if (password.text.length < 6) {
      return showMessage(context, 'Kata sandi minimal 6 karakter');
    }
    if (register && name.text.trim().isEmpty) {
      return showMessage(context, 'Isi nama kamu');
    }
    setState(() => busy = true);
    try {
      if (register) {
        await _register(ids.first);
      } else {
        await _login(ids);
      }
    } on AuthException catch (e) {
      if (mounted) showMessage(context, authErrorText(e, register: register));
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal terhubung. Cek internet kamu.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _login(List<AuthId> ids) async {
    AuthException? last;
    for (final id in ids) {
      try {
        await db.auth.signInWithPassword(
            email: id.email, phone: id.phone, password: password.text);
        return;
      } on AuthException catch (e) {
        last = e;
        if (_isUnconfirmed(e)) {
          // Akun sudah dibuat tetapi belum diverifikasi: kirim kode baru.
          await _sendCode(id);
          return;
        }
        if (!e.message.toLowerCase().contains('invalid login credentials')) rethrow;
      }
    }
    if (last != null) throw last;
  }

  Future<void> _register(AuthId id) async {
    final res = await db.auth.signUp(
      email: id.email,
      phone: id.phone,
      password: password.text,
      data: {'name': name.text.trim()},
    );
    // Email sudah terdaftar: Supabase mengembalikan user tanpa identitas.
    if (res.user != null && (res.user!.identities?.isEmpty ?? false)) {
      if (mounted) {
        showMessage(context, 'Akun ini sudah terdaftar. Silakan masuk');
        setState(() => register = false);
      }
      return;
    }
    if (res.session != null) return; // verifikasi dimatikan di Supabase: langsung masuk
    if (!mounted) return;
    code.clear();
    setState(() => otpTarget = id);
    startCooldown();
    showMessage(context, 'Kode verifikasi dikirim ke ${id.label}');
  }

  Future<void> _sendCode(AuthId id) async {
    await db.auth.resend(
      type: id.isPhone ? OtpType.sms : OtpType.signup,
      email: id.email,
      phone: id.phone,
    );
    if (!mounted) return;
    code.clear();
    setState(() => otpTarget = id);
    startCooldown();
    showMessage(context, 'Akun belum diverifikasi. Kode baru dikirim ke ${id.label}');
  }

  Future<void> verify() async {
    final id = otpTarget;
    if (id == null || busy) return;
    final token = code.text.trim();
    if (!RegExp(r'^\d{6,10}$').hasMatch(token)) {
      return showMessage(context, 'Masukkan kode verifikasi (angka)');
    }
    setState(() => busy = true);
    try {
      await db.auth.verifyOTP(
        type: id.isPhone ? OtpType.sms : OtpType.signup,
        email: id.email,
        phone: id.phone,
        token: token,
      );
      // Sesi terbentuk: StreamBuilder di main.dart membuka beranda.
    } on AuthException catch (e) {
      if (mounted) showMessage(context, authErrorText(e, register: true));
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal terhubung. Cek internet kamu.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resend() async {
    final id = otpTarget;
    if (id == null || busy || cooldown > 0) return;
    setState(() => busy = true);
    try {
      await _sendCode(id);
    } on AuthException catch (e) {
      if (mounted) showMessage(context, authErrorText(e, register: true));
    } catch (_) {
      if (mounted) showMessage(context, 'Gagal terhubung. Cek internet kamu.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _header() => Column(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Image.asset('assets/icon/icon.png', width: 88, height: 88),
        ),
        const SizedBox(height: 12),
        Text('VibesApp', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 8),
      ]);

  Widget _otpForm(AuthId id) => Column(children: [
        _header(),
        Text('Verifikasi akun', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Masukkan kode yang dikirim ke ${id.label}'
          '${id.isPhone ? ' lewat SMS' : ' (cek juga folder spam)'}.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        TextField(
          controller: code,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          textAlign: TextAlign.center,
          maxLength: 10,
          autofillHints: const [AutofillHints.oneTimeCode],
          style: const TextStyle(fontSize: 24, letterSpacing: 6),
          onSubmitted: (_) => verify(),
          decoration: const InputDecoration(labelText: 'Kode verifikasi', counterText: ''),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: busy ? null : verify,
            child: Text(busy ? 'Memproses...' : 'Verifikasi'),
          ),
        ),
        TextButton(
          onPressed: busy || cooldown > 0 ? null : resend,
          child: Text(cooldown > 0 ? 'Kirim ulang kode ($cooldown dtk)' : 'Kirim ulang kode'),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () {
                  timer?.cancel();
                  setState(() {
                    otpTarget = null;
                    cooldown = 0;
                  });
                },
          child: const Text('Ganti email/nomor'),
        ),
      ]);

  Widget _credentialsForm() => Column(children: [
        _header(),
        Text(register ? 'Buat akun baru' : 'Masuk ke akunmu',
            style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 24),
        if (register) ...[
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            decoration: const InputDecoration(labelText: 'Nama'),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: account,
          keyboardType: register ? TextInputType.emailAddress : TextInputType.text,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.email],
          decoration: InputDecoration(
            labelText: register ? 'Email' : 'Email atau nomor telepon',
            hintText: register ? 'nama@email.com' : 'nama@email.com atau 0812xxxxxxx',
            helperText: register ? 'Kode verifikasi akan dikirim ke email ini' : null,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: password,
          obscureText: hidePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => submit(),
          autofillHints: [register ? AutofillHints.newPassword : AutofillHints.password],
          decoration: InputDecoration(
            labelText: 'Kata sandi',
            helperText: register ? 'Minimal 6 karakter' : null,
            suffixIcon: IconButton(
              tooltip: hidePassword ? 'Tampilkan' : 'Sembunyikan',
              icon: Icon(hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => hidePassword = !hidePassword),
            ),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: busy ? null : submit,
            child: Text(busy ? 'Memproses...' : register ? 'Daftar' : 'Masuk'),
          ),
        ),
        TextButton(
          onPressed: busy ? null : () => setState(() => register = !register),
          child: Text(register ? 'Sudah punya akun? Masuk' : 'Belum punya akun? Daftar'),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final id = otpTarget;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: AutofillGroup(child: id == null ? _credentialsForm() : _otpForm(id)),
        ),
      ),
    );
  }
}

