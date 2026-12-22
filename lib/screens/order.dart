// Cart, checkout and the live receipt.
import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'package:qr_flutter/qr_flutter.dart';

import '../api.dart';
import '../catalog.dart' show readyMinutes;
import '../notify.dart';
import '../ui.dart';
import 'cards.dart';
import 'group.dart';
import 'meal.dart' show pickupLink, qrInk;
import 'wallet.dart' show topUpSheet;

/// The next five half hours, at least 15 minutes from now.
List<String> nextPickupSlots(DateTime now) {
  const half = 30 * 60 * 1000;
  final first = ((now.millisecondsSinceEpoch + 15 * 60 * 1000) / half).ceil() * half;
  return [for (var i = 0; i < 5; i++) clock(DateTime.fromMillisecondsSinceEpoch(first + i * half))];
}

/// Puts a past order's meals back in the cart and opens the cart.
Future<void> orderAgain(BuildContext context, dynamic receiptId, {bool replace = false}) => attempt(context, () async {
      try {
        final data = await app.post('reorder', {'receipt_id': '$receiptId', if (replace) 'replace_cart': '1'});
        final skipped = data['skipped'] as List? ?? const [];
        toast(skipped.isEmpty
            ? t('Added to your cart')
            : t('Added to your cart. Not available now: {items}', {'items': skipped.join(t(', '))}));
        app.openTab(3);
      } on ApiException catch (error) {
        if (error.data['conflict'] != true || !context.mounted) rethrow;
        if (await confirm(context, t('Start a new cart?'), error.message, t('Clear cart and add these'), t('Keep my cart')) &&
            context.mounted) {
          await orderAgain(context, receiptId, replace: true);
        }
      }
    });

/// "No onions": a note for the truck about one meal in the cart.
Future<void> _noteSheet(BuildContext context, Json item, Future<void> Function() reload) {
  final note = TextEditingController(text: '${item['note'] ?? ''}');
  return showSheet<void>(
    context,
    (sheet) => [
      Text(t('Note for {meal}', {'meal': item['name']}), style: title),
      gap(4),
      Text(t('The truck sees it with your order.'), style: soft),
      gap(14),
      Field(t('Your note'), note, maxLength: 200, hint: t('No onions, extra sauce…')),
      SubmitButton(t('Save note'), () async {
        final navigator = Navigator.of(sheet);
        await app.post('cart_note', {'product_id': '${item['product_id']}', 'note': note.text});
        navigator.pop();
        await reload();
      }),
    ],
  ).whenComplete(() => disposeAfterSheet([note]));
}

class CartPage extends StatelessWidget {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('cart'),
        builder: (context, data, reload) {
          final items = rows(data['items']);
          Future<void> change(Json item, num quantity) => attempt(context, () async {
                await app.post('cart_update', {'product_id': '${item['product_id']}', 'quantity': '$quantity'});
                await reload();
              });

          return AppPage(
            onRefresh: reload,
            top: Text(t('Your cart'), style: headline),
            children: items.isEmpty
                ? [
                    const MyGroups(),
                    EmptyNote(
                        heading: t('Nothing here yet'),
                        text: t('Pick a restaurant and add something tasty.'),
                        button: t('Browse restaurants'),
                        onTap: () => app.openTab(0)),
                    if (app.role == 'user')
                      Center(child: LinkButton(t('Join a group order with a code'), () => joinGroupSheet(context))),
                  ]
                : [
                    const MyGroups(),
                    Text('${items.first['truck_emoji']} ${t('From {truck}', {'truck': items.first['truck_name']})}',
                        style: TextStyle(color: moss)),
                    gap(12),
                    Lines([
                      for (final item in items)
                        Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${item['name']}', style: bold),
                              Text(t('{price} each', {'price': egp(item['price'])}), style: soft),
                              if (!yes(item['is_available'])) Text(t('Sold out'), style: small.copyWith(color: danger)),
                              if ('${item['note'] ?? ''}'.isNotEmpty)
                                Text('“${item['note']}”', style: small.copyWith(fontStyle: FontStyle.italic)),
                              LinkButton(t('${item['note'] ?? ''}'.isEmpty ? 'Add a note' : 'Edit note'),
                                  () => _noteSheet(context, item, reload)),
                            ]),
                          ),
                          IconButton(
                              tooltip: t(n(item['quantity']) == 1 ? 'Remove {name}' : 'One less {name}', {'name': item['name']}),
                              onPressed: () => change(item, n(item['quantity']) - 1),
                              icon: Icon(Icons.remove_rounded, color: forest)),
                          Text('${item['quantity']}', style: bold),
                          IconButton(
                              tooltip: t('One more {name}', {'name': item['name']}),
                              onPressed: n(item['quantity']) >= 20 ? null : () => change(item, n(item['quantity']) + 1),
                              icon: Icon(Icons.add_rounded, color: forest)),
                        ]),
                    ]),
                    gap(20),
                    amountRow(t('Subtotal'), egp(data['subtotal']), style: title),
                    gap(16),
                    BigButton(t('Choose pickup and pay'), () async {
                      if (app.me == null) return openLogin(context, tab: 3);
                      await open<void>(context, const CheckoutPage());
                      await reload(); // the cart is empty after an order
                    }),
                    if (app.role == 'user') ...[
                      gap(10),
                      BigButton(t('Order with friends'), () => startGroupOrder(context, items.first['truck_id']),
                          ghost: true, icon: Icons.group_add_outlined),
                      gap(4),
                      Text(t('Your meals move into a group order. Friends add theirs and each pays their share from their wallet.'),
                          style: soft),
                      Center(child: LinkButton(t('Join a group order with a code'), () => joinGroupSheet(context))),
                    ],
                  ],
          );
        },
      );
}

