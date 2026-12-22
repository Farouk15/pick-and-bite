// Truck admin: orders, stats, menu, calories, reviews, loyalty. The server limits each admin to their own truck.
import '../api.dart';
import '../ui.dart';
import 'account.dart';
import 'cards.dart';
import 'chat.dart' show Bubble;
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../catalog.dart' show photoUrl;
import 'meal.dart' show ScanPage, canScan, showMealQr;
import 'order.dart' show issueKinds;
import 'order.dart' show pickupText;

Future<Json> _dashboard([String period = 'week']) => app.get('admin_dashboard', {'period': period});
Json _truckOf(Json data) => Map<String, dynamic>.from(data['truck'] as Map);

class _AdminTop extends StatelessWidget {
  const _AdminTop(this.truck);
  final Json truck;
  @override
  Widget build(BuildContext context) {
    final isOpen = yes(truck['is_open']);
    return Row(children: [
      Emoji(truck['emoji'], size: 46),
      gap(10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${truck['name']}', style: title, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(t(isOpen ? 'Open for orders' : 'Closed'), style: soft),
        ]),
      ),
      Toggle(
        isOpen,
        (value) => attempt(context, () async {
          await app.post('admin_toggle_open', {'is_open': value ? '1' : '0'});
          toast(t(value ? 'Your truck is open' : 'Your truck is closed'));
          app.reloadScreens();
        }),
        label: t('Truck is open'),
      ),
      gap(6),
      const ThemeButton(),
      gap(6),
      const LanguageButton(),
      gap(6),
      RoundButton(Icons.logout_rounded, t('Sign out'), () => signOut(context)),
    ]);
  }
}

// ------------------------------------------------------------------ orders

const adminStatus = {'pending': 'New', 'preparing': 'Preparing', 'ready': 'Ready', 'collected': 'Collected', 'cancelled': 'Cancelled'};
String adminStatusText(dynamic status) => t(adminStatus['$status'] ?? '$status');
const _next = {
  'pending': ('preparing', 'Start preparing'),
  'preparing': ('ready', 'Mark as ready'),
  'ready': ('collected', 'Mark as collected'),
};

class AdminOrdersPage extends StatelessWidget {
  const AdminOrdersPage({super.key});
  @override
  Widget build(BuildContext context) => LoadView(
        load: _dashboard,
        every: 8,
        builder: (context, data, reload) {
          final orders = rows(data['orders']);
          final active = orders.where((order) => _next.containsKey(order['status'])).toList();
          final problems = rows(data['issues']).where((issue) => issue['status'] == 'open').toList();
          final done = orders.where((order) => !_next.containsKey(order['status'])).take(20).toList();
          return AppPage(
            onRefresh: reload,
            top: _AdminTop(_truckOf(data)),
            children: [
              Text(active.isEmpty ? t('All caught up') : t('{count} to finish', {'count': plural(active.length, 'order')}),
                  style: headline),
              gap(14),
              if (problems.isNotEmpty) ...[
                Text(t('{count} to answer', {'count': plural(problems.length, 'problem report')}), style: title.copyWith(color: danger)),
                gap(10),
                ...spaced(problems.map((issue) => IssueTile(issue))),
                gap(18),
              ],
              if (canScan) ...[
                BigButton(t('Scan a pickup'), () => open<void>(context, const ScanPage(pickups: true)),
                    icon: Icons.qr_code_scanner_rounded),
                gap(6),
                Text(t("Scan the QR code on the student's receipt to hand the order over."), style: soft),
                gap(14),
              ],
              if (active.isEmpty) Text(t('New orders appear here by themselves.'), style: soft),
              ...spaced(active.map((order) => _OrderCard(order, reload))),
              if (done.isNotEmpty) ...[
                section(t('Finished')),
                Lines([
                  for (final order in done)
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      amountRow(t('Order {id}', {'id': order['receipt_id']}), egp(order['total_amount']), style: bold),
                      Text('${order['items_summary']}', style: soft),
                      Text('${adminStatusText(order['status'])}${t(', ')}${shortDate(order['created_at'])}', style: small),
                    ]),
                ]),
              ],
            ],
          );
        },
      );
}

class _OrderCard extends StatelessWidget {
  const _OrderCard(this.order, this.reload);
  final Json order;
  final Future<void> Function() reload;

  Future<void> _set(BuildContext context, String status) => attempt(context, () async {
        final data = await app.post('admin_order_status', {'receipt_id': '${order['receipt_id']}', 'status': status});
        toast('${t('Order {id}', {'id': order['receipt_id']})}: ${adminStatusText(status)}'
            '${data['stamp_awarded'] == true ? t(', loyalty stamp added') : ''}');
        await reload();
      });

  Future<void> _cancel(BuildContext context) async {
    final sure = await confirm(context, t('Cancel order {id}?', {'id': order['receipt_id']}),
        t('The student will see it as cancelled. This cannot be undone.'), t('Cancel order'), t('Keep order'));
    if (sure && context.mounted) await _set(context, 'cancelled');
  }

