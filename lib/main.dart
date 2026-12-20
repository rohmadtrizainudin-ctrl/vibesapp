import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'call.dart';
import 'explore.dart';
import 'login.dart';
import 'notifications.dart';
import 'posts.dart';
import 'push.dart';
import 'reels.dart';
import 'shop.dart';
import 'social.dart';
import 'theme.dart';
import 'updater.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_ANON_KEY');

SupabaseClient get db => Supabase.instance.client;

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadThemeMode();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  await initLocalNotifications();
  runApp(const VibesApp());
}

class VibesApp extends StatelessWidget {
  const VibesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (context, mode, _) => MaterialApp(
        navigatorKey: navKey,
        title: 'VibesApp',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        home: StreamBuilder<AuthState>(
          stream: db.auth.onAuthStateChange,
          builder: (context, _) => db.auth.currentSession == null
              ? const LoginPage()
              : const HomePage(),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    checkBan();
    sweepExpiredBlue();
    startNotificationListener();
    startCallListener();
    startPushHub();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkForUpdate(context);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    appInForeground = state == AppLifecycleState.resumed;
    if (appInForeground) {
      // Aplikasi dibuka kembali: pastikan panggilan yang sedang berdering tidak terlewat.
      checkPendingCalls();
      refreshUnread();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stopPushHub();
    stopNotificationListener();
    stopCallListener();
    super.dispose();
  }

  Future<void> checkBan() async {
    final row = await db.from('profiles').select('banned').eq('id', db.auth.currentUser!.id).maybeSingle();
    if (row?['banned'] != true) return;
    if (mounted) showMessage(context, 'Akun kamu diblokir admin');
    await db.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: [const FeedPage(), const ExplorePage(), ReelsPage(active: tab == 2), const ContactsPage(), ProfileView(userId: db.auth.currentUser!.id)],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Beranda'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Jelajah'),
          NavigationDestination(icon: Icon(Icons.movie_outlined), selectedIcon: Icon(Icons.movie), label: 'Reels'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profil'),
        ],
      ),
    );
  }
}