class CheckoutPage extends StatefulWidget {
  const CheckoutPage({super.key});
  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  /// Stored with the order as typed here, in English, for the truck to read.
  static const _asap = 'ASAP';
  static const _notes = {
    'cash': 'Pay at the truck window',
    'instapay': 'Transfer, then add a screenshot',
    'visa': 'No card number needed, nothing is charged',
  };
  num _balance = 0, _due = 0; // wallet balance and what this order costs

  late final List<String> _slots = nextPickupSlots(DateTime.now());
  String _slot = _asap;
  int _minutes = 12;
  String _payment = 'cash';
  bool _useReward = false;

  /// The promo code applied (the preview checks it); [_sendCode] is what goes with the order.
  final _code = TextEditingController();
  String _promo = '';
  String _sendCode = '';

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }
  Uint8List? _screenshot;


  Future<void> _pickScreenshot() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _screenshot = bytes);
    } catch (_) {
      toast(t('The picture could not be opened. Try another one.'), bad: true);
    }
  }

  Future<void> _place() async {
    final navigator = Navigator.of(context);
    final pickup = _slot == _asap ? 'ASAP (about $_minutes min)' : _slot;
    final order = {
      'pickup_time': pickup,
      'payment_method': _payment,
      if (_useReward) 'redeem_loyalty': '1',
      if (_sendCode.isNotEmpty) 'promo_code': _sendCode,
    };
    final screenshot = _screenshot;
    Json data;
    if (_payment == 'instapay') {
      if (screenshot == null) throw ApiException(t('Add your Instapay screenshot first.'), 0);
      if (screenshot.length > 5 * 1024 * 1024) throw ApiException(t('That screenshot is larger than 5 MB.'), 0);
      data = await app.upload('checkout_place', order, 'instapay_screenshot', screenshot);
    } else {
      data = await app.post('checkout_place', order);
    }
    toast(t('Order placed'));
    unawaited(OrderAlerts.askPermission()); // to say when it is ready
    unawaited(navigator.pushReplacement<void, void>(MaterialPageRoute<void>(builder: (_) => ReceiptPage(n(data['receipt_id']).toInt()))));
  }

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('checkout', {if (_promo.isNotEmpty) 'promo': _promo}),
        watch: _promo,
        builder: (context, data, _) {
          final truck = Map<String, dynamic>.from(data['truck'] as Map);
          final reward = n(data['reward']), subtotal = n(data['subtotal']);
          final promo = data['promo'] is Map ? Map<String, dynamic>.from(data['promo'] as Map) : null;
          final used = _useReward ? reward : 0;
          final promoOff = promo == null ? 0 : n(promo['discount']).clamp(0, subtotal - used);
          _sendCode = promo != null && promo['code'] != null ? _promo : '';
          _minutes = readyMinutes(truck);
          _balance = n(data['wallet_balance']);
          _due = subtotal - used - promoOff;
          return AppPage(top: BackBar(t('Checkout')), children: [
            _panel([
              Text(t('When will you pick up?'), style: title),
              gap(4),
              Text('${truck['emoji']} ${truck['name']}, ${truck['location']}', style: soft),
              gap(12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final slot in [_asap, ..._slots]) _slotButton(slot)
              ]),
            ]),
            gap(14),
            _panel([
              Text(t('How will you pay?'), style: title),
              gap(12),
              for (final method in payments.keys) _paymentChoice(method, paymentName(method)),
            ]),
            if (reward > 0) ...[
              gap(14),
              Glass(
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t('Use your loyalty reward'), style: bold),
                      Text(t('{amount} off this order', {'amount': egp(reward)}), style: soft),
                    ]),
                  ),
                  Toggle(_useReward, (value) => setState(() => _useReward = value), label: t('Use your loyalty reward')),
                ]),
              ),
            ],
            gap(14),
            _panel([
              Text(t('Promo code'), style: title),
              gap(10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Field(t('Code'), _code, maxLength: 30, hint: 'WELCOME10', onSubmit: _apply)),
                gap(10),
                Padding(
                  padding: const EdgeInsets.only(top: 26),
                  child: SizedBox(width: 104, child: BigButton(t('Apply'), _apply, ghost: true)),
                ),
              ]),
              if (data['promo_error'] != null) Text(t('${data['promo_error']}'), style: small.copyWith(color: danger)),
              if (promo != null)
                Text(
                    promo['code'] == null
                        ? t('Happy hour: {n}% off, added for you', {'n': promo['percent']})
                        : t('{code}: {n}% off', {'code': promo['code'], 'n': promo['percent']}),
                    style: small.copyWith(color: profitColor, fontWeight: FontWeight.w600)),
            ]),
            gap(14),
            Lines([
              for (final item in rows(data['items']))
                amountRow('${item['quantity']} × ${item['name']}', egp(n(item['price']) * n(item['quantity']))),
              if (_useReward) amountRow(t('Loyalty reward'), '−${egp(reward)}'),
              if (promoOff > 0) amountRow(promo!['code'] == null ? t('Happy hour') : '${promo['code']}', '−${egp(promoOff)}'),
              amountRow(t('Total'), egp(subtotal - used - promoOff), style: title),
            ]),
            gap(16),
            SubmitButton(t('Place order'), _place),
          ]);
        },
      );

  void _apply() => setState(() => _promo = _code.text.trim().toUpperCase());

  Widget _panel(List<Widget> children) => Glass(
      radius: 24, padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children));

  Widget _slotButton(String slot) => _Choice(
        selected: _slot == slot,
        onTap: () => setState(() => _slot = slot),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: Text(slot == _asap ? t('ASAP (about {n} min)', {'n': _minutes}) : clockText(slot),
            style: small.copyWith(fontWeight: FontWeight.w500)),
      );

  Widget _paymentChoice(String id, String label) {
    final selected = _payment == id, screenshot = _screenshot;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Choice(
        selected: selected,
        onTap: () => setState(() => _payment = id),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: forest),
            gap(12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: bold),
                    Text(id == 'wallet' ? t('Balance: {amount}', {'amount': egp(_balance)}) : t(_notes[id] ?? ''), style: soft),
                  ]),
            ),
          ]),
          if (id == 'wallet' && selected && _balance < _due) ...[
            gap(10),
            Text(t('Not enough in your wallet for this order.'), style: small.copyWith(color: danger)),
            gap(8),
            BigButton(t('Top up {amount}', {'amount': egp(_due - _balance)}), () => topUpSheet(context, suggest: _due - _balance),
                ghost: true, icon: Icons.add_rounded),
          ],
          if (id == 'instapay' && selected) ...[
            gap(12),
            if (screenshot != null) ...[
              ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(screenshot, height: 150, fit: BoxFit.contain, semanticLabel: t('Chosen screenshot'))),
              gap(10),
            ],
            BigButton(t(screenshot == null ? 'Choose screenshot' : 'Choose a different one'), _pickScreenshot,
                ghost: true, icon: Icons.image_outlined),
            gap(6),
            Text(t('JPEG, PNG, WEBP or GIF, up to 5 MB'), style: soft),
          ],
        ]),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.selected, required this.onTap, required this.padding, required this.child});
  final bool selected;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final Widget child;
  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: veil(selected ? .85 : .5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(width: 2, color: selected ? forest : Colors.transparent),
            ),
            child: child,
          ),
        ),
      );
}