  Future<void> _screenshot(BuildContext context) => attempt(context, () async {
        final bytes = await app.image('admin_screenshot', {'receipt_id': '${order['receipt_id']}'});
        if (!context.mounted) return;
        await showSheet<void>(
          context,
          (sheet) => [
            Text(t('Payment for order {id}', {'id': order['receipt_id']}), style: title),
            gap(12),
            ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(bytes, semanticLabel: t('Instapay payment screenshot'))),
            gap(14),
            BigButton(t('Close'), () => Navigator.pop(sheet)),
          ],
        );
      });

  @override
  Widget build(BuildContext context) {
    final next = _next['${order['status']}'];
    return Glass(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(t('Order {id}', {'id': order['receipt_id']}), style: title)),
          order['status'] == 'pending' ? Tag.dark(t('New')) : Tag(adminStatusText(order['status'])),
        ]),
        gap(8),
        Text('${order['items_summary']}', style: bold),
        if ('${order['notes'] ?? ''}'.isNotEmpty) ...[
          gap(8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: costColor.withValues(alpha: .16), borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.sticky_note_2_outlined, size: 18, color: forest),
              gap(8),
              Expanded(child: Text('${order['notes']}', style: small.copyWith(fontWeight: FontWeight.w500))),
            ]),
          ),
        ],
        gap(8),
        Text('${order['student_name']}${t(', ')}${order['phone']}\n${t('Pickup: {time}', {'time': pickupText(order['pickup_time'])})}',
            style: soft),
        gap(8),
        Row(children: [
          Expanded(
              child:
                  Text(
                      '${paymentName(order['payment_method'])}${yes(order['reward_redeemed']) ? t(', reward used') : ''}'
                      '${n(order['promo_discount']) > 0 ? t(', promo {code}', {'code': order['promo_code']}) : ''}',
                      style: small)),
          Text(egp(order['total_amount']), style: bold),
        ]),
        gap(14),
        if (yes(order['has_screenshot'])) ...[BigButton(t('View payment screenshot'), () => _screenshot(context), ghost: true), gap(10)],
        if (next != null) BigButton(t(next.$2), () => _set(context, next.$1)),
        gap(10),
        BigButton(t('Cancel order'), () => _cancel(context), ghost: true, color: danger),
      ]),
    );
  }
}

// ------------------------------------------------------------------ stats

class AdminStatsPage extends StatefulWidget {
  const AdminStatsPage({super.key});
  @override
  State<AdminStatsPage> createState() => _AdminStatsPageState();
}

class _AdminStatsPageState extends State<AdminStatsPage> {
  String _period = 'week';
  String _rank = 'by_qty';

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => _dashboard(_period),
        watch: _period,
        builder: (context, data, reload) {
          final profit = Map<String, dynamic>.from(data['profit'] as Map);
          final totals = Map<String, dynamic>.from(profit['summary'] as Map);
          final best = rows((data['best_sellers'] as Map)[_rank]).where((item) => n(item['qty_sold']) > 0).toList();
          final measure = _rank == 'by_qty' ? 'qty_sold' : 'total_revenue';
          final most = best.isEmpty ? 1 : n(best.first[measure]);

          return AppPage(
            onRefresh: reload,
            top: _AdminTop(_truckOf(data)),
            children: [
              Segment({'day': t('Day'), 'week': t('Week'), 'month': t('Month')}, _period, (value) => setState(() => _period = value)),
              gap(14),
              Glass(
                radius: 24,
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(t('Net profit'), style: TextStyle(color: moss)),
                  Text(egp(totals['net_profit']), style: big),
                  Text(t('{revenue} revenue minus {cost} cost', {'revenue': egp(totals['revenue']), 'cost': egp(totals['cost'])}),
                      style: soft),
                  gap(16),
                  ProfitChart(rows(profit['series']),
                      key: ValueKey('${profit['period']}'), firstColumn: t(_period == 'day' ? 'Hour' : 'Date')),
                ]),
              ),
              gap(12),
              Row(children: [
                Expanded(child: StatTile(t('Orders'), '${totals['order_count']}')),
                gap(12),
                Expanded(child: StatTile(t('Items sold'), '${totals['items_sold']}')),
              ]),
              gap(12),
              _Insights(Map<String, dynamic>.from(data['insights'] as Map? ?? const {})),
              section(t('Busiest hours')),
              _BusyHours(rows(data['hours'])),
              if (rows(data['meal_ratings']).isNotEmpty) ...[
                section(t('Meal ratings')),
                Lines([
                  for (final meal in rows(data['meal_ratings']))
                    Row(children: [
                      Expanded(child: Text('${meal['name']}', style: bold)),
                      Rating(meal['avg_rating'], count: meal['review_count']),
                    ]),
                ]),
              ],
              section(t('Best sellers, all time')),
              Segment({'by_qty': t('By quantity'), 'by_revenue': t('By revenue')}, _rank, (value) => setState(() => _rank = value)),
              gap(12),
              if (best.isEmpty)
                Text(t('Nothing sold yet.'), style: soft)
              else
                Lines([
                  for (final item in best)
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      amountRow('${item['name']}', _rank == 'by_qty' ? t('{n} sold', {'n': item['qty_sold']}) : egp(item['total_revenue']),
                          style: bold),
                      gap(6),
                      FractionallySizedBox(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: (n(item[measure]) / (most == 0 ? 1 : most)).clamp(.01, 1.0).toDouble(),
                        child: Container(
                            height: 10,
                            decoration: BoxDecoration(
                                color: profitColor, borderRadius: BorderRadiusDirectional.horizontal(end: Radius.circular(4)))),
                      ),
                    ]),
                ]),
            ],
          );
        },
      );
}

