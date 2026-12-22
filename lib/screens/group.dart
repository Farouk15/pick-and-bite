// Group orders: one order at one truck, filled by friends. The host shares a code or link; everyone adds
// their own meals and pays their share from their wallet; when all have paid, the host places the order.
// The rules (who may do what, refunds) are on the server in GroupOrder.php.
import 'dart:async';

import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../api.dart';
import '../catalog.dart' show readyMinutes;
import '../notify.dart';
import '../ui.dart';
import 'cards.dart' show FoodImage;
import 'meal.dart' show canShare, copyLink, qrInk;
import 'order.dart' show PickupCode, nextPickupSlots;
import 'wallet.dart';

/// The code in a group link (pickandbite://group/K7M2QX), or null.
String? groupCodeFromLink(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || uri.scheme != 'pickandbite' || uri.host != 'group' || uri.pathSegments.length != 1) return null;
  final code = uri.pathSegments.first.toUpperCase();
  return RegExp(r'^[A-Z0-9]{6}$').hasMatch(code) ? code : null;
}

String groupLink(String code) => 'pickandbite://group/$code';

/// Opens a group at the truck (the cart's meals from it move in) and shows it.
Future<void> startGroupOrder(BuildContext context, dynamic truckId) => attempt(context, () async {
      final data = await app.post('group_create', {'truck_id': '$truckId'});
      app.reloadScreens(); // the cart moved into the group
      if (context.mounted) await open<void>(context, GroupPage(groupId: n(data['group_id']).toInt()));
    });

/// Asks for a code a friend shared.
Future<void> joinGroupSheet(BuildContext context) {
  final code = TextEditingController();
  return showSheet<void>(
    context,
    (sheet) => [
      Text(t('Join a group order'), style: title),
      gap(4),
      Text(t('Type the 6-letter code your friend shared, or open their link.'), style: soft),
      gap(14),
      Field(t('Code'), code, maxLength: 6, hint: 'K7M2QX'),
      SubmitButton(t('Join'), () async {
        final value = code.text.trim().toUpperCase();
        if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(value)) throw ApiException(t('A code has 6 letters and digits.'), 0);
        final navigator = Navigator.of(sheet);
        await app.post('group_join', {'code': value});
        navigator.pop();
        app.reloadScreens();
        await navigator.push<void>(MaterialPageRoute<void>(builder: (_) => GroupPage(code: value)));
      }),
    ],
  ).whenComplete(() => disposeAfterSheet([code]));
}

/// The student's open (and just placed) group orders, on the Cart tab.
class MyGroups extends StatelessWidget {
  const MyGroups({super.key});

  @override
  Widget build(BuildContext context) {
    if (app.role != 'user') return const SizedBox.shrink();
    return LoadView(
      load: () => app.get('groups'),
      builder: (context, data, _) {
        final groups = rows(data['groups']);
        if (groups.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t('Your group orders'), style: title),
          gap(10),
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                padding: const EdgeInsets.all(14),
                onTap: () => open<void>(context, GroupPage(groupId: n(group['group_id']).toInt())),
                child: Row(children: [
                  Text('${group['truck_emoji']}', style: const TextStyle(fontSize: 28)),
                  gap(12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${group['truck_name']}', style: bold),
                      Text(
                          '${group['code']}${t(', ')}${plural(n(group['members']).toInt(), 'person', 'people')}'
                          '${yes(group['is_host']) ? '${t(', ')}${t('you host')}' : ''}',
                          style: soft),
                    ]),
                  ),
                  group['status'] == 'open' ? Tag(t('Open'), dot: profitColor) : Tag(statusOf(group['order_status']).$1),
                ]),
              ),
            ),
          gap(18),
        ]);
      },
    );
  }
}

class GroupPage extends StatefulWidget {
  const GroupPage({super.key, this.groupId, this.code});
  final int? groupId;
  final String? code;
  @override
  State<GroupPage> createState() => _GroupPageState();
}

class _GroupPageState extends State<GroupPage> {
  late int? _groupId = widget.groupId;
  String _slot = 'ASAP';
  late final List<String> _slots = nextPickupSlots(DateTime.now());