class ReceiptPage extends StatelessWidget {
  const ReceiptPage(this.receiptId, {super.key});
  final int receiptId;

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('receipt', {'receipt_id': '$receiptId'}),
        every: 5, // asks the server for the newest status: this is called polling
        onFresh: (before, now) {
          final status = (now['receipt'] as Map)['order_status'];
          if ((before['receipt'] as Map)['order_status'] != status) toast(statusOf(status).$1);
        },
        builder: (context, data, reload) {
          final receipt = Map<String, dynamic>.from(data['receipt'] as Map);
          final (heading, note) = statusOf(receipt['order_status']);
          final paid = receipt['payment_status'] == 'paid';
          final payNote = t(paid
              ? 'paid'
              : receipt['payment_method'] == 'cash'
                  ? 'pay at the truck'
                  : 'waiting for the truck to confirm');

          return AppPage(
            onRefresh: reload,
            top: BackBar(t('Your order')),
            children: [
              ClipPath(
                clipper: const BittenCorner(),
                child: Glass(
                  radius: 28,
                  padding: const EdgeInsets.all(22),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 50),
                      child: Text('${receipt['truck_emoji']} ${receipt['truck_name']}', style: TextStyle(color: moss)),
                    ),
                    gap(4),
                    Text(heading, style: headline),
                    gap(6),
                    Text(note, style: TextStyle(color: moss)),
                    OrderSteps(receipt['order_status']),
                    gap(22),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t('Order number'), style: soft),
                          Text('${receipt['receipt_id']}', style: big),
                        ]),
                      ),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t('Pickup'), style: soft),
                          Text(pickupText(receipt['pickup_time']), style: title),
                          Text('${receipt['truck_location']}', style: small),
                        ]),
                      ),
                    ]),
                    Divider(height: 36, thickness: 1.5, color: faint),
                    for (final item in rows(receipt['items']))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: amountRow('${item['quantity']} × ${item['product_name']}', egp(n(item['unit_price']) * n(item['quantity']))),
                      ),
                    if (n(receipt['discount_amount']) > 0)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: amountRow(t('Loyalty reward'), '−${egp(receipt['discount_amount'])}')),
                    if (n(receipt['promo_discount']) > 0)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: amountRow(receipt['promo_code'] == 'HAPPY HOUR' ? t('Happy hour') : '${receipt['promo_code']}',
                              '−${egp(receipt['promo_discount'])}')),
                    gap(6),
                    amountRow(t('Total'), egp(receipt['total_amount']), style: title),
                    gap(10),
                    Text('${paymentName(receipt['payment_method'])}${t(', ')}$payNote', style: soft),
                  ]),
                ),
              ),
              gap(16),
              if (const ['pending', 'preparing', 'ready'].contains(receipt['order_status'])) ...[
                PickupCode(receipt),
                gap(16),
              ],
              if (receipt['order_status'] == 'collected' && receipt['review_id'] == null) ...[
                BigButton(t('Write a review'), () => reviewSheet(context, receiptId, receipt['truck_name'])),
                gap(12),
              ],
              if (receipt['issue'] is Map) ...[
                IssueNote(Map<String, dynamic>.from(receipt['issue'] as Map)),
                gap(12),
              ] else if (receipt['order_status'] == 'collected' && yes(receipt['can_report'])) ...[
                BigButton(t('Report a problem'), () => reportSheet(context, receiptId), ghost: true, icon: Icons.flag_outlined),
                gap(12),
              ],
              if (const ['collected', 'cancelled'].contains(receipt['order_status'])) ...[
                BigButton(t('Order again'), () => orderAgain(context, receiptId), icon: Icons.replay_rounded),
                gap(12),
              ],
              BigButton(t('Back to the menu'), () => openTruck(context, receipt['truck_id']), ghost: true),
            ],
          );
        },
      );
}

