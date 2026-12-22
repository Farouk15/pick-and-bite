// The demo's food chatbot and calorie calculator: msa-pickup/app/Controllers/ChatbotController.php
// and app/Core/CalorieTable.php in Dart, rule-based, English and Arabic, with the same answers.
part of 'demo_server.dart';

const _synonymMap = <String, List<String>>{
  // Arabic -> English search terms
  'بطاطس': ['fries', 'potato'],
  'فرايز': ['fries'],
  'شيبس': ['fries'],
  'برجر': ['burger'],
  'برغر': ['burger'],
  'همبرجر': ['burger'],
  'فراخ': ['chicken'],
  'دجاج': ['chicken'],
  'بانيه': ['chicken', 'crispy'],
  'تندر': ['tenders', 'chicken'],
  'شاورما': ['shawarma'],
  'كشري': ['koshary'],
  'حواوشي': ['hawawshi'],
  'طعميه': ['taameya', 'falafel'],
  'طعمية': ['taameya', 'falafel'],
  'فلافل': ['taameya', 'falafel'],
  'بيتزا': ['pizza'],
  'مكرونه': ['pasta', 'noodles'],
  'مكرونة': ['pasta', 'noodles'],
  'باستا': ['pasta'],
  'نودلز': ['noodles'],
  'سلطه': ['salad', 'quinoa'],
  'سلطة': ['salad', 'quinoa'],
  'دايت': ['__LOW_CAL__'],
  'سعرات': ['__LOW_CAL__'],
  'كالوري': ['__LOW_CAL__'],
  'صحي': ['salad', 'quinoa', 'healthy'],
  'قهوه': ['coffee', 'latte', 'americano', 'espresso'],
  'قهوة': ['coffee', 'latte', 'americano', 'espresso'],
  'لاتيه': ['latte'],
  'ماتشا': ['matcha'],
  'كرواسون': ['croissant'],
  'كريب': ['crepe'],
  'وافل': ['waffle'],
  'تاكو': ['taco', 'birria'],
  'كساديا': ['quesadilla'],
  'دونات': ['donut'],
  'براوني': ['brownie'],
  'عصير': ['juice', 'smoothie', 'lemonade', 'karkadeh'],
  'سموذي': ['smoothie', 'shake'],
  'مانجو': ['mango'],
  'شوكولاته': ['chocolate', 'nutella'],
  'شوكولاتة': ['chocolate', 'nutella'],
  'جبنه': ['cheese', 'cheddar', 'mozzarella'],
  'جبنة': ['cheese', 'cheddar', 'mozzarella'],
  'حلويات': ['donut', 'churro', 'waffle', 'brownie', 'nutella', 'lotus', 'crepe'],
  'حلو': ['donut', 'churro', 'waffle', 'brownie', 'nutella', 'lotus', 'crepe'],
  'مشروب': ['juice', 'tea', 'cola', 'lemonade', 'karkadeh', 'water', 'coffee'],
  'مشروبات': ['juice', 'tea', 'cola', 'lemonade', 'karkadeh', 'water', 'coffee'],
  'شاي': ['tea'],

  // English colloquial / plural synonyms
  'fries': ['fries', 'sweet potato'],
  'chips': ['fries'],
  'burgers': ['burger'],
  'tenders': ['tenders', 'chicken'],
  'coffee': ['coffee', 'latte', 'americano'],
  'drinks': ['juice', 'tea', 'cola', 'lemonade', 'karkadeh', 'water', 'coffee'],
  'drink': ['juice', 'tea', 'cola', 'lemonade', 'karkadeh', 'water', 'coffee'],
  'dessert': ['donut', 'churro', 'waffle', 'brownie', 'nutella', 'lotus'],
  'desserts': ['donut', 'churro', 'waffle', 'brownie', 'nutella', 'lotus'],
  'sweet': ['donut', 'crepe', 'waffle', 'brownie', 'chocolate'],
  'sweets': ['donut', 'crepe', 'waffle', 'brownie', 'chocolate'],
  'healthy': ['salad', 'quinoa', 'tuna', 'baked', 'green'],
};