/// Customers, repeat customers, average order, promos and rewards in the chosen period.
class _Insights extends StatelessWidget {
  const _Insights(this.insights);
  final Json insights;
  @override
  Widget build(BuildContext context) {
    final customers = n(insights['customers']), repeat = n(insights['repeat_customers']);
    return Column(children: [
      Row(children: [
        Expanded(child: StatTile(t('Customers'), '${customers.toInt()}')),
        gap(12),
        Expanded(child: StatTile(t('Came back'), customers == 0 ? '–' : '${(repeat / customers * 100).round()}%')),
      ]),
      gap(12),
      Row(children: [
        Expanded(child: StatTile(t('Average order'), egp(insights['avg_order']))),
        gap(12),
        Expanded(child: StatTile(t('Rewards used'), '${n(insights['rewards_used']).toInt()}')),
      ]),
      gap(12),
      Row(children: [
        Expanded(child: StatTile(t('Orders with a promo'), '${n(insights['promo_orders']).toInt()}')),
        gap(12),
        Expanded(child: StatTile(t('Given in promos'), egp(insights['promo_discount']))),
      ]),
    ]);
  }
}

/// Orders per hour of the day, from the first to the last busy hour.
class _BusyHours extends StatelessWidget {
  const _BusyHours(this.hours);
  final List<Json> hours;
  @override
  Widget build(BuildContext context) {
    if (hours.isEmpty) return Text(t('No orders in this period.'), style: soft);
    final count = {for (final hour in hours) n(hour['hour']).toInt(): n(hour['orders']).toInt()};
    final first = count.keys.reduce((a, b) => a < b ? a : b), last = count.keys.reduce((a, b) => a > b ? a : b);
    final most = count.values.reduce((a, b) => a > b ? a : b);
    final peak = count.entries.firstWhere((entry) => entry.value == most).key;
    return Glass(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('Busiest at {time}', {'time': clockText(hourText('$peak:00'))}), style: bold),
        gap(12),
        SizedBox(
          height: 110,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var hour = first; hour <= last; hour++)
              Expanded(
                child: Semantics(
                  label: t('{time}: {count}', {'time': clockText(hourText('$hour:00')), 'count': plural(count[hour] ?? 0, 'order')}),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if ((count[hour] ?? 0) > 0) Text('${count[hour]}', style: soft.copyWith(fontSize: 10)),
                      Container(
                        height: ((count[hour] ?? 0) / most * 80).clamp(2, 80).toDouble(),
                        decoration: BoxDecoration(
                            color: hour == peak ? costColor : profitColor,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        Container(height: 1, color: ink(.25)),
        gap(4),
        Row(children: [
          Text('$first:00', style: soft.copyWith(fontSize: 11)),
          const Spacer(),
          Text('$last:00', style: soft.copyWith(fontSize: 11)),
        ]),
      ]),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile(this.label, this.value, {super.key});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Glass(
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: soft),
            Text(value, style: title.copyWith(fontSize: 22, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

/// Cost + profit stacked: the full bar is revenue. Tap a bar for its numbers.
class ProfitChart extends StatefulWidget {
  const ProfitChart(this.series, {super.key, required this.firstColumn});
  final List<Json> series;
  final String firstColumn;
  @override
  State<ProfitChart> createState() => _ProfitChartState();
}

class _ProfitChartState extends State<ProfitChart> {
  static const double _height = 160;
  int? _picked;
  bool _table = false;

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    if (series.isEmpty) return Text(t('No sales in this period.'), style: soft);
    final highest = series.map((day) => n(day['revenue'])).fold<num>(1, (a, b) => b > a ? b : a);
    final step = (series.length / 5).ceil();
    final index = _picked;
    final picked = index != null && index < series.length ? series[index] : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [_legend(profitColor, t('Profit')), gap(16), _legend(costColor, t('Cost'))]),
      gap(12),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < series.length; i++) Expanded(child: _bar(i, highest)),
      ]),
      Container(height: 1, color: ink(.25)),
      gap(4),
      Row(children: [
        for (var i = 0; i < series.length; i += step)
          Expanded(
            flex: i + step > series.length ? series.length - i : step,
            child: Text('${series[i]['label']}',
                textAlign: step == 1 ? TextAlign.center : TextAlign.start, maxLines: 1, style: soft.copyWith(fontSize: 11)),
          ),
      ]),
      gap(10),
      Text(
        picked == null
            ? t('Tap a bar for its numbers. The full bar is revenue.')
            : t('{label}: {revenue} revenue, {cost} cost, {profit} profit', {
                'label': picked['label'],
                'revenue': egp(picked['revenue']),
                'cost': egp(picked['cost']),
                'profit': egp(picked['profit'])
              }),
        style: small,
      ),
      Align(
          alignment: AlignmentDirectional.centerStart,
          child: LinkButton(t(_table ? 'Hide table' : 'Show as a table'), () => setState(() => _table = !_table))),
      if (_table)
        Table(children: [
          TableRow(children: [
            for (final name in [widget.firstColumn, t('Revenue'), t('Cost'), t('Profit')]) _cell(name, soft, name == widget.firstColumn),
          ]),
          for (final day in series)
            TableRow(children: [
              _cell('${day['label']}', small, true),
              for (final key in ['revenue', 'cost', 'profit']) _cell(n(day[key]).toStringAsFixed(0), small, false),
            ]),
        ]),
    ]);
  }

  Widget _cell(String text, TextStyle style, bool first) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(text, style: style, textAlign: first ? TextAlign.start : TextAlign.end));

  Widget _legend(Color color, String name) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 11, height: 11, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        gap(6),
        Text(name, style: small),
      ]);

  Widget _bar(int index, num highest) {
    final day = widget.series[index];
    double tall(String key) => (n(day[key]) / highest * (_height - 4)).clamp(0, _height).toDouble();
    return Semantics(
      button: true,
      label: t('{label}: {revenue} revenue, {cost} cost, {profit} profit',
          {'label': day['label'], 'revenue': egp(day['revenue']), 'cost': egp(day['cost']), 'profit': egp(day['profit'])}),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _picked = index),
        child: Container(
          height: _height,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          alignment: Alignment.bottomCenter,
          color: index == _picked ? ink(.08) : null,
          child: SizedBox(
            width: 24, // narrower by itself when there are many days
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  height: tall('profit'),
                  decoration: BoxDecoration(color: profitColor, borderRadius: BorderRadius.vertical(top: Radius.circular(4)))),
              const SizedBox(height: 2),
              Container(height: tall('cost'), color: costColor),
            ]),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ menu