const issueKinds = {
  'missing': 'Something was missing',
  'wrong': 'Wrong order',
  'quality': 'Food was not right',
  'late': 'Took too long',
  'other': 'Something else',
};

/// "Report a problem" with a collected order. The truck answers, and may refund to the wallet.
Future<void> reportSheet(BuildContext context, int receiptId) {
  final message = TextEditingController();
  var kind = 'missing';
  return showSheet<void>(
    context,
    (sheet) => [
      Text(t('Report a problem'), style: title),
      gap(4),
      Text(t('The truck reads it and can refund you to your wallet.'), style: soft),
      gap(14),
      StatefulBuilder(
        builder: (context, setState) => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final entry in issueKinds.entries)
            ChoiceChip(label: Text(t(entry.value)), selected: kind == entry.key, onSelected: (_) => setState(() => kind = entry.key)),
        ]),
      ),
      gap(14),
      Field(t('What happened?'), message, lines: 3, maxLength: 500, hint: t('The fries were missing from my bag.')),
      SubmitButton(t('Send report'), () async {
        final navigator = Navigator.of(sheet);
        await app.post('issue_report', {'receipt_id': '$receiptId', 'kind': kind, 'message': message.text.trim()});
        navigator.pop();
        toast(t('Report sent. The truck will answer here.'));
        app.reloadScreens();
      }),
    ],
  ).whenComplete(() => disposeAfterSheet([message]));
}

