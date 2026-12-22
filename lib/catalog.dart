// Restaurants and their menus: the browsing rules, kept apart from the screens so they can be tested.
// A restaurant is a food truck; every product belongs to exactly one truck through its truck_id.
import 'api.dart';
import 'i18n.dart';

/// The "everything" choice in the cuisine and menu-category filters.
const everything = 'all';

/// Only the items of this restaurant. The server already sends only these; this makes sure
/// an item can never show up under the wrong restaurant.
List<Json> menuOf(int truckId, List<Json> products) => products.where((product) => n(product['truck_id']).toInt() == truckId).toList();

/// The menu's categories, in the order the menu lists them.
List<String> menuCategories(List<Json> menu) => {for (final product in menu) '${product['category']}'}.toList();

/// Items of one category, or the whole menu for [everything].
List<Json> inCategory(List<Json> menu, String category) =>
    category == everything ? menu : menu.where((product) => '${product['category']}' == category).toList();

/// Names of the dishes a restaurant sells right now (the server joins them with |).
List<String> dishesOf(Json truck) => '${truck['dishes'] ?? ''}'.split('|').where((dish) => dish.trim().isNotEmpty).toList();

/// The words of a search, lower case. Each can be English or Arabic.
List<String> searchWords(String query) => query.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

/// A search word and the English words it can stand for (بطاطس also finds fries).
List<String> _meanings(String word) => [word, ...foodSynonyms(word)];

bool _mentions(String text, String word) => _meanings(word).any(text.contains);

String _about(Json truck) => [
      truck['name'],
      truck['cuisine'],
      arabicFor('${truck['cuisine']}'),
      truck['description'],
      truck['location'],
      truck['dishes'],
    ].whereType<Object>().join(' ').toLowerCase();

/// Restaurants that match every search word (in the name, cuisine in either language, description,
/// location or a dish), are of [cuisine] and, with [openOnly], take orders now. Keeps the server's order.
List<Json> findRestaurants(List<Json> trucks, {String query = '', String cuisine = everything, bool openOnly = false}) {
  final words = searchWords(query);
  return trucks.where((truck) {
    if (cuisine != everything && '${truck['cuisine']}' != cuisine) return false;
    if (openOnly && !yes(truck['is_open'])) return false;
    final about = _about(truck);
    return words.every((word) => _mentions(about, word));
  }).toList();
}

/// The first dish that a search found, when the restaurant's own name does not mention it,
/// so a card can say why it is in the results.
String? dishFound(Json truck, String query) {
  final words = searchWords(query);
  if (words.isEmpty) return null;
  final name = '${truck['name']} ${truck['cuisine']}'.toLowerCase();
  if (words.every((word) => _mentions(name, word))) return null;
  for (final dish in dishesOf(truck)) {
    if (words.any((word) => _mentions(dish.toLowerCase(), word))) return dish;
  }
  return null;
}

/// Cuisines with the emoji of their first truck, for the filter chips.
Map<String, String> cuisineEmojis(List<Json> trucks, List<dynamic> cuisines) => {
      for (final cuisine in cuisines)
        '$cuisine': '${trucks.firstWhere((truck) => truck['cuisine'] == cuisine, orElse: () => const {'emoji': '🍽️'})['emoji']}',
    };

/// Minutes until an order is usually ready.
int prepMinutes(Json truck) {
  final minutes = n(truck['prep_minutes']).toInt();
  return minutes > 0 ? minutes : 12;
}

/// Orders waiting at the truck (new or being prepared).
int queueOf(Json truck) => n(truck['queue_orders']).toInt();

/// From this many orders waiting, a truck counts as busy.
const busyFrom = 4;

/// Minutes until a new order is ready: the usual time plus a share of it for each order ahead
/// (orders are made a few at a time), at most 90.
int readyMinutes(Json truck) {
  final prep = prepMinutes(truck);
  final perOrder = (prep / 4).ceil();
  return (prep + queueOf(truck) * perOrder).clamp(1, 90);
}

/// Diet filters on a menu: each one that is on must match.
List<Json> withDiet(List<Json> menu, {bool vegetarian = false, bool spicy = false, bool light = false}) => menu
    .where((product) =>
        (!vegetarian || yes(product['is_vegetarian'])) &&
        (!spicy || yes(product['is_spicy'])) &&
        (!light || (product['calories'] != null && n(product['calories']) < lightCalories)))
    .toList();

/// "Under 500 kcal".
const lightCalories = 500;

/// Where a meal's photo is served, or null when it has none.
String? photoUrl(Json product) {
  final image = '${product['image'] ?? ''}';
  if (image.isEmpty || !RegExp(r'^[a-f0-9]{32}\.(jpg|png|webp)$').hasMatch(image)) return null;
  return '${app.server}/public/uploads/products/$image';
}

const _dishEmoji = {
  'fries': '🍟',
  'burger': '🍔',
  'pizza': '🍕',
  'salad': '🥗',
  'latte': '☕',
  'coffee': '☕',
  'americano': '☕',
  'espresso': '☕',
  'matcha': '🍵',
  'croissant': '🥐',
  'bagel': '🥯',
  'taco': '🌮',
  'nachos': '🌮',
  'chips': '🌮',
  'quesadilla': '🫓',
  'donut': '🍩',
  'churro': '🥖',
  'cookie': '🍪',
  'waffle': '🧇',
  'crepe': '🥞',
  'noodle': '🍜',
  'bao': '🥟',
  'edamame': '🫛',
  'juice': '🧃',
  'smoothie': '🥤',
  'acai': '🫐',
  'shawarma': '🌯',
  'wrap': '🌯',
  'koshary': '🍲',
  'hawawshi': '🥙',
  'pasta': '🍝',
  'alfredo': '🍝',
  'garlic bread': '🥖',
  'bowl': '🥣',
  'chicken': '🍗',
  'tender': '🍗',
  'wings': '🍗',
  'cola': '🥤',
  'soda': '🥤',
  'water': '💧',
  'lemonade': '🍋',
};

const _categoryEmoji = {
  'Burgers': '🍔',
  'Sides': '🍟',
  'Drinks': '🥤',
  'Sandwiches': '🥪',
  'Chicken': '🍗',
  'Wraps': '🌯',
  'Main': '🍽️',
  'Breakfast': '🍳',
  'Boxes': '🍱',
  'Pizza': '🍕',
  'Pasta': '🍝',
  'Salads': '🥗',
  'Bowls': '🥣',
  'Coffee': '☕',
  'Bakery': '🥐',
  'Tacos': '🌮',
  'Quesadillas': '🫓',
  'Desserts': '🍰',
  'Savory Crepes': '🥞',
  'Sweet Crepes': '🥞',
  'Waffles': '🧇',
  'Noodles': '🍜',
  'Bao': '🥟',
  'Juices': '🧃',
  'Smoothies': '🥤',
  'Donuts': '🍩',
};

/// The picture of a dish: from its name, else its category, else its truck.
String foodEmoji(Json product, [dynamic truckEmoji]) {
  final name = '${product['name']}'.toLowerCase();
  for (final entry in _dishEmoji.entries) {
    if (name.contains(entry.key)) return entry.value;
  }
  return _categoryEmoji['${product['category']}'] ?? '${truckEmoji ?? product['truck_emoji'] ?? '🍽️'}';
}