class AdminMenuPage extends StatelessWidget {
  const AdminMenuPage({super.key});
  @override
  Widget build(BuildContext context) => LoadView(
        load: _dashboard,
        builder: (context, data, reload) {
          final products = rows(data['products']);
          final truck = _truckOf(data);
          void edit(Json product) => showSheet<void>(context, (_) => [_ProductForm(product)]);
          return AppPage(
            onRefresh: reload,
            top: _AdminTop(_truckOf(data)),
            children: [
              Row(children: [
                Expanded(child: BigButton(t('Add item'), () => edit(const {'is_available': 1}), icon: Icons.add_rounded)),
                gap(12),
                Expanded(child: BigButton(t('Count calories'), () => open<void>(context, CaloriesPage(products)), ghost: true)),
              ]),
              gap(14),
              _PrepTimeForm('${truck['prep_minutes'] ?? 12}', key: ValueKey(truck['prep_minutes'])),
              gap(18),
              ...spaced(products.map((product) => Opacity(
                    opacity: yes(product['is_available']) ? 1 : .65,
                    child: Glass(
                      onTap: () => edit(product),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${product['name']}', style: bold),
                            Text(t('Sells for {price}, costs {cost}', {'price': egp(product['price']), 'cost': egp(product['cost_price'])}),
                                style: soft),
                            tags([
                              Tag(t('${product['category']}')),
                              kcal(product) ?? Tag.red(t('No calories yet')),
                              if (!yes(product['is_available'])) Tag.red(t('Sold out'))
                            ]),
                          ]),
                        ),
                        IconButton(
                          tooltip: t('QR code'),
                          icon: Icon(Icons.qr_code_2_rounded, color: forest),
                          onPressed: () => showMealQr(context,
                              name: product['name'], truckName: truck['name'], url: '${data['meal_link']}${product['product_id']}'),
                        ),
                        Icon(Icons.edit_outlined, size: 20, color: forest),
                      ]),
                    ),
                  ))),
            ],
          );
        },
      );
}

class _ProductForm extends StatefulWidget {
  const _ProductForm(this.product);
  final Json product;
  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  static const _names = ['name', 'description', 'price', 'cost_price', 'calories', 'category'];
  late final Map<String, TextEditingController> _fields = {
    for (final name in _names) name: TextEditingController(text: '${widget.product[name] ?? ''}'),
  };
  late bool _available = yes(widget.product['is_available']);
  late bool _vegetarian = yes(widget.product['is_vegetarian']), _spicy = yes(widget.product['is_spicy']);
  Uint8List? _photo; // chosen now, sent after the item is saved
  bool _removePhoto = false;