/// The reported problem and the truck's answer, on the receipt.
class IssueNote extends StatelessWidget {
  const IssueNote(this.issue, {super.key});
  final Json issue;

  @override
  Widget build(BuildContext context) {
    final status = '${issue['status']}';
    final (answer, color) = switch (status) {
      'refunded' => (t('Refunded {amount} to your wallet', {'amount': egp(issue['refund_amount'])}), profitColor),
      'resolved' => (t('The truck marked it resolved'), forest),
      'rejected' => (t('The truck did not accept it'), danger),
      _ => (t('Waiting for the truck to answer'), costColor),
    };
    return Glass(
      radius: 24,
      border: color,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.flag_outlined, color: color),
          gap(8),
          Expanded(child: Text(t('Problem reported: {kind}', {'kind': t(issueKinds[issue['kind']] ?? '${issue['kind']}')}), style: bold)),
        ]),
        if ('${issue['message']}'.isNotEmpty) ...[gap(6), DataText('“${issue['message']}”')],
        gap(10),
        Text(answer, style: bold.copyWith(color: color)),
        if ('${issue['reply'] ?? ''}'.isNotEmpty) ...[gap(4), DataText(t('The truck: {reply}', {'reply': issue['reply']}))],
      ]),
    );
  }
}

/// The QR the truck scans at the window. It holds the order number and a code only this student sees.
class PickupCode extends StatelessWidget {
  const PickupCode(this.receipt, {super.key});
  final Json receipt;

  @override
  Widget build(BuildContext context) {
    final ready = receipt['order_status'] == 'ready';
    final code = '${receipt['pickup_code'] ?? ''}';
    return Glass(
      radius: 28,
      border: ready ? profitColor : null,
      padding: const EdgeInsets.all(20),
      child: Column(children: [
        Text(t(ready ? 'Show this at the window' : 'Your pickup code'), style: title, textAlign: TextAlign.center),
        gap(4),
        Text(t('The truck scans it to hand over your order.'), style: soft, textAlign: TextAlign.center),
        gap(14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
          child: Semantics(
            label: t('Pickup QR code for order {id}', {'id': receipt['receipt_id']}),
            image: true,
            child: QrImageView(
              data: pickupLink(receipt['receipt_id'], code),
              size: ready ? 220 : 160,
              backgroundColor: Colors.white,
              eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: qrInk),
              dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: qrInk),
            ),
          ),
        ),
        gap(10),
        Text(code.split('').join(' '), style: big.copyWith(fontSize: 26, letterSpacing: 2)),
      ]),
    );
  }
}

/// Takes a bite out of the top right corner, like the logo.
class BittenCorner extends CustomClipper<Path> {
  const BittenCorner();

  @override
  Path getClip(Size size) {
    final bites = Path()
      ..addOval(Rect.fromCircle(center: Offset(size.width - 46, 0), radius: 17))
      ..addOval(Rect.fromCircle(center: Offset(size.width - 16, 14), radius: 21))
      ..addOval(Rect.fromCircle(center: Offset(size.width, 44), radius: 13));
    return Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), bites);
  }

  @override
  bool shouldReclip(BittenCorner oldClipper) => false;
}

/// A stored pickup time ("ASAP (about 12 min)" or "06:30 PM") in the chosen language.
String pickupText(dynamic stored) {
  final text = '$stored';
  final asap = RegExp(r'^ASAP \((?:about )?(\d+)(?:-\d+)? mins?\)$').firstMatch(text);
  if (asap != null) return t('ASAP (about {n} min)', {'n': asap[1]});
  return clockText(text);
}