/// Words that ask for something, not for a food. Arabic is written without hamza on alef (see _normalize).
const _stopWords = <String>{
  'i', 'want', 'craving', 'crave', 'need', 'looking', 'look', 'for', 'some', 'a', 'an', 'the', 'food', 'please', 'find',
  'me', 'where', 'is', 'are', 'can', 'could', 'get', 'what', 'whats', "what's", 'which', 'who', 'show', 'give', 'any',
  'thing', 'things', 'stuff', 'eat', 'to', 'and', 'or', 'with', 'that', 'on', 'in', 'at', 'of', 'it', 'its', "it's",
  'campus', 'truck', 'trucks', 'meal', 'meals', 'dish', 'dishes', 'place', 'have', 'has', 'there', 'than', 'only',
  'also', 'like', 'would', "i'd", 'id', 'im', "i'm", 'my', 'you', 'your', 'do', 'does', 'recommend', 'suggest',
  'good', 'nice', 'today', 'ready', 'available', 'served', 'sell', 'sells', 'serve', 'serves', 'lunch', 'dinner', 'breakfast',
  'snack', 'one', 'ones', 'something', 'option', 'options',
  'عايز', 'عاوز', 'عايزه', 'عاوزه', 'ممكن', 'فين', 'ابحث', 'عن', 'اكل', 'اكله', 'حاجه', 'حاجات', 'في', 'فى', 'من',
  'على', 'علي', 'مين', 'ايه', 'اي', 'انا', 'لو', 'سمحت', 'بس', 'يا', 'عندكم', 'فيه', 'هات', 'اقترح', 'النهارده',
  'اليوم', 'وجبه', 'وجبات', 'اللي', 'الي', 'هو', 'هي', 'ده', 'دي', 'عربيه', 'عربيات', 'مطعم',
};

/// Phrases → what they ask for. English ones match whole words; Arabic ones anywhere in a word ("الأرخص").
const _phrases = <String, List<String>>{
  'surprise': ['surprise me', 'surprise', 'something new', 'anything', 'random', "i don't know", 'idk', 'whatever',
      'فاجئني', 'فاجئنى', 'فاجئ', 'اي حاجه', 'حاجه جديده', 'مش عارف', 'اختارلي', 'اختار لي'],
  'vegetarian': ['vegetarian', 'veggie', 'vegan', 'no meat', 'meatless', 'نباتي', 'نباتى', 'من غير لحمه', 'بدون لحمه'],
  'spicy': ['spicy', 'spice', 'hot sauce', 'حار', 'حراق', 'سبايسي', 'سبايسى'],
  'open_now': ['open now', 'open right now', 'opened', 'open', 'available now', 'right now', 'now',
      'فاتحين', 'فاتح', 'مفتوح', 'شغالين', 'شغال', 'دلوقتي', 'دلوقت', 'الان'],
  'best': ['best rated', 'top rated', 'top-rated', 'highest rated', 'best', 'top', 'most popular',
      'احسن', 'افضل', 'اعلى تقييم', 'اعلي تقييم'],
  'fastest': ['fastest', 'quickest', 'quick', 'fast', 'asap', 'in a hurry', 'hurry', 'least wait',
      'اسرع', 'بسرعه', 'مستعجل', 'سريع'],
  'cheap': ['cheapest', 'cheap', 'budget', 'affordable', 'lowest price', 'رخيص', 'ارخص', 'اوفر'],
  'calories': ['lowest calorie', 'low calorie', 'low cal', 'fewest calories', 'least calories', 'diet', 'light food',
      'light', 'اقل سعرات', 'سعرات قليله', 'اكلات دايت', 'صحي وخفيف', 'خفيف'],
};

const _calorieUnit = r'(?:kcal|k cal|calories|calorie|cals?|سعره|سعرات|كالوري)';
const _lessThan = r'(?:under|below|less than|cheaper than|lower than|max(?:imum)?|up to|within|at most|<|تحت|باقل من|اقل من|في حدود|حدود)';
const _moneyUnit = r'(?:egp|le|l\.e\.?|pounds?|bucks|جنيه|ج\.?م|ج)';

RegExp _u(String pattern) => RegExp(pattern, unicode: true);

final _arabicLetter = _u(r'\p{Script=Arabic}');
final _numericToken = RegExp(r'^[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?$');

const _normalizeMap = {
  '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
  '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4', '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
  'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ـ': '', 'ة': 'ه', 'ى': 'ي', '؟': ' ', '،': ' ', '’': "'",
};

