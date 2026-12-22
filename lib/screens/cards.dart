// Cards shared by several screens, and adding to the cart.
import '../api.dart';
import '../catalog.dart';
import '../ui.dart';
import 'browse.dart';
import 'meal.dart';

Future<void> addToCart(BuildContext context, dynamic productId, {bool replace = false}) => attempt(context, () async {
      try {
        final data = await app.post('cart_add', {'product_id': '$productId', 'quantity': '1', if (replace) 'replace_cart': '1'});
        toast(t('${data['message']}'));
      } on ApiException catch (error) {
        if (error.data['conflict'] != true || !context.mounted) rethrow;
        if (await confirm(context, t('Start a new cart?'), error.message, t('Clear cart and add this'), t('Keep my cart')) &&
            context.mounted) {
          await addToCart(context, productId, replace: true);
        }
      }
    });

class AddButton extends StatelessWidget {
  const AddButton(this.product, {super.key, this.isOpen});
  final Json product;
  final dynamic isOpen;
  @override
  Widget build(BuildContext context) {
    final canOrder = yes(isOpen ?? product['is_open']) && yes(product['is_available'] ?? 1);
    return DarkRound(Icons.add_rounded, t('Add {name} to cart', {'name': product['name']}),
        canOrder ? () => addToCart(context, product['product_id']) : null);
  }
}

/// Opens a restaurant's own page with its menu. Every way to a dish goes through here.
void openTruck(BuildContext context, dynamic truckId) => Navigator.of(context).push<void>(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, __, ___) => TruckPage(n(truckId).toInt()),
      transitionsBuilder: (_, animation, __, child) {
        final eased = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(
          opacity: eased,
          child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(eased), child: child),
        );
      },
    ));

// ------------------------------------------------------------------ restaurants

/// Two colours for each cuisine, picked from the logo's greens and warm food tones.
const _coverPalette = <List<Color>>[
  [Color(0xFF2F6B4A), Color(0xFF9CC38C)],
  [Color(0xFFB65A2C), Color(0xFFF0B46A)],
  [Color(0xFF7A4A2A), Color(0xFFD9A066)],
  [Color(0xFF1F5A5E), Color(0xFF7EC2B4)],
  [Color(0xFF8C3B3B), Color(0xFFE59A7E)],
  [Color(0xFF4C6A2A), Color(0xFFC6D879)],
  [Color(0xFF5B4A7A), Color(0xFFB9A6D9)],
  [Color(0xFF9A6A12), Color(0xFFF2D27A)],
];

List<Color> coverColors(dynamic cuisine) {
  final hash = '$cuisine'.codeUnits.fold<int>(7, (sum, unit) => (sum * 31 + unit) & 0x7fffffff);
  return _coverPalette[hash % _coverPalette.length];
}

/// A restaurant's cover: its cuisine's colours with its emoji drawn large.
class TruckCover extends StatelessWidget {
  const TruckCover(this.truck, {super.key, this.height = 140, this.radius = BorderRadius.zero});
  final Json truck;
  final double height;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final colors = coverColors(truck['cuisine']);
    final emoji = '${truck['emoji']}';
    Widget cover = Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: colors),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(children: [
          for (final (x, y, size, turn) in const [(.06, .18, .2, -.3), (.32, .72, .14, .4), (.55, .08, .12, .2)])
            PositionedDirectional(
              start: x * 400,
              top: y * height,
              child: Transform.rotate(
                angle: turn,
                child: Opacity(opacity: .18, child: Text(emoji, style: TextStyle(fontSize: height * size, height: 1))),
              ),
            ),
          PositionedDirectional(
            end: -height * .08,
            bottom: -height * .16,
            child: Transform.rotate(
              angle: -.18,
              child: Text(emoji,
                  style: TextStyle(fontSize: height * .86, height: 1, shadows: const [
                    Shadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
                  ])),
            ),
          ),
        ]),
      ),
    );
    if (!yes(truck['is_open'])) {
      cover = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          .33, .59, .11, 0, 0, //
          .33, .59, .11, 0, 0,
          .33, .59, .11, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: cover,
      );
    }
    return ExcludeSemantics(child: cover);
  }
}

/// The restaurant's round logo.
class TruckLogo extends StatelessWidget {
  const TruckLogo(this.truck, {super.key, this.size = 58});
  final Json truck;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: cream,
            shape: BoxShape.circle,
            border: Border.all(color: darkMode ? cream : Colors.white, width: 3),
            boxShadow: [BoxShadow(color: ink(.18), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Text('${truck['emoji']}', style: TextStyle(fontSize: size * .48, height: 1.15)),
        ),
      );
}

