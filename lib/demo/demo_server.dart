// Demo mode: the Pick & Bite server inside the app, for a prototype that works without XAMPP or a network.
// Build with --dart-define=DEMO=true. It answers the same actions with the same JSON as
// msa-pickup/app/Controllers/ApiController.php and its models, from the tables in demo_db.dart.
// Orders move on by themselves (preparing, ready, collected), so one phone shows the whole loop.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'demo_db.dart';

part 'demo_chat.dart';

/// True in the demo build.
const kDemo = bool.fromEnvironment('DEMO');

/// The accounts to try, shown on the sign-in page of the demo.
const demoLogins = {
  'user': ('student1@msa.edu.eg', 'password123'),
  'truck_admin': ('admin_smash', 'password123'),
  'super_admin': ('superadmin', 'password123'),
};

const _defaultLoyaltyThreshold = 8;
const _defaultPrepMinutes = 12;
const _loyaltyRewardCents = 5000;
const _maxTopup = 2000;
const _maxBalance = 5000;
const _issueDays = 3;
const _issueKinds = ['missing', 'wrong', 'quality', 'late', 'other'];
const _groupMaxMembers = 10;
const _groupMaxQuantity = 20;
const _codeLetters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const _paymentMethods = ['cash', 'instapay', 'visa', 'wallet'];
const _statusOrder = ['pending', 'preparing', 'ready', 'collected', 'cancelled'];

/// How a demo order moves on by itself after it is placed.
const demoPreparingAfter = Duration(seconds: 15);
const demoReadyAfter = Duration(seconds: 45);
const demoCollectedAfter = Duration(minutes: 5);

class _Fail implements Exception {
  _Fail(this.message, [this.status = 400, this.extra = const {}]);
  final String message;
  final int status;
  final Row extra;
}

/// A reply that is sent as it is, without ok/token/me (the chatbot answers like that).
class _Raw implements Exception {
  _Raw(this.data);
  final Row data;
}

class DemoServer {
  DemoServer(this.db, {DateTime Function()? clock, Random? random, this.autoAdvance = true})
      : _clock = clock ?? DateTime.now,
        _random = random ?? Random();

  final DemoDb db;

  /// Orders move on by themselves (tests that compare with the real server turn this off).
  final bool autoAdvance;
  final DateTime Function() _clock;
  final Random _random;

  /// Instapay screenshots of this run (not saved: they can be large).
  final Map<int, Uint8List> _screenshots = {};

  static Future<DemoServer>? _shared;

  /// The one demo server of the app.
  static Future<DemoServer> shared() => _shared ??= DemoDb.open(now: DateTime.now()).then(DemoServer.new);

  static void forgetShared() => _shared = null;

  // The request being answered.
  Map<String, String> _get = const {};
  Map<String, String> _post = const {};
  Uint8List? _file;
  late DateTime _t;
  String get _now => sqlTime(_t);

  static const _routes = <String, (String, bool)>{
    'home': ('any', false), 'truck': ('any', false), 'best_sellers': ('any', false), 'for_you': ('any', false),
    'reviews': ('any', false), 'meal': ('any', false), 'chat': ('any', true), 'cart': ('any', false),
    'cart_add': ('any', true), 'cart_update': ('any', true), 'cart_note': ('any', true), 'login': ('any', true),
    'register': ('any', true), 'logout': ('any', true),
    'checkout': ('user', false), 'checkout_place': ('user', true), 'receipt': ('user', false), 'profile': ('user', false),
    'review_submit': ('user', true), 'meal_review': ('user', true), 'fav_toggle': ('user', true), 'reorder': ('user', true),
    'order_watch': ('user', false), 'leaderboard': ('any', false), 'wallet': ('user', false), 'wallet_topup': ('user', true),
    'issue_report': ('user', true), 'groups': ('user', false), 'group': ('user', false), 'group_create': ('user', true),
    'group_join': ('user', true), 'group_item': ('user', true), 'group_pay': ('user', true), 'group_unpay': ('user', true),
    'group_leave': ('user', true), 'group_cancel': ('user', true), 'group_place': ('user', true),
    'admin_dashboard': ('truck_admin', false), 'admin_order_status': ('truck_admin', true),
    'admin_toggle_open': ('truck_admin', true), 'admin_save_product': ('truck_admin', true),
    'admin_delete_product': ('truck_admin', true), 'admin_calories': ('truck_admin', true),
    'admin_save_calories': ('truck_admin', true), 'admin_loyalty': ('truck_admin', true),
    'admin_prep_time': ('truck_admin', true), 'admin_pickup': ('truck_admin', true),
    'admin_save_promo': ('truck_admin', true), 'admin_promo_active': ('truck_admin', true),
    'admin_delete_promo': ('truck_admin', true), 'admin_product_photo': ('truck_admin', true),
    'admin_remove_photo': ('truck_admin', true), 'admin_issue_answer': ('truck_admin', true),
    'admin_screenshot': ('any', false),
    'super_dashboard': ('super_admin', false), 'super_toggle_truck': ('super_admin', true),
    'super_create_truck': ('super_admin', true),
  };

  /// Answers one API call like index.php?page=api&action=… would.
  Future<http.Response> handle(String method, String action,
      {Map<String, String> query = const {}, Map<String, String> body = const {}, Uint8List? file}) async {
    _get = query;
    _post = body;
    _file = file;
    _t = _clock();
    var changed = autoAdvance && _advanceOrders();
    int status = 200;
    Row data;
    try {
      final route = _routes[action];
      if (route == null) throw _Fail('Unknown action.', 404);
      if (route.$2 && method != 'POST') throw _Fail('Method not allowed.', 405);
      if (route.$1 != 'any' && _session[route.$1] == null) throw _Fail('Please sign in to continue.', 401);
      if (action == 'admin_screenshot') return _screenshot();
      data = _dispatch(action);
      changed = changed || route.$2;
    } on _Fail catch (e) {
      status = e.status;
      data = {'ok': false, 'error': e.message, 'token': 'demo', ...e.extra};
      changed = changed || action == 'logout';
    } on _Raw catch (raw) {
      data = raw.data;
      changed = true;
    } catch (_) {
      status = 500;
      data = {'ok': false, 'error': 'Something went wrong on the server. Please try again.', 'token': 'demo'};
    }
    if (changed) await db.save();
    return http.Response.bytes(utf8.encode(jsonEncode(data)), status,
        headers: {'content-type': 'application/json; charset=utf-8'});
  }

  Row _dispatch(String action) => switch (action) {
        'home' => _home(),
        'truck' => _truckPage(),
        'best_sellers' => _ok({'items': _globalBestSellers(15), 'top_trucks': _topOrderedTrucks(3)}),
        'for_you' => _forYou(),
        'reviews' => _reviewsPage(),
        'review_submit' => _reviewSubmit(),
        'meal' => _meal(),
        'meal_review' => _mealReview(),
        'fav_toggle' => _ok({'favorite': _favToggle(_userId!, _int(_post['product_id']))}),
        'reorder' => _reorder(),
        'order_watch' => _ok({'orders': _recentStatuses(_userId!), 'issues': _answeredIssues(_userId!)}),
        'chat' => _chat(),
        'cart' => _cartReply(),
        'cart_add' => _cartAddAction(),
        'cart_note' => _cartNoteAction(),
        'cart_update' => _cartUpdateAction(),
        'login' => _login(),
        'register' => _register(),
        'logout' => _logout(),
        'checkout' => _checkoutPage(),
        'checkout_place' => _checkoutPlace(),
        'receipt' => _receiptPage(),
        'profile' => _profile(),
        'leaderboard' => _leaderboard(),
        'wallet' => _walletPage(),
        'wallet_topup' => _walletTopup(),
        'issue_report' => _issueReport(),
        'admin_issue_answer' => _adminIssueAnswer(),
        'groups' => _ok({'groups': _groupsForUser(_userId!)}),
        'group' => _groupPage(),
        'group_create' => _groupCreate(),
        'group_join' => _groupJoin(),
        'group_item' => _groupAction((g, u) => _groupSetItem(g, u, _int(_post['product_id']), _int(_post['quantity']))),
        'group_pay' => _groupAction(_groupPay),
        'group_unpay' => _groupAction(_groupUnpay),
        'group_leave' => _groupAction((g, u) => _groupRemoveMember(g, u, _post.containsKey('member_id') ? _int(_post['member_id']) : u)),
        'group_cancel' => _groupAction(_groupCancel),
        'group_place' => _groupPlace(),
        'admin_dashboard' => _adminDashboard(),
        'admin_order_status' => _adminOrderStatus(),
        'admin_pickup' => _adminPickup(),
        'admin_toggle_open' => _adminToggleOpen(),
        'admin_save_product' => _adminSaveProduct(),
        'admin_delete_product' => _adminDeleteProduct(),
        'admin_product_photo' => throw _Fail('Meal photos cannot be changed in the demo.'),
        'admin_remove_photo' => _adminRemovePhoto(),
        'admin_save_promo' => _adminSavePromo(),
        'admin_promo_active' => _adminPromoActive(),
        'admin_delete_promo' => _adminDeletePromo(),
        'admin_calories' => _adminCalories(),
        'admin_save_calories' => _adminSaveCalories(),
        'admin_loyalty' => _adminLoyalty(),
        'admin_prep_time' => _adminPrepTime(),
        'super_dashboard' => _superDashboard(),
        'super_toggle_truck' => _superToggleTruck(),
        'super_create_truck' => _superCreateTruck(),
        _ => throw _Fail('Unknown action.', 404),
      };

  // ================================================================ request helpers

  Map<String, dynamic> get _session => db.meta['session'] as Map<String, dynamic>;
  Row? get _user => _session['user'] as Row?;
  int? get _userId => _user == null ? null : intOf(_user!['user_id']);
  Row? get _truckAdmin => _session['truck_admin'] as Row?;
  int get _adminTruckId => intOf(_truckAdmin!['truck_id']);

  /// (int) $_POST['x'] in PHP: the leading whole number, else 0.
  static int _int(String? text) => int.tryParse(RegExp(r'^\s*[+-]?\d+').stringMatch(text ?? '')?.trim() ?? '') ?? 0;

  /// (float) $_POST['x'] in PHP.
  static double _float(String? text) =>
      double.tryParse(RegExp(r'^\s*[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?').stringMatch(text ?? '')?.trim() ?? '') ?? 0;

  /// !empty($_POST['x']) in PHP.
  static bool _flag(String? text) => text != null && text != '' && text != '0';

  String _text(String key, [int max = 255]) {
    final value = (_post[key] ?? '').trim();
    final chars = value.runes.toList();
    return chars.length > max ? String.fromCharCodes(chars.take(max)) : value;
  }

  static String _cut(String text, int max) {
    final chars = text.runes.toList();
    return chars.length > max ? String.fromCharCodes(chars.take(max)) : text;
  }

  Row? _me() {
    if (_user case final u?) {
      return {'role': 'user', 'name': u['full_name'], 'email': u['email'], 'university_id': u['university_id']};
    }
    if (_truckAdmin case final a?) {
      return {'role': 'truck_admin', 'name': a['full_name'], 'truck_name': a['truck_name'], 'truck_emoji': a['truck_emoji']};
    }
    if (_session['super_admin'] case final Row s) return {'role': 'super_admin', 'name': s['full_name']};
    return null;
  }

  Row _ok([Row data = const {}]) => {...data, 'ok': true, 'token': 'demo', 'me': _me(), 'cart_count': _cartCount(_userId)};

  static List<Row> _without(List<Row> rows, List<String> keys) =>
      [for (final row in rows) {...row}..removeWhere((k, _) => keys.contains(k))];

  static T? _first<T>(Iterable<T> items, bool Function(T) test) {
    for (final item in items) {
      if (test(item)) return item;
    }
    return null;
  }

  static String _maxText(Iterable<dynamic> values) =>
      values.map((v) => '$v').fold<String>('', (best, v) => v.compareTo(best) > 0 ? v : best);

  String _ago(Duration d) => sqlTime(_t.subtract(d));

  static String _firstName(dynamic fullName) => '${fullName ?? ''}'.trim().split(' ').first;

  /// "Youssef Elsayed" → "Youssef E."
  static String _shortName(dynamic fullName) {
    final parts = '${fullName ?? ''}'.trim().split(RegExp(r'\s+'));
    return parts.first + (parts.length > 1 ? ' ${String.fromCharCodes(parts.last.runes.take(1)).toUpperCase()}.' : '');
  }

  String _pickupCode() => _random.nextInt(1000000).toString().padLeft(6, '0');

  // ================================================================ tables

  List<Row> get _trucks => db.table('Truck');
  List<Row> get _products => db.table('Product');
  List<Row> get _users => db.table('User');
  List<Row> get _carts => db.table('Cart');
  List<Row> get _checkouts => db.table('Checkout');
  List<Row> get _orders => db.table('Order');
  List<Row> get _reviewRows => db.table('Review');
  List<Row> get _productReviews => db.table('ProductReview');
  List<Row> get _cards => db.table('LoyaltyCard');
  List<Row> get _promos => db.table('Promo');
  List<Row> get _favorites => db.table('Favorite');
  List<Row> get _walletRows => db.table('WalletTransaction');
  List<Row> get _issues => db.table('OrderIssue');
  List<Row> get _groupRows => db.table('GroupOrder');
  List<Row> get _members => db.table('GroupMember');
  List<Row> get _groupItems => db.table('GroupItem');

  Row? _truckRow(int id) => _first(_trucks, (t) => t['truck_id'] == id);
  Row? _productRow(int id) => _first(_products, (p) => p['product_id'] == id);
  Row? _userRow(int id) => _first(_users, (u) => u['user_id'] == id);
  Row? _checkoutRow(int id) => _first(_checkouts, (c) => c['receipt_id'] == id);
  Iterable<Row> _ordersOf(int receiptId) => _orders.where((o) => o['receipt_id'] == receiptId);
  bool _hasCancelled(int receiptId) => _ordersOf(receiptId).any((o) => o['status'] == 'cancelled');

  // ================================================================ Truck model

  String? _truckRating(int truckId, {String? none = '0.0'}) =>
      avg1(_reviewRows.where((r) => r['truck_id'] == truckId).map((r) => r['rating']), none: none);