  Future<Json> _load() => app.get('group', _groupId != null ? {'group_id': '$_groupId'} : {'code': '${widget.code}'});

  /// Sends a change; the reply is the updated group, so the page reloads after.
  Future<void> _send(String action, Future<void> Function() reload, [Map<String, String> extra = const {}]) =>
      attempt(context, () async {
        final data = await app.post(action, {'group_id': '$_groupId', ...extra});
        if (yes(data['left']) && mounted) {
          app.reloadScreens();
          Navigator.of(context).maybePop();
          return;
        }
        await reload();
      });

  @override
  Widget build(BuildContext context) {
    if (app.me == null || app.role != 'user') {
      return AppPage(top: BackBar(t('Group order')), children: [
        EmptyNote(
          heading: t('Sign in to join'),
          text: t('Group orders are for signed-in students.'),
          button: t('Sign in'),
          onTap: () => openLogin(context),
        ),
      ]);
    }
    return LoadView(
      load: _load,
      watch: _groupId,
      every: 5, // friends add meals and pay at the same time
      builder: (context, data, reload) {
        final group = Map<String, dynamic>.from(data['group'] as Map);
        final truck = Map<String, dynamic>.from(data['truck'] as Map? ?? const {});
        if (!yes(data['joined'])) return _preview(context, data, group, truck);
        _groupId = n(group['group_id']).toInt();
        return _GroupView(
          data: data,
          send: (action, [extra = const {}]) => _send(action, reload, extra),
          slot: _slot,
          slots: _slots,
          onSlot: (slot) => setState(() => _slot = slot),
        );
      },
    );
  }

  Widget _preview(BuildContext context, Json data, Json group, Json truck) => AppPage(top: BackBar(t('Group order')), children: [
        Glass(
          radius: 28,
          padding: const EdgeInsets.all(22),
          child: Column(children: [
            Text('${truck['emoji'] ?? ''}', style: const TextStyle(fontSize: 48)),
            Text('${truck['name'] ?? ''}', style: title, textAlign: TextAlign.center),
            gap(6),
            Text(
                t('{name} invited you to a group order. {count} in it so far.',
                    {'name': data['host'], 'count': plural(n(data['members']).toInt(), 'person', 'people')}),
                style: soft,
                textAlign: TextAlign.center),
            gap(18),
            if (group['status'] == 'open')
              SubmitButton(t('Join'), () async {
                final joined = await app.post('group_join', {'code': '${group['code']}'});
                app.reloadScreens();
                if (mounted) setState(() => _groupId = n((joined['group'] as Map)['group_id']).toInt());
              })
            else
              Text(t('This group order is closed.'), style: bold),
          ]),
        ),
      ]);
}

class _GroupView extends StatelessWidget {
  const _GroupView({required this.data, required this.send, required this.slot, required this.slots, required this.onSlot});
  final Json data;
  final Future<void> Function(String action, [Map<String, String> extra]) send;
  final String slot;
  final List<String> slots;
  final ValueChanged<String> onSlot;