/// Ingredients the calorie calculator knows: kcal per 100 g and per usual piece.
const _foods = <String, (int, int, String)>{
  'chicken breast': (165, 198, 'Grilled Chicken Breast'),
  'chicken': (185, 220, 'Chicken'),
  'fried chicken': (260, 290, 'Fried Chicken'),
  'beef': (250, 225, 'Beef Patty / Minced Beef'),
  'steak': (240, 240, 'Beef Steak'),
  'shawarma': (215, 215, 'Shawarma Meat'),
  'tuna': (132, 140, 'Tuna'),
  'shrimp': (99, 15, 'Shrimp'),
  'egg': (155, 78, 'Egg'),
  'bun': (290, 150, 'Burger / Brioche Bun'),
  'bread': (265, 80, 'Bread / Slice'),
  'baladi bread': (255, 180, 'Baladi Bread Loaf'),
  'tortilla': (300, 140, 'Tortilla Wrap'),
  'crepe': (230, 170, 'Crepe Shell'),
  'waffle': (291, 220, 'Belgian Waffle'),
  'bao': (240, 110, 'Steamed Bao Bun'),
  'rice': (130, 195, 'Cooked Rice'),
  'pasta': (131, 210, 'Cooked Pasta'),
  'noodles': (138, 220, 'Egg Noodles'),
  'quinoa': (120, 185, 'Cooked Quinoa'),
  'fries': (312, 310, 'French Fries'),
  'potato': (87, 130, 'Potato'),
  'sweet potato': (90, 115, 'Sweet Potato'),
  'cheese': (380, 85, 'Cheese Slice / Portion'),
  'cheddar': (403, 90, 'Cheddar Cheese'),
  'mozzarella': (280, 75, 'Mozzarella Cheese'),
  'mayo': (680, 95, 'Mayonnaise'),
  'ketchup': (112, 18, 'Ketchup'),
  'ranch': (450, 70, 'Ranch Dressing'),
  'tahini': (595, 89, 'Tahini'),
  'garlic sauce': (500, 75, 'Garlic Toum'),
  'oil': (884, 120, 'Cooking Oil'),
  'butter': (717, 102, 'Butter'),
  'nutella': (539, 100, 'Nutella Spread'),
  'lotus': (584, 95, 'Lotus Biscoff Spread'),
  'lettuce': (15, 10, 'Lettuce'),
  'tomato': (18, 22, 'Tomato'),
  'onion': (40, 44, 'Onion'),
  'mushroom': (22, 15, 'Mushrooms'),
  'milk': (60, 145, 'Whole Milk'),
  'oat milk': (45, 110, 'Oat Milk'),
  'yogurt': (65, 110, 'Greek Yogurt'),
  'banana': (89, 105, 'Banana'),
  'mango': (60, 130, 'Mango'),
  'strawberry': (32, 45, 'Strawberries'),
  'sugar': (387, 48, 'Sugar'),
  'chocolate': (545, 110, 'Chocolate'),
  'lentils': (116, 180, 'Cooked Lentils'),
  'chickpeas': (164, 160, 'Chickpeas'),
  'avocado': (160, 240, 'Avocado'),
  'falafel': (333, 60, 'Taameya / Falafel'),
  'espresso': (9, 5, 'Espresso Shot'),
};

/// A float the way PHP prints it with %s: 4.0 → "4", 4.5 → "4.5".
String _phpFloat(num value) => value == value.truncateToDouble() ? '${value.toInt()}' : '$value';

