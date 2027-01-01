import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'language.dart';
import 'link/link_screen.dart';
import 'link/session.dart';
import 'onboarding/intro_screen.dart';
import 'reader/background.dart';
import 'setup/permissions_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/transfers_screen.dart';
import 'theme/coco_theme.dart';
import 'widgets/dots_spinner.dart';
import 'widgets/app_header.dart';
import 'widgets/appear.dart';
import 'widgets/floating_nav.dart';
import 'widgets/offline_banner.dart';

/// CoCo Pay: reads wallet receipts on the merchant's phone and confirms transfers automatically.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The status bar and the bottom system bar are see-through, so they take the color of the screen
  // under them (header, page background), with light icons.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  ));
  final session = Session()..restore();
  final showIntro = !await introHidden();
  runApp(CocoPayApp(session: session, showIntro: showIntro));
}

class CocoPayApp extends StatefulWidget {
  const CocoPayApp({super.key, required this.session, required this.showIntro});
  final Session session;

  /// The intro opens first unless the merchant chose "don't show again".
  final bool showIntro;

  @override
  State<CocoPayApp> createState() => _CocoPayAppState();
}

class _CocoPayAppState extends State<CocoPayApp> with WidgetsBindingObserver {
  late bool _intro = widget.showIntro;
  final _nav = GlobalKey<NavigatorState>();
  bool _linking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(_openLink);
  }

  @override
  void dispose() {
    widget.session.removeListener(_openLink);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _openLink();
    widget.session.check();
  }

  /// The dashboard's «ربط هذا الهاتف» button opened the app with a linking code (MainActivity.kt).
  Future<void> _openLink() async {
    if (_linking || widget.session.restoring) return;
    _linking = true;
    try {
      final code = PairCode.parse(await const MethodChannel('coco/device').invokeMethod<String>('takeLink') ?? '');
      if (code == null || !mounted) return;
      setState(() => _intro = false);
      await WidgetsBinding.instance.endOfFrame;
      final context = _nav.currentContext;
      if (context != null && context.mounted) await confirmLink(context, widget.session, code);
    } on MissingPluginException {
      // not Android
    } finally {
      _linking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return MaterialApp(
      title: 'CoCo Pay',
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      theme: cocoTheme(),
      builder: (_, child) => DecoratedBox(decoration: cocoGlow, child: child),
      locale: arabic ? const Locale('ar', 'EG') : const Locale('en'),
      supportedLocales: const [Locale('ar', 'EG'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: ListenableBuilder(
        listenable: session,
        builder: (_, __) {
          final Widget screen;
          final String key;
          if (_intro) {
            (screen, key) = (IntroScreen(onDone: () => setState(() => _intro = false)), 'intro');
          } else if (session.restoring) {
            (screen, key) = (const Scaffold(body: Center(child: DotsSpinner(size: 34, color: CocoColors.brand))), 'wait');
          } else if (session.link != null) {
            (screen, key) = (AppShell(session: session), 'app ${session.link!.key}'); // another store opens afresh
          } else {
            (screen, key) = (LinkScreen(session: session), 'link');
          }
          return SmoothSwitcher(switchKey: key, child: screen);
        },
      ),
    );
  }
}

/// The linked app: three tabs under the floating bottom bar.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.session});
  final Session session;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _tab = 0;
  bool _searching = false;
  // Tabs stay alive (no reload, no spinner on return) and the chosen one fades in once, quickly
  // (owner, 2026-12-04: switching blinked two or three times: out, in, then its data loading).
  late final _fade = cocoController(this, CocoMotion.fast)..value = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = widget.session;
    s.perms.refresh();
    // Right after linking the permissions page opens once (owner, 2026-11-26).
    if (s.justLinked) {
      s.justLinked = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openPermissionsScreen(context, s.perms);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fade.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.session.perms.refresh();
  }

  static List<NavItem> get _items => [
    NavItem(LucideIcons.house, tr('الرئيسية', 'Home')),
    NavItem(LucideIcons.arrowLeftRight, tr('التحويلات', 'Transfers')),
    NavItem(LucideIcons.settings, tr('الإعدادات', 'Settings')),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = [HomeScreen(session: widget.session), TransfersScreen(searching: _searching), SettingsScreen(session: widget.session)];
    return Scaffold(
      extendBody: true,
      // The header reaches under the status bar; it keeps its own top padding.
      body: Column(children: [
          AppHeader(
            onSearch: () => setState(() {
              _searching = _tab != 1 || !_searching;
              _tab = 1;
            }),
          ),
          const OfflineBanner(),
          Expanded(child: FadeTransition(opacity: CurvedAnimation(parent: _fade, curve: CocoMotion.curve), child: IndexedStack(index: _tab, children: pages))),
      ]),
      bottomNavigationBar: FloatingNav(items: _items, index: _tab, onTap: (i) {
        if (i == _tab) return;
        setState(() {
          _tab = i;
          _searching = false;
        });
        _fade.forward(from: 0);
      }),
    );
  }
}

/// The background reader's entry point, run by CocoService.kt in its own engine.
@pragma('vm:entry-point')
void backgroundMain() => runBackgroundReader();
