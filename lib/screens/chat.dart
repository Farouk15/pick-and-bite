// Food chatbot (English and Arabic). The rules run in ChatbotController.php.
import '../api.dart';
import '../ui.dart';
import 'cards.dart';

/// [data] is the whole answer: what the bot understood (filters, sort) and any open trucks.
typedef ChatMessage = ({bool mine, String text, List<Json> items, String intent, Json data});

/// Kept while the app is open, separately for each account.
final Map<String, List<ChatMessage>> _history = {};

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _text = TextEditingController();
  final _lastQuestion = GlobalKey();
  late final List<ChatMessage> _messages = _history.putIfAbsent('${app.role} ${app.me?['email']}', () => []);
  bool _waiting = false;

  /// Shown in the chosen language and sent as shown: the bot reads English and Arabic.
  static const _examples = [
    'Something under 60 EGP',
    'Vegetarian food',
    'Best burger',
    "What's open now?",
    'Fastest food',
    'Spicy chicken under 150 EGP that is open now',
    'Meals under 500 kcal',
    'Surprise me',
  ];

  @override
  void initState() {
    super.initState();
    final question = app.question;
    app.question = '';
    if (question.isNotEmpty) _ask(question);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _waiting) return;
    _text.clear();
    _waiting = true;
    _messages.add((mine: true, text: text, items: const [], intent: '', data: const {}));
    if (mounted) setState(() {});
    _showLastQuestion();

    ChatMessage answer;
    try {
      final data = await app.post('chat', {'message': text});
      answer = (mine: false, text: _reply(data), items: rows(data['items']).take(8).toList(), intent: '${data['intent']}', data: data);
    } on ApiException catch (error) {
      answer = (mine: false, text: error.message, items: const [], intent: 'error', data: const {});
    }
    _messages.add(answer);
    _waiting = false;
    if (mounted) setState(() {});
    _showLastQuestion();
  }

  /// The bot's sentence, written here so it reads well in English and Arabic.
  String _reply(Json data) {
    final best = data['best_option'] is Map ? Map<String, dynamic>.from(data['best_option'] as Map) : null;
    final count = n(data['count'] ?? rows(data['items']).length).toInt();
    switch (data['intent']) {
      case 'help':
        return t('Tell me what you feel like: a food, a budget like "under 60 EGP", vegetarian, spicy, best rated, fastest, or "surprise me".');
      case 'no_results':
        return data['filters'] is Map && (data['filters'] as Map).isNotEmpty
            ? t('Nothing matches all of that. Try removing a filter.')
            : t('I could not find that on any menu. Try fries, burger, shawarma or coffee.');
      case 'open_trucks':
        final trucks = rows(data['trucks']);
        return trucks.isEmpty
            ? t('No truck is open right now.')
            : t('{count} open now. The quickest is first.', {'count': plural(trucks.length, 'restaurant')});
      case 'surprise' when best != null:
        final text = t('How about {dish} at {truck}? {price}.', {'dish': best['name'], 'truck': best['truck_name'], 'price': egp(best['price'])});
        return yes(data['new_to_you']) ? '$text ${t("You haven't tried it yet.")}' : text;
    }
    if (best == null) return t('${data['reply'] ?? ''}');

    final values = {
      'count': plural(count, 'match', 'matches'),
      'dish': best['name'],
      'truck': best['truck_name'],
      'price': egp(best['price']),
    };
    final rating = n(best['rating'] ?? best['truck_rating']) > 0
        ? t('rated {n}', {'n': best['rating'] ?? best['truck_rating']})
        : t('no ratings yet');
    return switch (data['sort']) {
      'best' => t('{count}. Best rated: {dish} at {truck}, {rating}.', {...values, 'rating': rating}),
      'fastest' => t('{count}. Quickest: {dish} at {truck}, ready in about {n} min.', {...values, 'n': best['ready_minutes']}),
      'cheap' => t('{count}. Cheapest: {dish} at {truck} for {price}.', values),
      'calories' => t('{count}. Fewest calories: {dish} at {truck}, {kcal} kcal.', {...values, 'kcal': best['calories']}),
      _ => t('{count}. Go for {dish} at {truck}: {price}, {rating}, {open}.', {
          ...values,
          'rating': rating,
          'open': t(yes(best['available_now']) ? 'open now' : 'closed right now'),
        }),
    };
  }

  /// What the bot understood, as tags under its answer: "Under 60 EGP", "Vegetarian", "Open now".
  List<Widget> _understood(Json data) {
    final filters = data['filters'] is Map ? Map<String, dynamic>.from(data['filters'] as Map) : const <String, dynamic>{};
    return [
      if (filters['max_price'] != null) Tag(t('Up to {price}', {'price': egp(filters['max_price'])})),
      if (filters['max_calories'] != null) Tag(t('Under {n} kcal', {'n': filters['max_calories']})),
      if (yes(filters['vegetarian'])) Tag('🌱 ${t('Vegetarian')}'),
      if (yes(filters['spicy'])) Tag('🌶️ ${t('Spicy')}'),
      if (yes(filters['open_now'])) Tag(t('Open now'), dot: profitColor),
    ];
  }

  /// The label on the first answer, matching what was asked.
  String _firstTag(ChatMessage message) {
    final first = message.items.first;
    return switch (message.data['sort']) {
      'best' => t('Best rated'),
      'fastest' => t('Ready in ~{n} min', {'n': first['ready_minutes']}),
      'cheap' => t('Cheapest'),
      'calories' => t('Fewest calories'),
      'surprise' => t('Try this'),
      _ => t(message.intent == 'lowest_calories' ? 'Fewest calories' : 'Best option'),
    };
  }

  void _showLastQuestion() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _lastQuestion.currentContext;
        if (target != null && target.mounted) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250));
      });

  @override
  Widget build(BuildContext context) {
    final last = _messages.lastIndexWhere((message) => message.mine);
    return AppPage(
      top: Text(t('What do you feel like eating?'), style: headline),
      footer: Glass(
        blur: true,
        radius: 30,
        padding: const EdgeInsets.all(6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _text,
              maxLength: 200,
              textInputAction: TextInputAction.send,
              onSubmitted: _ask,
              decoration: InputDecoration(
                  hintText: t('I want fries'),
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none),
            ),
          ),
          DarkRound(Icons.send_rounded, t('Send'), () => _ask(_text.text)),
        ]),
      ),
      // One Column, so the newest question can always be scrolled to.
      children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Bubble(t('Ask in English or Arabic. Name a food, a budget, vegetarian or spicy, best rated, fastest, what is open, or say "surprise me". You can mix them.')),
          if (_messages.isEmpty)
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final example in _examples)
                ActionChip(
                  label: Text(t(example), style: small.copyWith(fontWeight: FontWeight.w500)),
                  backgroundColor: veil(.6),
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  onPressed: () => _ask(t(example)),
                ),
            ]),
          for (var i = 0; i < _messages.length; i++) ...[
            Bubble(_messages[i].text, mine: _messages[i].mine, key: i == last ? _lastQuestion : null),
            if (!_messages[i].mine && _understood(_messages[i].data).isNotEmpty)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: tags(_understood(_messages[i].data))),
            for (final truck in rows(_messages[i].data['trucks']))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SimpleTruckTile(truck, '${truck['location']}', trailing: ReadyIn(truck)),
              ),
            for (var j = 0; j < _messages[i].items.length; j++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: DishRow(
                  _messages[i].items[j],
                  highlight: j == 0,
                  tag: j == 0 ? Tag.dark(_firstTag(_messages[i])) : null,
                ),
              ),
          ],
          if (_waiting) Bubble(t('Searching the menus…')),
        ]),
      ],
    );
  }
}

class Bubble extends StatelessWidget {
  const Bubble(this.text, {super.key, this.mine = false});
  final String text;
  final bool mine;
  @override
  Widget build(BuildContext context) => Align(
        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: mine ? forest : veil(.6),
            borderRadius: BorderRadiusDirectional.only(
              topStart: const Radius.circular(22),
              topEnd: const Radius.circular(22),
              bottomStart: Radius.circular(mine ? 22 : 6),
              bottomEnd: Radius.circular(mine ? 6 : 22),
            ),
          ),
          child: Text(text, textDirection: directionOf(text), style: TextStyle(color: mine ? cream : forest)),
        ),
      );
}
