// The demo build's server inside the app (lib/demo): sample data, orders that move on by themselves, saving.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pick_and_bite/demo/demo_db.dart';
import 'package:pick_and_bite/demo/demo_server.dart';
import 'package:pick_and_bite/screens/meal.dart' show mealIdFromLink;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final seed = File('assets/demo/seed.json').readAsStringSync();
  var now = DateTime(2027, 3, 10, 13, 0);
  late DemoServer server;

  Future<Map<String, dynamic>> call(String action, [Map<String, String> params = const {}, bool post = false]) async {
    final reply = await server.handle(post ? 'POST' : 'GET', action, query: post ? const {} : params, body: post ? params : const {});
    return jsonDecode(utf8.decode(reply.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> post(String action, [Map<String, String> params = const {}]) => call(action, params, true);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2027, 3, 10, 13, 0);
    final db = await DemoDb.open(now: now, seedJson: seed, prefs: await SharedPreferences.getInstance());
    server = DemoServer(db, clock: () => now);
  });

  test('the sample data is moved up to today', () async {
    final data = jsonDecode(seed) as Map<String, dynamic>;
    final exported = parseSqlTime('${data['exported_at']}');
    final newest = [for (final c in data['tables']['Checkout'] as List) parseSqlTime('${c['created_at']}')]
        .reduce((a, b) => a.isAfter(b) ? a : b);
    await post('login', {'role': 'super_admin', 'identifier': 'superadmin', 'password': 'password123'});
    final dashboard = await call('super_dashboard');
    final shown = parseSqlTime('${(dashboard['checkouts'] as List).first['created_at']}');
    expect(wallClock(now).difference(shown), exported.difference(newest));
  });

  test('a wrong password is refused and the sample accounts sign in', () async {
    final wrong = await server.handle('POST', 'login', body: {'role': 'user', 'identifier': 'student1@msa.edu.eg', 'password': 'nope'});
    expect(wrong.statusCode, 401);
    for (final entry in demoLogins.entries) {
      final reply = await post('login', {'role': entry.key, 'identifier': entry.value.$1, 'password': entry.value.$2});
      expect(reply['ok'], true, reason: entry.key);
      expect(reply['me']['role'], entry.key);
    }
  });

  test('an order moves on by itself and earns a stamp', () async {
    await post('login', {'role': 'user', 'identifier': 'student1@msa.edu.eg', 'password': 'password123'});
    final wallet = await call('wallet');
    expect(wallet['balance'], greaterThan(0)); // demo money to try the wallet

    expect((await post('cart_add', {'product_id': '6', 'quantity': '2'}))['cart_count'], 2);
    final checkout = await call('checkout', {'promo': 'welcome10'});
    expect(checkout['promo']['percent'], 10);
    final placed = await post('checkout_place', {'pickup_time': '1:30 PM', 'payment_method': 'wallet', 'promo_code': 'WELCOME10'});
    final id = placed['receipt_id'];
    expect(id, isA<int>());

    Future<String> status() async {
      final watch = await call('order_watch');
      return '${(watch['orders'] as List).firstWhere((o) => o['receipt_id'] == id)['order_status']}';
    }

    expect(await status(), 'pending');
    now = now.add(demoPreparingAfter);
    expect(await status(), 'preparing');
    now = now.add(demoReadyAfter - demoPreparingAfter);
    expect(await status(), 'ready');
    now = now.add(demoCollectedAfter - demoReadyAfter);
    expect(await status(), 'collected');
    final receipt = await call('receipt', {'receipt_id': '$id'});
    expect(receipt['receipt']['order_status'], 'collected');
    final cards = (await call('profile'))['loyalty'] as List;
    expect(cards.any((c) => c['truck_id'] == 2 && c['stamps'] >= 1), true);
  });

  test('a truck admin changing an order stops the timer', () async {
    await post('login', {'role': 'user', 'identifier': 'student1@msa.edu.eg', 'password': 'password123'});
    await post('cart_add', {'product_id': '1'});
    final id = (await post('checkout_place', {'pickup_time': '1:30 PM', 'payment_method': 'cash'}))['receipt_id'];
    await post('login', {'role': 'truck_admin', 'identifier': 'admin_smash', 'password': 'password123'});
    expect((await post('admin_order_status', {'receipt_id': '$id', 'status': 'preparing'}))['ok'], true);
    now = now.add(const Duration(hours: 1));
    final orders = (await call('admin_dashboard'))['orders'] as List;
    expect(orders.firstWhere((o) => o['receipt_id'] == id)['status'], 'preparing');
  });

  test('changes are saved on the phone and survive a restart', () async {
    await post('login', {'role': 'user', 'identifier': 'nourhan@msa.edu.eg', 'password': 'password123'});
    await post('cart_add', {'product_id': '31', 'quantity': '3'});
    final reopened = DemoServer(await DemoDb.open(now: now, prefs: await SharedPreferences.getInstance()), clock: () => now);
    final cart = jsonDecode(utf8.decode((await reopened.handle('GET', 'cart')).bodyBytes)) as Map<String, dynamic>;
    expect(cart['me']['email'], 'nourhan@msa.edu.eg');
    expect(cart['cart_count'], 3);

    await DemoDb.forget(await SharedPreferences.getInstance());
    final fresh = DemoServer(await DemoDb.open(now: now, seedJson: seed, prefs: await SharedPreferences.getInstance()));
    final guest = jsonDecode(utf8.decode((await fresh.handle('GET', 'cart')).bodyBytes)) as Map<String, dynamic>;
    expect(guest['me'], isNull);
  });

  test('meal links open in the app, the chatbot and calorie calculator answer', () async {
    final meal = await call('meal', {'product_id': '31'});
    expect(mealIdFromLink('${meal['share_url']}'), 31);
    final chat = await post('chat', {'message': 'عايز بطاطس تحت ٨٠ جنيه'});
    expect(chat['intent'], 'food_search');
    expect(chat['filters']['max_price'], 80);
    expect((chat['items'] as List).every((i) => num.parse('${i['price']}') <= 80), true);
    await post('login', {'role': 'truck_admin', 'identifier': 'admin_smash', 'password': 'password123'});
    final calories = await post('admin_calories', {'ingredients': '150g chicken, 1 bun, 1 tbsp mayo'});
    expect(calories['total_calories'], 278 + 150 + 102);
    final photo = await server.handle('POST', 'admin_product_photo', body: {'product_id': '1'});
    expect(photo.statusCode, 400);
  });
}
