// Talks to the PHP backend: index.php?page=api&action=...
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show SystemChrome, SystemUiOverlayStyle;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'demo/demo_db.dart' show DemoDb;
import 'demo/demo_server.dart';
import 'i18n.dart';
import 'server.dart';

typedef Json = Map<String, dynamic>;

/// MySQL sends some numbers as text ("135.00"), so every number goes through here.
num n(dynamic value) => value is num ? value : num.tryParse('${value ?? ''}') ?? 0;
bool yes(dynamic value) => value == true || n(value) != 0;
List<Json> rows(dynamic value) => value is List ? value.map((row) => Map<String, dynamic>.from(row as Map)).toList() : <Json>[];

class ApiException implements Exception {
  ApiException(this.message, this.status, [this.data = const {}]);
  final String message;
  final int status;
  final Json data;
  @override
  String toString() => message;
}

/// The one shared app state: server address, who is signed in, items in the cart.
class AppState extends ChangeNotifier {
  late SharedPreferences _prefs;
  String server = '';
  String token = '';

  /// 'en' or 'ar'. The whole app follows it, also the direction of the layout.
  String lang = 'en';

  /// Dark colours. Follows the phone's setting until the moon button is used once.
  bool dark = false;

  /// True until start() has finished looking for the server. The app shows a splash meanwhile.
  bool starting = true;
  Json? me;
  int cartCount = 0;

  /// Tab to open after the next sign-in (so checkout can send you back to the cart).
  int startTab = 0;

  /// Switches the bottom tab from any screen. The tab bar sets this.
  void Function(int tab) openTab = (_) {};

  /// Text to send to the chatbot when its tab opens.
  String question = '';

  /// A meal to open as soon as the screens are ready: from a shared link, or after signing in.
  int? pendingMeal;

  /// Opens a meal's page above the current tab. The tab bar sets this.
  void Function(int productId)? openMeal;

  /// A group order code to open once the screens are ready (from a shared link).
  String? pendingGroup;

  /// Opens a group order page above the current tab. The tab bar sets this.
  void Function(String code)? openGroup;

  void showGroup(String code) {
    final opener = openGroup;
    if (opener != null && !starting && server.isNotEmpty) {
      opener(code);
    } else {
      pendingGroup = code;
    }
  }

  /// Opens a receipt (from a "your order is ready" notification). The tab bar sets this.
  void Function(int receiptId)? openReceipt;

  /// Opens a shared meal link now, or once the server is found and the screens are ready.
  void showMeal(int productId) {
    final opener = openMeal;
    if (opener != null && !starting && server.isNotEmpty) {
      opener(productId);
    } else {
      pendingMeal = productId;
    }
  }

  /// Screens reload their data when this number changes.
  final ValueNotifier<int> refresh = ValueNotifier<int>(0);

  String get role => '${me?['role'] ?? 'guest'}';
  String get firstName => '${me?['name'] ?? ''}'.split(' ').first;

