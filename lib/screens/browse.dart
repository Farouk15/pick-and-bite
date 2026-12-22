// A restaurant and its menu, best sellers, For You, reviews.
import '../api.dart';
import '../catalog.dart';
import '../ui.dart';
import 'cards.dart';

/// A restaurant's own page. Loads the restaurant and its menu, then shows [RestaurantView].
class TruckPage extends StatelessWidget {
  const TruckPage(this.truckId, {super.key});
  final int truckId;

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('truck', {'truck_id': '$truckId'}),
        builder: (context, data, reload) => RestaurantView(truckId, data, onRefresh: reload),
      );
}

/// Cover, logo and details of one restaurant, its menu categories and only its own dishes.
class RestaurantView extends StatefulWidget {
  const RestaurantView(this.truckId, this.data, {super.key, this.onRefresh});
  final int truckId;

  /// The server's reply to the 'truck' action: truck, products, best_seller_ids, loyalty.
  final Json data;
  final Future<void> Function()? onRefresh;

  @override
  State<RestaurantView> createState() => _RestaurantViewState();
}

class _RestaurantViewState extends State<RestaurantView> {
  String _category = everything;
  bool _vegetarian = false, _spicy = false, _light = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final truck = Map<String, dynamic>.from(data['truck'] as Map);
    final fullMenu = menuOf(widget.truckId, rows(data['products']));
    final menu = withDiet(fullMenu, vegetarian: _vegetarian, spicy: _spicy, light: _light);
    final dieting = _vegetarian || _spicy || _light;
    final happy = rows(data['happy_hours']);
    final categories = menuCategories(menu);
    if (!categories.contains(_category)) _category = everything;
    final best = (data['best_seller_ids'] as List? ?? const []).map((id) => n(id)).toSet();
    final isOpen = yes(truck['is_open']);

    Widget dishes(List<Json> items) => ResponsiveGrid(
          minTileWidth: 340,
          spacing: 12,
          children: [
            for (var i = 0; i < items.length; i++)
              FadeSlideIn(index: i, child: FoodCard(items[i], truck: truck, best: best.contains(n(items[i]['product_id'])))),
          ],
        );

    final content = <Widget>[
      _RestaurantHeader(truck, loyalty: data['loyalty']),
      if (!isOpen)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Glass(
            border: danger,
            child: Row(children: [
              Icon(Icons.info_outline_rounded, color: danger),
              gap(10),
              Expanded(
                  child:
                      Text(t('This truck is closed. You can look at the menu but not order yet.'), style: small.copyWith(color: danger))),
            ]),
          ),
        ),
      if (happy.isNotEmpty && isOpen)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Glass(
            border: costColor,
            child: Row(children: [
              const Text('🎉', style: TextStyle(fontSize: 26)),
              gap(10),
              Expanded(
                child: Text(
                    t('Happy hour: {n}% off every order until {time}',
                        {'n': happy.first['percent'], 'time': clockText(hourText(happy.first['end_time']))}),
                    style: bold),
              ),
            ]),
          ),
        ),
      if (fullMenu.isEmpty)
        EmptyNote(heading: t('No items yet'), text: t('This truck has not added its menu.'))
      else ...[
        gap(22),
        Text(t('Menu'), style: title.copyWith(fontSize: 22)),
        gap(10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(children: [
            Pill(label: '🌱 ${t('Vegetarian')}', selected: _vegetarian, onTap: () => setState(() => _vegetarian = !_vegetarian)),
            gap(8),
            Pill(label: '🌶️ ${t('Spicy')}', selected: _spicy, onTap: () => setState(() => _spicy = !_spicy)),
            gap(8),
            Pill(
                label: t('Under {n} kcal', {'n': lightCalories}),
                selected: _light,
                onTap: () => setState(() => _light = !_light)),
          ]),
        ),
        gap(10),
        if (menu.isEmpty)
          EmptyNote(
              heading: t('Nothing matches'),
              text: t('No meal here fits these filters.'),
              button: t('Clear filters'),
              onTap: () => setState(() => _vegetarian = _spicy = _light = false))
        else ...[
        CategoryChips(
          choices: {
            for (final category in categories) category: foodEmoji({'category': category}, truck['emoji'])
          },
          value: _category,
          onPick: (category) => setState(() => _category = category),
        ),
        gap(6),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Column(
            key: ValueKey(_category),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _category == everything
                ? [
                    for (final category in categories) ...[
                      section(t(category)),
                      dishes(inCategory(menu, category)),
                    ],
                  ]
                : [gap(16), dishes(inCategory(menu, _category))],
          ),
        ),
        ],
        if (dieting && menu.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(t('Showing {n} of {total} meals', {'n': menu.length, 'total': fullMenu.length}), style: soft),
          ),
      ],
    ];

    return ListenableBuilder(
      listenable: app,
      builder: (_, __) => AppPage(
        maxWidth: 1100,
        onRefresh: widget.onRefresh,
        footer: app.cartCount == 0
            ? null
            : BigButton(t('View cart, {count}', {'count': plural(app.cartCount, 'item')}), () {
                Navigator.of(context).popUntil((route) => route.isFirst);
                app.openTab(3);
              }, icon: Icons.shopping_bag_outlined),
        children: content,
      ),
    );
  }
}

class _RestaurantHeader extends StatelessWidget {
  const _RestaurantHeader(this.truck, {this.loyalty});
  final Json truck;
  final dynamic loyalty;

