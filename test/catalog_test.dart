// The restaurant-to-food rules: menus, categories, search and filters.
import 'package:flutter_test/flutter_test.dart';
import 'package:pick_and_bite/api.dart';
import 'package:pick_and_bite/catalog.dart';

// MySQL sends some ids as text, so the samples mix both.
final burgers = <String, dynamic>{
  'truck_id': 1,
  'name': 'Campus Smash Burgers',
  'cuisine': 'Burgers',
  'emoji': '🍔',
  'description': 'Juicy smashed beef patties and crispy golden fries.',
  'location': 'Engineering Gate',
  'is_open': 1,
  'prep_minutes': 12,
  'dishes': 'Classic Smash Burger|Crispy Fries|Cola',
};
final koshary = <String, dynamic>{
  'truck_id': '3',
  'name': 'El-Koshary Express',
  'cuisine': 'Egyptian',
  'emoji': '🍲',
  'description': 'Authentic Egyptian koshary and hawawshi.',
  'location': 'Main Library Plaza',
  'is_open': '1',
  'prep_minutes': '8',
  'dishes': 'Koshary Bowl|Hawawshi|Spiced Fries',
};
final donuts = <String, dynamic>{
  'truck_id': 12,
  'name': 'Sweet Bite Donuts',
  'cuisine': 'Desserts',
  'emoji': '🍩',
  'description': 'Glazed artisan donuts and churros.',
  'location': 'Main Gate',
  'is_open': 0,
  'dishes': 'Glazed Donut|Churros',
};
final trucks = [burgers, koshary, donuts];

final products = <Json>[
  {'product_id': 1, 'truck_id': 1, 'name': 'Classic Smash Burger', 'category': 'Burgers'},
  {'product_id': 2, 'truck_id': '1', 'name': 'Crispy Fries', 'category': 'Sides'},
  {'product_id': 3, 'truck_id': 1, 'name': 'Double Smash', 'category': 'Burgers'},
  {'product_id': 4, 'truck_id': 1, 'name': 'Cola', 'category': 'Drinks'},
  {'product_id': 10, 'truck_id': 3, 'name': 'Koshary Bowl', 'category': 'Main'},
  {'product_id': 11, 'truck_id': '3', 'name': 'Spiced Fries', 'category': 'Sides'},
  {'product_id': 20, 'truck_id': 12, 'name': 'Glazed Donut', 'category': 'Donuts'},
];

List<String> names(List<Json> list) => [for (final item in list) '${item['name']}'];