  int _queueOrders(int truckId) => _orders
      .where((o) => o['truck_id'] == truckId && (o['status'] == 'pending' || o['status'] == 'preparing'))
      .map((o) => o['receipt_id'])
      .toSet()
      .length;

  Row _withRating(Row truck) {
    final id = intOf(truck['truck_id']);
    return {
      ...truck,
      'avg_rating': _truckRating(id),
      'review_count': _reviewRows.where((r) => r['truck_id'] == id).length,
      'queue_orders': _queueOrders(id),
    };
  }

  List<Row> _trucksWithRatings() {
    final rows = [
      for (final truck in _trucks)
        () {
          final id = intOf(truck['truck_id']);
          final dishes = _products.where((p) => p['truck_id'] == id && p['is_available'] == 1).toList();
          stableSort<Row>(dishes, (a, b) => textOrder(a['name'], b['name']));
          return {
            ..._withRating(truck),
            'item_count': dishes.length,
            'dishes': dishes.isEmpty ? null : dishes.map((p) => p['name']).join('|'),
          };
        }(),
    ];
    stableSort<Row>(rows, (a, b) {
      final open = intOf(b['is_open']).compareTo(intOf(a['is_open']));
      if (open != 0) return open;
      final rating = numOf(b['avg_rating']).compareTo(numOf(a['avg_rating']));
      return rating != 0 ? rating : textOrder(a['name'], b['name']);
    });
    return rows;
  }

  List<String> _cuisines() {
    final list = _trucks.map((t) => '${t['cuisine']}').toSet().toList();
    stableSort<String>(list, textOrder);
    return list;
  }

  Row? _truckWithRating(int truckId) {
    final truck = _truckRow(truckId);
    return truck == null ? null : _withRating(truck);
  }

  List<Row> _topOrderedTrucks(int limit) {
    final rows = <Row>[];
    for (final truck in _trucks) {
      final id = intOf(truck['truck_id']);
      final orders = _orders.where((o) => o['truck_id'] == id && o['status'] != 'cancelled').toList();
      if (orders.isEmpty) continue;
      rows.add({
        'truck_id': id, 'name': truck['name'], 'cuisine': truck['cuisine'], 'emoji': truck['emoji'],
        'location': truck['location'], 'is_open': truck['is_open'],
        'total_orders': orders.map((o) => o['receipt_id']).toSet().length,
        'total_items_sold': '${orders.fold<int>(0, (s, o) => s + intOf(o['quantity']))}',
        'avg_rating': _truckRating(id),
      });
    }
    stableSort<Row>(rows, (a, b) {
      final c = intOf(b['total_orders']).compareTo(intOf(a['total_orders']));
      return c != 0 ? c : intOf(b['total_items_sold']).compareTo(intOf(a['total_items_sold']));
    });
    return rows.take(limit).toList();
  }

  void _toggleOpen(int truckId, int isOpen) => _truckRow(truckId)?['is_open'] = isOpen != 0 ? 1 : 0;

  static int _clampPrep(int minutes) => max(1, min(120, minutes));

  // ================================================================ Product model

  String? _mealRating(int productId) =>
      avg1(_productReviews.where((r) => r['product_id'] == productId).map((r) => r['rating']));

  List<Row> _byTruck(int truckId, {bool onlyAvailable = false}) {
    final rows = [
      for (final p in _products)
        if (p['truck_id'] == truckId && (!onlyAvailable || p['is_available'] == 1))
          {
            ...p,
            'total_sold':
                '${_orders.where((o) => o['product_id'] == p['product_id'] && o['status'] != 'cancelled').fold<int>(0, (s, o) => s + intOf(o['quantity']))}',
            'avg_rating': _mealRating(intOf(p['product_id'])),
            'review_count': _productReviews.where((r) => r['product_id'] == p['product_id']).length,
          },
    ];
    stableSort<Row>(rows, (a, b) {
      final c = textOrder(a['category'], b['category']);
      return c != 0 ? c : textOrder(a['name'], b['name']);
    });
    return rows;
  }

  Row? _findProduct(int productId) {
    final p = _productRow(productId);
    final truck = p == null ? null : _truckRow(intOf(p['truck_id']));
    if (p == null || truck == null) return null;
    return {...p, 'truck_name': truck['name'], 'truck_emoji': truck['emoji'], 'truck_is_open': truck['is_open']};
  }

  List<Row> _globalBestSellers(int limit) {
    final rows = <Row>[];
    for (final p in _products) {
      if (p['is_available'] != 1) continue;
      final truck = _truckRow(intOf(p['truck_id']));
      if (truck == null) continue;
      final sold = _orders.where((o) => o['product_id'] == p['product_id'] && o['status'] != 'cancelled');
      final qty = sold.fold<int>(0, (s, o) => s + intOf(o['quantity']));
      if (qty <= 0) continue;
      rows.add({
        'product_id': p['product_id'], 'truck_id': p['truck_id'], 'name': p['name'], 'description': p['description'],
        'price': p['price'], 'calories': p['calories'], 'category': p['category'], 'is_available': p['is_available'],
        'truck_name': truck['name'], 'truck_emoji': truck['emoji'], 'cuisine': truck['cuisine'], 'is_open': truck['is_open'],
        'total_qty': '$qty',
        'total_revenue': money(sold.fold<int>(0, (s, o) => s + intOf(o['quantity']) * cents(o['unit_price']))),
        'truck_rating': _truckRating(intOf(truck['truck_id'])),
      });
    }
    stableSort<Row>(rows, (a, b) {
      final c = intOf(b['total_qty']).compareTo(intOf(a['total_qty']));
      return c != 0 ? c : cents(b['total_revenue']).compareTo(cents(a['total_revenue']));
    });
    return rows.take(limit).toList();
  }

  List<int> _bestSellerIds(int truckId, int limit) {
    final qty = <int, int>{};
    for (final o in _orders) {
      if (o['truck_id'] == truckId && o['status'] != 'cancelled') {
        qty[intOf(o['product_id'])] = (qty[intOf(o['product_id'])] ?? 0) + intOf(o['quantity']);
      }
    }
    final ids = (qty.keys.where((id) => qty[id]! > 0).toList()..sort());
    stableSort<int>(ids, (a, b) => qty[b]!.compareTo(qty[a]!));
    return ids.take(limit).toList();
  }

  List<Row> _lowestCalorieItems(int limit) {
    final rows = <Row>[];
    for (final p in _products) {
      final truck = _truckRow(intOf(p['truck_id']));
      if (p['calories'] == null || p['is_available'] != 1 || truck == null) continue;
      rows.add({
        'product_id': p['product_id'], 'truck_id': p['truck_id'], 'name': p['name'], 'price': p['price'],
        'calories': p['calories'], 'category': p['category'], 'is_available': p['is_available'],
        'truck_name': truck['name'], 'truck_emoji': truck['emoji'], 'is_open': truck['is_open'],
        'truck_rating': _truckRating(intOf(truck['truck_id'])),
      });
    }
    stableSort<Row>(rows, (a, b) {
      final c = intOf(a['calories']).compareTo(intOf(b['calories']));
      return c != 0 ? c : cents(a['price']).compareTo(cents(b['price']));
    });
    return rows.take(limit).toList();
  }

  // ================================================================ Cart model

  Map<String, dynamic> get _guestCart => db.meta['guest_cart'] as Map<String, dynamic>;
  Map<String, dynamic> get _guestNotes => db.meta['guest_notes'] as Map<String, dynamic>;