/// Pickup, not delivery: how long an order usually takes.
class ReadyIn extends StatelessWidget {
  const ReadyIn(this.truck, {super.key, this.light = false});
  final Json truck;
  final bool light;
  @override
  Widget build(BuildContext context) {
    final busy = queueOf(truck) >= busyFrom;
    final color = light ? cream : (busy ? costColor : forest);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(busy ? Icons.local_fire_department_rounded : Icons.schedule_rounded, size: 16, color: color),
      const SizedBox(width: 4),
      Text(t(busy ? 'Busy, ready in ~{n} min' : 'Ready in ~{n} min', {'n': readyMinutes(truck)}),
          style: small.copyWith(fontWeight: FontWeight.w500, color: color)),
    ]);
  }
}

/// Cover, logo, name, description, cuisine, rating, pickup time and whether it is open.
class RestaurantCard extends StatelessWidget {
  const RestaurantCard(this.truck, {super.key, this.popular = false, this.dish});
  final Json truck;
  final bool popular;

  /// The dish a search found here, shown so it is clear why this restaurant is listed.
  final String? dish;

  @override
  Widget build(BuildContext context) {
    final isOpen = yes(truck['is_open']);
    final cuisine = '${truck['cuisine']}';
    return Semantics(
      button: true,
      label: '${truck['name']}, ${t(cuisine)}, ${isOpen ? t('Open') : t('Closed')}',
      excludeSemantics: false,
      child: Glass(
        padding: EdgeInsets.zero,
        radius: 26,
        onTap: () => openTruck(context, truck['truck_id']),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Stack(clipBehavior: Clip.none, children: [
            Hero(tag: 'truck-cover-${truck['truck_id']}', child: TruckCover(truck, height: 128)),
            PositionedDirectional(top: 12, start: 12, child: _StatusPill(isOpen)),
            if (popular) PositionedDirectional(top: 12, end: 12, child: Tag.dark(t('Popular'))),
            PositionedDirectional(start: 14, bottom: -26, child: TruckLogo(truck)),
          ]),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 32, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${truck['name']}', style: title.copyWith(fontSize: 18), maxLines: 1, overflow: TextOverflow.ellipsis),
              gap(2),
              SizedBox(width: double.infinity, child: DataText('${truck['description'] ?? ''}', style: soft, maxLines: 2)),
              if (dish != null) ...[
                gap(6),
                Row(children: [
                  Icon(Icons.search_rounded, size: 15, color: profitColor),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(t('Serves {dish}', {'dish': dish}),
                        style: small.copyWith(color: profitColor, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ),
                ]),
              ],
              gap(10),
              Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Tag(t(cuisine)),
                Rating(truck['avg_rating'], count: truck['review_count']),
                ReadyIn(truck),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.isOpen);
  final bool isOpen;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: isOpen ? cream.withValues(alpha: .95) : danger, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: isOpen ? profitColor : cream, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(isOpen ? t('Open now') : t('Closed'),
              style: TextStyle(fontSize: 12, height: 1.5, fontWeight: FontWeight.w600, color: isOpen ? forest : cream)),
        ]),
      );
}

// ------------------------------------------------------------------ food

/// A dish's picture: its emoji on its restaurant's colours.
class FoodImage extends StatelessWidget {
  const FoodImage(this.product, {super.key, required this.cuisine, this.truckEmoji, this.size = 92, this.wide = false});
  final Json product;
  final dynamic cuisine;
  final dynamic truckEmoji;
  final double size;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final emoji = _emojiTile();
    final url = photoUrl(product);
    if (url == null) return emoji;
    // The truck's own photo, with the emoji while it loads or if it cannot be loaded.
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .22),
      child: Image.network(
        url,
        width: wide ? double.infinity : size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: '${product['name']}',
        frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : emoji,
        errorBuilder: (_, __, ___) => emoji,
      ),
    );
  }

  Widget _emojiTile() {
    final colors = coverColors(cuisine);
    return ExcludeSemantics(
      child: Container(
        width: wide ? double.infinity : size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .22),
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: darkMode
                ? [Color.lerp(colors.last, cream, .35)!, Color.lerp(colors.first, cream, .45)!]
                : [Color.lerp(colors.last, Colors.white, .45)!, Color.lerp(colors.first, Colors.white, .55)!],
          ),
        ),
        child: Text(foodEmoji(product, truckEmoji), style: TextStyle(fontSize: size * .5, height: 1.15)),
      ),
    );
  }
}

/// One dish on a restaurant's menu.
class FoodCard extends StatelessWidget {
  const FoodCard(this.product, {super.key, required this.truck, this.best = false});
  final Json product;
  final Json truck;
  final bool best;