void main() {
  setUp(() => app.lang = 'en');

  group('every dish belongs to one restaurant', () {
    test("a restaurant's menu has only its own dishes", () {
      expect(names(menuOf(1, products)), ['Classic Smash Burger', 'Crispy Fries', 'Double Smash', 'Cola']);
      expect(names(menuOf(3, products)), ['Koshary Bowl', 'Spiced Fries']);
    });

    test('a dish from another restaurant is left out even if the server sends it', () {
      final mixed = [
        ...products.where((p) => p['truck_id'] == 12),
        {'product_id': 99, 'truck_id': 1, 'name': 'Stray'}
      ];
      expect(names(menuOf(12, mixed)), ['Glazed Donut']);
    });

    test('the menus split the dishes with no dish in two places and none lost', () {
      final menus = [for (final truck in trucks) menuOf(n(truck['truck_id']).toInt(), products)];
      final ids = [
        for (final menu in menus)
          for (final dish in menu) dish['product_id']
      ];
      expect(ids.length, products.length);
      expect(ids.toSet().length, products.length);
    });

    test('a restaurant with no dishes has an empty menu', () {
      expect(menuOf(42, products), isEmpty);
    });
  });

  group('menu categories', () {
    final menu = menuOf(1, products);

    test('are listed once each, in menu order', () {
      expect(menuCategories(menu), ['Burgers', 'Sides', 'Drinks']);
    });

    test('filter the menu, and "all" keeps everything', () {
      expect(names(inCategory(menu, 'Burgers')), ['Classic Smash Burger', 'Double Smash']);
      expect(names(inCategory(menu, everything)), names(menu));
      expect(inCategory(menu, 'Pizza'), isEmpty);
    });
  });

  group('finding restaurants', () {
    List<String> find({String query = '', String cuisine = everything, bool openOnly = false}) =>
        names(findRestaurants(trucks, query: query, cuisine: cuisine, openOnly: openOnly));

    test('no search and no filter shows every restaurant in the server order', () {
      expect(find(), ['Campus Smash Burgers', 'El-Koshary Express', 'Sweet Bite Donuts']);
    });

    test('by name, case does not matter', () {
      expect(find(query: 'KOSHARY'), ['El-Koshary Express']);
    });

    test('by location and description', () {
      expect(find(query: 'library'), ['El-Koshary Express']);
      expect(find(query: 'churros'), ['Sweet Bite Donuts']);
    });

    test('by a dish on the menu', () {
      expect(find(query: 'fries'), ['Campus Smash Burgers', 'El-Koshary Express']);
      expect(find(query: 'hawawshi'), ['El-Koshary Express']);
    });

    test('every word must match', () {
      expect(find(query: 'spiced fries'), ['El-Koshary Express']);
      expect(find(query: 'fries donut'), isEmpty);
    });

    test('in Arabic, by food word or cuisine name', () {
      expect(find(query: 'بطاطس'), ['Campus Smash Burgers', 'El-Koshary Express']);
      expect(find(query: 'برجر'), ['Campus Smash Burgers']);
      expect(find(query: 'حلويات'), ['Sweet Bite Donuts']);
      expect(find(query: 'مصري'), ['El-Koshary Express']);
    });

    test('by cuisine', () {
      expect(find(cuisine: 'Egyptian'), ['El-Koshary Express']);
      expect(find(cuisine: 'Pizza'), isEmpty);
    });

    test('only open ones', () {
      expect(find(openOnly: true), ['Campus Smash Burgers', 'El-Koshary Express']);
    });

    test('search, cuisine and open filters together', () {
      expect(find(query: 'fries', cuisine: 'Burgers', openOnly: true), ['Campus Smash Burgers']);
      expect(find(query: 'donut', openOnly: true), isEmpty);
    });

    test('a card says which dish the search found', () {
      expect(dishFound(burgers, 'fries'), 'Crispy Fries');
      expect(dishFound(burgers, 'burger'), isNull); // the name already says it
      expect(dishFound(burgers, ''), isNull);
      expect(dishFound(koshary, 'بطاطس'), 'Spiced Fries');
    });
  });

  test('cuisine chips use the emoji of a truck of that cuisine', () {
    expect(cuisineEmojis(trucks, ['Burgers', 'Desserts', 'Pizza']), {'Burgers': '🍔', 'Desserts': '🍩', 'Pizza': '🍽️'});
  });

  test('pickup time falls back to 12 minutes', () {
    expect(prepMinutes(burgers), 12);
    expect(prepMinutes(koshary), 8);
    expect(prepMinutes(donuts), 12);
  });

  test('a dish picture comes from its name, then category, then truck', () {
    expect(foodEmoji({'name': 'Crispy Fries', 'category': 'Sides'}), '🍟');
    expect(foodEmoji({'name': 'House Special', 'category': 'Drinks'}), '🥤');
    expect(foodEmoji({'name': 'House Special', 'category': 'Other'}, '🚚'), '🚚');
  });

  group('busy trucks', () {
    test('an empty queue keeps the usual time', () {
      expect(readyMinutes({'prep_minutes': 12}), 12);
      expect(readyMinutes({'prep_minutes': 12, 'queue_orders': 0}), 12);
    });
    test('each order ahead adds a quarter of the usual time', () {
      expect(readyMinutes({'prep_minutes': 12, 'queue_orders': 3}), 21);
      expect(readyMinutes({'prep_minutes': '10', 'queue_orders': '2'}), 16);
    });
    test('the wait never shows more than 90 minutes', () {
      expect(readyMinutes({'prep_minutes': 60, 'queue_orders': 40}), 90);
    });
  });

  group('diet filters', () {
    final menu = <Json>[
      {'name': 'Fries', 'is_vegetarian': 1, 'is_spicy': 0, 'calories': 320},
      {'name': 'Cheese Fries', 'is_vegetarian': '1', 'is_spicy': '1', 'calories': 610},
      {'name': 'Hot Tenders', 'is_vegetarian': 0, 'is_spicy': 1, 'calories': 480},
      {'name': 'Cola', 'is_vegetarian': 1, 'is_spicy': 0, 'calories': null},
    ];
    test('no filter keeps the whole menu', () => expect(names(withDiet(menu)).length, 4));
    test('vegetarian', () => expect(names(withDiet(menu, vegetarian: true)), ['Fries', 'Cheese Fries', 'Cola']));
    test('filters add up', () => expect(names(withDiet(menu, vegetarian: true, spicy: true)), ['Cheese Fries']));
    test('light leaves out meals without calories', () => expect(names(withDiet(menu, light: true)), ['Fries', 'Hot Tenders']));
  });

  test('a photo link only for a stored file name', () {
    app.server = 'http://10.0.2.2/msa-pickup';
    expect(photoUrl({'image': '0123456789abcdef0123456789abcdef.jpg'}),
        'http://10.0.2.2/msa-pickup/public/uploads/products/0123456789abcdef0123456789abcdef.jpg');
    expect(photoUrl({'image': null}), isNull);
    expect(photoUrl({'image': '../../index.php'}), isNull);
  });
}
