// Student home: the restaurants on campus. Pick one to see its own menu.
import '../api.dart';
import '../catalog.dart';
import '../ui.dart';
import 'browse.dart';
import 'cards.dart';
import 'meal.dart';
import 'order.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _search = TextEditingController();
  String _cuisine = everything;
  bool _openOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _announce(Json before, Json now) {
    final old = before['active_order'], fresh = now['active_order'];
    if (old is Map && fresh is Map && old['receipt_id'] == fresh['receipt_id'] && old['order_status'] != fresh['order_status']) {
      toast('${fresh['truck_name']}: ${statusOf(fresh['order_status']).$1}');
    }
  }

  void _clearFilters() => setState(() {
        _search.clear();
        _cuisine = everything;
        _openOnly = false;
      });

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('home'),
        every: app.role == 'user' ? 10 : 0,
        onFresh: _announce,
        builder: (context, data, reload) {
          final trucks = rows(data['trucks']);
          final cuisines = data['cuisines'] as List? ?? const [];
          final popular = {for (final truck in rows(data['top_trucks']).take(2)) n(truck['truck_id'])};
          final query = _search.text.trim();
          final found = findRestaurants(trucks, query: query, cuisine: _cuisine, openOnly: _openOnly);
          final filtered = query.isNotEmpty || _cuisine != everything || _openOnly;
          final order = data['active_order'];

          return AppPage(
            maxWidth: 1100,
            onRefresh: reload,
            top: Row(children: [
              brand('assets/mark.png', height: 38),
              gap(10),
              Expanded(child: Text('Pick & Bite', style: title)),
              if (canScan) ...[
                RoundButton(Icons.qr_code_scanner_rounded, t('Scan a meal'), () => open<void>(context, const ScanPage())),
                gap(8),
              ],
              if (app.me != null) ...[const ThemeButton(), gap(8)],
              const LanguageButton(),
              if (app.me == null) ...[gap(8), SizedBox(width: 112, child: BigButton(t('Sign in'), () => openLogin(context)))],
            ]),
            children: [
              Text(app.me == null ? t('Order now, skip the queue.') : t('What are you picking up, {name}?', {'name': app.firstName}),
                  style: headline),
              gap(4),
              Text(t('Choose a restaurant, then pick your food from its menu.'), style: soft),
              gap(18),
              if (order is Map) ...[_ActiveOrder(Map<String, dynamic>.from(order)), gap(14)],
              _searchBox(),
              gap(14),
              CategoryChips(
                choices: cuisineEmojis(trucks, cuisines),
                value: _cuisine,
                onPick: (cuisine) => setState(() => _cuisine = cuisine),
                leading: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Pill(
                      label: t('Open now'),
                      icon: Icons.storefront_rounded,
                      selected: _openOnly,
                      onTap: () => setState(() => _openOnly = !_openOnly),
                    ),
                  ),
                ],
              ),
              section(
                filtered ? plural(found.length, 'restaurant') : t('Restaurants on campus'),
                action: filtered
                    ? LinkButton(t('Clear filters'), _clearFilters)
                    : LinkButton(t('Best sellers'), () => open<void>(context, const BestSellersPage())),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: found.isEmpty
                    ? EmptyNote(
                        key: const ValueKey('none'),
                        heading: t('No restaurant matches that'),
                        text: t('Looking for a dish? The assistant searches every menu.'),
                        button: t('Ask the assistant'),
                        onTap: () {
                          app.question = query;
                          app.openTab(2);
                        },
                      )
                    : ResponsiveGrid(
                        key: ValueKey('$_cuisine $_openOnly $query'),
                        minTileWidth: 320,
                        children: [
                          for (var i = 0; i < found.length; i++)
                            FadeSlideIn(
                              index: i,
                              child: RestaurantCard(
                                found[i],
                                popular: popular.contains(n(found[i]['truck_id'])),
                                dish: dishFound(found[i], query),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      );

  Widget _searchBox() => Glass(
        blur: true,
        radius: 99,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: t('Search restaurants, cuisines or dishes'),
            filled: false,
            prefixIcon: Icon(Icons.search_rounded, color: forest),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: t('Clear search'),
                    icon: Icon(Icons.close_rounded, color: forest),
                    onPressed: () => setState(_search.clear),
                  ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      );
}

/// The order that is being prepared, at the top of the home page.
class _ActiveOrder extends StatelessWidget {
  const _ActiveOrder(this.order);
  final Json order;
  @override
  Widget build(BuildContext context) => Glass(
        blur: true,
        radius: 28,
        onTap: () => open<void>(context, ReceiptPage(n(order['receipt_id']).toInt())),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('{emoji} {truck}, order {id}', {'emoji': order['truck_emoji'], 'truck': order['truck_name'], 'id': order['receipt_id']}),
              style: TextStyle(fontSize: 13, height: 1.4, color: moss)),
          Text(statusOf(order['order_status']).$1, style: title),
          OrderSteps(order['order_status']),
        ]),
      );
}
