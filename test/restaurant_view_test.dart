// The restaurant page shows only its own dishes, by category, in English and Arabic.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pick_and_bite/api.dart';
import 'package:pick_and_bite/screens/browse.dart';

Json reply() => {
      'truck': {
        'truck_id': 1,
        'name': 'Campus Smash Burgers',
        'cuisine': 'Burgers',
        'emoji': '🍔',
        'description': 'Juicy smashed beef patties.',
        'location': 'Engineering Gate',
        'is_open': 1,
        'prep_minutes': 12,
        'loyalty_threshold': 8,
        'avg_rating': '4.8',
        'review_count': 4,
      },
      'products': [
        {'product_id': 1, 'truck_id': 1, 'name': 'Classic Smash', 'price': '135.00', 'category': 'Burgers', 'is_available': 1},
        {'product_id': 2, 'truck_id': 1, 'name': 'Crispy Fries', 'price': '45.00', 'category': 'Sides', 'is_available': 1},
        {'product_id': 3, 'truck_id': 1, 'name': 'Cola', 'price': '25.00', 'category': 'Drinks', 'is_available': 0},
        // Belongs to another truck: must never show here.
        {'product_id': 9, 'truck_id': 3, 'name': 'Koshary Bowl', 'price': '60.00', 'category': 'Main', 'is_available': 1},
      ],
      'best_seller_ids': [1],
      'loyalty': null,
    };

Future<void> showRestaurant(WidgetTester tester, {String lang = 'en'}) async {
  app.lang = lang;
  tester.view.physicalSize = const Size(1000, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: Locale(lang),
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(body: RestaurantView(1, reply())),
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => app.lang = 'en');

  testWidgets("shows the restaurant and only its own dishes", (tester) async {
    await showRestaurant(tester);
    expect(find.text('Campus Smash Burgers'), findsOneWidget);
    expect(find.text('Classic Smash'), findsOneWidget);
    expect(find.text('Crispy Fries'), findsOneWidget);
    expect(find.text('Cola'), findsOneWidget);
    expect(find.text('Koshary Bowl'), findsNothing);
    expect(find.text('Ready in ~12 min'), findsWidgets);
    expect(find.text('Best seller'), findsOneWidget);
    expect(find.text('Sold out'), findsOneWidget);
  });

  testWidgets('a category chip shows only that category', (tester) async {
    await showRestaurant(tester);
    await tester.tap(find.text('Sides').first);
    await tester.pumpAndSettle();
    expect(find.text('Crispy Fries'), findsOneWidget);
    expect(find.text('Classic Smash'), findsNothing);
    expect(find.text('Koshary Bowl'), findsNothing);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Classic Smash'), findsOneWidget);
  });

  testWidgets('in Arabic the page reads right to left', (tester) async {
    await showRestaurant(tester, lang: 'ar');
    expect(Directionality.of(tester.element(find.text('Classic Smash'))), TextDirection.rtl);
    expect(find.text('القائمة'), findsOneWidget);
    expect(find.text('أطباق جانبية'), findsWidgets);
    expect(find.text('Koshary Bowl'), findsNothing);
  });
}