  Future<void> _pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        toast(t('The photo must be smaller than 5 MB.'), bad: true);
        return;
      }
      if (mounted) {
        setState(() {
          _photo = bytes;
          _removePhoto = false;
        });
      }
    } catch (_) {
      toast(t('The picture could not be opened. Try another one.'), bad: true);
    }
  }

  Widget _photoRow() {
    final url = _removePhoto ? null : photoUrl(widget.product);
    final photo = _photo;
    Widget preview = Container(
      width: 84,
      height: 84,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: veil(.6), borderRadius: BorderRadius.circular(18)),
      child: Icon(Icons.photo_camera_outlined, color: moss),
    );
    if (photo != null) {
      preview = Image.memory(photo, width: 84, height: 84, fit: BoxFit.cover, semanticLabel: t('Chosen photo'));
    } else if (url != null) {
      preview = Image.network(url, width: 84, height: 84, fit: BoxFit.cover, errorBuilder: (_, __, ___) => preview);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(18), child: preview),
        gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BigButton(t(photo == null && url == null ? 'Add a photo' : 'Change photo'), _pickPhoto,
                ghost: true, icon: Icons.image_outlined),
            if (photo != null || url != null)
              LinkButton(t('Remove photo'), () => setState(() {
                    _photo = null;
                    _removePhoto = true;
                  })),
          ]),
        ),
      ]),
    );
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    final sure = await confirm(
        context,
        t('Delete {name}?', {'name': widget.product['name']}),
        t('Its past sales also disappear from your stats. To hide it for now, mark it unavailable instead.'),
        t('Delete item'),
        t('Keep it'));
    if (!sure || !mounted) return;
    await attempt(context, () async {
      await app.post('admin_delete_product', {'product_id': '${widget.product['product_id']}'});
      navigator.pop();
      toast(t('Item deleted'));
      app.reloadScreens();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.product['product_id'] == null;
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t(isNew ? 'New menu item' : 'Edit item'), style: title),
      gap(14),
      _photoRow(),
      Field(t('Name'), _fields['name']!, maxLength: 140),
      Field(t('Description'), _fields['description']!, maxLength: 255),
      Row(children: [
        Expanded(child: Field(t('Price (EGP)'), _fields['price']!, keyboard: decimal)),
        gap(12),
        Expanded(child: Field(t('Cost (EGP)'), _fields['cost_price']!, keyboard: decimal)),
      ]),
      Row(children: [
        Expanded(child: Field(t('Calories'), _fields['calories']!, keyboard: TextInputType.number)),
        gap(12),
        Expanded(child: Field(t('Category'), _fields['category']!, hint: 'Main', maxLength: 60)),
      ]),
      Row(children: [
        Expanded(child: Text(t('Available to order'), style: bold)),
        Toggle(_available, (value) => setState(() => _available = value), label: t('Available to order')),
      ]),
      Row(children: [
        Expanded(child: Text('🌱 ${t('Vegetarian')}', style: bold)),
        Toggle(_vegetarian, (value) => setState(() => _vegetarian = value), label: t('Vegetarian')),
      ]),
      Row(children: [
        Expanded(child: Text('🌶️ ${t('Spicy')}', style: bold)),
        Toggle(_spicy, (value) => setState(() => _spicy = value), label: t('Spicy')),
      ]),
      gap(14),
      SubmitButton(t('Save item'), () async {
        final navigator = Navigator.of(context);
        final saved = await app.post('admin_save_product', {
          if (!isNew) 'product_id': '${widget.product['product_id']}',
          for (final field in _fields.entries) field.key: field.value.text.trim(),
          'is_available': _available ? '1' : '',
          'is_vegetarian': _vegetarian ? '1' : '',
          'is_spicy': _spicy ? '1' : '',
        });
        final id = '${saved['product_id']}', photo = _photo;
        if (photo != null) {
          await app.upload('admin_product_photo', {'product_id': id}, 'photo', photo);
        } else if (_removePhoto) {
          await app.post('admin_remove_photo', {'product_id': id});
        }
        navigator.pop();
        toast(t('Item saved'));
        app.reloadScreens();
      }),
      if (!isNew) ...[gap(10), BigButton(t('Delete item'), _delete, ghost: true, color: danger)],
    ]);
  }
}

// ------------------------------------------------------------------ calorie chatbot

class CaloriesPage extends StatefulWidget {
  const CaloriesPage(this.products, {super.key});
  final List<Json> products;
  @override
  State<CaloriesPage> createState() => _CaloriesPageState();
}

class _CaloriesPageState extends State<CaloriesPage> {
  final _text = TextEditingController();
  final List<(String, Json)> _answers = [];

  static const _example = '150g chicken, 1 bun, 1 tbsp mayo';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _count(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    _text.clear();
    await attempt(context, () async {
      final data = await app.post('admin_calories', {'ingredients': text});
      if (mounted) setState(() => _answers.insert(0, (text, data)));
    });
  }

  @override
  Widget build(BuildContext context) => AppPage(
        top: BackBar(t('Calorie helper')),
        footer: Glass(
          blur: true,
          radius: 30,
          padding: const EdgeInsets.all(6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                textInputAction: TextInputAction.send,
                onSubmitted: _count,
                decoration: InputDecoration(
                    hintText: t('150g chicken, 1 bun'),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none),
              ),
            ),
            DarkRound(Icons.send_rounded, t('Send'), () => _count(_text.text)),
          ]),
        ),
        children: [
          Bubble(t('List the ingredients with amounts, separated by commas. I add up the calories.')),
          if (_answers.isEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ActionChip(
                label: Text(_example, style: small),
                backgroundColor: veil(.6),
                side: BorderSide.none,
                shape: const StadiumBorder(),
                onPressed: () => _count(_example),
              ),
            ),
          for (final (question, answer) in _answers) ...[
            Bubble(question, mine: true),
            _CalorieAnswer(answer, widget.products, key: ObjectKey(answer)),
            gap(20),
          ],
        ],
      );
}

