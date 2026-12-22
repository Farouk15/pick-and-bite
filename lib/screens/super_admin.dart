// Super admin: campus totals, all trucks, orders and students.
import '../api.dart';
import '../ui.dart';
import 'account.dart';
import 'admin.dart' show StatTile, adminStatusText;
import 'leaderboard.dart';

class SuperAdminPage extends StatefulWidget {
  const SuperAdminPage({super.key});
  @override
  State<SuperAdminPage> createState() => _SuperAdminPageState();
}

class _SuperAdminPageState extends State<SuperAdminPage> {
  String _tab = 'trucks';

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('super_dashboard'),
        builder: (context, data, reload) {
          final stats = data['stats'] as Map;
          return AppPage(
            onRefresh: reload,
            top: Row(children: [
              brand('assets/mark.png', height: 38),
              gap(10),
              Expanded(child: Text(t('Campus overview'), style: title)),
              const ThemeButton(),
              gap(8),
              const LanguageButton(),
              gap(8),
              RoundButton(Icons.logout_rounded, t('Sign out'), () => signOut(context)),
            ]),
            children: [
              Row(children: [
                Expanded(child: StatTile(t('Revenue'), egp(stats['total_revenue']))),
                gap(12),
                Expanded(child: StatTile(t('Orders'), '${stats['total_orders']}')),
              ]),
              gap(12),
              Row(children: [
                Expanded(
                    child:
                        StatTile(t('Trucks open'), t('{have} of {need}', {'have': stats['open_trucks'], 'need': stats['total_trucks']}))),
                gap(12),
                Expanded(child: StatTile(t('Students'), '${stats['total_users']}')),
              ]),
              gap(12),
              BigButton(t('Top spenders'), () => open<void>(context, const LeaderboardPage()),
                  ghost: true, icon: Icons.emoji_events_outlined),
              gap(24),
              Segment(
                  {'trucks': t('Trucks'), 'orders': t('Orders'), 'students': t('Students')}, _tab, (value) => setState(() => _tab = value)),
              gap(14),
              ...switch (_tab) {
                'orders' => _orders(data),
                'students' => _students(data),
                _ => _trucks(context, data),
              },
            ],
          );
        },
      );

  List<Widget> _trucks(BuildContext context, Json data) {
    final owners = {for (final admin in rows(data['admins'])) admin['truck_id']: admin['full_name']};
    return [
      BigButton(t('Add truck'), () => showSheet<void>(context, (_) => [const _TruckForm()]), icon: Icons.add_rounded),
      gap(12),
      ...spaced(rows(data['trucks']).map((truck) => Glass(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Emoji(truck['emoji'], size: 46),
              gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${truck['name']}', style: bold),
                  Text('${owners[truck['truck_id']] ?? t('No admin yet')}${t(', ')}${plural(truck['item_count'], 'item')}', style: soft),
                  Rating(truck['avg_rating'], count: truck['review_count']),
                ]),
              ),
              Toggle(
                yes(truck['is_open']),
                (value) => attempt(context, () async {
                  await app.post('super_toggle_truck', {'truck_id': '${truck['truck_id']}', 'is_open': value ? '1' : '0'});
                  app.reloadScreens();
                }),
                label: t('{truck} is open', {'truck': truck['name']}),
              ),
            ]),
          ))),
    ];
  }

  List<Widget> _orders(Json data) => [
        Lines([
          for (final order in rows(data['checkouts']))
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              amountRow('${order['truck_emoji']} ${t('Order {id}', {'id': order['receipt_id']})}', egp(order['total_amount']), style: bold),
              Text([order['student_name'], adminStatusText(order['status']), shortDate(order['created_at'])].join(t(', ')), style: soft),
            ]),
        ]),
      ];

  List<Widget> _students(Json data) => [
        Lines([
          for (final user in rows(data['users']))
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${user['full_name']}', style: bold),
                  Text('${user['university_id']}, ${user['email']}', style: soft),
                ]),
              ),
              gap(8),
              Text(plural(user['order_count'], 'order'), style: small),
            ]),
        ]),
      ];
}

class _TruckForm extends StatefulWidget {
  const _TruckForm();
  @override
  State<_TruckForm> createState() => _TruckFormState();
}

class _TruckFormState extends State<_TruckForm> {
  final _name = TextEditingController(),
      _cuisine = TextEditingController(),
      _emoji = TextEditingController(),
      _location = TextEditingController(),
      _prep = TextEditingController(text: '12'),
      _description = TextEditingController();

  @override
  void dispose() {
    for (final field in [_name, _cuisine, _emoji, _location, _prep, _description]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('Add a truck'), style: title),
        gap(14),
        Field(t('Name'), _name, maxLength: 120),
        Row(children: [
          Expanded(child: Field(t('Cuisine'), _cuisine, maxLength: 80)),
          gap(12),
          Expanded(child: Field(t('Emoji'), _emoji, hint: '🚚', maxLength: 8)),
        ]),
        Row(children: [
          Expanded(flex: 3, child: Field(t('Location'), _location, hint: 'Main Plaza', maxLength: 120)),
          gap(12),
          Expanded(flex: 2, child: Field(t('Ready in (minutes)'), _prep, keyboard: TextInputType.number, maxLength: 3)),
        ]),
        Field(t('Description'), _description, lines: 3, maxLength: 500),
        SubmitButton(t('Add truck'), () async {
          final navigator = Navigator.of(context);
          await app.post('super_create_truck', {
            'name': _name.text,
            'cuisine': _cuisine.text,
            'emoji': _emoji.text,
            'location': _location.text,
            'prep_minutes': _prep.text.trim(),
            'description': _description.text,
          });
          navigator.pop();
          toast(t('Truck added'));
          app.reloadScreens();
        }),
      ]);
}
