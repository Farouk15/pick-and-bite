// Shared meal links and QR codes: which meal they open.
import 'package:flutter_test/flutter_test.dart';
import 'package:pick_and_bite/screens/group.dart';
import 'package:pick_and_bite/screens/meal.dart';

void main() {
  test('the website link opens its meal', () {
    expect(mealIdFromLink('http://192.168.1.13/msa-pickup/index.php?page=meal&product_id=12'), 12);
    expect(mealIdFromLink('  https://pickandbite.example.com/index.php?product_id=7&page=meal  '), 7);
  });

  test('the app link opens its meal', () {
    expect(mealIdFromLink('pickandbite://meal/12'), 12);
  });

  test('a receipt QR gives the order and its pickup code', () {
    final pickup = pickupFromLink(pickupLink(21, '715752'));
    expect(pickup?.receiptId, 21);
    expect(pickup?.code, '715752');
    expect(pickupFromLink('pickandbite://pickup/21/12'), isNull);
    expect(pickupFromLink('pickandbite://meal/21'), isNull);
    expect(mealIdFromLink(pickupLink(21, '715752')), isNull);
  });

  test('a group invite gives its code', () {
    expect(groupCodeFromLink(groupLink('K7M2QX')), 'K7M2QX');
    expect(groupCodeFromLink('pickandbite://group/k7m2qx'), 'K7M2QX');
    expect(groupCodeFromLink('pickandbite://group/K7M2'), isNull);
    expect(groupCodeFromLink('pickandbite://group/K7M2QX/extra'), isNull);
    expect(groupCodeFromLink('pickandbite://meal/12'), isNull);
    expect(mealIdFromLink(groupLink('K7M2QX')), isNull);
  });

  test('other codes open nothing', () {
    expect(mealIdFromLink('http://192.168.1.13/msa-pickup/index.php?page=truck&truck_id=3'), isNull);
    expect(mealIdFromLink('pickandbite://meal/'), isNull);
    expect(mealIdFromLink('pickandbite://meal/abc'), isNull);
    expect(mealIdFromLink('http://example.com/?page=meal&product_id=-4'), isNull);
    expect(mealIdFromLink('hello'), isNull);
    expect(mealIdFromLink(''), isNull);
  });
}