  Future<void> start() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      server = _prefs.getString('server') ?? '';
      token = _prefs.getString('token') ?? '';
      lang = _prefs.getString('lang') == 'ar' ? 'ar' : 'en';
      final theme = _prefs.getString('theme');
      dark = theme == null
          ? WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark
          : theme == 'dark';
      _systemBars();
      if (kDemo) {
        server = 'demo'; // the demo build answers inside the app (lib/demo), with no server to find
      } else if (!await findServer()) {
        server = ''; // show the Connect screen with its Try again button
        return;
      }
      await get('cart'); // finds out who is signed in
    } catch (error) {
      // The first screen shows the problem and a Try again button.
      debugPrint('Start-up problem: $error');
    } finally {
      starting = false;
      notifyListeners();
    }
  }

  void reloadScreens() => refresh.value++;

  /// Demo build: throws away the friends' changes and starts again from the sample data.
  Future<void> resetDemo() async {
    await DemoDb.forget(_prefs);
    DemoServer.forgetShared();
    token = '';
    await get('cart');
    reloadScreens();
  }

  Future<void> setLanguage(String code) async {
    if (code == lang) return;
    lang = code;
    notifyListeners();
    try {
      await _prefs.setString('lang', code);
    } catch (_) {
      // Not saved yet (the phone's storage was not ready); it still applies until the app closes.
    }
  }

  Future<void> setDark(bool value) async {
    if (value == dark) return;
    dark = value;
    _systemBars();
    notifyListeners();
    try {
      await _prefs.setString('theme', value ? 'dark' : 'light');
    } catch (_) {
      // Not saved yet; it still applies until the app closes.
    }
  }

  /// Light status-bar icons on dark colours, dark icons on light ones.
  void _systemBars() => SystemChrome.setSystemUIOverlayStyle(dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark);

  // ------------------------------------------------------------- server address

  /// Asks every likely address at the same time and keeps the first one that answers.
  Future<bool> findServer() async {
    final places = <String>{
      if (server.isNotEmpty) server,
      if (kIsWeb) cleanAddress(Uri.base.origin), // the computer this web app was opened from (an iPhone's Safari)
      cleanAddress('localhost'), // Chrome on the same computer
      if (!kIsWeb) cleanAddress('10.0.2.2'), // the computer, seen from the Android emulator
      if (!kIsWeb) ...computerAddresses.map(cleanAddress), // the computer, seen from a real phone
    };
    final found = Completer<String>();
    var waiting = places.length;
    for (final place in places) {
      _answers(place).then((works) {
        waiting--;
        if (found.isCompleted) return;
        if (works) {
          found.complete(place);
        } else if (waiting == 0) {
          found.complete('');
        }
      });
    }
    final address = await found.future;
    if (address.isEmpty) return false;
    if (address != server) {
      server = address;
      await _prefs.setString('server', server);
      notifyListeners();
    }
    return true;
  }

  static Future<bool> _answers(String address) async {
    try {
      final response = await http.get(Uri.parse('$address/index.php?page=api&action=home')).timeout(const Duration(seconds: 5));
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      return data is Map && data['ok'] == true && data['trucks'] is List;
    } catch (_) {
      return false;
    }
  }

  static String cleanAddress(String text) {
    var address = text.trim().replaceFirst(RegExp(r'/index\.php.*$'), '').replaceFirst(RegExp(r'/+$'), '');
    if (!address.startsWith(RegExp(r'https?://'))) address = 'http://$address';
    final uri = Uri.tryParse(address);
    if (uri != null && uri.path.isEmpty) address = '$address/msa-pickup';
    return address;
  }

  Future<void> connect(String text) async {
    final oldServer = server, oldToken = token;
    final address = cleanAddress(text);
    if (address != server) token = '';
    server = address;
    try {
      await get('home');
    } on ApiException {
      server = oldServer;
      token = oldToken;
      rethrow;
    }
    await _prefs.setString('server', server);
    await _prefs.setString('token', token);
    notifyListeners();
  }

  // ------------------------------------------------------------- requests

  Uri _url(String action, [Map<String, String> query = const {}]) =>
      Uri.parse('$server/index.php').replace(queryParameters: {'page': 'api', 'action': action, ...query});

  Map<String, String> get _headers => token.isEmpty ? {} : {'X-Auth-Token': token};

  Future<Json> get(String action, [Map<String, String> query = const {}]) => _call(
      action, () => kDemo ? _demo('GET', action, query: query) : http.get(_url(action, query), headers: _headers));

  Future<Json> post(String action, [Map<String, String> body = const {}]) => _call(
      action, () => kDemo ? _demo('POST', action, body: body) : http.post(_url(action), headers: _headers, body: body));

  Future<Json> upload(String action, Map<String, String> body, String field, Uint8List bytes) => _call(action, () async {
        if (kDemo) return _demo('POST', action, body: body, file: bytes);
        final request = http.MultipartRequest('POST', _url(action))
          ..headers.addAll(_headers)
          ..fields.addAll(body)
          ..files.add(http.MultipartFile.fromBytes(field, bytes, filename: 'screenshot'));
        return http.Response.fromStream(await request.send());
      });

  Future<Uint8List> image(String action, Map<String, String> query) async {
    final response =
        await _send(() => kDemo ? _demo('GET', action, query: query) : http.get(_url(action, query), headers: _headers));
    if (response.statusCode != 200) {
      throw ApiException(t('The screenshot could not be loaded.'), response.statusCode);
    }
    return response.bodyBytes;
  }

  /// The demo build's server, inside the app.
  static Future<http.Response> _demo(String method, String action,
          {Map<String, String> query = const {}, Map<String, String> body = const {}, Uint8List? file}) async =>
      (await DemoServer.shared()).handle(method, action, query: query, body: body, file: file);

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 15));
    } catch (_) {
      throw ApiException(t('Cannot reach the server. Check that XAMPP is running and both devices are on the same Wi-Fi.'), 0);
    }
  }

  Future<Json> _call(String action, Future<http.Response> Function() request) async {
    final sentToken = token;
    final response = await _send(request);

    Json data;
    try {
      data = Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
    } catch (_) {
      throw ApiException(t('The server sent an unexpected reply. Check the server address.'), response.statusCode);
    }

    // Ignore tokens from replies that were already on their way when we signed in or out.
    final newToken = data['token'];
    if (newToken is String && sentToken == token && newToken != token) {
      token = newToken;
      await _prefs.setString('token', token);
    }

    if (data['ok'] != true) {
      if (response.statusCode == 401 && action != 'login') _setAccount(null, cartCount);
      throw ApiException(t('${data['error'] ?? 'Something went wrong. Try again.'}'), response.statusCode, data);
    }
    if (data.containsKey('me')) {
      final account = data['me'];
      _setAccount(account is Map ? Map<String, dynamic>.from(account) : null, n(data['cart_count']).toInt());
    }
    return data;
  }

  void _setAccount(Json? account, int count) {
    final changed = '$account' != '$me' || count != cartCount;
    me = account;
    cartCount = count;
    if (changed) notifyListeners();
  }
}

final app = AppState();