extension _Chatbot on DemoServer {
  Row _chat() {
    final raw = (_post['message'] ?? _get['message'] ?? '').trim();
    if (raw.isEmpty) {
      _help('Ask me in English or Arabic! Try: "I want fries", "lowest calorie food", "عايز شاورما", or "بطاطس".');
    }

    var text = ' ${_normalize(raw)} ';
    final filters = <String, dynamic>{};

    // Numbers first, so "500 kcal" is not read as a price.
    final calories = _u('(?:$_lessThan\\s*)?(\\d{2,4})\\s*$_calorieUnit').firstMatch(text);
    if (calories != null) {
      filters['max_calories'] = int.parse(calories[1]!);
      text = text.replaceAll(calories[0]!, ' ');
    }
    final price = _u('(?:$_lessThan\\s*|(?<![\\p{L}\\p{N}_])for\\s*|(?<![\\p{L}])ب\\s*)?(\\d{1,4}(?:\\.\\d+)?)\\s*$_moneyUnit(?![\\p{L}])')
            .firstMatch(text) ??
        _u('$_lessThan\\s*(\\d{1,4}(?:\\.\\d+)?)(?!\\d)').firstMatch(text) ??
        _u(r'(?<![\p{L}])ب\s*(\d{1,4})(?!\d)').firstMatch(text);
    if (price != null) {
      filters['max_price'] = double.parse(price[1]!);
      text = text.replaceAll(price[0]!, ' ');
    }

    final asks = <String>{};
    for (final entry in _phrases.entries) {
      for (final phrase in entry.value) {
        final pattern = _arabicLetter.hasMatch(phrase)
            ? _u(RegExp.escape(phrase))
            : _u("(?<![\\p{L}'])${RegExp.escape(phrase)}(?![\\p{L}])");
        if (pattern.hasMatch(text)) {
          asks.add(entry.key);
          text = text.replaceAll(pattern, ' ');
        }
      }
    }
    for (final flag in ['vegetarian', 'spicy', 'open_now']) {
      if (asks.contains(flag)) filters[flag] = true;
    }
    var sort = asks.contains('fastest')
        ? 'fastest'
        : asks.contains('best')
            ? 'best'
            : asks.contains('cheap')
                ? 'cheap'
                : asks.contains('calories')
                    ? 'calories'
                    : 'match';

    final (keywords, lowCalWord) = _keywords(text);
    if (lowCalWord && sort == 'match') sort = 'calories';

    if (asks.contains('surprise')) _surprise(keywords, filters);
    if (keywords.isEmpty && sort == 'match' && filters.isEmpty) {
      _help('Tell me what you are craving (e.g. "fries", "burger", "بطاطس", "شاورما", or "lowest calorie food").');
    }
    if (keywords.isEmpty && sort == 'match' && filters.length == 1 && filters.containsKey('open_now')) _openTrucks();

    if (sort == 'calories') filters['need_calories'] = true;
    if (sort == 'fastest') filters['open_now'] = true; // a closed truck is never the quickest
    final rows = _rank(_relevant(_chatSearch(keywords, filters), keywords), sort);
    filters.remove('need_calories');

    if (rows.isEmpty) {
      throw _Raw({
        'ok': true,
        'intent': 'no_results',
        'reply': 'Nothing on the menus matches "$raw". Try fewer filters, or a food like fries, burger, shawarma or coffee.',
        'sort': sort,
        'filters': _filtersJson(filters),
        'has_keywords': keywords.isNotEmpty,
        'items': [],
        'best_option': null,
      });
    }
    throw _Raw({
      'ok': true,
      'intent': sort == 'calories' ? 'lowest_calories' : 'food_search',
      'reply': _englishReply(rows, sort),
      'sort': sort,
      'filters': _filtersJson(filters),
      'items': rows.take(20).toList(),
      'count': rows.length,
      'best_option': rows.first,
    });
  }

  /// PHP sends an empty array as [], not {}.
  static Object _filtersJson(Map<String, dynamic> filters) => filters.isEmpty ? <Object>[] : filters;

  /// Lower case, Western digits, alef without hamza, no tatweel; ة→ه so "قهوة" and "قهوه" are the same.
  static String _normalize(String text) {
    final out = StringBuffer();
    for (final char in text.toLowerCase().runes.map(String.fromCharCode)) {
      out.write(_normalizeMap[char] ?? char);
    }
    return out.toString().replaceAll(_u(r'\s+'), ' ');
  }

  /// The food words left in the message, expanded through the synonym map.
  static (List<String>, bool) _keywords(String text) {
    final synonyms = <String, List<String>>{
      for (final entry in _synonymMap.entries) entry.key.replaceAll('ة', 'ه'): entry.value,
    };
    final keywords = <String>[];
    var lowCal = false;
    for (final token in text.split(_u(r'[\s,?!.]+'))) {
      if (token.isEmpty || _stopWords.contains(token) || token.runes.length < 2 || _numericToken.hasMatch(token)) continue;
      var matched = synonyms[token];
      if (matched == null) {
        // "البطاطس" contains "بطاطس"
        for (final entry in synonyms.entries) {
          if (entry.key.runes.length >= 3 && token.contains(entry.key)) matched = [...?matched, ...entry.value];
        }
      }
      for (final keyword in matched ?? [token]) {
        if (keyword == '__LOW_CAL__') {
          lowCal = true;
        } else if (!keywords.contains(keyword)) {
          keywords.add(keyword);
        }
      }
    }
    return (keywords, lowCal);
  }