  @override
  Widget build(BuildContext context) {
    final group = Map<String, dynamic>.from(data['group'] as Map);
    final truck = Map<String, dynamic>.from(data['truck'] as Map);
    final members = rows(data['members']);
    final me = members.firstWhere((member) => yes(member['is_me']), orElse: () => const {});
    final host = yes(group['is_host']), open = group['status'] == 'open', paid = yes(me['paid']);
    final mine = {for (final item in rows(me['items'])) n(item['product_id']).toInt(): n(item['quantity']).toInt()};
    final share = n(me['share']), balance = n(data['wallet_balance']), waiting = n(data['waiting']).toInt();
    final receipt = data['receipt'] is Map ? Map<String, dynamic>.from(data['receipt'] as Map) : null;
    final code = '${group['code']}';

    return AppPage(top: BackBar(t('Group order')), children: [
      _Header(truck: truck, code: code, open: open),
      gap(14),
      if (group['status'] == 'cancelled')
        Text(t('This group order was cancelled. Paid shares went back to the wallets.'), style: bold),
      if (receipt != null) ...[
        Glass(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(statusOf(receipt['order_status']).$1, style: title),
            Text(t('Order {id}, pickup {time}', {'id': receipt['receipt_id'], 'time': receipt['pickup_time']}), style: soft),
            gap(12),
            OrderSteps(receipt['order_status']),
          ]),
        ),
        gap(14),
        if (const ['pending', 'preparing', 'ready'].contains(receipt['order_status'])) ...[
          PickupCode(receipt),
          gap(6),
          Text(t('Anyone in the group can show this code at the window.'), style: soft, textAlign: TextAlign.center),
        ],
      ],
      section(t('Who is ordering')),
      for (final member in members)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: _MemberCard(member, canRemove: host && open, send: send)),
      Lines([
        amountRow(t('Group total'), egp(data['total']), style: title),
        if (open) amountRow(t('Paid so far'), egp(data['paid'])),
      ]),
      if (open && !paid) ...[
        section(t('Add your meals')),
        for (final product in rows(data['menu']))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _MenuRow(product, mine[n(product['product_id']).toInt()] ?? 0, truck,
                (quantity) => send('group_item', {'product_id': '${product['product_id']}', 'quantity': '$quantity'})),
          ),
      ],
      if (open) ...[
        gap(18),
        Glass(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            amountRow(t('Your share'), egp(share), style: title),
            amountRow(t('Your wallet'), egp(balance)),
            gap(12),
            if (paid) ...[
              Text(t('Paid. Your meals are saved for the group.'), style: bold.copyWith(color: profitColor)),
              gap(8),
              BigButton(t('Change my meals'), () => send('group_unpay'), ghost: true),
            ] else if (share <= 0)
              Text(t('Add a meal above, then pay your share.'), style: soft)
            else if (balance < share)
              BigButton(t('Top up {amount} to pay', {'amount': egp(share - balance)}),
                  () => topUpSheet(context, suggest: share - balance),
                  icon: Icons.add_rounded)
            else
              SubmitButton(t('Pay my share: {amount}', {'amount': egp(share)}), () => send('group_pay')),
          ]),
        ),
      ],
      if (open && host) ...[
        section(t('Place the order')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final choice in ['ASAP', ...slots])
            ChoiceChip(
              label: Text(choice == 'ASAP' ? t('ASAP (about {n} min)', {'n': readyMinutes(truck)}) : clockText(choice)),
              selected: slot == choice,
              onSelected: (_) => onSlot(choice),
            ),
        ]),
        gap(12),
        if (waiting > 0)
          Text(t('Waiting for {count} to pay.', {'count': plural(waiting, 'person', 'people')}), style: soft)
        else if (n(data['total']) <= 0)
          Text(t('Nobody has added a meal yet.'), style: soft),
        gap(8),
        if (waiting == 0 && n(data['total']) > 0)
          SubmitButton(t('Place group order'), () async {
            await send('group_place', {'pickup_time': slot == 'ASAP' ? 'ASAP (about ${readyMinutes(truck)} min)' : slot});
            toast(t('Order placed'));
            unawaited(OrderAlerts.askPermission());
          }),
        gap(10),
        BigButton(t('Cancel group order'), () async {
          if (await confirm(context, t('Cancel the group order?'), t('Everyone who paid gets their share back.'), t('Cancel it'),
              t('Keep it'))) {
            await send('group_cancel');
          }
        }, ghost: true),
      ],
      if (open && !host) ...[
        gap(14),
        BigButton(t('Leave the group order'), () async {
          if (await confirm(context, t('Leave the group order?'), t('Your meals are removed and your share comes back.'),
              t('Leave'), t('Stay'))) {
            await send('group_leave');
          }
        }, ghost: true),
      ],
    ]);
  }
}

/// The truck, the code to share, and buttons to share it.
class _Header extends StatelessWidget {
  const _Header({required this.truck, required this.code, required this.open});
  final Json truck;
  final String code;
  final bool open;

