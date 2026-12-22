// Connect to the server, sign in, create an account, profile.
import '../api.dart';
import '../demo/demo_server.dart' show kDemo, demoLogins;
import '../ui.dart';
import 'cards.dart';
import 'leaderboard.dart';
import 'order.dart';
import 'wallet.dart';

/// Logo and a glass form, without the tab bar.
class _FormFrame extends StatelessWidget {
  const _FormFrame({required this.children, this.below = const []});
  final List<Widget> children;
  final List<Widget> below;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: AppPage(children: [
          Row(children: [
            if (Navigator.of(context).canPop()) RoundButton(Icons.arrow_back_rounded, t('Back'), () => Navigator.maybePop(context)),
            const Spacer(),
            const ThemeButton(),
            gap(8),
            const LanguageButton(),
          ]),
          gap(12),
          Center(child: brand('assets/logo.png', width: 205, label: 'Pick & Bite')),
          gap(26),
          Glass(
              radius: 28,
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
          gap(8),
          ...below,
        ]),
      );
}

class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final _address = TextEditingController(text: app.server.replaceFirst('http://', ''));

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  bool _typing = false;

  void _finish(NavigatorState navigator) {
    if (navigator.canPop()) navigator.popUntil((route) => route.isFirst);
    app.reloadScreens();
  }

  @override
  Widget build(BuildContext context) => _FormFrame(children: [
        Text(t('The server is not answering'), style: title),
        gap(6),
        Text(t('Start Apache and MySQL in XAMPP on your computer, then try again. The app finds the computer by itself.'), style: soft),
        gap(14),
        SubmitButton(t('Try again'), () async {
          final navigator = Navigator.of(context);
          if (!await app.findServer()) {
            throw ApiException(t('Still no answer. On a real phone, use the same Wi-Fi as the computer and run find_computer.bat.'), 0);
          }
          _finish(navigator);
        }),
        gap(4),
        if (!_typing)
          LinkButton(t('Type an address instead'), () => setState(() => _typing = true))
        else ...[
          gap(14),
          Field(t('Server address'), _address, hint: '192.168.1.5', keyboard: TextInputType.url),
          SubmitButton(t('Connect'), () async {
            if (_address.text.trim().isEmpty) throw ApiException(t('Type the server address first.'), 0);
            final navigator = Navigator.of(context);
            await app.connect(_address.text);
            _finish(navigator);
          }),
        ],
      ]);
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _login = TextEditingController(), _password = TextEditingController();
  String _role = 'user';

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final navigator = Navigator.of(context);
    if (_role != 'user') app.startTab = 0;
    await app.post('login', {'role': _role, 'identifier': _login.text.trim(), 'password': _password.text});
    navigator.popUntil((route) => route.isFirst);
    toast(t('Welcome, {name}', {'name': app.firstName}));
  }

  /// Demo build: fills in the sample account of the chosen type.
  void _fillDemoAccount() => setState(() {
        final (login, password) = demoLogins[_role]!;
        _login.text = login;
        _password.text = password;
      });

  Future<void> _resetDemo() async {
    if (!await confirm(context, t('Start the demo again?'), t('Your orders and changes in this demo are deleted.'),
        t('Start again'), t('Keep them'))) {
      return;
    }
    await app.resetDemo();
    toast(t('The demo starts again from the beginning.'));
  }

  @override
  Widget build(BuildContext context) => _FormFrame(
        below: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            LinkButton(t('Create account'), () => open<void>(context, const RegisterPage())),
            LinkButton(t('Browse first'), () => Navigator.maybePop(context)),
          ]),
          if (kDemo) Center(child: LinkButton(t('Start the demo again'), _resetDemo)),
        ],
        children: [
          Text(t('Sign in'), style: headline.copyWith(fontSize: 24)),
          gap(14),
          Segment({'user': t('Student'), 'truck_admin': t('Truck'), 'super_admin': t('Super')}, _role,
              (value) => setState(() => _role = value)),
          gap(16),
          Field(t(_role == 'user' ? 'University email' : 'Username'), _login,
              keyboard: _role == 'user' ? TextInputType.emailAddress : TextInputType.text),
          Field(t('Password'), _password, hidden: true),
          SubmitButton(t('Sign in'), _signIn),
          if (kDemo) ...[
            gap(8),
            Text(t('Demo version: no server needed. Every sample account uses the password password123.'),
                style: soft, textAlign: TextAlign.center),
            Center(child: LinkButton(t('Fill in a sample account'), _fillDemoAccount)),
          ],
        ],
      );
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _name = TextEditingController(),
      _id = TextEditingController(),
      _email = TextEditingController(),
      _phone = TextEditingController(),
      _password = TextEditingController();

  @override
  void dispose() {
    for (final field in [_name, _id, _email, _phone, _password]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FormFrame(children: [
        Text(t('Create account'), style: headline.copyWith(fontSize: 24)),
        gap(14),
        Field(t('Full name'), _name, keyboard: TextInputType.name, maxLength: 120),
        Field(t('University ID'), _id, keyboard: TextInputType.number, maxLength: 30),
        Field(t('University email'), _email, keyboard: TextInputType.emailAddress, maxLength: 150),
        Field(t('Phone'), _phone, keyboard: TextInputType.phone, maxLength: 30),
        Field(t('Password (6 characters or more)'), _password, hidden: true),
        SubmitButton(t('Create account'), () async {
          final navigator = Navigator.of(context);
          await app.post('register', {
            'full_name': _name.text,
            'university_id': _id.text,
            'email': _email.text,
            'phone': _phone.text,
            'password': _password.text,
          });
          navigator.popUntil((route) => route.isFirst);
          toast(t('Welcome, {name}', {'name': app.firstName}));
        }),
      ]);
}

Future<void> signOut(BuildContext context) async {
  if (!await confirm(context, t('Sign out?'), t('Everything stays saved to your account.'), t('Sign out'), t('Stay signed in'))) return;
  if (!context.mounted) return;
  await attempt(context, () async {
    await app.post('logout');
    toast(t('Signed out'));
  });
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('profile'),
        builder: (context, data, reload) {
          final cards = rows(data['loyalty']), orders = rows(data['orders']);
          final stats = data['stats'] is Map ? Map<String, dynamic>.from(data['stats'] as Map) : null;
          final me = app.me ?? const <String, dynamic>{};
          return AppPage(
            onRefresh: reload,
            top: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${me['name'] ?? ''}', style: headline),
                  gap(4),
                  Text('${me['university_id'] ?? ''}, ${me['email'] ?? ''}', style: soft),
                ]),
              ),
              const ThemeButton(),
              gap(8),
              const LanguageButton(),
              gap(8),
              RoundButton(Icons.logout_rounded, t('Sign out'), () => signOut(context)),
            ]),
            children: [
              WalletCard(data['wallet_balance'] ?? 0),
              gap(26),
              if (stats != null && orders.isNotEmpty) ...[SpendingSummary(stats), gap(14)],
              BigButton(t('Top spenders'), () => open<void>(context, const LeaderboardPage()),
                  ghost: true, icon: Icons.emoji_events_outlined),
              gap(26),
              Text(t('Loyalty cards'), style: title),
              gap(12),
              if (cards.isEmpty) Text(t('You get a stamp each time you collect an order.'), style: soft),
              ...spaced(cards.map((card) => LoyaltyTile(card))),
              section(t('Orders')),
              if (orders.isEmpty)
                EmptyNote(
                    heading: t('No orders yet'),
                    text: t('Your receipts will appear here.'),
                    button: t('Browse restaurants'),
                    onTap: () => app.openTab(0)),
              ...spaced(orders.map((order) => _OrderTile(order))),
              LinkButton(t('Server connection'), () => Navigator.of(context, rootNavigator: true).pushNamed('/connect')),
            ],
          );
        },
      );
}