class _CalorieAnswer extends StatefulWidget {
  const _CalorieAnswer(this.answer, this.products, {super.key});
  final Json answer;
  final List<Json> products;
  @override
  State<_CalorieAnswer> createState() => _CalorieAnswerState();
}

class _CalorieAnswerState extends State<_CalorieAnswer> {
  late String? _product = widget.products.isEmpty ? null : '${widget.products.first['product_id']}';

  @override
  Widget build(BuildContext context) {
    final found = rows(widget.answer['breakdown']);
    final unknown = widget.answer['unknown'] as List? ?? const [];
    final total = n(widget.answer['total_calories']);
    return Glass(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('{n} kcal', {'n': total}), style: big),
        gap(6),
        for (final item in found)
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: amountRow('${item['input']}', '${item['calories']}')),
        if (unknown.isNotEmpty)
          Text(t('Not in my table, so not counted: {words}', {'words': unknown.join(t(', '))}), style: small.copyWith(color: danger)),
        if (found.isNotEmpty && _product != null) ...[
          gap(12),
          Text(t('Save to'), style: small.copyWith(fontWeight: FontWeight.w500)),
          DropdownButton<String>(
            value: _product,
            isExpanded: true,
            borderRadius: BorderRadius.circular(16),
            style: bold.copyWith(fontFamily: 'Poppins'),
            items: [
              for (final product in widget.products)
                DropdownMenuItem<String>(
                    value: '${product['product_id']}', child: Text('${product['name']}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) => setState(() => _product = value),
          ),
          gap(12),
          SubmitButton(t('Save to product'), () async {
            await app.post('admin_save_calories', {'product_id': '$_product', 'calories': '$total'});
            toast(t('Saved {n} kcal', {'n': total}));
            app.reloadScreens();
          }),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ reviews and loyalty

class AdminReviewsPage extends StatefulWidget {
  const AdminReviewsPage({super.key});
  @override
  State<AdminReviewsPage> createState() => _AdminReviewsPageState();
}

class _AdminReviewsPageState extends State<AdminReviewsPage> {
  String _kind = 'truck';

  @override
  Widget build(BuildContext context) => LoadView(
        load: _dashboard,
        builder: (context, data, reload) {
          final reviews = rows(data['reviews']), mealReviews = rows(data['meal_reviews']), ratings = rows(data['meal_ratings']);
          return AppPage(onRefresh: reload, top: _AdminTop(_truckOf(data)), children: [
            Segment({'truck': t('Your truck'), 'meals': t('Meals'), 'problems': t('Problems')}, _kind,
                (value) => setState(() => _kind = value)),
            gap(14),
            if (_kind == 'problems') ...[
              if (rows(data['issues']).isEmpty)
                EmptyNote(heading: t('No problems reported'), text: t('Students can report a problem after they collect an order.')),
              ...spaced(rows(data['issues']).map((issue) => IssueTile(issue))),
            ] else if (_kind == 'truck') ...[
              RatingSummary(Map<String, dynamic>.from(data['review_summary'] as Map)),
              gap(20),
              if (reviews.isEmpty) EmptyNote(heading: t('No reviews yet'), text: t('Students can review after they collect an order.')),
              ...spaced(reviews.map((review) => ReviewTile(review))),
            ] else ...[
              if (ratings.isEmpty)
                EmptyNote(heading: t('No meal reviews yet'), text: t('Students can rate a meal after they collect it.'))
              else ...[
                Text(t('Best and worst rated'), style: title),
                gap(10),
                Lines([
                  for (final meal in ratings)
                    Row(children: [
                      Expanded(child: Text('${meal['name']}', style: bold)),
                      Rating(meal['avg_rating'], count: meal['review_count']),
                    ]),
                ]),
                section(t('Latest meal reviews')),
                ...spaced(mealReviews.map((review) => ReviewTile(review))),
              ],
            ],
          ]);
        },
      );
}

/// A student's problem report; open ones have an Answer button.
class IssueTile extends StatelessWidget {
  const IssueTile(this.issue, {super.key});
  final Json issue;

  @override
  Widget build(BuildContext context) {
    final status = '${issue['status']}';
    return Glass(
      border: status == 'open' ? danger : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(t(issueKinds[issue['kind']] ?? '${issue['kind']}'), style: bold)),
          switch (status) {
            'open' => Tag.red(t('Needs an answer')),
            'refunded' => Tag(t('Refunded {amount}', {'amount': egp(issue['refund_amount'])}), dot: profitColor),
            'resolved' => Tag(t('Resolved')),
            _ => Tag(t('Not accepted')),
          },
        ]),
        Text(t('Order {id}, {name}, {date}', {'id': issue['receipt_id'], 'name': issue['student_name'], 'date': shortDate(issue['created_at'])}),
            style: soft),
        gap(6),
        Text('${issue['items_summary'] ?? ''}', style: small),
        if ('${issue['message']}'.isNotEmpty) ...[gap(6), DataText('“${issue['message']}”')],
        if ('${issue['reply'] ?? ''}'.isNotEmpty) ...[gap(6), Text(t('Your answer: {reply}', {'reply': issue['reply']}), style: soft)],
        if (status == 'open') ...[
          gap(10),
          BigButton(t('Answer'), () => _answerSheet(context, issue), icon: Icons.reply_rounded),
        ],
      ]),
    );
  }
}

