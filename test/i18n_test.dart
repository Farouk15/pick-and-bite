// English and Arabic.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pick_and_bite/api.dart';
import 'package:pick_and_bite/i18n.dart';
import 'package:pick_and_bite/i18n_ar.dart';
import 'package:pick_and_bite/ui.dart' show egp, plural, clockText;

void main() {
  tearDown(() => app.lang = 'en');

  test('English stays as written', () {
    expect(t('Add to cart'), 'Add to cart');
    expect(t('Order {id}', {'id': 7}), 'Order 7');
    expect(plural(1, 'order'), '1 order');
    expect(plural(3, 'order'), '3 orders');
    expect(egp(135), '135 EGP');
  });

  test('Arabic replaces texts and keeps the filled-in values', () {
    app.lang = 'ar';
    expect(t('Add to cart'), 'أضف إلى السلة');
    expect(t('Order {id}', {'id': 7}), 'طلب 7');
    expect(t('Burgers'), 'برجر');
    expect(egp(135), '135 ج.م');
    expect(clockText('06:30 PM'), '06:30 م');
  });

  test('Arabic counts use one, two and plural forms', () {
    app.lang = 'ar';
    expect(plural(1, 'order'), '1 طلب');
    expect(plural(2, 'order'), '2 طلبان');
    expect(plural(5, 'order'), '5 طلبات');
    expect(plural(12, 'order'), '12 طلب');
  });

  test('server messages with names are translated', () {
    app.lang = 'ar';
    expect(t('Crispy Fries added to your cart.'), 'أضفنا Crispy Fries إلى السلة.');
    expect(t('Your cart already has items from A. Clear cart to order from B?'), 'في سلتك أصناف من A. هل تفرغ السلة لتطلب من B؟');
    expect(t('This order is already collected.'), 'هذا الطلب مستلم بالفعل.');
  });

  test('a text without a translation falls back to English', () {
    app.lang = 'ar';
    expect(t('Campus Smash Burgers'), 'Campus Smash Burgers');
  });

  test('every text the app passes to t() has an Arabic translation', () {
    final single = RegExp(r"""(?<![\w.])t\(\s*'((?:[^'\\$]|\\.)*)'\s*[,)]""");
    final double = RegExp(r'''(?<![\w.])t\(\s*"((?:[^"\\$]|\\.)*)"\s*[,)]''');
    final choice = RegExp(r"""(?<![\w.])t\([^()'"]*\?\s*'([^'$]*)'\s*:\s*'([^'$]*)'\s*\)""");
    final missing = <String>{}, checked = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final source = file.readAsStringSync();
      for (final match in [...single.allMatches(source), ...double.allMatches(source), ...choice.allMatches(source)]) {
        for (var group = 1; group <= match.groupCount; group++) {
          final text = match.group(group)?.replaceAll(r"\'", "'");
          if (text == null || text.isEmpty) continue;
          checked.add(text);
          if (!arabicTexts.containsKey(text)) missing.add('$text  (${file.path})');
        }
      }
    }
    expect(checked.length, greaterThan(200), reason: 'the search for t() calls found too few to be working');
    expect(missing, isEmpty);
  });

  test('every counted word has Arabic forms', () {
    final counted = RegExp(r"""plural\([^;]*?,\s*'([a-z ]+)'""");
    final missing = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final match in counted.allMatches(file.readAsStringSync())) {
        if (!arabicPlurals.containsKey(match[1])) missing.add(match[1]!);
      }
    }
    expect(missing, isEmpty);
  });
}