class _OrderTile extends StatelessWidget {
  const _OrderTile(this.order);
  final Json order;
  @override
  Widget build(BuildContext context) => Glass(
        onTap: () => open<void>(context, ReceiptPage(n(order['receipt_id']).toInt())),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          amountRow('${order['truck_emoji']} ${order['truck_name']}', egp(order['total_amount']), style: bold),
          gap(4),
          Text('${order['items_summary']}', style: soft),
          gap(4),
          Row(children: [
            Expanded(child: Text(statusOf(order['order_status']).$1, style: small)),
            Text(shortDate(order['created_at']), style: soft),
          ]),
          Wrap(spacing: 8, children: [
            if (order['order_status'] == 'collected' && order['review_id'] == null)
              LinkButton(t('Write a review'), () => reviewSheet(context, order['receipt_id'], order['truck_name'])),
            if (const ['collected', 'cancelled'].contains(order['order_status']))
              LinkButton(t('Order again'), () => orderAgain(context, order['receipt_id'])),
          ]),
        ]),
      );
}

/// What the student spent and ate: all time, this month, and month by month.
class SpendingSummary extends StatelessWidget {
  const SpendingSummary(this.stats, {super.key});
  final Json stats;

  @override
  Widget build(BuildContext context) {
    final total = stats['total'] is Map ? stats['total'] as Map : const {};
    final months = rows(stats['months']);
    final now = DateTime.now();
    final thisKey = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final thisMonth = months.firstWhere((month) => month['month'] == thisKey, orElse: () => const {'spent': 0, 'calories': 0});
    final most = months.fold<num>(1, (high, month) => n(month['spent']) > high ? n(month['spent']) : high);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t('Your spending'), style: title),
      gap(12),
      Row(children: [
        Expanded(child: _Stat(t('Spent in total'), egp(total['spent']))),
        gap(12),
        Expanded(child: _Stat(t('This month'), egp(thisMonth['spent']))),
      ]),
      gap(12),
      Row(children: [
        Expanded(child: _Stat(t('Calories this month'), t('{n} kcal', {'n': n(thisMonth['calories']).toInt()}))),
        gap(12),
        Expanded(child: _Stat(t('Orders'), '${n(total['orders']).toInt()}')),
      ]),
      if (n(total['saved']) > 0) ...[
        gap(8),
        Text(t('You saved {amount} with rewards and promos.', {'amount': egp(total['saved'])}), style: soft),
      ],
      if (months.isNotEmpty) ...[
        section(t('Month by month')),
        Lines([
          for (final month in months)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              amountRow(monthText(month['month']), egp(month['spent']), style: bold),
              Text(
                  '${plural(n(month['orders']).toInt(), 'order')}${t(', ')}'
                  '${t('{n} kcal', {'n': n(month['calories']).toInt()})}',
                  style: soft),
              gap(6),
              FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: (n(month['spent']) / most).clamp(.02, 1.0).toDouble(),
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                      color: profitColor, borderRadius: const BorderRadiusDirectional.horizontal(end: Radius.circular(4))),
                ),
              ),
            ]),
        ]),
        gap(6),
        Text(t('Cancelled orders do not count. Calories count meals that list them.'), style: soft),
      ],
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Glass(
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: soft, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(value, style: title.copyWith(fontSize: 20, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );
}
