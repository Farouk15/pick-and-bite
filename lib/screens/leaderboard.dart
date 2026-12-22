// Top spenders: the ten students who spent the most this month or of all time.
// Students see first names and an initial, and their own place; the super admin sees full names.
import '../api.dart';
import '../ui.dart';

class LeaderboardPage extends StatefulWidget {
  const LeaderboardPage({super.key});
  @override
  State<LeaderboardPage> createState() => _LeaderboardPageState();
}

class _LeaderboardPageState extends State<LeaderboardPage> {
  String _period = 'month';

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Backdrop(
          child: LoadView(
            load: () => app.get('leaderboard', {'period': _period}),
            watch: _period,
            builder: (context, data, reload) {
              final top = rows(data['top']);
              final mine = data['mine'] is Map ? Map<String, dynamic>.from(data['mine'] as Map) : null;
              final inTop = top.any((row) => yes(row['is_me']));
              return AppPage(
                onRefresh: reload,
                top: Row(children: [
                  RoundButton(Icons.arrow_back_rounded, t('Back'), () => Navigator.maybePop(context)),
                  gap(12),
                  Expanded(child: Text(t('Top spenders'), style: title)),
                ]),
                children: [
                  Text(t('The 10 students who spent the most on Pick & Bite.'), style: soft),
                  gap(14),
                  Segment({'month': t('This month'), 'all': t('All time')}, _period, (value) => setState(() => _period = value)),
                  gap(18),
                  if (top.isEmpty)
                    EmptyNote(heading: t('No orders yet'), text: t('The board fills up as students order.'))
                  else ...[
                    _Podium(top.take(3).toList()),
                    gap(18),
                    ...spaced(top.skip(3).map((row) => _Row(row))),
                    if (mine != null && !inTop) ...[
                      gap(14),
                      Text(t('Your place'), style: bold),
                      gap(8),
                      _Row(mine),
                    ],
                  ],
                  gap(14),
                  Text(t('Cancelled orders do not count.'), style: soft),
                ],
              );
            },
          ),
        ),
      );
}

const _medals = ['🥇', '🥈', '🥉'];

/// The first three, the winner in the middle and tallest.
class _Podium extends StatelessWidget {
  const _Podium(this.top);
  final List<Json> top;

  @override
  Widget build(BuildContext context) {
    final order = [if (top.length > 1) 1, 0, if (top.length > 2) 2]; // 2nd, 1st, 3rd
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (final index in order)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: _Step(top[index], height: const [150.0, 120.0, 100.0][index]),
          ),
        ),
    ]);
  }
}

class _Step extends StatelessWidget {
  const _Step(this.row, {required this.height});
  final Json row;
  final double height;

  @override
  Widget build(BuildContext context) {
    final rank = n(row['rank']).toInt(), me = yes(row['is_me']);
    return Semantics(
      label: t('Place {rank}: {name}, {amount}', {'rank': rank, 'name': row['name'], 'amount': egp(row['spent'])}),
      excludeSemantics: true,
      child: Column(children: [
        Text(rank <= 3 ? _medals[rank - 1] : '#$rank', style: const TextStyle(fontSize: 34)),
        gap(4),
        Text(me ? t('You') : '${row['name']}',
            style: bold, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
        Text(egp(row['spent']), style: soft, maxLines: 1, overflow: TextOverflow.ellipsis),
        gap(6),
        Glass(
          radius: 20,
          border: me ? profitColor : null,
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Center(child: Text('$rank', style: big.copyWith(fontSize: 40))),
          ),
        ),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.row);
  final Json row;

  @override
  Widget build(BuildContext context) {
    final me = yes(row['is_me']);
    final id = row['university_id'];
    return Glass(
      border: me ? profitColor : null,
      child: Row(children: [
        SizedBox(width: 40, child: Text('#${row['rank']}', style: title)),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(me ? t('You ({name})', {'name': row['name']}) : '${row['name']}', style: bold),
            Text('${plural(n(row['orders']).toInt(), 'order')}${id == null ? '' : '${t(', ')}$id'}', style: soft),
          ]),
        ),
        Text(egp(row['spent']), style: bold),
      ]),
    );
  }
}