  Future<void> _share(BuildContext button) async {
    if (!canShare) return copyLink(code);
    final box = button.findRenderObject() as RenderBox?;
    final text = t('Join my group order at {truck} on Pick & Bite. Code {code}', {'truck': truck['name'], 'code': code});
    try {
      await SharePlus.instance.share(ShareParams(
        text: '$text\n${groupLink(code)}',
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (_) {
      await copyLink(code);
    }
  }

  void _qr(BuildContext context) => showSheet<void>(
      context,
      (_) => [
            Text(t('Scan to join'), style: title, textAlign: TextAlign.center),
            gap(14),
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                child: Semantics(
                  label: t('QR code to join the group order'),
                  image: true,
                  child: QrImageView(
                    data: groupLink(code),
                    size: 230,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: qrInk),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: qrInk),
                  ),
                ),
              ),
            ),
            gap(12),
            Text(t('Friends scan it with Scan on the Home tab.'), style: soft, textAlign: TextAlign.center),
          ]);

  @override
  Widget build(BuildContext context) => Glass(
        radius: 28,
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          Row(children: [
            Text('${truck['emoji']}', style: const TextStyle(fontSize: 34)),
            gap(10),
            Expanded(child: Text('${truck['name']}', style: title)),
          ]),
          gap(14),
          Text(t('Group code'), style: soft),
          SelectableText(code.split('').join(' '), style: big.copyWith(fontSize: 30, letterSpacing: 2)),
          if (open) ...[
            gap(12),
            Row(children: [
              Expanded(
                child: Builder(builder: (button) => BigButton(t('Invite'), () => _share(button), icon: Icons.ios_share_rounded)),
              ),
              gap(10),
              Expanded(child: BigButton(t('QR code'), () => _qr(context), ghost: true, icon: Icons.qr_code_2_rounded)),
            ]),
          ],
        ]),
      );
}

class _MemberCard extends StatelessWidget {
  const _MemberCard(this.member, {required this.canRemove, required this.send});
  final Json member;
  final bool canRemove;
  final Future<void> Function(String action, [Map<String, String> extra]) send;

  @override
  Widget build(BuildContext context) {
    final items = rows(member['items']), me = yes(member['is_me']);
    return Glass(
      border: me ? forest : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(me ? t('You ({name})', {'name': member['name']}) : '${member['name']}', style: bold),
          ),
          if (yes(member['is_host'])) ...[Tag(t('Host')), gap(6)],
          if (items.isNotEmpty) yes(member['paid']) ? Tag(t('Paid'), dot: profitColor) : Tag.red(t('Not paid')),
        ]),
        if (items.isEmpty) Text(t('No meals yet'), style: soft),
        for (final item in items) amountRow('${item['quantity']} × ${item['name']}', egp(item['line_total'])),
        if (items.length > 1) Align(alignment: AlignmentDirectional.centerEnd, child: Text(egp(member['share']), style: bold)),
        if (canRemove && !me && !yes(member['is_host']))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: LinkButton(t('Take out of the group'), () async {
              if (await confirm(context, t('Take {name} out?', {'name': member['name']}),
                  t('Their meals are removed and their share goes back to their wallet.'), t('Take out'), t('Keep'))) {
                await send('group_leave', {'member_id': '${member['user_id']}'});
              }
            }),
          ),
      ]),
    );
  }
}

/// A meal on the truck's menu with − n + for the member's own part.
class _MenuRow extends StatelessWidget {
  const _MenuRow(this.product, this.quantity, this.truck, this.setQuantity);
  final Json product;
  final int quantity;
  final Json truck;
  final Future<void> Function(int quantity) setQuantity;

  @override
  Widget build(BuildContext context) => Glass(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          FoodImage(product, cuisine: truck['cuisine'], truckEmoji: truck['emoji'], size: 48),
          gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${product['name']}', style: bold),
              Text(egp(product['price']), style: soft),
            ]),
          ),
          if (quantity > 0) ...[
            IconButton(
                tooltip: t(quantity == 1 ? 'Remove {name}' : 'One less {name}', {'name': product['name']}),
                onPressed: () => setQuantity(quantity - 1),
                icon: Icon(Icons.remove_rounded, color: forest)),
            Text('$quantity', style: bold),
          ],
          IconButton(
              tooltip: t('One more {name}', {'name': product['name']}),
              onPressed: quantity >= 20 ? null : () => setQuantity(quantity + 1),
              icon: Icon(Icons.add_circle_rounded, color: forest)),
        ]),
      );
}