Future<void> _answerSheet(BuildContext context, Json issue) {
  final reply = TextEditingController(), refund = TextEditingController(text: '${n(issue['total_amount']).round()}');
  Future<void> answer(NavigatorState navigator, String action) async {
    await app.post('admin_issue_answer', {
      'issue_id': '${issue['issue_id']}',
      'action': action,
      'refund': refund.text.trim(),
      'reply': reply.text.trim(),
    });
    navigator.pop();
    toast(t('Answer sent to the student.'));
    app.reloadScreens();
  }

  return showSheet<void>(
    context,
    (sheet) => [
      Text(t('Answer the report'), style: title),
      Text(t('Order {id}, total {amount}', {'id': issue['receipt_id'], 'amount': egp(issue['total_amount'])}), style: soft),
      gap(14),
      Field(t('Message to the student (optional)'), reply, lines: 2, maxLength: 500, hint: t('Sorry about that!')),
      Field(t('Refund in EGP'), refund, keyboard: TextInputType.number, maxLength: 7),
      SubmitButton(t('Refund to their wallet'), () => answer(Navigator.of(sheet), 'refund')),
      gap(10),
      Row(children: [
        Expanded(child: SubmitButton(t('Resolved, no refund'), () => answer(Navigator.of(sheet), 'resolve'))),
        gap(10),
        Expanded(child: SubmitButton(t('Not accepted'), () => answer(Navigator.of(sheet), 'reject'))),
      ]),
    ],
  ).whenComplete(() => disposeAfterSheet([reply, refund]));
}

class AdminLoyaltyPage extends StatelessWidget {
  const AdminLoyaltyPage({super.key});
  @override
  Widget build(BuildContext context) => LoadView(
        load: _dashboard,
        builder: (context, data, reload) {
          final truck = _truckOf(data), loyalty = data['loyalty'] as Map;
          final summary = loyalty['summary'] as Map, members = rows(loyalty['members']);
          final need = n(truck['loyalty_threshold']);
          return AppPage(onRefresh: reload, top: _AdminTop(truck), children: [
            Row(children: [
              Expanded(child: StatTile(t('Active cards'), '${summary['active_cards']}')),
              gap(12),
              Expanded(child: StatTile(t('Rewards used'), '${summary['rewards_redeemed']}')),
            ]),
            gap(12),
            _ThresholdForm('$need'),
            section(t('Promo codes and happy hours')),
            Text(t('A code gives a discount when students type it. A happy hour applies by itself between its times.'),
                style: soft),
            gap(12),
            ...spaced(rows(data['promos']).map((promo) => _PromoTile(promo))),
            gap(12),
            BigButton(t('New promo'), () => showSheet<void>(context, (_) => [const _PromoForm()]), icon: Icons.add_rounded),
            section(t('Card holders')),
            if (members.isEmpty)
              Text(t('Nobody has a card yet.'), style: soft)
            else
              Lines([
                for (final member in members)
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    amountRow('${member['full_name']}', t('{have} of {need}', {'have': member['stamps'], 'need': need}), style: bold),
                    gap(10),
                    Stamps(member['stamps'], need),
                  ]),
              ]),
          ]);
        },
      );
}

class _PromoTile extends StatelessWidget {
  const _PromoTile(this.promo);
  final Json promo;

  Future<void> _delete(BuildContext context) async {
    if (!await confirm(context, t('Delete this promo?'), t('Students can no longer use it.'), t('Delete'), t('Keep it'))) return;
    if (!context.mounted) return;
    await attempt(context, () async {
      await app.post('admin_delete_promo', {'promo_id': '${promo['promo_id']}'});
      app.reloadScreens();
    });
  }

  @override
  Widget build(BuildContext context) {
    final code = promo['code'], active = yes(promo['is_active']);
    final hours = promo['start_time'] == null
        ? t('All day')
        : '${clockText(hourText(promo['start_time']))} – ${clockText(hourText(promo['end_time']))}';
    return Glass(
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(code == null ? t('Happy hour, {n}% off', {'n': promo['percent']}) : t('{code}: {n}% off', {'code': code, 'n': promo['percent']}),
                style: bold),
            Text(hours, style: soft),
            tags([
              if (active && yes(promo['valid_now'])) Tag(t('On now'), dot: profitColor),
              if (!active) Tag.red(t('Switched off')),
            ]),
          ]),
        ),
        Toggle(
            active,
            (value) => attempt(context, () async {
                  await app.post('admin_promo_active', {'promo_id': '${promo['promo_id']}', 'is_active': value ? '1' : ''});
                  app.reloadScreens();
                }),
            label: t('Promo is on')),
        IconButton(tooltip: t('Delete'), onPressed: () => _delete(context), icon: Icon(Icons.delete_outline_rounded, color: danger)),
      ]),
    );
  }
}