  @override
  Widget build(BuildContext context) {
    final available = yes(product['is_available']);
    return Opacity(
      opacity: available ? 1 : .6,
      child: Glass(
        padding: const EdgeInsets.all(12),
        radius: 24,
        onTap: () => openMeal(context, product['product_id']),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FoodImage(product, cuisine: truck['cuisine'], truckEmoji: truck['emoji']),
          gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${product['name']}', style: bold, maxLines: 2, overflow: TextOverflow.ellipsis),
              if ('${product['description'] ?? ''}'.isNotEmpty)
                SizedBox(width: double.infinity, child: DataText('${product['description']}', style: soft, maxLines: 2)),
              tags([
                if (best) Tag.dark(t('Best seller')),
                ...dietTags(product),
                kcal(product),
                if (n(product['review_count']) > 0) Rating(product['avg_rating'], count: product['review_count']),
                if (!available) Tag.red(t('Sold out')),
              ]),
              gap(8),
              Row(children: [
                Expanded(child: Text(egp(product['price']), style: bold.copyWith(fontSize: 16))),
                AddButton(product, isOpen: truck['is_open']),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A menu's categories as chips; [onPick] receives [everything] or a category.
class CategoryChips extends StatelessWidget {
  const CategoryChips({super.key, required this.choices, required this.value, required this.onPick, this.leading = const []});

  /// Category (English, as stored) and its emoji, or null for none.
  final Map<String, String?> choices;
  final String value;
  final ValueChanged<String> onPick;
  final List<Widget> leading;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(children: [
          ...leading,
          for (final choice in {everything: null, ...choices}.entries)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Pill(
                label: choice.key == everything ? t('All') : t(choice.key),
                emoji: choice.value,
                selected: choice.key == value,
                onTap: () => onPick(choice.key),
              ),
            ),
        ]),
      );
}

/// A rounded choice that is dark when selected.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.selected, required this.onTap, this.emoji, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? emoji;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? forest : veil(.62),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: selected ? forest : veil(.9)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (emoji != null) ...[
                ExcludeSemantics(child: Text(emoji!, style: const TextStyle(fontSize: 17, height: 1.2))),
                const SizedBox(width: 6)
              ],
              if (icon != null) ...[Icon(icon, size: 17, color: selected ? cream : forest), SizedBox(width: 6)],
              Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: selected ? cream : forest)),
            ]),
          ),
        ),
      );
}

class DishCard extends StatelessWidget {
  const DishCard(this.product, {super.key});
  final Json product;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 172,
        child: Glass(
          radius: 28,
          padding: const EdgeInsets.all(14),
          onTap: () => openMeal(context, product['product_id']),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ExcludeSemantics(child: Text(foodEmoji(product), style: const TextStyle(fontSize: 38, height: 1.25))),
            gap(4),
            Text('${product['name']}', style: bold, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text('${product['truck_name']}', style: soft, maxLines: 1, overflow: TextOverflow.ellipsis),
            tags([kcal(product), if (!yes(product['is_open'])) openTag(0)]),
            const Spacer(),
            gap(8),
            Row(children: [Expanded(child: Text(egp(product['price']), style: bold)), AddButton(product)]),
          ]),
        ),
      );
}

/// Cards side by side that scroll past the edge of the screen.
class DishScroller extends StatelessWidget {
  const DishScroller(this.products, {super.key});
  final List<Json> products;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final product in products) Padding(padding: const EdgeInsetsDirectional.only(end: 12), child: DishCard(product)),
          ]),
        ),
      );
}

class DishRow extends StatelessWidget {
  const DishRow(this.product, {super.key, this.tag, this.highlight = false});
  final Json product;
  final Widget? tag;
  final bool highlight;
  @override
  Widget build(BuildContext context) => Glass(
        padding: const EdgeInsets.all(12),
        border: highlight ? forest : null,
        onTap: () => openMeal(context, product['product_id']),
        child: Row(children: [
          Emoji(product['truck_emoji']),
          gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${product['name']}', style: bold),
              Text('${product['truck_name']}', style: soft),
              tags([
                tag,
                kcal(product),
                if (!yes(product['is_open'])) openTag(0),
                if (n(product['truck_rating']) > 0) Rating(product['truck_rating']),
              ]),
            ]),
          ),
          gap(8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(egp(product['price']), style: bold),
            gap(6),
            AddButton(product),
          ]),
        ]),
      );
}