  @override
  Widget build(BuildContext context) {
    final truckId = n(truck['truck_id']).toInt();
    final card = loyalty;
    final stamps = card is Map ? n(card['stamps']) : 0, need = n(truck['loyalty_threshold']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Stack(clipBehavior: Clip.none, children: [
        Hero(
          tag: 'truck-cover-$truckId',
          child: TruckCover(truck, height: 190, radius: BorderRadius.circular(28)),
        ),
        PositionedDirectional(
            top: 12, start: 12, child: RoundButton(Icons.arrow_back_rounded, t('Back'), () => Navigator.maybePop(context))),
        PositionedDirectional(start: 18, bottom: -34, child: TruckLogo(truck, size: 76)),
      ]),
      gap(42),
      Text('${truck['name']}', style: headline),
      gap(6),
      DataText('${truck['description'] ?? ''}', style: TextStyle(color: moss)),
      gap(12),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        openTag(truck['is_open']),
        Tag(t('${truck['cuisine']}')),
        ReadyIn(truck),
        if (queueOf(truck) > 0) Text(t('{n} ahead of you', {'n': plural(queueOf(truck), 'order')}), style: soft),
      ]),
      gap(14),
      Glass(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(children: [
          Row(children: [
            Icon(Icons.place_outlined, size: 19, color: forest),
            gap(8),
            Expanded(child: Text('${truck['location']}', style: small)),
          ]),
          Divider(height: 14, color: faint),
          Row(children: [
            Expanded(
                child:
                    Align(alignment: AlignmentDirectional.centerStart, child: Rating(truck['avg_rating'], count: truck['review_count']))),
            LinkButton(t('Read reviews'), () => open<void>(context, ReviewsPage(truckId))),
          ]),
          if (app.role == 'user') ...[
            Divider(height: 14, color: faint),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Stamps(stamps, need, size: 22),
                gap(8),
                Text(
                    stamps >= need
                        ? t('Reward ready. Use it at checkout.')
                        : t('{have} of {need}', {'have': stamps, 'need': plural(need, 'stamp')}),
                    style: small),
              ]),
            ),
          ],
        ]),
      ),
    ]);
  }
}

class BestSellersPage extends StatelessWidget {
  const BestSellersPage({super.key});
  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('best_sellers'),
        builder: (context, data, reload) => AppPage(
          onRefresh: reload,
          top: BackBar(t('Best sellers')),
          children: [
            Text(t('Most ordered trucks'), style: title),
            gap(12),
            ...spaced(rows(data['top_trucks']).map((truck) => SimpleTruckTile(
                truck, '${plural(truck['total_orders'], 'order')}${t(', ')}${plural(truck['total_items_sold'], 'item')}',
                trailing: Rating(truck['avg_rating'])))),
            section(t('Top dishes')),
            ...spaced(rows(data['items']).map((item) => DishRow(item, tag: Tag(t('{n} sold', {'n': item['total_qty']}))))),
          ],
        ),
      );
}

class ForYouPage extends StatelessWidget {
  const ForYouPage({super.key});
  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('for_you'),
        builder: (context, data, reload) {
          final rewards = rows(data['loyalty_progress']), again = rows(data['reorders']);
          final trucks = rows(data['favorite_trucks']), discover = rows(data['discover']);
          final favorites = rows(data['favorites']);
          return AppPage(
            onRefresh: reload,
            top: Text(t('For you'), style: headline),
            children: [
              if (app.me == null)
                Glass(
                  radius: 28,
                  padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(t('Sign in and this page learns what you like from your orders.')),
                    gap(14),
                    BigButton(t('Sign in'), () => openLogin(context, tab: 1)),
                  ]),
                ),
              if (rewards.isNotEmpty) ...[
                Text(t('Closest rewards'), style: title),
                gap(12),
                ...spaced(rewards.take(2).map((card) => LoyaltyTile(card))),
              ],
              if (favorites.isNotEmpty) ...[section(t('Your favourites')), DishScroller(favorites)],
              if (again.isNotEmpty) ...[section(t('Order it again')), DishScroller(again)],
              if (trucks.isNotEmpty) ...[
                section(t('Your trucks')),
                ...spaced(trucks.map((truck) => SimpleTruckTile(
                    truck,
                    n(truck['orders_here']) == 1
                        ? t('You ordered here once')
                        : t('You ordered here {n} times', {'n': truck['orders_here']})))),
              ],
              section(t(app.me == null ? 'Popular on campus' : 'New to you')),
              if (discover.isEmpty) Text(t('You have tried everything from your favorite kinds of truck.'), style: soft),
              ...spaced(discover.map((item) => DishRow(item))),
            ],
          );
        },
      );
}

class ReviewsPage extends StatelessWidget {
  const ReviewsPage(this.truckId, {super.key});
  final int truckId;
  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('reviews', {'truck_id': '$truckId'}),
        builder: (context, data, reload) {
          final truck = Map<String, dynamic>.from(data['truck'] as Map);
          final reviews = rows(data['reviews']), eligible = rows(data['eligible']);
          return AppPage(
            onRefresh: reload,
            top: BackBar(t('Reviews of {truck}', {'truck': truck['name']})),
            children: [
              RatingSummary(Map<String, dynamic>.from(data['summary'] as Map)),
              if (eligible.isNotEmpty) ...[
                gap(14),
                BigButton(t('Review your order {id}', {'id': eligible.first['receipt_id']}),
                    () => reviewSheet(context, eligible.first['receipt_id'], truck['name'])),
              ],
              gap(24),
              if (reviews.isEmpty)
                EmptyNote(heading: t('No reviews yet'), text: t('Order here and collect your food to write the first one.')),
              ...spaced(reviews.map((review) => ReviewTile(review))),
            ],
          );
        },
      );
}