class _PromoForm extends StatefulWidget {
  const _PromoForm();
  @override
  State<_PromoForm> createState() => _PromoFormState();
}

class _PromoFormState extends State<_PromoForm> {
  final _code = TextEditingController(), _percent = TextEditingController(text: '10');
  String _kind = 'code';
  TimeOfDay? _start, _end;

  @override
  void dispose() {
    _code.dispose();
    _percent.dispose();
    super.dispose();
  }

  String _hhmm(TimeOfDay? time) => time == null ? '' : '${time.hour}:${time.minute.toString().padLeft(2, '0')}';

  Future<void> _pick(bool start) async {
    final picked = await showTimePicker(
        context: context, initialTime: (start ? _start : _end) ?? TimeOfDay(hour: start ? 14 : 16, minute: 0));
    if (picked != null && mounted) setState(() => start ? _start = picked : _end = picked);
  }

  Widget _timeButton(bool start) {
    final time = start ? _start : _end;
    return BigButton(
        time == null ? t(start ? 'Start time' : 'End time') : clockText(clock(DateTime(2000, 1, 1, time.hour, time.minute))),
        () => _pick(start),
        ghost: true,
        icon: Icons.schedule_rounded);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('New promo'), style: title),
        gap(12),
        Segment({'code': t('Promo code'), 'happy': t('Happy hour')}, _kind, (value) => setState(() => _kind = value)),
        gap(14),
        if (_kind == 'code') Field(t('Code'), _code, maxLength: 30, hint: 'WELCOME10'),
        Field(t('Discount in percent (1 to 90)'), _percent, keyboard: TextInputType.number, maxLength: 2),
        Text(t(_kind == 'code' ? 'Only between these times (leave empty for all day)' : 'Every day between'), style: small),
        gap(8),
        Row(children: [Expanded(child: _timeButton(true)), gap(10), Expanded(child: _timeButton(false))]),
        gap(16),
        SubmitButton(t('Save promo'), () async {
          final percent = int.tryParse(_percent.text.trim()) ?? 0;
          if (percent < 1 || percent > 90) throw ApiException(t('Choose a discount from 1 to 90 percent.'), 0);
          final navigator = Navigator.of(context);
          await app.post('admin_save_promo', {
            'code': _kind == 'code' ? _code.text.trim() : '',
            'percent': '$percent',
            'start_time': _hhmm(_start),
            'end_time': _hhmm(_end),
          });
          navigator.pop();
          toast(t('Promo saved.'));
          app.reloadScreens();
        }),
      ]);
}

class _ThresholdForm extends StatefulWidget {
  const _ThresholdForm(this.current);
  final String current;
  @override
  State<_ThresholdForm> createState() => _ThresholdFormState();
}

class _ThresholdFormState extends State<_ThresholdForm> {
  late final _stamps = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _stamps.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Glass(
        radius: 24,
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t('Stamps for a reward'), style: title),
          gap(4),
          Text(t("Students get one stamp per collected order. The change applies to everyone's card."), style: soft),
          gap(14),
          Field(t('Number of stamps (1 to 30)'), _stamps, keyboard: TextInputType.number, maxLength: 2),
          SubmitButton(t('Save'), () async {
            final value = int.tryParse(_stamps.text) ?? 0;
            if (value < 1 || value > 30) throw ApiException(t('Choose a number from 1 to 30.'), 0);
            await app.post('admin_loyalty', {'loyalty_threshold': '$value'});
            toast(t('Saved'));
            app.reloadScreens();
          }),
        ]),
      );
}

/// How long an order usually takes; students see it on the restaurant cards.
class _PrepTimeForm extends StatefulWidget {
  const _PrepTimeForm(this.current, {super.key});
  final String current;
  @override
  State<_PrepTimeForm> createState() => _PrepTimeFormState();
}

class _PrepTimeFormState extends State<_PrepTimeForm> {
  late final _minutes = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Glass(
        radius: 24,
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t('Ready in'), style: title),
          gap(4),
          Text(t('About how many minutes an order takes. Students see it on your card.'), style: soft),
          gap(14),
          Field(t('Minutes (1 to 120)'), _minutes, keyboard: TextInputType.number, maxLength: 3),
          SubmitButton(t('Save'), () async {
            final value = int.tryParse(_minutes.text.trim()) ?? 0;
            if (value < 1 || value > 120) throw ApiException(t('Choose a number from 1 to 120.'), 0);
            await app.post('admin_prep_time', {'prep_minutes': '$value'});
            toast(t('Saved'));
            app.reloadScreens();
          }),
        ]),
      );
}