class SimpleTruckTile extends StatelessWidget {
  const SimpleTruckTile(this.truck, this.note, {super.key, this.trailing});
  final Json truck;
  final String note;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Glass(
        padding: const EdgeInsets.all(12),
        onTap: () => openTruck(context, truck['truck_id']),
        child: Row(children: [
          Emoji(truck['emoji'], size: 46),
          gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${truck['name']}', style: bold),
              Text(note, style: soft),
            ]),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

class LoyaltyTile extends StatelessWidget {
  const LoyaltyTile(this.card, {super.key});
  final Json card;
  @override
  Widget build(BuildContext context) {
    final need = n(card['loyalty_threshold']), left = need - n(card['stamps']);
    return Glass(
      radius: 28,
      onTap: () => openTruck(context, card['truck_id']),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        amountRow(
            '${card['truck_emoji']} ${card['truck_name']}', t('{have} of {need}', {'have': left < 0 ? need : card['stamps'], 'need': need}),
            style: bold),
        gap(12),
        Stamps(card['stamps'], need),
        gap(10),
        Text(left <= 0 ? t('Reward ready. Use it at checkout.') : t('{count} until your reward', {'count': plural(left, 'more order')}),
            style: small),
      ]),
    );
  }
}

/// Average, total and the 5-to-1 star bars.
class RatingSummary extends StatelessWidget {
  const RatingSummary(this.summary, {super.key});
  final Json summary;
  @override
  Widget build(BuildContext context) {
    final total = n(summary['total_reviews']);
    return Glass(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Row(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(total == 0 ? '–' : n(summary['avg_rating']).toStringAsFixed(1), style: big),
          Text(plural(total, 'review'), style: soft),
        ]),
        gap(20),
        Expanded(
          child: Column(children: [
            for (var star = 5; star >= 1; star--)
              Row(children: [
                SizedBox(width: 30, child: Text('$star ★', style: soft)),
                Expanded(
                  child: ClipRRect(
                    borderRadius: const BorderRadiusDirectional.horizontal(end: Radius.circular(4)),
                    child: LinearProgressIndicator(
                        value: total == 0 ? 0 : n(summary['stars_$star']) / total, minHeight: 9, color: starColor, backgroundColor: faint),
                  ),
                ),
                SizedBox(width: 26, child: Text('${n(summary['stars_$star'])}', style: small, textAlign: TextAlign.end)),
              ]),
          ]),
        ),
      ]),
    );
  }
}

/// 🌱 and 🌶️ tags of a meal.
List<Widget> dietTags(Json product) => [
      if (yes(product['is_vegetarian'])) Tag('🌱 ${t('Vegetarian')}'),
      if (yes(product['is_spicy'])) Tag('🌶️ ${t('Spicy')}'),
    ];

class ReviewTile extends StatelessWidget {
  const ReviewTile(this.review, {super.key});
  final Json review;
  @override
  Widget build(BuildContext context) => Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Text('${review['full_name']}', style: bold)), starLine(review['rating'])]),
          if (review['product_name'] != null)
            Text(t('About {meal}', {'meal': review['product_name']}), style: small.copyWith(color: profitColor)),
          if ('${review['comment'] ?? ''}'.isNotEmpty) ...[
            gap(6),
            Text('${review['comment']}', textDirection: directionOf('${review['comment']}')),
          ],
          gap(6),
          Text(shortDate(review['created_at']), style: soft),
        ]),
      );
}

Future<void> reviewSheet(BuildContext context, dynamic receiptId, dynamic truckName) =>
    showSheet<void>(context, (_) => [_ReviewForm('$receiptId', '$truckName')]);

class _ReviewForm extends StatefulWidget {
  const _ReviewForm(this.receiptId, this.truckName);
  final String receiptId;
  final String truckName;
  @override
  State<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends State<_ReviewForm> {
  final _comment = TextEditingController();
  int _rating = 0;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('How was {truck}?', {'truck': widget.truckName}), style: title),
        gap(10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var star = 1; star <= 5; star++)
            IconButton(
              tooltip: plural(star, 'star'),
              iconSize: 38,
              onPressed: () => setState(() => _rating = star),
              icon: Icon(Icons.star_rounded, color: star <= _rating ? starColor : faint),
            ),
        ]),
        gap(6),
        Field(t('Your review'), _comment, lines: 3, maxLength: 500, hint: t('What did you order, and was it good?')),
        SubmitButton(t('Post review'), () async {
          if (_rating == 0) throw ApiException(t('Tap a star to rate your order.'), 0);
          final navigator = Navigator.of(context);
          await app.post('review_submit', {'receipt_id': widget.receiptId, 'rating': '$_rating', 'comment': _comment.text});
          navigator.pop();
          toast(t('Review posted'));
          app.reloadScreens();
        }),
      ]);
}
