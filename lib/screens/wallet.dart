// Campus wallet: top up once, pay orders and group-order shares in one tap; refunds come back here.
// Topping up is a demo, like the Visa payment: no card number is asked for and nothing is charged.
import '../api.dart';
import '../ui.dart';

/// The balance on the Me tab, with Top up and History.
class WalletCard extends StatelessWidget {
  const WalletCard(this.balance, {super.key});
  final dynamic balance;

  @override
  Widget build(BuildContext context) => Glass(
        radius: 24,
        padding: const EdgeInsets.all(18),
        onTap: () => open<void>(context, const WalletPage()),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.account_balance_wallet_outlined, color: forest),
            gap(8),
            Expanded(child: Text(t('Wallet'), style: bold)),
            Icon(Icons.chevron_right_rounded, color: moss),
          ]),
          gap(4),
          Text(egp(balance), style: big.copyWith(fontSize: 30)),
          gap(12),
          Row(children: [
            Expanded(child: BigButton(t('Top up'), () => topUpSheet(context), icon: Icons.add_rounded)),
            gap(10),
            Expanded(child: BigButton(t('History'), () => open<void>(context, const WalletPage()), ghost: true)),
          ]),
        ]),
      );
}

/// Adds money to the wallet (demo). Reloads the screens afterwards.
Future<void> topUpSheet(BuildContext context, {num? suggest}) {
  final amount = TextEditingController(text: suggest == null ? '' : '${suggest.ceil()}');
  return showSheet<void>(
    context,
    (sheet) => [
      Text(t('Top up your wallet'), style: title),
      gap(4),
      Text(t('Demo: no card number is needed and nothing is charged.'), style: soft),
      gap(14),
      StatefulBuilder(
        builder: (context, setState) => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final value in const [50, 100, 200, 500])
            ChoiceChip(
              label: Text(egp(value)),
              selected: amount.text == '$value',
              onSelected: (_) => setState(() => amount.text = '$value'),
            ),
        ]),
      ),
      gap(12),
      Field(t('Amount in EGP'), amount, keyboard: TextInputType.number, maxLength: 4),
      SubmitButton(t('Top up'), () async {
        final value = num.tryParse(amount.text.trim()) ?? 0;
        if (value < 1 || value > 2000) throw ApiException(t('Top up between 1 and 2000 EGP.'), 0);
        final navigator = Navigator.of(sheet);
        final data = await app.post('wallet_topup', {'amount': '$value'});
        navigator.pop();
        toast(t('Wallet topped up. Balance: {amount}', {'amount': egp(data['balance'])}));
        app.reloadScreens();
      }),
    ],
  ).whenComplete(() => disposeAfterSheet([amount]));
}

class WalletPage extends StatelessWidget {
  const WalletPage({super.key});

  static const _kinds = {
    'topup': 'Top up',
    'payment': 'Paid an order',
    'refund': 'Refund',
    'group_share': 'Group order share',
    'group_refund': 'Group order refund',
  };

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('wallet'),
        builder: (context, data, reload) {
          final history = rows(data['history']);
          return AppPage(onRefresh: reload, top: BackBar(t('Wallet')), children: [
            Glass(
              radius: 28,
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(t('Balance'), style: soft),
                Text(egp(data['balance']), style: big.copyWith(fontSize: 40)),
                gap(14),
                BigButton(t('Top up'), () => topUpSheet(context), icon: Icons.add_rounded),
                gap(10),
                Text(t('Pay orders and your share of group orders with it. Refunds come back here.'), style: soft),
              ]),
            ),
            section(t('History')),
            if (history.isEmpty) Text(t('Nothing yet.'), style: soft),
            if (history.isNotEmpty)
              Lines([
                for (final row in history)
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t(_kinds['${row['kind']}'] ?? '${row['kind']}'), style: bold),
                        Text(
                            [
                              if (row['truck_name'] != null) '${row['truck_name']}',
                              if (row['receipt_id'] != null) t('order {id}', {'id': row['receipt_id']}),
                              shortDate(row['created_at']),
                            ].join(t(', ')),
                            style: soft),
                      ]),
                    ),
                    Text('${n(row['amount']) > 0 ? '+' : '−'}${egp(n(row['amount']).abs())}',
                        style: bold.copyWith(color: n(row['amount']) > 0 ? profitColor : forest)),
                  ]),
              ]),
          ]);
        },
      );
}
