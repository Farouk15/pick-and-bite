import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api.dart';
import 'screens/account.dart';
import 'screens/admin.dart';
import 'screens/browse.dart';
import 'screens/chat.dart';
import 'screens/home.dart';
import 'notify.dart';
import 'screens/group.dart';
import 'screens/meal.dart';
import 'screens/order.dart';
import 'screens/super_admin.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
  // Draw the first frame right away; looking for the server can take several seconds.
  runApp(const PickAndBiteApp());
  _listenForMealLinks();
  await app.start();
  unawaited(OrderAlerts.start());
}

/// A meal link or QR code (pickandbite://meal/12) opened the app, at start or while it runs.
void _listenForMealLinks() {
  try {
    AppLinks().uriLinkStream.listen((uri) {
      final id = mealIdFromLink('$uri'), group = groupCodeFromLink('$uri');
      if (id != null) app.showMeal(id);
      if (group != null) app.showGroup(group);
    }, onError: (Object error) => debugPrint('Link problem: $error'));
  } catch (error) {
    debugPrint('Links are not available here: $error'); // for example in tests
  }
}

class PickAndBiteApp extends StatefulWidget {
  const PickAndBiteApp({super.key});
  @override
  State<PickAndBiteApp> createState() => _PickAndBiteAppState();
}

class _PickAndBiteAppState extends State<PickAndBiteApp> {
  String _lang = app.lang;
  bool _dark = app.dark;

  @override
  void initState() {
    super.initState();
    app.addListener(_languageChanged);
  }

  @override
  void dispose() {
    app.removeListener(_languageChanged);
    super.dispose();
  }

  /// Screens read their texts with t() and their colours from ui.dart, so all of them draw again
  /// when the language or light/dark changes, keeping where the user is.
  void _languageChanged() {
    if (app.lang == _lang && app.dark == _dark) return;
    setState(() {
      _lang = app.lang;
      _dark = app.dark;
    });
    void redraw(Element element) {
      element.markNeedsBuild();
      element.visitChildren(redraw);
    }

    (context as Element).visitChildren(redraw);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pick & Bite',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: Locale(_lang),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        scaffoldMessengerKey: messengerKey,
        routes: {'/connect': (_) => const ConnectPage()},
        home: ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            if (app.starting) return const SplashPage();
            if (app.server.isEmpty) return const ConnectPage();
            // A new key per account starts every screen fresh after signing in or out.
            return Shell(key: ValueKey('${app.server} ${app.role} ${app.me?['name']}'));
          },
        ),
      );
}

/// [label] is English; the bar shows it translated.
typedef TabInfo = ({IconData icon, String label, Widget Function() page});

List<TabInfo> tabsFor(String role) => switch (role) {
      'truck_admin' => [
          (icon: Icons.shopping_bag_outlined, label: 'Orders', page: () => const AdminOrdersPage()),
          (icon: Icons.bar_chart_rounded, label: 'Stats', page: () => const AdminStatsPage()),
          (icon: Icons.list_rounded, label: 'Menu', page: () => const AdminMenuPage()),
          (icon: Icons.chat_bubble_outline_rounded, label: 'Reviews', page: () => const AdminReviewsPage()),
          (icon: Icons.local_offer_outlined, label: 'Offers', page: () => const AdminLoyaltyPage()),
        ],
      'super_admin' => [(icon: Icons.home_outlined, label: 'Campus', page: () => const SuperAdminPage())],
      _ => [
          (icon: Icons.home_outlined, label: 'Home', page: () => const HomePage()),
          (icon: Icons.favorite_border_rounded, label: 'For you', page: () => const ForYouPage()),
          (icon: Icons.chat_bubble_outline_rounded, label: 'Ask', page: () => const ChatPage()),
          (icon: Icons.shopping_bag_outlined, label: 'Cart', page: () => const CartPage()),
          (icon: Icons.person_outline_rounded, label: 'Me', page: () => const ProfilePage()),
        ],
    };

