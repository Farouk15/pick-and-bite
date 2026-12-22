// "Your order is ready": while a student is signed in, the app asks the server about their orders
// every few seconds, also in the background until the phone stops the app, and shows a phone
// notification when one becomes ready or is cancelled. Real push messages would need Firebase;
// this asks the server (polling), like the live receipt does.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';
import 'i18n.dart';
import 'ui.dart' show egp, toast;

class OrderAlerts {
  OrderAlerts._();

  static const every = Duration(seconds: 10);
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false, _busy = false, _first = true;
  static Timer? _timer;
  static String _account = '';

  /// Last status seen for each receipt, and for each problem report.
  static final _known = <int, String>{};
  static final _knownIssues = <int, String>{};

  /// Phone notifications work on Android, iPhone and Mac; elsewhere the app shows a message instead.
  static bool get _phone =>
      !kIsWeb && {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform);

  static Future<void> start() async {
    if (_phone) {
      try {
        const darwin = DarwinInitializationSettings(
            requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false);
        _ready = await _plugin.initialize(
              settings: const InitializationSettings(
                  android: AndroidInitializationSettings('@mipmap/ic_launcher'), iOS: darwin, macOS: darwin),
              onDidReceiveNotificationResponse: (response) {
                final id = int.tryParse(response.payload ?? '');
                if (id != null) app.openReceipt?.call(id);
              },
            ) ??
            false;
      } catch (error) {
        debugPrint('Notifications are not available: $error');
      }
    }
    app.addListener(_accountChanged);
    _accountChanged();
  }

  /// Asks once to show notifications (Android 13+ and iPhone). Called when an order is placed.
  static Future<void> askPermission() async {
    if (!_ready) return;
    try {
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (error) {
      debugPrint('Notification permission: $error');
    }
  }

  /// Watches while a student is signed in; stops for guests and trucks.
  static void _accountChanged() {
    final account = app.role == 'user' ? '${app.server} ${app.me?['email']}' : '';
    if (account == _account) return;
    _account = account;
    _timer?.cancel();
    _timer = null;
    _known.clear();
    _knownIssues.clear();
    _first = true;
    if (account.isNotEmpty) {
      _timer = Timer.periodic(every, (_) => _check());
      unawaited(_check());
    }
  }

  static Future<void> _check() async {
    if (_busy || app.role != 'user' || app.server.isEmpty) return;
    _busy = true;
    try {
      final data = await app.get('order_watch');
      for (final order in rows(data['orders'])) {
        final id = n(order['receipt_id']).toInt(), status = '${order['order_status']}';
        final before = _known[id];
        _known[id] = status;
        if (_first || before == status || (before == null && status == 'pending')) continue;
        final truck = order['truck_name'];
        if (status == 'ready') {
          await _show(id, t('Your order is ready'), t('Order {id} from {truck} is waiting for you at the window.', {'id': id, 'truck': truck}));
        } else if (status == 'cancelled') {
          await _show(id, t('Order cancelled'), t('{truck} cancelled order {id}.', {'id': id, 'truck': truck}));
        }
      }
      for (final issue in rows(data['issues'])) {
        final id = n(issue['issue_id']).toInt(), status = '${issue['status']}';
        final before = _knownIssues[id];
        _knownIssues[id] = status;
        if (_first || before == status || status == 'open') continue;
        final receipt = n(issue['receipt_id']).toInt();
        await _show(
          receipt,
          t('{truck} answered your report', {'truck': issue['truck_name']}),
          status == 'refunded'
              ? t('{amount} is back in your wallet.', {'amount': egp(issue['refund_amount'])})
              : t('Open the order to read their answer.'),
          id: 1000000 + id, // not the same notification as the order's
        );
      }
      _first = false;
    } catch (_) {
      // No connection right now; the next check tries again.
    } finally {
      _busy = false;
    }
  }

  static Future<void> _show(int receiptId, String title, String body, {int? id}) async {
    if (!_ready) {
      toast('$title. $body');
      return;
    }
    await _plugin.show(
      id: id ?? receiptId,
      title: title,
      body: body,
      payload: '$receiptId',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('orders', 'Order updates',
            channelDescription: 'Tells you when your order is ready', importance: Importance.high, priority: Priority.high),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }
}
