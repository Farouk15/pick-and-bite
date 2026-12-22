// The demo's database: the server's MySQL tables as lists of rows, kept on the phone.
// It starts from assets/demo/seed.json (exported from the real database) and is saved after every change.
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

typedef Row = Map<String, dynamic>;

/// Where the demo keeps its database on the phone.
const demoStorageKey = 'demo_database_v1';

/// A number from a row: MySQL sends DECIMAL as text ("135.00").
double numOf(dynamic value) => value is num ? value.toDouble() : double.tryParse('${value ?? ''}') ?? 0;
int intOf(dynamic value) => value is int ? value : (value is num ? value.toInt() : int.tryParse('${value ?? ''}') ?? 0);

/// Money is counted in whole piastres, so sums are exact like MySQL's DECIMAL.
int cents(dynamic value) => (numOf(value) * 100).round();

/// A DECIMAL(10,2) the way the server sends it: "135.00".
String money(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// Integer division rounded half away from zero, like MySQL's ROUND on DECIMAL.
int roundDiv(int a, int b) {
  if (b == 0) return 0;
  final negative = (a < 0) != (b < 0);
  final q = (a.abs() * 2 + b.abs()) ~/ (b.abs() * 2);
  return negative ? -q : q;
}

/// ROUND(AVG(ints), 1) as MySQL writes it ("4.7"); [none] when there is nothing to average.
String? avg1(Iterable<dynamic> values, {String? none = '0.0'}) {
  final list = values.map(intOf).toList();
  if (list.isEmpty) return none;
  final sum = list.fold<int>(0, (a, b) => a + b);
  final four = roundDiv(sum * 10000, list.length); // AVG keeps 4 decimals first
  final tenths = roundDiv(four, 1000);
  return (tenths / 10).toStringAsFixed(1);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// A DATETIME the way MySQL writes it: "2026-12-22 19:06:00".
String sqlTime(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

/// A DATETIME as a plain wall-clock time (kept in UTC so summer time never moves it).
DateTime parseSqlTime(String text) => DateTime.parse('${text.replaceFirst(' ', 'T')}Z');

/// The same wall-clock time as [t], comparable with [parseSqlTime].
DateTime wallClock(DateTime t) => DateTime.utc(t.year, t.month, t.day, t.hour, t.minute, t.second);

final _dateTime = RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$');

/// Compares like MySQL's case-insensitive text order.
int textOrder(dynamic a, dynamic b) => '${a ?? ''}'.toLowerCase().compareTo('${b ?? ''}'.toLowerCase());

/// A stable sort (MySQL keeps rows that compare equal in the order it read them).
void stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((x, y) {
    final c = compare(x.$2, y.$2);
    return c != 0 ? c : x.$1.compareTo(y.$1);
  });
  for (var i = 0; i < list.length; i++) {
    list[i] = indexed[i].$2;
  }
}

class DemoDb {
  DemoDb(this.tables, this.meta, [this._prefs]);

  /// Table name → rows, with the same columns as MySQL.
  final Map<String, List<Row>> tables;

  /// Everything else: who is signed in, the guest cart, order timers, the next ids.
  final Map<String, dynamic> meta;
  final SharedPreferences? _prefs;

  List<Row> table(String name) => tables[name]!;

  /// Opens the saved demo, or starts a new one from the seed with its dates moved up to [now].
  static Future<DemoDb> open({required DateTime now, String? seedJson, SharedPreferences? prefs}) async {
    prefs ??= await SharedPreferences.getInstance();
    final saved = prefs.getString(demoStorageKey);
    if (saved != null) {
      try {
        final data = jsonDecode(saved) as Map<String, dynamic>;
        return DemoDb(_tablesOf(data['tables']), Map<String, dynamic>.from(data['meta'] as Map), prefs);
      } catch (_) {
        // A damaged save: start again from the seed.
      }
    }
    seedJson ??= await rootBundle.loadString('assets/demo/seed.json');
    final db = fromSeed(seedJson, now: now, prefs: prefs);
    await db.save();
    return db;
  }

  /// A fresh demo from the seed. [shift] moves every date so the newest data looks as recent as it was at export time;
  /// [extras] adds wallet money and a promo code (tests that compare with the real server leave both out).
  static DemoDb fromSeed(String seedJson,
      {required DateTime now, SharedPreferences? prefs, bool shift = true, bool extras = true}) {
    final seed = jsonDecode(seedJson) as Map<String, dynamic>;
    final tables = _tablesOf(seed['tables']);
    if (shift) {
      final offset = wallClock(now).difference(parseSqlTime('${seed['exported_at']}'));
      for (final rows in tables.values) {
        for (final row in rows) {
          for (final key in row.keys.toList()) {
            final value = row[key];
            if (value is String && _dateTime.hasMatch(value)) row[key] = sqlTime(parseSqlTime(value).add(offset));
          }
        }
      }
    }
    final db = DemoDb(tables, {'session': <String, dynamic>{}, 'guest_cart': <String, dynamic>{}, 'guest_notes': <String, dynamic>{}, 'auto': <String, dynamic>{}}, prefs);
    if (extras) db._addDemoExtras(now);
    return db;
  }

  static Map<String, List<Row>> _tablesOf(dynamic data) => {
        for (final entry in (data as Map).entries)
          '${entry.key}': [for (final row in entry.value as List) Map<String, dynamic>.from(row as Map)],
      };

  /// A little extra so every part of the demo works at once: money in each student's wallet and a promo code.
  void _addDemoExtras(DateTime now) {
    final when = sqlTime(now.subtract(const Duration(days: 1)));
    for (final user in table('User')) {
      if (cents(user['wallet_balance']) > 0) continue;
      user['wallet_balance'] = money(50000);
      insert('WalletTransaction', 'txn_id', {
        'user_id': user['user_id'], 'amount': money(50000), 'kind': 'topup', 'receipt_id': null, 'group_id': null,
        'balance_after': money(50000), 'note': 'Visa (demo)', 'created_at': when,
      });
    }
    for (final truck in table('Truck')) {
      final exists = table('Promo').any((p) => p['truck_id'] == truck['truck_id'] && p['code'] == 'WELCOME10');
      if (!exists) {
        insert('Promo', 'promo_id', {
          'truck_id': truck['truck_id'], 'code': 'WELCOME10', 'percent': 10, 'start_time': null, 'end_time': null,
          'is_active': 1, 'created_at': when,
        });
      }
    }
  }

  /// Adds a row with the next id (AUTO_INCREMENT) and returns the id.
  int insert(String table, String idKey, Row row) {
    final rows = this.table(table);
    final counters = (meta['next_id'] ??= <String, dynamic>{}) as Map;
    final highest = rows.fold<int>(0, (m, r) => intOf(r[idKey]) > m ? intOf(r[idKey]) : m);
    final id = intOf(counters[table]) > highest ? intOf(counters[table]) : highest + 1;
    counters[table] = id + 1;
    rows.add({idKey: id, ...row});
    return id;
  }

  Future<void> save() async {
    await _prefs?.setString(demoStorageKey, jsonEncode({'tables': tables, 'meta': meta}));
  }

  /// Starts the demo again from the seed (used by "Reset demo").
  static Future<void> forget(SharedPreferences prefs) => prefs.remove(demoStorageKey);
}