/// Glass tab bar at the bottom; the screens open inside, above it.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final _navigator = GlobalKey<NavigatorState>();
  final _heroes = MaterialApp.createMaterialHeroController();
  late final List<TabInfo> _tabs = tabsFor(app.role);
  late int _tab;

  @override
  void initState() {
    super.initState();
    _tab = app.startTab < _tabs.length ? app.startTab : 0;
    app.startTab = 0;
    app.openTab = _openTab;
    app.openMeal = _openMeal;
    app.openReceipt = _openReceipt;
    app.openGroup = _openGroup;
    final waiting = app.pendingMeal;
    if (waiting != null) {
      app.pendingMeal = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openMeal(waiting));
    }
    final group = app.pendingGroup;
    if (group != null) {
      app.pendingGroup = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openGroup(group));
    }
  }

  @override
  void dispose() {
    // After signing in, the new tab bar has already taken over; leave its opener in place.
    if (app.openMeal == _openMeal) app.openMeal = null;
    if (app.openReceipt == _openReceipt) app.openReceipt = null;
    if (app.openGroup == _openGroup) app.openGroup = null;
    super.dispose();
  }

  void _openReceipt(int receiptId) {
    if (!mounted || app.role != 'user') return;
    _navigator.currentState?.push<void>(MaterialPageRoute<void>(builder: (_) => ReceiptPage(receiptId)));
  }

  void _openGroup(String code) {
    if (!mounted) return;
    _navigator.currentState?.push<void>(MaterialPageRoute<void>(builder: (_) => GroupPage(code: code)));
  }

  void _openMeal(int productId) {
    if (!mounted) return;
    _navigator.currentState?.push<void>(MaterialPageRoute<void>(builder: (_) => MealPage(productId)));
  }

  Route<void> _route(int tab) => PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => _tabs[tab].page(),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      );

  void _openTab(int tab) {
    if (!mounted || tab >= _tabs.length) return;
    setState(() => _tab = tab);
    _navigator.currentState?.pushAndRemoveUntil(_route(tab), (_) => false);
  }

  void _back() {
    final navigator = _navigator.currentState;
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
    } else if (_tab != 0) {
      _openTab(0);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        extendBody: true,
        bottomNavigationBar: typing || _tabs.length < 2 ? null : _bar(context),
        // The HeroController lets a restaurant's cover fly from its card to its page.
        body: Navigator(key: _navigator, observers: [_heroes], onGenerateRoute: (_) => _route(_tab)),
      ),
    );
  }

  Widget _bar(BuildContext context) => SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Glass(
                blur: true,
                radius: 30,
                padding: const EdgeInsets.all(6),
                child: ListenableBuilder(
                  listenable: app,
                  builder: (context, _) => Row(children: [for (var i = 0; i < _tabs.length; i++) Expanded(child: _button(i))]),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _button(int index) {
    final tab = _tabs[index], active = index == _tab;
    final color = active ? cream : forest;
    return Semantics(
      selected: active,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openTab(index),
        child: Container(
          height: 56,
          decoration: BoxDecoration(color: active ? forest : null, borderRadius: BorderRadius.circular(24)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Badge(
              isLabelVisible: tab.label == 'Cart' && app.cartCount > 0,
              label: Text('${app.cartCount}'),
              backgroundColor: const Color(0xFFB5401F), // the badge stays red in both modes
              child: Icon(tab.icon, size: 22, color: color),
            ),
            Text(t(tab.label),
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(fontSize: 11.5, height: 1.5, fontWeight: FontWeight.w500, color: color)),
          ]),
        ),
      ),
    );
  }
}

/// Shown while the app looks for the server, instead of a black screen.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: cream,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            brand('assets/logo.png', width: 205, label: 'Pick & Bite'),
            const SizedBox(height: 28),
            SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: forest)),
          ]),
        ),
      );
}
