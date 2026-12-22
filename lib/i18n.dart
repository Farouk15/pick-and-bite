// English and Arabic. The app is written in English; t() gives the Arabic text when Arabic is chosen.
// Names typed in by the trucks (truck, dish and location names) stay as they were typed.
import 'api.dart';
import 'i18n_ar.dart';

bool get arabic => app.lang == 'ar';

/// The Arabic text for an English one, or null when there is none.
String? arabicFor(String english) => arabicTexts[english] ?? _serverArabic(english);

/// Translates [english] when Arabic is chosen. {name} in the text is filled from [args].
String t(String english, [Map<String, Object?> args = const {}]) {
  var text = arabic ? arabicFor(english) ?? english : english;
  args.forEach((key, value) => text = text.replaceAll('{$key}', '$value'));
  return text;
}

/// "3 orders", "١ طلب": a count with the right form of the word.
String countOf(dynamic count, String word, [String? many]) {
  final number = n(count);
  if (arabic) {
    final forms = arabicPlurals[word];
    if (forms != null) {
      final form = number == 1
          ? forms.$1
          : number == 2
              ? forms.$2
              : number >= 3 && number <= 10
                  ? forms.$3
                  : forms.$1;
      return '$count $form';
    }
  }
  return '$count ${number == 1 ? word : many ?? '${word}s'}';
}

/// English words an Arabic (or Franco) search word can mean, so بطاطس also finds fries.
List<String> foodSynonyms(String word) => [
      for (final entry in arabicFoodWords.entries)
        if (word.contains(entry.key) || entry.key.contains(word) && word.length >= 3) ...entry.value,
    ];

/// Server messages that contain names or numbers.
final _serverPatterns = <(RegExp, String Function(Match))>[
  (RegExp(r'^(.+) added to your cart\.$'), (m) => 'أضفنا ${m[1]} إلى السلة.'),
  (
    RegExp(r'^Your cart already has items from (.+)\. Clear cart to order from (.+)\?$'),
    (m) => 'في سلتك أصناف من ${m[1]}. هل تفرغ السلة لتطلب من ${m[2]}؟'
  ),
  (RegExp(r'^(.+) just sold out\. Remove it from your cart to continue\.$'), (m) => 'نفد ${m[1]} للتو. احذفه من السلة لتكمل.'),
  (RegExp(r'^This order is already (\w+)\.$'), (m) => 'هذا الطلب ${arabicTexts[m[1]] ?? m[1]} بالفعل.'),
  (
    RegExp(r'^I could not find "(.+)" on any truck menu\..*$'),
    (m) => 'لم أجد "${m[1]}" في أي قائمة. جرّب كلمات مثل بطاطس، فراخ، برجر، شاورما، قهوة.'
  ),
];

String? _serverArabic(String english) {
  for (final (pattern, arabicText) in _serverPatterns) {
    final match = pattern.firstMatch(english);
    if (match != null) return arabicText(match);
  }
  return null;
}