  List<Row> _cartItems(int? userId) {
    Row line(Row p, Row truck) => {
          'truck_id': p['truck_id'], 'name': p['name'], 'price': p['price'], 'cost_price': p['cost_price'],
          'calories': p['calories'], 'is_available': p['is_available'], 'image': p['image'],
          'truck_name': truck['name'], 'truck_emoji': truck['emoji'], 'truck_is_open': truck['is_open'],
        };
    if (userId != null) {
      final rows = <Row>[];
      final mine = _carts.where((c) => c['user_id'] == userId).toList();
      stableSort<Row>(mine, (a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'));
      for (final c in mine) {
        final p = _productRow(intOf(c['product_id']));
        final truck = p == null ? null : _truckRow(intOf(p['truck_id']));
        if (p == null || truck == null) continue;
        rows.add({'product_id': c['product_id'], 'quantity': c['quantity'], 'note': c['note'], ...line(p, truck)});
      }
      return rows;
    }
    if (_guestCart.isEmpty) return [];
    final ids = _guestCart.keys.map(int.parse).toList()..sort();
    return [
      for (final id in ids)
        if (_productRow(id) case final p?)
          if (_truckRow(intOf(p['truck_id'])) case final truck?)
            {'product_id': id, ...line(p, truck), 'quantity': intOf(_guestCart['$id']), 'note': '${_guestNotes['$id'] ?? ''}'},
    ];
  }

  int _cartCount(int? userId) => _cartItems(userId).fold<int>(0, (s, i) => s + intOf(i['quantity']));

  Row _cartAdd(int? userId, int productId, int quantity, bool replaceOtherTruck) {
    quantity = max(1, min(20, quantity));
    final product = _findProduct(productId);
    if (product == null || intOf(product['is_available']) == 0) return {'ok': false, 'message': 'This item is currently unavailable.'};
    if (intOf(product['truck_is_open']) == 0) return {'ok': false, 'message': 'This food truck is currently closed.'};
    final current = _cartItems(userId);
    if (current.isNotEmpty && intOf(current.first['truck_id']) != intOf(product['truck_id'])) {
      if (!replaceOtherTruck) {
        return {
          'ok': false,
          'conflict': true,
          'message': 'Your cart already has items from ${current.first['truck_name']}. Clear cart to order from ${product['truck_name']}?',
        };
      }
      _cartClear(userId);
    }
    if (userId != null) {
      final existing = _first(_carts, (c) => c['user_id'] == userId && c['product_id'] == productId);
      if (existing != null) {
        existing['quantity'] = min(20, intOf(existing['quantity']) + quantity);
      } else {
        db.insert('Cart', 'cart_id',
            {'user_id': userId, 'product_id': productId, 'quantity': quantity, 'note': '', 'created_at': _now});
      }
    } else {
      _guestCart['$productId'] = min(20, intOf(_guestCart['$productId']) + quantity);
    }
    return {'ok': true, 'message': '${product['name']} added to your cart.'};
  }

  void _cartUpdate(int? userId, int productId, int quantity) {
    if (quantity <= 0) return _cartRemove(userId, productId);
    quantity = min(20, quantity);
    if (userId != null) {
      _first(_carts, (c) => c['user_id'] == userId && c['product_id'] == productId)?['quantity'] = quantity;
    } else if (_guestCart.containsKey('$productId')) {
      _guestCart['$productId'] = quantity;
    }
  }

  void _cartSetNote(int? userId, int productId, String note) {
    note = _cut(note.trim(), 200);
    if (userId != null) {
      _first(_carts, (c) => c['user_id'] == userId && c['product_id'] == productId)?['note'] = note;
    } else if (_guestCart.containsKey('$productId')) {
      _guestNotes['$productId'] = note;
    }
  }

  void _cartRemove(int? userId, int productId) {
    if (userId != null) {
      _carts.removeWhere((c) => c['user_id'] == userId && c['product_id'] == productId);
    } else {
      _guestCart.remove('$productId');
      _guestNotes.remove('$productId');
    }
  }

  void _cartClear(int? userId) {
    if (userId != null) {
      _carts.removeWhere((c) => c['user_id'] == userId);
    } else {
      _guestCart.clear();
      _guestNotes.clear();
    }
  }

  void _mergeGuestCart(int userId) {
    if (_guestCart.isEmpty) return;
    for (final entry in Map<String, dynamic>.from(_guestCart).entries) {
      final pid = int.parse(entry.key);
      _cartAdd(userId, pid, intOf(entry.value), true);
      final note = '${_guestNotes[entry.key] ?? ''}';
      if (note.isNotEmpty) _cartSetNote(userId, pid, note);
    }
    _guestCart.clear();
    _guestNotes.clear();
  }

  // ================================================================ browsing

  Row _home() {
    final userId = _userId;
    Row? active;
    var cards = <Row>[];
    if (userId != null) {
      for (final order in _receiptsByUser(userId)) {
        if (['pending', 'preparing', 'ready'].contains(order['order_status'])) {
          active = _without([order], ['payment_screenshot']).first;
          break;
        }
      }
      cards = _userCards(userId);
    }
    final lightest = _lowestCalorieItems(1);
    return _ok({
      'trucks': _trucksWithRatings(),
      'cuisines': _cuisines(),
      'top_trucks': _topOrderedTrucks(3),
      'best_sellers': _globalBestSellers(6),
      'lightest': lightest.isEmpty ? null : lightest.first,
      'active_order': active,
      'loyalty': cards,
    });
  }

  Row _truckPage() {
    final truckId = _int(_get['truck_id']);
    final truck = _truckWithRating(truckId);
    if (truck == null) throw _Fail('Food truck not found.', 404);
    final userId = _userId;
    return _ok({
      'truck': truck,
      'products': _without(_byTruck(truckId), ['cost_price']),
      'best_seller_ids': _bestSellerIds(truckId, 2),
      'loyalty': userId != null ? _card(userId, truckId) : null,
      'happy_hours': _runningHappyHours(truckId),
    });
  }

  Row _forYou() {
    final userId = _userId;
    if (userId == null) {
      return _ok({'favorite_trucks': [], 'reorders': [], 'loyalty_progress': [], 'discover': _globalBestSellers(6)});
    }
    return _ok({..._recommendations(userId), 'favorites': _favoritesOf(userId)});
  }

  Row _reviewsPage() {
    final truckId = _int(_get['truck_id']);
    final truck = _truckWithRating(truckId);
    if (truck == null) throw _Fail('Food truck not found.', 404);
    final userId = _userId;
    return _ok({
      'truck': truck,
      'summary': _reviewSummary(truckId),
      'reviews': _without(_truckReviews(truckId), ['university_id', 'user_id']),
      'eligible': userId != null ? _eligibleReceipts(userId, truckId) : [],
    });
  }

  Row _reviewSubmit() {
    final result = _submitReview(_userId!, _int(_post['receipt_id']), _int(_post['rating']), _text('comment', 500));
    if (result['ok'] != true) throw _Fail('${result['message']}');
    return _ok(result);
  }

  Row _meal() {
    final productId = _int(_get['product_id']);
    final product = _findProduct(productId);
    final truck = product == null ? null : _truckWithRating(intOf(product['truck_id']));
    if (product == null || truck == null) throw _Fail('That meal is no longer on the menu.', 404);
    product.remove('cost_price');
    final userId = _userId;
    return _ok({
      'product': product,
      'truck': truck,
      'best': _bestSellerIds(intOf(truck['truck_id']), 2).contains(productId),
      'summary': _mealSummary(productId),
      'reviews': _without(_mealReviews(productId), ['user_id']),
      'can_review': userId != null && _hasCollected(userId, productId),
      'my_review': userId != null ? _myMealReview(userId, productId) : null,
      'favorite': userId != null && _isFavorite(userId, productId),
      'share_url': 'pickandbite://meal/$productId', // the demo has no website; the app opens this link itself
    });
  }

  Row _mealReview() {
    final result = _saveMealReview(_userId!, _int(_post['product_id']), _int(_post['rating']), _text('comment', 500));
    if (result['ok'] != true) throw _Fail('${result['message']}');
    return _ok(result);
  }

  Row _reorder() {
    final userId = _userId!;
    final items = _itemsForReorder(_int(_post['receipt_id']), userId);
    if (items.isEmpty) throw _Fail('Receipt not found.', 404);
    final current = _cartItems(userId);
    final truckId = intOf(items.first['truck_id']);
    if (current.isNotEmpty && intOf(current.first['truck_id']) != truckId) {
      if (!_flag(_post['replace_cart'])) {
        final truck = _truckWithRating(truckId);
        throw _Fail('Your cart already has items from ${current.first['truck_name']}. Clear cart to order from ${truck?['name'] ?? ''}?',
            409, {'conflict': true});
      }
      _cartClear(userId);
    }
    var added = 0;
    final skipped = <dynamic>[];
    var problem = '';
    for (final item in items) {
      final result = _cartAdd(userId, intOf(item['product_id']), intOf(item['quantity']), true);
      if (result['ok'] == true) {
        added++;
        if ('${item['note']}' != '') _cartSetNote(userId, intOf(item['product_id']), '${item['note']}');
      } else {
        skipped.add(item['name']);
        problem = '${result['message']}';
      }
    }
    if (added == 0) throw _Fail(problem.isNotEmpty ? problem : 'This item is currently unavailable.', 409);
    return _ok({'added': added, 'skipped': skipped});
  }

  // ================================================================ cart

  Row _cartReply() {
    final items = _cartItems(_userId);
    final subtotal = items.fold<int>(0, (s, i) => s + cents(i['price']) * intOf(i['quantity']));
    return _ok({'items': _without(items, ['cost_price']), 'subtotal': subtotal / 100});
  }

  Row _cartAddAction() {
    final result = _cartAdd(_userId, _int(_post['product_id']), _post.containsKey('product_id') ? _int(_post['quantity'] ?? '1') : 1,
        _flag(_post['replace_cart']));
    if (result['ok'] != true) throw _Fail('${result['message']}', 409, {'conflict': result['conflict'] == true});
    return _ok({'message': result['message']});
  }

  Row _cartNoteAction() {
    _cartSetNote(_userId, _int(_post['product_id']), _text('note', 200));
    return _cartReply();
  }

  Row _cartUpdateAction() {
    _cartUpdate(_userId, _int(_post['product_id']), _int(_post['quantity']));
    return _cartReply();
  }

  // ================================================================ account

  Row _login() {
    final role = _text('role', 20);
    final login = _text('identifier', 150).toLowerCase();
    final password = _post['password'] ?? '';
    Row? account;
    switch (role) {
      case 'user':
        account = _first(_users, (u) => '${u['email']}'.toLowerCase() == login);
      case 'truck_admin':
        final admin = _first(db.table('TruckAdmin'),
            (a) => '${a['username']}'.toLowerCase() == login || '${a['email']}'.toLowerCase() == login);
        final truck = admin == null ? null : _truckRow(intOf(admin['truck_id']));
        if (admin != null && truck != null) {
          account = {
            ...admin, 'truck_name': truck['name'], 'truck_emoji': truck['emoji'], 'is_open': truck['is_open'],
            'loyalty_threshold': truck['loyalty_threshold'],
          };
        }
      case 'super_admin':
        account = _first(db.table('SuperAdmin'),
            (s) => '${s['username']}'.toLowerCase() == login || '${s['email']}'.toLowerCase() == login);
      default:
        throw _Fail('Choose an account type.');
    }
    if (account == null || account['demo_password'] == null || account['demo_password'] != password) {
      throw _Fail('That login and password do not match.', 401);
    }
    final signedIn = {...account}..remove('demo_password');
    _session
      ..remove('user')
      ..remove('truck_admin')
      ..remove('super_admin');
    _session[role] = signedIn;
    if (role == 'user') _mergeGuestCart(intOf(signedIn['user_id']));
    return _ok();
  }

  Row _register() {
    final data = {
      'full_name': _text('full_name', 120),
      'university_id': _text('university_id', 30),
      'email': _text('email', 150),
      'phone': _text('phone', 30),
    };
    final password = _post['password'] ?? '';
    if (data['full_name'] == '' || data['university_id'] == '' || data['phone'] == '') {
      throw _Fail('Fill in your name, university ID and phone number.');
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(data['email']!)) throw _Fail('Enter a valid email address.');
    if (utf8.encode(password).length < 6) throw _Fail('Use a password with at least 6 characters.');
    final email = data['email']!.toLowerCase(), uni = data['university_id']!.toLowerCase();
    if (_users.any((u) => '${u['email']}'.toLowerCase() == email || '${u['university_id']}'.toLowerCase() == uni)) {
      throw _Fail('An account with this email or university ID already exists.', 409);
    }
    final id = db.insert('User', 'user_id', {
      ...data, 'created_at': _now, 'wallet_balance': money(0), 'demo_password': password,
    });
    _session
      ..remove('truck_admin')
      ..remove('super_admin');
    final user = _userRow(id)!;
    _session['user'] = {
      for (final key in ['user_id', 'full_name', 'university_id', 'email', 'phone', 'created_at']) key: user[key],
    };
    _mergeGuestCart(id);
    return _ok();
  }

  Row _logout() {
    _session.clear();
    _guestCart.clear();
    _guestNotes.clear();
    return _ok();
  }

  // ================================================================ checkout

  Row _checkoutPage() {
    final userId = _userId!;
    final items = _cartItems(userId);
    if (items.isEmpty) throw _Fail('Your cart is empty.', 409);
    final truckId = intOf(items.first['truck_id']);
    var subtotal = 0;
    final prices = <int>[];
    for (final item in items) {
      prices.add(cents(item['price']));
      subtotal += cents(item['price']) * intOf(item['quantity']);
    }
    final card = _card(userId, truckId);
    final rewardReady = card != null && intOf(card['stamps']) >= intOf(card['loyalty_threshold']);
    final deal = _bestPromo(truckId, _get['promo'] ?? '');
    final promo = deal.$1;
    return _ok({
      'promo': promo == null
          ? null
          : {'code': promo['code'], 'percent': intOf(promo['percent']), 'discount': roundDiv(subtotal * intOf(promo['percent']), 100) / 100},
      'promo_error': deal.$2,
      'wallet_balance': _balance(userId) / 100,
      'truck': _truckWithRating(truckId),
      'items': _without(items, ['cost_price']),
      'subtotal': subtotal / 100,
      'reward': rewardReady ? min(subtotal, max(prices.reduce(min), _loyaltyRewardCents)) / 100 : 0,
    });
  }

  Row _checkoutPlace() {
    final userId = _userId!;
    final items = _cartItems(userId);
    if (items.isEmpty) throw _Fail('Your cart is empty.', 409);
    final truckId = intOf(items.first['truck_id']);
    final truck = _truckWithRating(truckId);
    if (truck == null || intOf(truck['is_open']) == 0) throw _Fail('This truck just closed and cannot take orders.', 409);
    for (final item in items) {
      if (intOf(item['is_available']) == 0) throw _Fail('${item['name']} just sold out. Remove it from your cart to continue.', 409);
    }
    final pickupTime = _text('pickup_time', 60);
    final payment = _text('payment_method', 20);
    if (pickupTime.isEmpty) throw _Fail('Choose a pickup time.');
    if (!_paymentMethods.contains(payment)) throw _Fail('Choose a payment method.');
    if (payment == 'instapay' && (_file == null || _file!.isEmpty)) throw _Fail('Upload your Instapay screenshot.');
    final deal = _bestPromo(truckId, _text('promo_code', 30));
    if (deal.$2 != null) throw _Fail(deal.$2!);
    final result = _createReceipt(userId, truckId, items, pickupTime, payment, _flag(_post['redeem_loyalty']), deal.$1);
    if (result['ok'] != true) throw _Fail('${result['message']}', intOf(result['status'] ?? 500));
    final receiptId = intOf(result['receipt_id']);
    if (payment == 'instapay') _screenshots[receiptId] = _file!;
    _startTimer(receiptId);
    return _ok({'receipt_id': receiptId});
  }

  Row _createReceipt(int userId, int truckId, List<Row> items, String pickupTime, String payment, bool redeem, Row? promo) {
    var subtotal = 0;
    int? cheapest;
    for (final item in items) {
      final price = cents(item['price']);
      subtotal += price * intOf(item['quantity']);
      if (cheapest == null || price < cheapest) cheapest = price;
    }
    var discount = 0;
    var rewardRedeemed = 0;
    final card = redeem ? _card(userId, truckId) : null;
    final threshold = intOf(card?['loyalty_threshold'] ?? _defaultLoyaltyThreshold);
    final canRedeem = card != null && intOf(card['stamps']) >= threshold;
    if (canRedeem) discount = min(subtotal, max(cheapest ?? 0, _loyaltyRewardCents));
    var promoDiscount = promo != null ? roundDiv(subtotal * intOf(promo['percent']), 100) : 0;
    promoDiscount = min(promoDiscount, max(0, subtotal - discount));
    final total = max(0, subtotal - discount - promoDiscount);

    if (payment == 'wallet') {
      final balance = _balance(userId);
      if (balance - total < 0) {
        return {'ok': false, 'message': 'Your wallet has ${_moneyText(balance)} EGP. Top up or choose another way to pay.', 'status': 409};
      }
    }
    if (canRedeem && _redeemReward(userId, truckId, threshold)) {
      rewardRedeemed = 1;
    } else {
      discount = 0;
    }
    final receiptId = db.insert('Checkout', 'receipt_id', {
      'user_id': userId, 'truck_id': truckId, 'pickup_time': pickupTime, 'payment_method': payment,
      'payment_screenshot': payment == 'instapay' ? 'demo-screenshot.jpg' : null,
      'subtotal': money(subtotal), 'discount_amount': money(discount),
      'promo_code': promo == null ? null : (promo['code'] ?? 'HAPPY HOUR'),
      'promo_discount': money(promoDiscount), 'total_amount': money(total), 'reward_redeemed': rewardRedeemed,
      'payment_status': payment == 'visa' || payment == 'wallet' ? 'paid' : 'pending', 'pickup_code': _pickupCode(),
      'created_at': _now, 'group_id': null,
    });
    if (payment == 'wallet') _walletChange(userId, -total, 'payment', receiptId, null, '');
    for (final item in items) {
      db.insert('Order', 'order_id', {
        'receipt_id': receiptId, 'user_id': userId, 'truck_id': truckId, 'product_id': intOf(item['product_id']),
        'quantity': intOf(item['quantity']), 'note': _cut('${item['note'] ?? ''}', 200),
        'unit_price': money(cents(item['price'])), 'unit_cost': money(cents(item['cost_price'] ?? 0)), 'status': 'pending',
        'created_at': _now,
      });
    }
    _cartClear(userId);
    return {'ok': true, 'receipt_id': receiptId, 'reward_redeemed': rewardRedeemed == 1};
  }

  Row? _receiptDetails(int receiptId) {
    final c = _checkoutRow(receiptId);
    if (c == null) return null;
    final truck = _truckRow(intOf(c['truck_id']));
    final user = _userRow(intOf(c['user_id']));
    if (truck == null || user == null) return null;
    final orders = _ordersOf(receiptId).toList()..sort((a, b) => intOf(a['order_id']).compareTo(intOf(b['order_id'])));
    return {
      ...c,
      'truck_name': truck['name'], 'truck_emoji': truck['emoji'], 'truck_location': truck['location'],
      'user_name': user['full_name'], 'university_id': user['university_id'], 'user_phone': user['phone'],
      'order_status': orders.isEmpty ? null : orders.first['status'],
      'review_id': _first(_reviewRows, (r) => r['receipt_id'] == receiptId)?['review_id'],
      'items': [
        for (final o in orders)
          if (_productRow(intOf(o['product_id'])) case final p?)
            {...o, 'product_name': p['name'], 'calories': p['calories'], 'image': p['image']},
      ],
    };
  }

  Row _receiptPage() {
    final receipt = _receiptDetails(_int(_get['receipt_id']));
    if (receipt == null || intOf(receipt['user_id']) != _userId) throw _Fail('Receipt not found.', 404);
    receipt['items'] = _without(List<Row>.from(receipt['items'] as List), ['unit_cost']);
    receipt.remove('payment_screenshot');
    receipt['issue'] = _issueOf(intOf(receipt['receipt_id']));
    receipt['can_report'] = receipt['issue'] == null && '${receipt['created_at']}'.compareTo(_ago(const Duration(days: _issueDays))) >= 0;
    return _ok({'receipt': receipt});
  }

  Row _profile() {
    final userId = _userId!;
    return _ok({
      'orders': _without(_receiptsByUser(userId), ['payment_screenshot', 'pickup_code']),
      'loyalty': _userCards(userId),
      'stats': _spendingStats(userId),
      'wallet_balance': _balance(userId) / 100,
    });
  }

  Row _spendingStats(int userId) {
    final since = DateTime(_t.year, _t.month - 11, 1);
    final sinceText = '${since.year.toString().padLeft(4, '0')}-${since.month.toString().padLeft(2, '0')}-01';
    final mine = _checkouts.where((c) => c['user_id'] == userId && !_hasCancelled(intOf(c['receipt_id']))).toList();
    int calories(Row c) => _ordersOf(intOf(c['receipt_id']))
        .fold<int>(0, (s, o) => s + intOf(o['quantity']) * intOf(_productRow(intOf(o['product_id']))?['calories']));
    final months = <String, List<Row>>{};
    for (final c in mine) {
      if ('${c['created_at']}'.compareTo(sinceText) >= 0) (months['${c['created_at']}'.substring(0, 7)] ??= []).add(c);
    }
    final keys = months.keys.toList()..sort((a, b) => b.compareTo(a));
    return {
      'total': {
        'orders': mine.length,
        'spent': money(mine.fold<int>(0, (s, c) => s + cents(c['total_amount']))),
        'saved': money(mine.fold<int>(0, (s, c) => s + cents(c['discount_amount']) + cents(c['promo_discount']))),
      },
      'months': [
        for (final key in keys)
          {
            'month': key,
            'orders': months[key]!.length,
            'spent': money(months[key]!.fold<int>(0, (s, c) => s + cents(c['total_amount']))),
            'saved': money(months[key]!.fold<int>(0, (s, c) => s + cents(c['discount_amount']) + cents(c['promo_discount']))),
            'calories': '${months[key]!.fold<int>(0, (s, c) => s + calories(c))}',
          },
      ],
    };
  }

  /// Top spenders: [{user_id, full_name, university_id, orders, spent, rank}], and the given student's row.
  (List<Row>, Row?) _topSpenders(String period, int limit, int? userId) {
    final monthStart = '${_t.year.toString().padLeft(4, '0')}-${_t.month.toString().padLeft(2, '0')}-01';
    final totals = <int, (int, int)>{};
    final order = <int>[];
    for (final c in _checkouts) {
      if (_hasCancelled(intOf(c['receipt_id']))) continue;
      if (period == 'month' && '${c['created_at']}'.compareTo(monthStart) < 0) continue;
      final id = intOf(c['user_id']);
      if (!totals.containsKey(id)) order.add(id);
      final t = totals[id] ?? (0, 0);
      totals[id] = (t.$1 + 1, t.$2 + cents(c['total_amount']));
    }
    Row? rowOf(int id) {
      final user = _userRow(id);
      final t = totals[id];
      if (user == null || t == null) return null;
      return {
        'user_id': id, 'full_name': user['full_name'], 'university_id': user['university_id'], 'orders': t.$1,
        'spent': money(t.$2), 'rank': 1 + totals.values.where((b) => b.$2 > t.$2).length,
      };
    }

    final rows = [for (final id in order) if (rowOf(id) case final row?) row];
    stableSort<Row>(rows, (a, b) {
      var c = cents(b['spent']).compareTo(cents(a['spent']));
      if (c == 0) c = intOf(b['orders']).compareTo(intOf(a['orders']));
      return c != 0 ? c : textOrder(a['full_name'], b['full_name']);
    });
    return (rows.take(max(1, min(50, limit))).toList(), userId == null ? null : rowOf(userId));
  }

  List<Row> _recentStatuses(int userId) {
    final since = _ago(const Duration(days: 1));
    final myGroups = _members.where((m) => m['user_id'] == userId).map((m) => m['group_id']).toSet();
    final rows = <Row>[];
    for (final c in _checkouts) {
      final mine = c['user_id'] == userId || (c['group_id'] != null && myGroups.contains(c['group_id']));
      if (!mine || '${c['created_at']}'.compareTo(since) < 0) continue;
      final orders = _ordersOf(intOf(c['receipt_id']));
      if (orders.isEmpty) continue;
      rows.add({
        'receipt_id': c['receipt_id'],
        'truck_name': _truckRow(intOf(c['truck_id']))?['name'],
        'order_status': _maxText(orders.map((o) => o['status'])),
      });
    }
    rows.sort((a, b) => intOf(b['receipt_id']).compareTo(intOf(a['receipt_id'])));
    return rows;
  }

  List<Row> _itemsForReorder(int receiptId, int userId) {
    final c = _checkoutRow(receiptId);
    if (c == null || c['user_id'] != userId) return [];
    final orders = _ordersOf(receiptId).toList()..sort((a, b) => intOf(a['order_id']).compareTo(intOf(b['order_id'])));
    return [
      for (final o in orders)
        if (_productRow(intOf(o['product_id'])) case final p?)
          {
            'product_id': o['product_id'], 'quantity': o['quantity'], 'note': o['note'], 'name': p['name'],
            'is_available': p['is_available'], 'truck_id': c['truck_id'],
          },
    ];
  }

  List<Row> _receiptsByUser(int userId) {
    final rows = <Row>[];
    for (final c in _checkouts.where((c) => c['user_id'] == userId)) {
      final truck = _truckRow(intOf(c['truck_id']));
      final orders = _ordersOf(intOf(c['receipt_id'])).toList()
        ..sort((a, b) => intOf(a['order_id']).compareTo(intOf(b['order_id'])));
      final lines = [
        for (final o in orders)
          if (_productRow(intOf(o['product_id'])) case final p?) '${p['name']} x${o['quantity']}',
      ];
      if (truck == null || lines.isEmpty) continue;
      rows.add({
        ...c,
        'truck_name': truck['name'], 'truck_emoji': truck['emoji'],
        'order_status': _maxText(orders.map((o) => o['status'])),
        'items_summary': lines.join(', '),
        'review_id': _first(_reviewRows, (r) => r['receipt_id'] == c['receipt_id'])?['review_id'],
      });
    }
    stableSort<Row>(rows, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return rows;
  }

  Row _leaderboard() {
    final isSuper = _session['super_admin'] != null;
    final userId = _userId;
    if (!isSuper && userId == null) throw _Fail('Please sign in to continue.', 401);
    final period = _get['period'] == 'all' ? 'all' : 'month';
    final board = _topSpenders(period, 10, isSuper ? null : userId);
    Row? show(Row? row) => row == null
        ? null
        : {
            'rank': intOf(row['rank']),
            'name': isSuper ? row['full_name'] : _shortName(row['full_name']),
            'university_id': isSuper ? row['university_id'] : null,
            'orders': intOf(row['orders']),
            'spent': numOf(row['spent']),
            'is_me': !isSuper && intOf(row['user_id']) == userId,
          };
    return _ok({'period': period, 'top': board.$1.map(show).toList(), 'mine': show(board.$2)});
  }

  // ================================================================ order timers (demo only)

  Map<String, dynamic> get _timers => db.meta['auto'] as Map<String, dynamic>;

  void _startTimer(int receiptId) {
    if (autoAdvance) _timers['$receiptId'] = _t.millisecondsSinceEpoch;
  }

  /// Moves demo orders on by themselves, as if the truck were working: preparing, ready, then collected.
  /// Orders that were already waiting when the demo started get a timer too, from then on.
  bool _advanceOrders() {
    var changed = false;
    if (db.meta['timers_started'] != true) {
      db.meta['timers_started'] = true;
      for (final c in _checkouts) {
        final status = _maxText(_ordersOf(intOf(c['receipt_id'])).map((o) => o['status']));
        if (['pending', 'preparing', 'ready'].contains(status)) _startTimer(intOf(c['receipt_id']));
      }
      changed = true;
    }
    for (final entry in Map<String, dynamic>.from(_timers).entries) {
      final receiptId = int.parse(entry.key);
      final elapsed = _t.difference(DateTime.fromMillisecondsSinceEpoch(intOf(entry.value)));
      final status = _maxText(_ordersOf(receiptId).map((o) => o['status']));
      final target = elapsed >= demoCollectedAfter
          ? 'collected'
          : elapsed >= demoReadyAfter
              ? 'ready'
              : elapsed >= demoPreparingAfter
                  ? 'preparing'
                  : 'pending';
      if (!['pending', 'preparing', 'ready'].contains(status)) {
        _timers.remove(entry.key);
        changed = true;
        continue;
      }
      if (_statusOrder.indexOf(target) > _statusOrder.indexOf(status)) {
        final truckId = intOf(_checkoutRow(receiptId)?['truck_id']);
        _updateStatus(receiptId, truckId, target);
        changed = true;
      }
      if (target == 'collected') _timers.remove(entry.key);
    }
    return changed;
  }

  // ================================================================ wallet

  int _balance(int userId) => cents(_userRow(userId)?['wallet_balance']);

  static String _moneyText(int cents) {
    final text = money(cents);
    return text.endsWith('.00') ? text.substring(0, text.length - 3) : (text.endsWith('0') ? text.substring(0, text.length - 1) : text);
  }

  List<Row> _walletHistory(int userId, [int limit = 30]) {
    final rows = _walletRows.where((w) => w['user_id'] == userId).toList()
      ..sort((a, b) => intOf(b['txn_id']).compareTo(intOf(a['txn_id'])));
    return [
      for (final w in rows.take(max(1, min(100, limit))))
        {
          'txn_id': w['txn_id'], 'amount': w['amount'], 'kind': w['kind'], 'receipt_id': w['receipt_id'],
          'group_id': w['group_id'], 'balance_after': w['balance_after'], 'note': w['note'], 'created_at': w['created_at'],
          'truck_name': () {
            final c = w['receipt_id'] == null ? null : _checkoutRow(intOf(w['receipt_id']));
            final g = w['group_id'] == null ? null : _first(_groupRows, (g) => g['group_id'] == w['group_id']);
            final truckId = c?['truck_id'] ?? g?['truck_id'];
            return truckId == null ? null : _truckRow(intOf(truckId))?['name'];
          }(),
        },
    ];
  }

  /// Adds (or takes, when negative) money; returns the message to show, or null when done.
  String? _walletChange(int userId, int amount, String kind, int? receiptId, int? groupId, String note, [int? capCents]) {
    final user = _userRow(userId);
    if (user == null) throw StateError('No such student.');
    final balance = cents(user['wallet_balance']);
    final after = balance + amount;
    if (after < 0) return 'Your wallet has ${_moneyText(balance)} EGP. Top up or choose another way to pay.';
    if (capCents != null && after > capCents) return 'Your wallet can hold up to ${capCents ~/ 100} EGP.';
    user['wallet_balance'] = money(after);
    db.insert('WalletTransaction', 'txn_id', {
      'user_id': userId, 'amount': money(amount), 'kind': kind, 'receipt_id': receiptId, 'group_id': groupId,
      'balance_after': money(after), 'note': _cut(note, 120), 'created_at': _now,
    });
    return null;
  }

  void _walletRefund(int userId, int amount, String kind, int? receiptId, int? groupId, String note) {
    if (amount > 0) _walletChange(userId, amount, kind, receiptId, groupId, note);
  }

  void _refundCancelledReceipt(int receiptId) {
    if (_walletRows.any((w) => w['receipt_id'] == receiptId && (w['kind'] == 'refund' || w['kind'] == 'group_refund'))) return;
    final receipt = _checkoutRow(receiptId);
    if (receipt == null) return;
    if (receipt['group_id'] != null) {
      for (final m in _members.where((m) => m['group_id'] == receipt['group_id'] && cents(m['paid_amount']) > 0).toList()) {
        _walletRefund(intOf(m['user_id']), cents(m['paid_amount']), 'group_refund', receiptId, intOf(receipt['group_id']), 'Order cancelled');
      }
    } else if (receipt['payment_method'] == 'wallet') {
      _walletRefund(intOf(receipt['user_id']), cents(receipt['total_amount']), 'refund', receiptId, null, 'Order cancelled');
    }
  }

  Row _walletPage() {
    final userId = _userId!;
    return _ok({
      'balance': _balance(userId) / 100,
      'history': _walletHistory(userId),
      'max_topup': _maxTopup,
      'max_balance': _maxBalance,
    });
  }

  Row _walletTopup() {
    final amount = (_float(_post['amount']) * 100).round();
    final error = amount < 100 || amount > _maxTopup * 100
        ? 'Top up between 1 and $_maxTopup EGP.'
        : _walletChange(_userId!, amount, 'topup', null, null, 'Visa (demo)', _maxBalance * 100);
    if (error != null) throw _Fail(error);
    return _walletPage();
  }

  // ================================================================ loyalty

  List<Row> _userCards(int userId) {
    final rows = <Row>[];
    for (final lc in _cards.where((c) => c['user_id'] == userId)) {
      final truck = _truckRow(intOf(lc['truck_id']));
      if (truck == null) continue;
      rows.add({
        ...lc, 'truck_name': truck['name'], 'truck_emoji': truck['emoji'], 'cuisine': truck['cuisine'],
        'loyalty_threshold': truck['loyalty_threshold'],
      });
    }
    stableSort<Row>(rows, (a, b) {
      int full(Row r) => intOf(r['stamps']) >= intOf(r['loyalty_threshold']) ? 1 : 0;
      final c = full(b).compareTo(full(a));
      return c != 0 ? c : intOf(b['stamps']).compareTo(intOf(a['stamps']));
    });
    return rows;
  }

  Row? _card(int userId, int truckId) {
    final lc = _first(_cards, (c) => c['user_id'] == userId && c['truck_id'] == truckId);
    final truck = _truckRow(truckId);
    if (lc == null || truck == null) return null;
    return {...lc, 'loyalty_threshold': truck['loyalty_threshold'], 'truck_name': truck['name']};
  }

  void _addStamp(int userId, int truckId) {
    final lc = _first(_cards, (c) => c['user_id'] == userId && c['truck_id'] == truckId);
    if (lc != null) {
      lc['stamps'] = intOf(lc['stamps']) + 1;
      lc['updated_at'] = _now;
    } else {
      db.insert('LoyaltyCard', 'card_id',
          {'user_id': userId, 'truck_id': truckId, 'stamps': 1, 'free_rewards_used': 0, 'updated_at': _now});
    }
  }

  bool _redeemReward(int userId, int truckId, int threshold) {
    final lc = _first(_cards, (c) => c['user_id'] == userId && c['truck_id'] == truckId && intOf(c['stamps']) >= threshold);
    if (lc == null) return false;
    lc['stamps'] = intOf(lc['stamps']) - threshold;
    lc['free_rewards_used'] = intOf(lc['free_rewards_used']) + 1;
    lc['updated_at'] = _now;
    return true;
  }

  Row _truckLoyaltyStats(int truckId) {
    final cards = _cards.where((c) => c['truck_id'] == truckId).toList();
    final members = <Row>[
      for (final lc in cards)
        if (_userRow(intOf(lc['user_id'])) case final u?)
          {
            'stamps': lc['stamps'], 'free_rewards_used': lc['free_rewards_used'], 'updated_at': lc['updated_at'],
            'full_name': u['full_name'], 'university_id': u['university_id'],
          },
    ];
    stableSort<Row>(members, (a, b) {
      final c = intOf(b['stamps']).compareTo(intOf(a['stamps']));
      return c != 0 ? c : intOf(b['free_rewards_used']).compareTo(intOf(a['free_rewards_used']));
    });
    return {
      'summary': {
        'active_cards': cards.length,
        'total_stamps': '${cards.fold<int>(0, (s, c) => s + intOf(c['stamps']))}',
        'rewards_redeemed': '${cards.fold<int>(0, (s, c) => s + intOf(c['free_rewards_used']))}',
      },
      'members': members.take(20).toList(),
    };
  }

  // ================================================================ promos

  int _validNow(Row p) {
    if (intOf(p['is_active']) != 1) return 0;
    final start = p['start_time'], end = p['end_time'];
    if (start == null || end == null) return 1;
    final now = sqlTime(_t).substring(11);
    final s = '$start', e = '$end';
    if (s.compareTo(e) <= 0) return now.compareTo(s) >= 0 && now.compareTo(e) <= 0 ? 1 : 0;
    return now.compareTo(s) >= 0 || now.compareTo(e) <= 0 ? 1 : 0;
  }

  List<Row> _promosOf(int truckId) {
    final rows = [for (final p in _promos) if (p['truck_id'] == truckId) {...p, 'valid_now': _validNow(p)}];
    stableSort<Row>(rows, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return rows;
  }

  List<Row> _runningHappyHours(int truckId) {
    final rows = [
      for (final p in _promos)
        if (p['truck_id'] == truckId && p['code'] == null && _validNow(p) == 1)
          {'promo_id': p['promo_id'], 'percent': p['percent'], 'start_time': p['start_time'], 'end_time': p['end_time']},
    ];
    stableSort<Row>(rows, (a, b) => intOf(b['percent']).compareTo(intOf(a['percent'])));
    return rows;
  }

  (Row?, String?) _bestPromo(int truckId, String code) {
    code = code.trim().toUpperCase();
    Row? typed;
    String? error;
    if (code.isNotEmpty) {
      final p = _first(_promos, (p) => p['truck_id'] == truckId && '${p['code'] ?? ''}'.toUpperCase() == code);
      if (p == null) {
        error = 'That promo code does not work at this truck.';
      } else if (_validNow(p) == 0) {
        error = 'That promo code is not active right now.';
      } else {
        typed = {'promo_id': p['promo_id'], 'code': p['code'], 'percent': p['percent'], 'valid_now': 1};
      }
    }
    final hours = _runningHappyHours(truckId);
    final happy = hours.isEmpty ? null : {...hours.first, 'code': null};
    var best = typed;
    if (happy != null && (best == null || intOf(happy['percent']) > intOf(best['percent']))) best = happy;
    return (best, error);
  }

  static String? _clock24(String? text) {
    final m = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$').firstMatch((text ?? '').trim());
    return m == null ? null : '${m[1]!.padLeft(2, '0')}:${m[2]}:00';
  }

  // ================================================================ favourites

  bool _isFavorite(int userId, int productId) => _favorites.any((f) => f['user_id'] == userId && f['product_id'] == productId);

  bool _favToggle(int userId, int productId) {
    if (_isFavorite(userId, productId)) {
      _favorites.removeWhere((f) => f['user_id'] == userId && f['product_id'] == productId);
      return false;
    }
    if (_productRow(productId) == null) return false;
    _favorites.add({'user_id': userId, 'product_id': productId, 'created_at': _now});
    return true;
  }

  List<Row> _favoritesOf(int userId) {
    final favs = _favorites.where((f) => f['user_id'] == userId).toList();
    stableSort<Row>(favs, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return [
      for (final f in favs)
        if (_productRow(intOf(f['product_id'])) case final p?)
          if (_truckRow(intOf(p['truck_id'])) case final t?)
            {
              'product_id': p['product_id'], 'truck_id': p['truck_id'], 'name': p['name'], 'description': p['description'],
              'price': p['price'], 'calories': p['calories'], 'category': p['category'], 'is_available': p['is_available'],
              'is_vegetarian': p['is_vegetarian'], 'is_spicy': p['is_spicy'], 'image': p['image'],
              'truck_name': t['name'], 'truck_emoji': t['emoji'], 'cuisine': t['cuisine'], 'is_open': t['is_open'],
            },
    ];
  }

  // ================================================================ "For you"

  Row _recommendations(int userId) {
    final mine = _orders.where((o) => o['user_id'] == userId && o['status'] != 'cancelled').toList();
    final perTruck = <int, Set<dynamic>>{};
    for (final o in mine) {
      (perTruck[intOf(o['truck_id'])] ??= {}).add(o['receipt_id']);
    }
    final favTrucks = <Row>[
      for (final id in (perTruck.keys.toList()..sort()))
        if (_truckRow(id) case final t?)
          {'truck_id': id, 'name': t['name'], 'cuisine': t['cuisine'], 'emoji': t['emoji'], 'orders_here': perTruck[id]!.length},
    ];
    stableSort<Row>(favTrucks, (a, b) => intOf(b['orders_here']).compareTo(intOf(a['orders_here'])));
    final topTrucks = favTrucks.take(3).toList();

    final perProduct = <int, (int, String)>{};
    for (final o in mine) {
      final p = _productRow(intOf(o['product_id']));
      if (p == null || p['is_available'] != 1) continue;
      final old = perProduct[intOf(p['product_id'])] ?? (0, '');
      final when = '${o['created_at']}';
      perProduct[intOf(p['product_id'])] = (old.$1 + intOf(o['quantity']), when.compareTo(old.$2) > 0 ? when : old.$2);
    }
    final reorderIds = perProduct.keys.toList()..sort();
    stableSort<int>(reorderIds, (a, b) {
      final c = perProduct[b]!.$1.compareTo(perProduct[a]!.$1);
      return c != 0 ? c : perProduct[b]!.$2.compareTo(perProduct[a]!.$2);
    });
    final reorders = [
      for (final id in reorderIds.take(6))
        if (_productRow(id) case final p?)
          if (_truckRow(intOf(p['truck_id'])) case final t?)
            {
              'product_id': id, 'truck_id': p['truck_id'], 'name': p['name'], 'description': p['description'], 'price': p['price'],
              'calories': p['calories'], 'truck_name': t['name'], 'truck_emoji': t['emoji'], 'is_open': t['is_open'],
              'times_ordered': '${perProduct[id]!.$1}',
            },
    ];

    final cuisines = topTrucks.map((t) => t['cuisine']).toSet();
    final ordered = _orders.where((o) => o['user_id'] == userId).map((o) => o['product_id']).toSet();
    final discover = <Row>[];
    for (final p in _products) {
      final t = _truckRow(intOf(p['truck_id']));
      if (t == null || p['is_available'] != 1 || t['is_open'] != 1) continue;
      if (cuisines.isNotEmpty && (!cuisines.contains(t['cuisine']) || ordered.contains(p['product_id']))) continue;
      discover.add({
        'product_id': p['product_id'], 'truck_id': p['truck_id'], 'name': p['name'], 'description': p['description'],
        'price': p['price'], 'calories': p['calories'], 'truck_name': t['name'], 'truck_emoji': t['emoji'],
        'cuisine': t['cuisine'], 'is_open': t['is_open'], 'truck_rating': _truckRating(intOf(t['truck_id'])),
      });
    }
    stableSort<Row>(discover, (a, b) {
      final c = numOf(b['truck_rating']).compareTo(numOf(a['truck_rating']));
      if (c != 0) return c;
      return cuisines.isNotEmpty
          ? cents(a['price']).compareTo(cents(b['price']))
          : intOf(a['product_id']).compareTo(intOf(b['product_id']));
    });

    final progress = <Row>[
      for (final lc in _cards.where((c) => c['user_id'] == userId))
        if (_truckRow(intOf(lc['truck_id'])) case final t?)
          {
            'stamps': lc['stamps'], 'free_rewards_used': lc['free_rewards_used'], 'truck_id': t['truck_id'],
            'truck_name': t['name'], 'truck_emoji': t['emoji'], 'loyalty_threshold': t['loyalty_threshold'], 'is_open': t['is_open'],
          },
    ];
    stableSort<Row>(progress, (a, b) => (intOf(b['stamps']) / max(1, intOf(b['loyalty_threshold'])))
        .compareTo(intOf(a['stamps']) / max(1, intOf(a['loyalty_threshold']))));

    return {
      'favorite_trucks': topTrucks,
      'reorders': reorders,
      'discover': discover.take(6).toList(),
      'loyalty_progress': progress.take(4).toList(),
    };
  }

  // ================================================================ truck reviews

  List<Row> _truckReviews(int truckId) {
    final rows = [
      for (final r in _reviewRows)
        if (r['truck_id'] == truckId)
          if (_userRow(intOf(r['user_id'])) case final u?) {...r, 'full_name': u['full_name'], 'university_id': u['university_id']},
    ];
    stableSort<Row>(rows, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return rows;
  }

  Row _reviewSummary(int truckId) {
    final ratings = _reviewRows.where((r) => r['truck_id'] == truckId).map((r) => intOf(r['rating'])).toList();
    String? stars(int n) => ratings.isEmpty ? null : '${ratings.where((r) => r == n).length}';
    return {
      'total_reviews': ratings.length,
      'avg_rating': avg1(ratings),
      'stars_5': stars(5), 'stars_4': stars(4), 'stars_3': stars(3), 'stars_2': stars(2), 'stars_1': stars(1),
    };
  }

  List<Row> _eligibleReceipts(int userId, int? truckId) {
    final rows = <Row>[];
    for (final c in _checkouts) {
      if (c['user_id'] != userId || (truckId != null && c['truck_id'] != truckId)) continue;
      if (!_ordersOf(intOf(c['receipt_id'])).any((o) => o['status'] == 'collected')) continue;
      if (_reviewRows.any((r) => r['receipt_id'] == c['receipt_id'])) continue;
      final t = _truckRow(intOf(c['truck_id']));
      if (t == null) continue;
      rows.add({
        'receipt_id': c['receipt_id'], 'truck_id': c['truck_id'], 'total_amount': c['total_amount'], 'created_at': c['created_at'],
        'truck_name': t['name'], 'truck_emoji': t['emoji'],
      });
    }
    stableSort<Row>(rows, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return rows;
  }

  Row _submitReview(int userId, int receiptId, int rating, String comment) {
    if (rating < 1 || rating > 5) return {'ok': false, 'message': 'Rating must be between 1 and 5 stars.'};
    comment = comment.trim();
    if (comment.isEmpty) return {'ok': false, 'message': 'Please write a short review comment.'};
    final c = _checkoutRow(receiptId);
    if (c == null || c['user_id'] != userId || _ordersOf(receiptId).isEmpty) {
      return {'ok': false, 'message': 'Order receipt not found.'};
    }
    if (_maxText(_ordersOf(receiptId).map((o) => o['status'])) != 'collected') {
      return {'ok': false, 'message': 'You can only review an order after it has been collected.'};
    }
    if (_reviewRows.any((r) => r['receipt_id'] == receiptId)) return {'ok': false, 'message': 'You have already reviewed this order.'};
    db.insert('Review', 'review_id', {
      'user_id': userId, 'truck_id': intOf(c['truck_id']), 'receipt_id': receiptId, 'rating': rating, 'comment': comment,
      'created_at': _now,
    });
    return {'ok': true, 'truck_id': intOf(c['truck_id']), 'message': 'Thank you! Your verified review has been posted.'};
  }

  // ================================================================ meal reviews

  static String _reviewTime(Row r) => '${r['updated_at'] ?? r['created_at']}';

  List<Row> _mealReviews(int productId) {
    final rows = [
      for (final r in _productReviews)
        if (r['product_id'] == productId)
          if (_userRow(intOf(r['user_id'])) case final u?)
            {
              'product_review_id': r['product_review_id'], 'user_id': r['user_id'], 'rating': r['rating'], 'comment': r['comment'],
              'created_at': _reviewTime(r), 'full_name': u['full_name'],
            },
    ];
    stableSort<Row>(rows, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return rows;
  }

  Row _mealSummary(int productId) {
    final ratings = _productReviews.where((r) => r['product_id'] == productId).map((r) => intOf(r['rating'])).toList();
    String stars(int n) => '${ratings.where((r) => r == n).length}';
    return {
      'total_reviews': ratings.length,
      'avg_rating': avg1(ratings),
      'stars_5': stars(5), 'stars_4': stars(4), 'stars_3': stars(3), 'stars_2': stars(2), 'stars_1': stars(1),
    };
  }

  List<Row> _truckMealReviews(int truckId, [int limit = 30]) {
    final rows = <Row>[];
    for (final r in _productReviews) {
      final p = _productRow(intOf(r['product_id']));
      final u = _userRow(intOf(r['user_id']));
      if (p == null || u == null || p['truck_id'] != truckId) continue;
      rows.add({
        'rating': r['rating'], 'comment': r['comment'], 'created_at': _reviewTime(r), 'full_name': u['full_name'],
        'product_id': p['product_id'], 'product_name': p['name'],
      });
    }
    stableSort<Row>(rows, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return rows.take(limit).toList();
  }

  List<Row> _mealRatings(int truckId) {
    final byProduct = <int, List<int>>{};
    for (final r in _productReviews) {
      final p = _productRow(intOf(r['product_id']));
      if (p != null && p['truck_id'] == truckId) (byProduct[intOf(p['product_id'])] ??= []).add(intOf(r['rating']));
    }
    final rows = [
      for (final id in (byProduct.keys.toList()..sort()))
        {'product_id': id, 'name': _productRow(id)!['name'], 'avg_rating': avg1(byProduct[id]!), 'review_count': byProduct[id]!.length},
    ];
    stableSort<Row>(rows, (a, b) {
      final c = numOf(b['avg_rating']).compareTo(numOf(a['avg_rating']));
      return c != 0 ? c : intOf(b['review_count']).compareTo(intOf(a['review_count']));
    });
    return rows;
  }

  bool _hasCollected(int userId, int productId) =>
      _orders.any((o) => o['user_id'] == userId && o['product_id'] == productId && o['status'] == 'collected');

  Row? _myMealReview(int userId, int productId) {
    final r = _first(_productReviews, (r) => r['user_id'] == userId && r['product_id'] == productId);
    return r == null ? null : {'rating': r['rating'], 'comment': r['comment']};
  }

  Row _saveMealReview(int userId, int productId, int rating, String comment) {
    if (rating < 1 || rating > 5) return {'ok': false, 'message': 'Rating must be between 1 and 5 stars.'};
    if (!_hasCollected(userId, productId)) return {'ok': false, 'message': 'You can rate a meal after you have collected it.'};
    final existing = _first(_productReviews, (r) => r['user_id'] == userId && r['product_id'] == productId);
    if (existing != null) {
      if (existing['rating'] != rating || existing['comment'] != comment.trim()) existing['updated_at'] = _now;
      existing['rating'] = rating;
      existing['comment'] = comment.trim();
    } else {
      db.insert('ProductReview', 'product_review_id', {
        'product_id': productId, 'user_id': userId, 'rating': rating, 'comment': comment.trim(), 'created_at': _now,
        'updated_at': null,
      });
    }
    return {'ok': true, 'message': 'Thank you! Your meal review has been posted.'};
  }

  // ================================================================ problem reports

  Row? _issueOf(int receiptId) {
    final issue = _first(_issues, (i) => i['receipt_id'] == receiptId);
    return issue == null ? null : {...issue};
  }

  Row _issueReport() {
    final userId = _userId!;
    final receiptId = _int(_post['receipt_id']);
    final kind = _text('kind', 20);
    final message = _text('message', 500);
    String? error;
    final c = _checkoutRow(receiptId);
    final orders = _ordersOf(receiptId).toList();
    final mine = c != null &&
        (c['user_id'] == userId || (c['group_id'] != null && _members.any((m) => m['group_id'] == c['group_id'] && m['user_id'] == userId)));
    if (!_issueKinds.contains(kind)) {
      error = 'Choose what went wrong.';
    } else if (c == null || orders.isEmpty || !mine) {
      error = 'Receipt not found.';
    } else if (_maxText(orders.map((o) => o['status'])) != 'collected') {
      error = 'You can report a problem after you collect the order.';
    } else if ('${c['created_at']}'.compareTo(_ago(const Duration(days: _issueDays))) < 0) {
      error = 'Problems can be reported up to 3 days after the order.';
    } else if (_issueOf(receiptId) != null) {
      error = 'A problem was already reported for this order.';
    }
    if (error != null) throw _Fail(error, error == 'Receipt not found.' ? 404 : 409);
    db.insert('OrderIssue', 'issue_id', {
      'receipt_id': receiptId, 'user_id': userId, 'truck_id': intOf(c!['truck_id']), 'kind': kind, 'message': _cut(message, 500),
      'status': 'open', 'reply': '', 'refund_amount': money(0), 'created_at': _now, 'updated_at': null,
    });
    return _ok();
  }

  List<Row> _truckIssues(int truckId, [int limit = 30]) {
    final rows = <Row>[];
    for (final i in _issues.where((i) => i['truck_id'] == truckId)) {
      final u = _userRow(intOf(i['user_id']));
      final c = _checkoutRow(intOf(i['receipt_id']));
      if (u == null || c == null) continue;
      final orders = _ordersOf(intOf(i['receipt_id'])).toList()..sort((a, b) => intOf(a['order_id']).compareTo(intOf(b['order_id'])));
      final lines = [
        for (final o in orders)
          if (_productRow(intOf(o['product_id'])) case final p?) '${o['quantity']} × ${p['name']}',
      ];
      rows.add({...i, 'student_name': u['full_name'], 'total_amount': c['total_amount'], 'items_summary': lines.isEmpty ? null : lines.join(', ')});
    }
    stableSort<Row>(rows, (a, b) {
      final c = (b['status'] == 'open' ? 1 : 0).compareTo(a['status'] == 'open' ? 1 : 0);
      return c != 0 ? c : intOf(b['issue_id']).compareTo(intOf(a['issue_id']));
    });
    return rows.take(max(1, min(100, limit))).toList();
  }

  Row _adminIssueAnswer() {
    final truckId = _adminTruckId;
    final action = _text('action', 10);
    final reply = _text('reply', 500);
    var refund = (_float(_post['refund']) * 100).round();
    if (!['refund', 'resolve', 'reject'].contains(action)) throw _Fail('Choose how to answer.', 409);
    final issue = _first(_issues, (i) => i['issue_id'] == _int(_post['issue_id']) && i['truck_id'] == truckId);
    if (issue == null) throw _Fail('This report is not for your truck.', 409);
    if (issue['status'] != 'open') throw _Fail('This report was already answered.', 409);
    final total = cents(_checkoutRow(intOf(issue['receipt_id']))?['total_amount']);
    if (action != 'refund') refund = 0;
    if (action == 'refund' && (refund <= 0 || refund > total)) throw _Fail('Refund between 1 EGP and the order total.', 409);
    if (action == 'refund') _walletRefund(intOf(issue['user_id']), refund, 'refund', intOf(issue['receipt_id']), null, 'Problem report');
    issue['status'] = const {'refund': 'refunded', 'resolve': 'resolved', 'reject': 'rejected'}[action];
    issue['reply'] = _cut(reply, 500);
    issue['refund_amount'] = money(refund);
    issue['updated_at'] = _now;
    return _ok();
  }

  List<Row> _answeredIssues(int userId) {
    final since = _ago(const Duration(days: 3));
    return [
      for (final i in _issues)
        if (i['user_id'] == userId && i['updated_at'] != null && '${i['updated_at']}'.compareTo(since) >= 0)
          {
            'issue_id': i['issue_id'], 'receipt_id': i['receipt_id'], 'status': i['status'], 'refund_amount': i['refund_amount'],
            'truck_name': _truckRow(intOf(i['truck_id']))?['name'],
          },
    ];
  }

  // ================================================================ group orders

  Row? _groupRow(int id) => _first(_groupRows, (g) => g['group_id'] == id);
  Row? _groupByCode(String code) => _first(_groupRows, (g) => g['code'] == code.trim().toUpperCase());
  bool _isMember(int groupId, int userId) => _members.any((m) => m['group_id'] == groupId && m['user_id'] == userId);
  Row? _memberRow(int groupId, int userId) => _first(_members, (m) => m['group_id'] == groupId && m['user_id'] == userId);

  Row _groupDetails(Row group, int viewerId) {
    final groupId = intOf(group['group_id']);
    final byMember = <int, List<Row>>{};
    final items = _groupItems.where((i) => i['group_id'] == groupId).toList()
      ..sort((a, b) => intOf(a['group_item_id']).compareTo(intOf(b['group_item_id'])));
    for (final gi in items) {
      final p = _productRow(intOf(gi['product_id']));
      if (p == null) continue;
      final price = gi['unit_price'] ?? p['price'];
      (byMember[intOf(gi['user_id'])] ??= []).add({
        'user_id': gi['user_id'], 'product_id': gi['product_id'], 'quantity': gi['quantity'], 'unit_price': gi['unit_price'],
        'name': p['name'], 'price': p['price'], 'is_available': p['is_available'], 'calories': p['calories'],
        'line_total': cents(price) * intOf(gi['quantity']) / 100,
      });
    }
    final list = <Row>[];
    var total = 0, paid = 0, waiting = 0;
    for (final m in _members.where((m) => m['group_id'] == groupId)) {
      final id = intOf(m['user_id']);
      final user = _userRow(id);
      if (user == null) continue;
      final mine = byMember[id] ?? [];
      final share = mine.fold<int>(0, (s, i) => s + (numOf(i['line_total']) * 100).round());
      final hasPaid = m['paid_amount'] != null;
      if (mine.isNotEmpty && !hasPaid) waiting++;
      total += share;
      if (hasPaid) paid += cents(m['paid_amount']);
      list.add({
        'user_id': id, 'name': _shortName(user['full_name']), 'is_host': id == intOf(group['host_user_id']),
        'is_me': id == viewerId, 'paid': hasPaid, 'share': share / 100, 'items': mine,
      });
    }
    Row? receipt;
    if (group['receipt_id'] != null) {
      final c = _checkoutRow(intOf(group['receipt_id']));
      final orders = c == null ? const <Row>[] : _ordersOf(intOf(c['receipt_id'])).toList();
      if (c != null && orders.isNotEmpty) {
        receipt = {
          'receipt_id': c['receipt_id'], 'pickup_code': c['pickup_code'], 'pickup_time': c['pickup_time'],
          'total_amount': c['total_amount'], 'order_status': _maxText(orders.map((o) => o['status'])),
        };
      }
    }
    return {
      'group': {
        'group_id': groupId, 'code': group['code'], 'status': group['status'],
        'is_host': intOf(group['host_user_id']) == viewerId, 'created_at': group['created_at'],
      },
      'truck': _truckWithRating(intOf(group['truck_id'])),
      'members': list,
      'total': total / 100,
      'paid': paid / 100,
      'waiting': waiting,
      'receipt': receipt,
    };
  }

  Row _groupPreview(Row group) {
    final groupId = intOf(group['group_id']);
    return {
      'group': {'group_id': groupId, 'code': group['code'], 'status': group['status']},
      'truck': _truckWithRating(intOf(group['truck_id'])),
      'host': _firstName(_userRow(intOf(group['host_user_id']))?['full_name']),
      'members': _members.where((m) => m['group_id'] == groupId).length,
    };
  }

  Row _groupPage() {
    final userId = _userId!;
    final group = _get.containsKey('code') ? _groupByCode(_get['code']!) : _groupRow(_int(_get['group_id']));
    if (group == null) throw _Fail('No group order has this code.', 404);
    if (!_isMember(intOf(group['group_id']), userId)) return _ok({'joined': false, ..._groupPreview(group)});
    final menu = group['status'] == 'open'
        ? _without(_byTruck(intOf(group['truck_id']), onlyAvailable: true), ['cost_price', 'total_sold'])
        : <Row>[];
    return _ok({'joined': true, 'wallet_balance': _balance(userId) / 100, 'menu': menu, ..._groupDetails(group, userId)});
  }

  Row _groupCreate() {
    final userId = _userId!;
    var truckId = _int(_post['truck_id']);
    if (truckId <= 0) {
      final items = _cartItems(userId);
      truckId = items.isEmpty ? 0 : intOf(items.first['truck_id']);
    }
    if (_truckRow(truckId) == null) throw _Fail('Restaurant not found.', 404);
    String code;
    do {
      code = String.fromCharCodes(List.generate(6, (_) => _codeLetters.codeUnitAt(_random.nextInt(_codeLetters.length))));
    } while (_groupByCode(code) != null);
    final groupId = db.insert('GroupOrder', 'group_id', {
      'code': code, 'host_user_id': userId, 'truck_id': truckId, 'status': 'open', 'receipt_id': null, 'created_at': _now,
    });
    _members.add({'group_id': groupId, 'user_id': userId, 'paid_amount': null, 'paid_at': null, 'joined_at': _now});
    final moved = [
      for (final c in _carts)
        if (c['user_id'] == userId && _productRow(intOf(c['product_id']))?['truck_id'] == truckId) c,
    ];
    for (final item in moved) {
      db.insert('GroupItem', 'group_item_id', {
        'group_id': groupId, 'user_id': userId, 'product_id': item['product_id'],
        'quantity': min(_groupMaxQuantity, intOf(item['quantity'])), 'unit_price': null,
      });
    }
    if (moved.isNotEmpty) _cartClear(userId);
    return _ok({'group_id': groupId, 'code': code});
  }

  Row _groupJoin() {
    final group = _groupByCode(_text('code', 10));
    if (group == null) throw _Fail('No group order has this code.', 404);
    final userId = _userId!;
    String? error;
    if (group['status'] != 'open') {
      error = 'This group order is closed.';
    } else if (!_isMember(intOf(group['group_id']), userId)) {
      if (_members.where((m) => m['group_id'] == group['group_id']).length >= _groupMaxMembers) {
        error = 'This group order is full (10 people).';
      } else {
        _members.add({'group_id': group['group_id'], 'user_id': userId, 'paid_amount': null, 'paid_at': null, 'joined_at': _now});
      }
    }
    return _groupResult(error, group);
  }

  /// A change to a group the user is in (the posted group_id).
  Row _groupAction(String? Function(Row group, int userId) change) {
    final userId = _userId!;
    final group = _groupRow(_int(_post['group_id']));
    if (group == null || !_isMember(intOf(group['group_id']), userId)) throw _Fail('You are not in this group order.', 404);
    return _groupResult(change(group, userId), group);
  }

  Row _groupResult(String? error, Row group) {
    if (error != null) throw _Fail(error, 409);
    final userId = _userId!;
    final fresh = _groupRow(intOf(group['group_id']))!;
    if (!_isMember(intOf(fresh['group_id']), userId)) return _ok({'joined': false, 'left': true});
    return _ok({'joined': true, 'wallet_balance': _balance(userId) / 100, ..._groupDetails(fresh, userId)});
  }

  /// The member's row while the group is open, or the message to show.
  Object _openMember(Row group, int userId) {
    if (_groupRow(intOf(group['group_id']))?['status'] != 'open') return 'This group order is closed.';
    return _memberRow(intOf(group['group_id']), userId) ?? 'You are not in this group order.';
  }

  String? _groupSetItem(Row group, int userId, int productId, int quantity) {
    final groupId = intOf(group['group_id']);
    final member = _openMember(group, userId);
    if (member is String) return member;
    if ((member as Row)['paid_amount'] != null) return 'You already paid. Tap "Change my meals" first.';
    if (quantity <= 0) {
      _groupItems.removeWhere((i) => i['group_id'] == groupId && i['user_id'] == userId && i['product_id'] == productId);
      return null;
    }
    final p = _productRow(productId);
    if (p == null || p['truck_id'] != group['truck_id']) return "That meal is not on this truck's menu.";
    if (intOf(p['is_available']) == 0) return 'That meal is sold out right now.';
    final existing = _first(_groupItems, (i) => i['group_id'] == groupId && i['user_id'] == userId && i['product_id'] == productId);
    if (existing != null) {
      existing['quantity'] = min(_groupMaxQuantity, quantity);
    } else {
      db.insert('GroupItem', 'group_item_id', {
        'group_id': groupId, 'user_id': userId, 'product_id': productId, 'quantity': min(_groupMaxQuantity, quantity),
        'unit_price': null,
      });
    }
    return null;
  }

  String? _groupPay(Row group, int userId) {
    final groupId = intOf(group['group_id']);
    final member = _openMember(group, userId);
    if (member is String) return member;
    if ((member as Row)['paid_amount'] != null) return null;
    final mine = _groupItems.where((i) => i['group_id'] == groupId && i['user_id'] == userId).toList();
    if (mine.isEmpty) return 'Add a meal before you pay.';
    var share = 0;
    for (final item in mine) {
      final p = _productRow(intOf(item['product_id']))!;
      if (intOf(p['is_available']) == 0) return '${p['name']} just sold out. Remove it to continue.';
      share += cents(p['price']) * intOf(item['quantity']);
    }
    final error = _walletChange(userId, -share, 'group_share', null, groupId, '');
    if (error != null) return error;
    for (final item in mine) {
      item['unit_price'] = _productRow(intOf(item['product_id']))!['price'];
    }
    member['paid_amount'] = money(share);
    member['paid_at'] = _now;
    return null;
  }

  void _refundMember(int groupId, int userId, Row member) {
    if (member['paid_amount'] == null) return;
    _walletRefund(userId, cents(member['paid_amount']), 'group_refund', null, groupId, 'Group order changed');
    member['paid_amount'] = null;
    member['paid_at'] = null;
    for (final item in _groupItems.where((i) => i['group_id'] == groupId && i['user_id'] == userId)) {
      item['unit_price'] = null;
    }
  }

  String? _groupUnpay(Row group, int userId) {
    final member = _openMember(group, userId);
    if (member is String) return member;
    _refundMember(intOf(group['group_id']), userId, member as Row);
    return null;
  }

  String? _groupRemoveMember(Row group, int byUserId, int memberId) {
    final groupId = intOf(group['group_id']);
    final hostId = intOf(group['host_user_id']);
    if (memberId == hostId) return 'The host cannot leave. Cancel the group order instead.';
    if (memberId != byUserId && byUserId != hostId) return 'Only the host can take someone out.';
    final member = _openMember(group, memberId);
    if (member is String) return member;
    _refundMember(groupId, memberId, member as Row);
    _groupItems.removeWhere((i) => i['group_id'] == groupId && i['user_id'] == memberId);
    _members.removeWhere((m) => m['group_id'] == groupId && m['user_id'] == memberId);
    return null;
  }

  String? _groupCancel(Row group, int hostId) {
    if (intOf(group['host_user_id']) != hostId) return 'Only the host can cancel the group order.';
    final groupId = intOf(group['group_id']);
    final row = _groupRow(groupId)!;
    if (row['status'] != 'open') return 'This group order is closed.';
    for (final m in _members.where((m) => m['group_id'] == groupId && m['paid_amount'] != null).toList()) {
      _refundMember(groupId, intOf(m['user_id']), m);
    }
    row['status'] = 'cancelled';
    return null;
  }

  Row _groupPlace() {
    final userId = _userId!;
    final group = _groupRow(_int(_post['group_id']));
    if (group == null || !_isMember(intOf(group['group_id']), userId)) throw _Fail('You are not in this group order.', 404);
    final pickupTime = _text('pickup_time', 60);
    if (pickupTime.isEmpty) throw _Fail('Choose a pickup time.');
    final error = _groupPlaceOrder(group, userId, pickupTime);
    if (error is String) throw _Fail(error, 409);
    _startTimer(error as int);
    return _ok({'receipt_id': error});
  }

  /// Places the group order; returns the receipt id, or the message to show.
  Object _groupPlaceOrder(Row group, int hostId, String pickupTime) {
    if (intOf(group['host_user_id']) != hostId) return 'Only the host can place the group order.';
    final groupId = intOf(group['group_id']);
    final truckId = intOf(group['truck_id']);
    if (group['status'] != 'open') return 'This group order is closed.';
    if (intOf(_truckRow(truckId)?['is_open']) == 0) return 'This truck just closed and cannot take orders.';
    final lines = _groupItems.where((i) => i['group_id'] == groupId).toList()
      ..sort((a, b) => intOf(a['group_item_id']).compareTo(intOf(b['group_item_id'])));
    if (lines.isEmpty) return 'Nobody has added a meal yet.';
    var total = 0;
    for (final line in lines) {
      final member = _memberRow(groupId, intOf(line['user_id']));
      final p = _productRow(intOf(line['product_id']))!;
      if (member?['paid_amount'] == null || line['unit_price'] == null) return 'Not everyone has paid yet.';
      if (intOf(p['is_available']) == 0) {
        return '${p['name']} just sold out. Ask ${_firstName(_userRow(intOf(line['user_id']))?['full_name'])} to change their meals.';
      }
      total += cents(line['unit_price']) * intOf(line['quantity']);
    }
    final receiptId = db.insert('Checkout', 'receipt_id', {
      'user_id': hostId, 'truck_id': truckId, 'pickup_time': pickupTime, 'payment_method': 'wallet', 'payment_screenshot': null,
      'subtotal': money(total), 'discount_amount': money(0), 'promo_code': null, 'promo_discount': money(0),
      'total_amount': money(total), 'reward_redeemed': 0, 'payment_status': 'paid', 'pickup_code': _pickupCode(),
      'created_at': _now, 'group_id': groupId,
    });
    for (final line in lines) {
      final p = _productRow(intOf(line['product_id']))!;
      db.insert('Order', 'order_id', {
        'receipt_id': receiptId, 'user_id': line['user_id'], 'truck_id': truckId, 'product_id': line['product_id'],
        'quantity': line['quantity'], 'note': 'For ${_firstName(_userRow(intOf(line['user_id']))?['full_name'])}',
        'unit_price': money(cents(line['unit_price'])), 'unit_cost': money(cents(p['cost_price'])), 'status': 'pending',
        'created_at': _now,
      });
    }
    final row = _groupRow(groupId)!;
    row['status'] = 'placed';
    row['receipt_id'] = receiptId;
    for (final w in _walletRows) {
      if (w['group_id'] == groupId && w['kind'] == 'group_share' && w['receipt_id'] == null) w['receipt_id'] = receiptId;
    }
    return receiptId;
  }

  List<Row> _groupsForUser(int userId) {
    final since = _ago(const Duration(days: 1));
    final rows = <Row>[];
    for (final g in _groupRows) {
      if (!_isMember(intOf(g['group_id']), userId)) continue;
      final t = _truckRow(intOf(g['truck_id']));
      if (t == null) continue;
      final recent = g['status'] == 'open' || (g['status'] == 'placed' && '${g['created_at']}'.compareTo(since) >= 0);
      if (!recent) continue;
      final orders = g['receipt_id'] == null ? const <Row>[] : _ordersOf(intOf(g['receipt_id'])).toList();
      final orderStatus = orders.isEmpty ? null : _maxText(orders.map((o) => o['status']));
      if (g['status'] != 'open' && !['pending', 'preparing', 'ready'].contains(orderStatus)) continue;
      rows.add({
        'group_id': g['group_id'], 'code': g['code'], 'status': g['status'], 'receipt_id': g['receipt_id'],
        'is_host': intOf(g['host_user_id']) == userId ? 1 : 0, 'truck_name': t['name'], 'truck_emoji': t['emoji'],
        'members': _members.where((m) => m['group_id'] == g['group_id']).length, 'order_status': orderStatus,
      });
    }
    rows.sort((a, b) => intOf(b['group_id']).compareTo(intOf(a['group_id'])));
    return rows;
  }

  // ================================================================ truck admin

  List<Row> _truckOrders(int truckId) {
    final rows = <Row>[];
    for (final c in _checkouts.where((c) => c['truck_id'] == truckId)) {
      final u = _userRow(intOf(c['user_id']));
      final orders = _ordersOf(intOf(c['receipt_id'])).toList()..sort((a, b) => intOf(a['order_id']).compareTo(intOf(b['order_id'])));
      final named = [
        for (final o in orders)
          if (_productRow(intOf(o['product_id'])) case final p?) (o, p),
      ];
      if (u == null || named.isEmpty) continue;
      final notes = [for (final (o, p) in named) if ('${o['note']}' != '') '${p['name']}: ${o['note']}'];
      rows.add({
        'receipt_id': c['receipt_id'], 'pickup_time': c['pickup_time'], 'payment_method': c['payment_method'],
        'payment_screenshot': c['payment_screenshot'], 'subtotal': c['subtotal'], 'discount_amount': c['discount_amount'],
        'promo_code': c['promo_code'], 'promo_discount': c['promo_discount'], 'total_amount': c['total_amount'],
        'reward_redeemed': c['reward_redeemed'], 'created_at': c['created_at'],
        'student_name': u['full_name'], 'university_id': u['university_id'], 'phone': u['phone'],
        'status': _maxText(named.map((x) => x.$1['status'])),
        'items_summary': [for (final (o, p) in named) '${p['name']} (x${o['quantity']})'].join(', '),
        'notes': notes.isEmpty ? null : notes.join('\n'),
      });
    }
    int rank(Row r) => _statusOrder.indexOf('${r['status']}') + 1;
    stableSort<Row>(rows, (a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : '${b['created_at']}'.compareTo('${a['created_at']}');
    });
    return rows;
  }

  /// Changes an order's status for its truck; returns {ok, user_id, truck_name, stamp_awarded} or {ok: false, message}.
  Row _updateStatus(int receiptId, int truckId, String newStatus) {
    if (!_statusOrder.contains(newStatus)) return {'ok': false, 'message': 'Invalid order status.'};
    final orders = _orders.where((o) => o['receipt_id'] == receiptId && o['truck_id'] == truckId).toList();
    final c = _checkoutRow(receiptId);
    final truck = _truckRow(truckId);
    if (orders.isEmpty || c == null || truck == null) return {'ok': false, 'message': 'Order not found for your truck.'};
    final previous = _maxText(orders.map((o) => o['status']));
    final userId = intOf(c['user_id']);
    if (previous == 'collected' || previous == 'cancelled') return {'ok': false, 'message': 'This order is already $previous.'};
    for (final o in orders) {
      o['status'] = newStatus;
    }
    if (newStatus == 'collected') c['payment_status'] = 'paid';
    if (newStatus == 'cancelled') _refundCancelledReceipt(receiptId);
    var stamp = false;
    if (newStatus == 'collected') {
      _addStamp(userId, truckId);
      stamp = true;
    }
    return {'ok': true, 'user_id': userId, 'truck_name': truck['name'], 'stamp_awarded': stamp};
  }

  Row _changeOrderStatus(int receiptId, String status) {
    final result = _updateStatus(receiptId, _adminTruckId, status);
    if (result['ok'] != true) throw _Fail('${result['message']}', 409);
    _timers.remove('$receiptId'); // the truck took over from the demo's timer
    return result;
  }

  Row _profitDashboard(int truckId, String period) {
    const days = {'day': 1, 'week': 7, 'month': 30};
    if (!days.containsKey(period)) period = 'week';
    final since = _ago(Duration(days: days[period]!));
    final orders = _orders
        .where((o) => o['truck_id'] == truckId && o['status'] != 'cancelled' && '${o['created_at']}'.compareTo(since) >= 0)
        .toList();
    int revenue(Iterable<Row> list) => list.fold<int>(0, (s, o) => s + intOf(o['quantity']) * cents(o['unit_price']));
    int cost(Iterable<Row> list) => list.fold<int>(0, (s, o) => s + intOf(o['quantity']) * cents(o['unit_cost']));
    final groups = <String, List<Row>>{};
    final firstSeen = <String, String>{};
    for (final o in orders) {
      final when = '${o['created_at']}';
      final key = period == 'day' ? when.substring(0, 13) : when.substring(0, 10);
      (groups[key] ??= []).add(o);
      if (!firstSeen.containsKey(key) || when.compareTo(firstSeen[key]!) < 0) firstSeen[key] = when;
    }
    final keys = groups.keys.toList()..sort((a, b) => period == 'day' ? firstSeen[a]!.compareTo(firstSeen[b]!) : a.compareTo(b));
    const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String label(String key) => period == 'day'
        ? '${key.substring(11, 13)}:00'
        : '${monthNames[int.parse(key.substring(5, 7)) - 1]} ${key.substring(8, 10)}';
    return {
      'period': period,
      'summary': {
        'revenue': money(revenue(orders)),
        'cost': money(cost(orders)),
        'net_profit': money(revenue(orders) - cost(orders)),
        'order_count': orders.map((o) => o['receipt_id']).toSet().length,
        'items_sold': '${orders.fold<int>(0, (s, o) => s + intOf(o['quantity']))}',
      },
      'series': [
        for (final key in keys)
          {
            'label': label(key),
            'revenue': money(revenue(groups[key]!)),
            'cost': money(cost(groups[key]!)),
            'profit': money(revenue(groups[key]!) - cost(groups[key]!)),
          },
      ],
    };
  }

  List<Row> _periodCheckouts(int truckId, String period, {bool skipCancelled = true}) {
    final days = const {'day': 1, 'week': 7, 'month': 30}[period] ?? 7;
    final since = _ago(Duration(days: days));
    return _checkouts
        .where((c) =>
            c['truck_id'] == truckId &&
            '${c['created_at']}'.compareTo(since) >= 0 &&
            (!skipCancelled || !_hasCancelled(intOf(c['receipt_id']))))
        .toList();
  }

  List<Row> _busyHours(int truckId, String period) {
    final counts = <int, int>{};
    for (final c in _periodCheckouts(truckId, period)) {
      final hour = int.parse('${c['created_at']}'.substring(11, 13));
      counts[hour] = (counts[hour] ?? 0) + 1;
    }
    return [for (final hour in (counts.keys.toList()..sort())) {'hour': hour, 'orders': counts[hour]}];
  }

  Row _insights(int truckId, String period) {
    final list = _periodCheckouts(truckId, period);
    final perUser = <dynamic, int>{};
    for (final c in _periodCheckouts(truckId, period, skipCancelled: false)) {
      perUser[c['user_id']] = (perUser[c['user_id']] ?? 0) + 1;
    }
    final totalCents = list.fold<int>(0, (s, c) => s + cents(c['total_amount']));
    return {
      'customers': list.map((c) => c['user_id']).toSet().length,
      'orders': list.length,
      'avg_order': list.isEmpty ? '0.00' : money(roundDiv(totalCents, list.length)),
      'promo_orders': '${list.where((c) => cents(c['promo_discount']) > 0).length}',
      'promo_discount': money(list.fold<int>(0, (s, c) => s + cents(c['promo_discount']))),
      'rewards_used': '${list.fold<int>(0, (s, c) => s + intOf(c['reward_redeemed']))}',
      'reward_discount': money(list.fold<int>(0, (s, c) => s + cents(c['discount_amount']))),
      'repeat_customers': perUser.values.where((n) => n > 1).length,
    };
  }

  Row _truckBestSellers(int truckId) {
    final byQty = <Row>[];
    for (final p in _products.where((p) => p['truck_id'] == truckId)) {
      final sold = _orders.where((o) => o['product_id'] == p['product_id'] && o['status'] != 'cancelled');
      final revenue = sold.fold<int>(0, (s, o) => s + intOf(o['quantity']) * cents(o['unit_price']));
      final profit = sold.fold<int>(0, (s, o) => s + intOf(o['quantity']) * (cents(o['unit_price']) - cents(o['unit_cost'])));
      byQty.add({
        'product_id': p['product_id'], 'name': p['name'], 'price': p['price'], 'cost_price': p['cost_price'],
        'calories': p['calories'], 'qty_sold': '${sold.fold<int>(0, (s, o) => s + intOf(o['quantity']))}',
        'total_revenue': money(revenue), 'total_profit': money(profit),
      });
    }
    stableSort<Row>(byQty, (a, b) {
      final c = intOf(b['qty_sold']).compareTo(intOf(a['qty_sold']));
      return c != 0 ? c : cents(b['total_revenue']).compareTo(cents(a['total_revenue']));
    });
    final byRevenue = [...byQty];
    stableSort<Row>(byRevenue, (a, b) => cents(b['total_revenue']).compareTo(cents(a['total_revenue'])));
    return {'by_qty': byQty, 'by_revenue': byRevenue};
  }

  Row _adminDashboard() {
    final truckId = _adminTruckId;
    final period = _get['period'] ?? 'week';
    final list = [
      for (final order in _truckOrders(truckId))
        {...order, 'has_screenshot': '${order['payment_screenshot'] ?? ''}'.isNotEmpty}..remove('payment_screenshot'),
    ];
    return _ok({
      'truck': _truckWithRating(truckId),
      'profit': _profitDashboard(truckId, period),
      'best_sellers': _truckBestSellers(truckId),
      'orders': list,
      'products': _byTruck(truckId),
      'meal_link': 'pickandbite://meal/', // the app adds each meal's id
      'meal_ratings': _mealRatings(truckId),
      'meal_reviews': _truckMealReviews(truckId),
      'promos': _promosOf(truckId),
      'issues': _truckIssues(truckId),
      'hours': _busyHours(truckId, period),
      'insights': _insights(truckId, period),
      'review_summary': _reviewSummary(truckId),
      'reviews': _without(_truckReviews(truckId), ['university_id', 'user_id']),
      'loyalty': _truckLoyaltyStats(truckId),
    });
  }

  Row _adminOrderStatus() {
    final result = _changeOrderStatus(_int(_post['receipt_id']), _text('status', 20));
    return _ok({'stamp_awarded': result['stamp_awarded']});
  }

  Row _adminPickup() {
    final receiptId = _int(_post['receipt_id']);
    final order = _receiptDetails(receiptId);
    if (order == null || intOf(order['truck_id']) != _adminTruckId) throw _Fail('This order is not for your truck.', 404);
    if ('${order['pickup_code']}' != _text('code', 6)) throw _Fail('This pickup code does not match the order.', 409);
    final result = _changeOrderStatus(receiptId, 'collected');
    return _ok({
      'receipt_id': receiptId,
      'student_name': order['user_name'],
      'items': [for (final i in order['items'] as List) '${i['quantity']} × ${i['product_name']}'],
      'total_amount': order['total_amount'],
      'stamp_awarded': result['stamp_awarded'],
    });
  }

  Row _adminToggleOpen() {
    _toggleOpen(_adminTruckId, _int(_post['is_open']));
    return _ok();
  }

  Row _adminSaveProduct() {
    final productId = _int(_post['product_id']);
    final calories = _text('calories', 6);
    final data = {
      'name': _text('name', 140),
      'description': _text('description'),
      'price': (_float(_post['price']) * 100).round(),
      'cost_price': (_float(_post['cost_price']) * 100).round(),
      'category': _text('category', 60),
      'is_available': _flag(_post['is_available']) ? 1 : 0,
      'is_vegetarian': _flag(_post['is_vegetarian']) ? 1 : 0,
      'is_spicy': _flag(_post['is_spicy']) ? 1 : 0,
    };
    if (data['name'] == '' || (data['price'] as int) <= 0) throw _Fail('Enter a name and a price above zero.');
    if ((data['cost_price'] as int) < 0 || (calories.isNotEmpty && !RegExp(r'^\d+$').hasMatch(calories))) {
      throw _Fail('Cost and calories cannot be negative.');
    }
    final values = {
      'name': data['name'], 'description': data['description'], 'price': money(data['price'] as int),
      'cost_price': money(data['cost_price'] as int), 'calories': calories.isEmpty ? null : int.parse(calories),
      'category': data['category'] == '' ? 'Main' : data['category'], 'is_available': data['is_available'],
      'is_vegetarian': data['is_vegetarian'], 'is_spicy': data['is_spicy'],
    };
    final truckId = _adminTruckId;
    if (productId > 0) {
      final p = _first(_products, (p) => p['product_id'] == productId && p['truck_id'] == truckId);
      p?.addAll(values);
      return _ok({'product_id': productId});
    }
    final id = db.insert('Product', 'product_id', {'truck_id': truckId, ...values, 'image': null, 'created_at': _now});
    return _ok({'product_id': id});
  }

  Row _adminDeleteProduct() {
    final productId = _int(_post['product_id']);
    final truckId = _adminTruckId;
    _products.removeWhere((p) => p['product_id'] == productId && p['truck_id'] == truckId);
    return _ok();
  }

  Row _adminRemovePhoto() {
    final p = _first(_products, (p) => p['product_id'] == _int(_post['product_id']) && p['truck_id'] == _adminTruckId);
    p?['image'] = null;
    return _ok();
  }

  Row _adminSavePromo() {
    var code = _text('code', 30).toUpperCase();
    final percent = _int(_post['percent']);
    final start = _clock24(_text('start_time', 5)), end = _clock24(_text('end_time', 5));
    final truckId = _adminTruckId;
    String? error;
    if (code.isNotEmpty && !RegExp(r'^[A-Z0-9_-]{3,30}$').hasMatch(code)) {
      error = 'Use 3 to 30 letters or digits for the code.';
    } else if (percent < 1 || percent > 90) {
      error = 'Choose a discount from 1 to 90 percent.';
    } else if (code.isEmpty && (start == null || end == null)) {
      error = 'A happy hour needs a start and an end time.';
    } else if ((start == null) != (end == null)) {
      error = 'Give both a start and an end time, or neither.';
    } else if (code.isNotEmpty && _promos.any((p) => p['truck_id'] == truckId && '${p['code'] ?? ''}'.toUpperCase() == code)) {
      error = 'You already have a promo with this code.';
    }
    if (error != null) throw _Fail(error);
    db.insert('Promo', 'promo_id', {
      'truck_id': truckId, 'code': code.isEmpty ? null : code, 'percent': percent, 'start_time': start, 'end_time': end,
      'is_active': 1, 'created_at': _now,
    });
    return _ok();
  }

  Row _adminPromoActive() {
    _first(_promos, (p) => p['promo_id'] == _int(_post['promo_id']) && p['truck_id'] == _adminTruckId)?['is_active'] =
        _flag(_post['is_active']) ? 1 : 0;
    return _ok();
  }

  Row _adminDeletePromo() {
    final truckId = _adminTruckId;
    _promos.removeWhere((p) => p['promo_id'] == _int(_post['promo_id']) && p['truck_id'] == truckId);
    return _ok();
  }

  Row _adminCalories() {
    final ingredients = _text('ingredients', 500);
    if (ingredients.isEmpty) throw _Fail('Type some ingredients, like "150g chicken, 1 bun, 1 tbsp mayo".');
    return _ok(_estimateCalories(ingredients));
  }

  Row _adminSaveCalories() {
    final productId = _int(_post['product_id']);
    final calories = _post.containsKey('calories') ? _int(_post['calories']) : -1;
    final p = _productRow(productId);
    if (p == null || intOf(p['truck_id']) != _adminTruckId || calories < 0) throw _Fail('Choose one of your menu items.', 404);
    p['calories'] = max(0, calories);
    return _ok();
  }

  Row _adminLoyalty() {
    final value = _post.containsKey('loyalty_threshold') ? _int(_post['loyalty_threshold']) : _defaultLoyaltyThreshold;
    _truckRow(_adminTruckId)?['loyalty_threshold'] = max(1, min(30, value));
    return _ok();
  }

  Row _adminPrepTime() {
    final value = _post.containsKey('prep_minutes') ? _int(_post['prep_minutes']) : _defaultPrepMinutes;
    _truckRow(_adminTruckId)?['prep_minutes'] = _clampPrep(value);
    return _ok();
  }

  /// The Instapay screenshot of an order (only this run's uploads; the demo does not keep pictures).
  http.Response _screenshot() {
    final receiptId = _int(_get['receipt_id']);
    final c = _checkoutRow(receiptId);
    final allowed = _session['super_admin'] != null || (_truckAdmin != null && c != null && intOf(c['truck_id']) == _adminTruckId);
    final bytes = _screenshots[receiptId];
    if (!allowed || bytes == null) {
      return http.Response.bytes(utf8.encode('{"ok":false,"error":"Screenshot not found."}'), 404,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }
    return http.Response.bytes(bytes, 200, headers: {'content-type': 'image/jpeg'});
  }

  // ================================================================ super admin

  Row _superDashboard() {
    final checkouts = <Row>[];
    for (final c in _checkouts) {
      final t = _truckRow(intOf(c['truck_id']));
      final u = _userRow(intOf(c['user_id']));
      final orders = _ordersOf(intOf(c['receipt_id']));
      if (t == null || u == null || orders.isEmpty) continue;
      checkouts.add({
        ...c, 'truck_name': t['name'], 'truck_emoji': t['emoji'], 'student_name': u['full_name'],
        'university_id': u['university_id'], 'status': _maxText(orders.map((o) => o['status'])),
      });
    }
    stableSort<Row>(checkouts, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    final admins = <Row>[
      for (final a in db.table('TruckAdmin'))
        if (_truckRow(intOf(a['truck_id'])) case final t?)
          {
            'admin_id': a['admin_id'], 'truck_id': a['truck_id'], 'username': a['username'], 'full_name': a['full_name'],
            'email': a['email'], 'truck_name': t['name'], 'emoji': t['emoji'], 'is_open': t['is_open'], 'cuisine': t['cuisine'],
          },
    ]..sort((a, b) => intOf(a['truck_id']).compareTo(intOf(b['truck_id'])));
    final users = [
      for (final u in _users)
        {
          'user_id': u['user_id'], 'full_name': u['full_name'], 'university_id': u['university_id'], 'email': u['email'],
          'phone': u['phone'], 'created_at': u['created_at'],
          'order_count': _checkouts.where((c) => c['user_id'] == u['user_id']).length,
        },
    ];
    stableSort<Row>(users, (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return _ok({
      'stats': {
        'total_users': _users.length,
        'total_trucks': _trucks.length,
        'open_trucks': _trucks.where((t) => t['is_open'] == 1).length,
        'total_orders': _checkouts.length,
        'total_revenue': money(_checkouts.fold<int>(0, (s, c) => s + cents(c['total_amount']))),
        'total_reviews': _reviewRows.length,
      },
      'trucks': _trucksWithRatings(),
      'admins': admins,
      'checkouts': _without(checkouts.take(25).toList(), ['payment_screenshot']),
      'users': users,
    });
  }

  Row _superToggleTruck() {
    _toggleOpen(_int(_post['truck_id']), _int(_post['is_open']));
    return _ok();
  }

  Row _superCreateTruck() {
    final location = _text('location', 120);
    final data = {
      'name': _text('name', 120),
      'cuisine': _text('cuisine', 80),
      'emoji': _text('emoji', 8),
      'description': _text('description', 500),
      'location': location.isEmpty ? 'Main Plaza' : location,
    };
    if (data['name'] == '' || data['cuisine'] == '') throw _Fail('Enter a truck name and a cuisine.');
    final prep = _post.containsKey('prep_minutes') ? _int(_post['prep_minutes']) : _defaultPrepMinutes;
    db.insert('Truck', 'truck_id', {
      'name': data['name'], 'cuisine': data['cuisine'], 'emoji': data['emoji']!.isEmpty ? '🚚' : data['emoji'],
      'description': data['description'], 'location': data['location'], 'is_open': 1,
      'loyalty_threshold': _defaultLoyaltyThreshold, 'prep_minutes': _clampPrep(prep), 'created_at': _now,
    });
    return _ok();
  }
}