  /// Product::chatSearch: the dishes matching the words and filters, with their truck's rating and queue.
  List<Row> _chatSearch(List<String> keywords, Map<String, dynamic> filters, {int? notOrderedBy}) {
    final orderedByUser = notOrderedBy == null
        ? const <dynamic>{}
        : {
            for (final o in _orders)
              if (_checkoutRow(intOf(o['receipt_id']))?['user_id'] == notOrderedBy) o['product_id'],
          };
    final rows = <Row>[];
    for (final p in _products) {
      final t = _truckRow(intOf(p['truck_id']));
      if (t == null) continue;
      if (keywords.isNotEmpty) {
        final fields = [p['name'], p['description'], p['category'], t['cuisine']].map((v) => '${v ?? ''}'.toLowerCase());
        if (!keywords.any((k) => fields.any((f) => f.contains(k.toLowerCase())))) continue;
      }
      if (filters['max_price'] != null && numOf(p['price']) > numOf(filters['max_price'])) continue;
      if (filters['max_calories'] != null && (p['calories'] == null || intOf(p['calories']) > intOf(filters['max_calories']))) {
        continue;
      }
      if (filters['need_calories'] == true && p['calories'] == null) continue;
      if (filters['vegetarian'] == true && p['is_vegetarian'] != 1) continue;
      if (filters['spicy'] == true && p['is_spicy'] != 1) continue;
      if (filters['open_now'] == true && (t['is_open'] != 1 || p['is_available'] != 1)) continue;
      if (orderedByUser.contains(p['product_id'])) continue;
      final truckId = intOf(t['truck_id']);
      final productId = intOf(p['product_id']);
      rows.add({
        'product_id': p['product_id'], 'truck_id': p['truck_id'], 'name': p['name'], 'description': p['description'],
        'price': p['price'], 'calories': p['calories'], 'category': p['category'], 'is_available': p['is_available'],
        'is_vegetarian': p['is_vegetarian'], 'is_spicy': p['is_spicy'], 'image': p['image'],
        'truck_name': t['name'], 'truck_emoji': t['emoji'], 'cuisine': t['cuisine'], 'location': t['location'],
        'is_open': t['is_open'], 'prep_minutes': t['prep_minutes'],
        'queue_orders': _queueOrders(truckId),
        'truck_rating': _truckRating(truckId),
        'review_count': _reviewRows.where((r) => r['truck_id'] == truckId).length,
        'avg_rating': _mealRating(productId),
        'meal_reviews': _productReviews.where((r) => r['product_id'] == productId).length,
      });
      if (rows.length >= 200) break;
    }
    return rows;
  }

  /// Keeps only dishes whose name, category or description has the food asked for (the search also matches the
  /// truck's cuisine, so "chicken" finds every item of the chicken truck; those alone don't count).
  static List<Row> _relevant(List<Row> rows, List<String> keywords) {
    if (keywords.isEmpty) return rows;
    return rows.where((row) {
      final own = '${row['name'] ?? ''} ${row['category'] ?? ''} ${row['description'] ?? ''}'.toLowerCase();
      return keywords.any((k) => own.contains(k.toLowerCase()));
    }).toList();
  }

  static int _readyMinutes(Row row) {
    final prepMinutes = intOf(row['prep_minutes']);
    final prep = max(1, prepMinutes == 0 ? _defaultPrepMinutes : prepMinutes);
    return min(90, max(1, prep + intOf(row['queue_orders']) * (prep / 4).ceil()));
  }

  /// Puts the answers in the order asked for. Dishes that can be ordered now always come first.
  static List<Row> _rank(List<Row> rows, String sort) {
    if (rows.isEmpty) return [];
    final openPrices = <double>[];
    for (final row in rows) {
      row['ready_minutes'] = _readyMinutes(row);
      row['available_now'] = intOf(row['is_open']) == 1 && intOf(row['is_available']) == 1;
      row['rating'] = intOf(row['meal_reviews']) > 0 ? numOf(row['avg_rating']) : numOf(row['truck_rating']);
      if (row['available_now'] == true) openPrices.add(numOf(row['price']));
    }
    final minPrice = (openPrices.isNotEmpty ? openPrices : rows.map((r) => numOf(r['price']))).reduce(min);
    for (final row in rows) {
      // Availability (40) + truck rating (35) + price value (25).
      final score = (row['available_now'] == true ? 40.0 : -100.0) +
          (numOf(row['truck_rating']) / 5.0) * 35.0 +
          (minPrice / max(1.0, numOf(row['price']))) * 25.0;
      row['match_score'] = (score * 10).round() / 10;
    }
    int byList(List<num> a, List<num> b) {
      for (var i = 0; i < a.length; i++) {
        final c = a[i].compareTo(b[i]);
        if (c != 0) return c;
      }
      return 0;
    }

    double rating(Row r) => (r['rating'] as num).toDouble();
    int reviews(Row r) => intOf(r['meal_reviews']) + intOf(r['review_count']);
    stableSort<Row>(rows, (a, b) {
      final open = (b['available_now'] == true ? 1 : 0).compareTo(a['available_now'] == true ? 1 : 0);
      if (open != 0) return open;
      return switch (sort) {
        'best' => byList([rating(b), reviews(b), numOf(a['price'])], [rating(a), reviews(a), numOf(b['price'])]),
        'fastest' => byList([intOf(a['ready_minutes']), numOf(a['price'])], [intOf(b['ready_minutes']), numOf(b['price'])]),
        'cheap' => byList([numOf(a['price']), -rating(a)], [numOf(b['price']), -rating(b)]),
        'calories' => byList([intOf(a['calories']), numOf(a['price'])], [intOf(b['calories']), numOf(b['price'])]),
        'surprise' => 0, // keep the random order
        _ => (b['match_score'] as num).compareTo(a['match_score'] as num),
      };
    });
    return rows;
  }

  /// A random dish from an open truck; a new one for a signed-in student when there is one.
  Never _surprise(List<String> keywords, Map<String, dynamic> filters) {
    filters['open_now'] = true;
    final userId = _userId;
    var rows = userId != null ? _chatSearch(keywords, filters, notOrderedBy: userId) : <Row>[];
    final isNew = rows.isNotEmpty;
    if (rows.isEmpty) rows = _chatSearch(keywords, filters);
    if (rows.isEmpty) {
      throw _Raw({
        'ok': true, 'intent': 'no_results', 'sort': 'surprise', 'filters': _filtersJson(filters),
        'has_keywords': keywords.isNotEmpty, 'items': [], 'best_option': null,
        'reply': 'Nothing open matches that right now. Try again a bit later.',
      });
    }
    // A surprise is a meal or a treat, not a can or a side, unless only those are left.
    final meals = rows.where((r) => r['category'] != 'Drinks' && r['category'] != 'Sides').toList();
    rows = _relevant(keywords.isNotEmpty ? rows : (meals.isNotEmpty ? meals : rows), keywords);
    rows.shuffle(_random);
    rows = _rank(rows.take(3).toList(), 'surprise');
    final pick = rows.first;
    throw _Raw({
      'ok': true,
      'intent': 'surprise',
      'reply': 'How about ${pick['name']} at ${pick['truck_emoji']} ${pick['truck_name']}? '
          '${numOf(pick['price']).toStringAsFixed(0)} EGP.${isNew ? ' You have not tried it yet.' : ''}',
      'sort': 'surprise',
      'filters': _filtersJson(filters),
      'new_to_you': isNew && userId != null,
      'items': rows,
      'count': rows.length,
      'best_option': pick,
    });
  }

  /// "What's open now?": the open trucks, the quickest first.
  Never _openTrucks() {
    final trucks = [
      for (final truck in _trucksWithRatings())
        if (intOf(truck['is_open']) == 1) {...truck, 'ready_minutes': _readyMinutes(truck)}..remove('dishes'),
    ];
    stableSort<Row>(trucks, (a, b) => intOf(a['ready_minutes']).compareTo(intOf(b['ready_minutes'])));
    throw _Raw({
      'ok': true,
      'intent': 'open_trucks',
      'reply': trucks.isNotEmpty ? 'Open now: ${trucks.map((t) => '${t['emoji']} ${t['name']}').join(', ')}.' : 'No truck is open right now.',
      'trucks': trucks,
      'items': [],
      'best_option': null,
    });
  }

  static String _englishReply(List<Row> rows, String sort) {
    final best = rows.first;
    final at = '${best['name']} at ${best['truck_emoji']} ${best['truck_name']}';
    final count = '${rows.length} option${rows.length == 1 ? '' : 's'}';
    final rating = best['rating'] as num;
    return switch (sort) {
      'best' => '$count. Best rated: $at (★ ${rating > 0 ? _phpFloat(rating) : 'new'}).',
      'fastest' => '$count. Quickest: $at, ready in about ${best['ready_minutes']} min.',
      'cheap' => '$count. Cheapest: $at for ${numOf(best['price']).toStringAsFixed(0)} EGP.',
      'calories' => '$count. Fewest calories: $at, ${intOf(best['calories'])} kcal.',
      _ => '$count. Best option: $at (${numOf(best['price']).toStringAsFixed(0)} EGP, '
          '★ ${numOf(best['truck_rating']) > 0 ? best['truck_rating'] : 'New'}/5, ${best['available_now'] == true ? 'Open Now' : 'Closed'}).',
    };
  }

  static Never _help(String reply) =>
      throw _Raw({'ok': true, 'intent': 'help', 'reply': reply, 'items': [], 'best_option': null});

  // ---------------------------------------------------------------- calorie calculator (truck admin)

  /// Reads input like "150g chicken, 1 bun, 1 tbsp mayo" into calories per ingredient.
  Row _estimateCalories(String input) {
    final breakdown = <Row>[];
    final unknown = <String>[];
    var total = 0;
    // Longest names first, so "chicken breast" wins over "chicken".
    final keys = _foods.keys.toList();
    stableSort<String>(keys, (a, b) => b.length.compareTo(a.length));
    final amount = RegExp(
        r'(\d+(?:\.\d+)?)\s*(kg|g|grams?|gram|ml|l|tbsp|tablespoons?|tsp|teaspoons?|cups?|slices?|pcs?|pieces?)?',
        caseSensitive: false);

    for (final rawPart in input.trim().split(RegExp(r'[,;\n]+|\band\b', caseSensitive: false))) {
      final part = rawPart.trim();
      if (part.isEmpty) continue;
      final lower = part.toLowerCase();
      final key = DemoServer._first(keys, (String k) => lower.contains(k));
      if (key == null) {
        unknown.add(part);
        continue;
      }
      final (per100g, perPiece, label) = _foods[key]!;
      var qty = 1.0;
      var unit = 'piece';
      final m = amount.firstMatch(lower);
      if (m != null) {
        qty = double.parse(m[1]!);
        final rawUnit = (m[2] ?? '').toLowerCase();
        if (['g', 'gram', 'grams', 'ml'].contains(rawUnit)) {
          unit = 'g';
        } else if (['kg', 'l'].contains(rawUnit)) {
          qty *= 1000;
          unit = 'g';
        } else if (['tbsp', 'tablespoon', 'tablespoons'].contains(rawUnit)) {
          unit = 'tbsp';
        } else if (['tsp', 'teaspoon', 'teaspoons'].contains(rawUnit)) {
          unit = 'tsp';
        } else if (['cup', 'cups'].contains(rawUnit)) {
          unit = 'cup';
        }
      }
      final kcal = switch (unit) {
        'g' => (qty / 100.0 * per100g).round(),
        'tbsp' => (qty * 15.0 / 100.0 * per100g).round(), // about 15 g a tablespoon
        'tsp' => (qty * 5.0 / 100.0 * per100g).round(), // about 5 g a teaspoon
        'cup' => (qty * 200.0 / 100.0 * per100g).round(), // about 200 g a cup
        _ => (qty * perPiece).round(),
      };
      total += kcal;
      breakdown.add({'input': part, 'food': label, 'calories': kcal});
    }
    return {'total_calories': total, 'breakdown': breakdown, 'unknown': unknown};
  }
}
