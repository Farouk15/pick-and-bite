// Look and feel: colors from the logo, glass panels, and the small pieces every screen uses.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'api.dart';
import 'i18n.dart';
import 'screens/account.dart' show LoginPage;

// One place for this import. Flutter 3.47+ suggests material_ui instead; both work.
export 'package:flutter/material.dart';
export 'i18n.dart' show t, arabic;

// Light or dark: every screen reads its colours here, so they change together.
// In dark mode the deep green and the cream swap places: text stays readable
// and filled buttons stay the strongest thing on the screen.
bool get darkMode => app.dark;

/// The page background (and the text on filled buttons).
Color get cream => darkMode ? Color(0xFF0E1A14) : Color(0xFFF8F5EC);

/// Text, icons and filled buttons.
Color get forest => darkMode ? Color(0xFFE4EEDF) : Color(0xFF183D2C);
Color get sage => darkMode ? Color(0xFF4F6E59) : Color(0xFFB0CCA5);
Color get moss => darkMode ? Color(0xFFA9BEB0) : Color(0xFF4C6656);
Color get profitColor => darkMode ? Color(0xFF4FC489) : Color(0xFF1C7F50);
const costColor = Color(0xFFD4913A);
Color get starColor => darkMode ? Color(0xFFE5AC3C) : Color(0xFFC98516);
Color get danger => darkMode ? Color(0xFFF08A7E) : Color(0xFFA8322A);
Color get faint => forest.withValues(alpha: .18);

/// The text colour at [opacity]: thin lines, empty bars, highlights.
Color ink(double opacity) => forest.withValues(alpha: opacity);

/// A see-through panel: white on the light background, a faint light layer on the dark one.
Color veil(double opacity) => darkMode ? Color.fromRGBO(255, 255, 255, opacity * .16) : Color.fromRGBO(255, 255, 255, opacity);

TextStyle get headline => TextStyle(fontSize: 29, height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -.6, color: forest);
TextStyle get title => TextStyle(fontSize: 19, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: -.2, color: forest);
TextStyle get bold => TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w600, color: forest);
TextStyle get big => TextStyle(fontSize: 33, height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -1, color: forest);
TextStyle get soft => TextStyle(fontSize: 13, height: 1.5, color: moss);
TextStyle get small => TextStyle(fontSize: 13, height: 1.5, color: forest);

/// The logo mark and wordmark: drawn in the text colour on the dark background, where the green would disappear.
Widget brand(String asset, {double? width, double? height, String? label}) => Image.asset(asset,
    width: width,
    height: height,
    color: darkMode ? forest : null,
    semanticLabel: label,
    excludeFromSemantics: label == null);

ThemeData buildTheme() {
  OutlineInputBorder border(Color color, double width) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: color, width: width));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Poppins',
    brightness: darkMode ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: cream,
    colorScheme: ColorScheme.fromSeed(
        seedColor: forest,
        brightness: darkMode ? Brightness.dark : Brightness.light,
        primary: forest,
        onPrimary: cream,
        surface: darkMode ? Color(0xFF16261D) : null,
        onSurface: forest,
        error: danger),
    textTheme: TextTheme(bodyMedium: TextStyle(fontSize: 15, height: 1.5, color: forest)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: veil(.75),
      hintStyle: TextStyle(color: moss),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(faint, 1),
      enabledBorder: border(faint, 1),
      focusedBorder: border(forest, 2),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: forest,
      contentTextStyle: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w500, color: cream),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
  );
}

// ------------------------------------------------------------------ text helpers

String egp(dynamic amount) {
  final value = n(amount);
  final text = value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2);
  return '${text.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d)(?=\.|$))'), (_) => ',')} ${t('EGP')}';
}

/// A count and a word in the right form for the chosen language: "1 order", "3 orders".
String plural(dynamic count, String word, [String? many]) => countOf(count, word, many);

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _arabicMonths = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

String shortDate(dynamic text) {
  final date = DateTime.tryParse('$text');
  if (date == null) return '$text';
  return '${date.day} ${(arabic ? _arabicMonths : _months)[date.month - 1]}${arabic ? '،' : ','} ${clockText(clock(date))}';
}

/// "2026-12" → "Dec 2026" (or the Arabic month).
String monthText(dynamic yearMonth) {
  final parts = '$yearMonth'.split('-');
  final month = parts.length == 2 ? int.tryParse(parts[1]) ?? 0 : 0;
  if (month < 1 || month > 12) return '$yearMonth';
  return '${(arabic ? _arabicMonths : _months)[month - 1]} ${parts[0]}';
}

/// "16:30:00" from the database → "04:30 PM". Show it with [clockText].
String hourText(dynamic time) {
  final parts = '$time'.split(':');
  final hour = int.tryParse(parts.first) ?? 0, minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return clock(DateTime(2000, 1, 1, hour, minute));
}

/// A time as the server stores it ("06:30 PM"). Show it with [clockText].
String clock(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  return '${hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'AM' : 'PM'}';
}

/// A stored time ("06:30 PM") in the chosen language.
String clockText(String time) => arabic ? time.replaceFirst('AM', 'ص').replaceFirst('PM', 'م') : time;

/// Chat messages can be Arabic, so each one picks its own direction.
TextDirection directionOf(String text) => RegExp(r'^[^A-Za-z؀-ۿ]*[؀-ۿ]').hasMatch(text) ? TextDirection.rtl : TextDirection.ltr;

const payments = {'wallet': 'Wallet', 'cash': 'Cash', 'instapay': 'Instapay', 'visa': 'Visa (demo)'};

const statusText = {
  'pending': ('Waiting for the truck', 'The kitchen will confirm in a moment.'),
  'preparing': ('Being prepared', 'Your food is on the grill.'),
  'ready': ('Ready for pickup', 'Go and get it while it is hot.'),
  'collected': ('Collected', 'Enjoy your meal.'),
  'cancelled': ('Cancelled', 'This order will not be prepared.'),
};
(String, String) statusOf(dynamic status) {
  final (heading, note) = statusText['$status'] ?? ('$status', '');
  return (t(heading), t(note));
}

String paymentName(dynamic method) => t(payments['$method'] ?? '$method');

// ------------------------------------------------------------------ glass

/// A translucent panel. [blur] adds real frosting; use it only where something sharp is behind,
/// because blurring every row of a long list makes scrolling slow.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.blur = false,
    this.onTap,
    this.border,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool blur;
  final VoidCallback? onTap;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    Widget panel = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        border: Border.all(color: border ?? veil(.85), width: border == null ? 1 : 2),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [veil(.66), veil(.26)],
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: corners,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    if (blur) {
      panel = BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: panel);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        // "outer" keeps the shadow from showing through the glass.
        boxShadow: [
          BoxShadow(
              color: darkMode ? Color.fromRGBO(0, 0, 0, .35) : Color.fromRGBO(24, 61, 44, .12),
              blurRadius: 20,
              offset: const Offset(0, 6),
              blurStyle: BlurStyle.outer),
        ],
      ),
      child: ClipRRect(borderRadius: corners, child: panel),
    );
  }
}

/// Cream with soft pools of green: this is what the glass picks up.
class Backdrop extends StatelessWidget {
  const Backdrop({super.key, required this.child});
  final Widget child;

  static Widget _pool(Alignment center, double radius, Color color) => Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: center, radius: radius, colors: [color, color.withAlpha(0)]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: cream,
        child: Stack(children: [
          _pool(const Alignment(1.2, -.95), .95,
              darkMode ? Color.fromRGBO(40, 92, 62, .75) : Color.fromRGBO(126, 178, 116, .85)),
          _pool(const Alignment(-1.3, -.1), .85,
              darkMode ? Color.fromRGBO(30, 72, 50, .7) : Color.fromRGBO(160, 198, 148, .85)),
          _pool(const Alignment(1.1, .95), .95,
              darkMode ? Color.fromRGBO(26, 64, 44, .6) : Color.fromRGBO(98, 152, 110, .6)),
          Positioned.fill(child: child),
        ]),
      );
}

/// Frame of every screen: background, optional top bar, scrolling content, optional fixed footer.
class AppPage extends StatelessWidget {
  const AppPage({super.key, this.top, required this.children, this.footer, this.onRefresh, this.controller, this.maxWidth = 480});

  final Widget? top;
  final List<Widget> children;
  final Widget? footer;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;

  /// Lists of restaurants and dishes use more of a wide screen.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    Widget list = ListView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(18, 10, 18, footer == null ? bottom + 24 : 16),
      children: [
        if (top != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: top),
        ...children,
      ],
    );
    if (onRefresh != null) list = RefreshIndicator(color: forest, onRefresh: onRefresh!, child: list);

    return Backdrop(
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(children: [
                Expanded(child: list),
                if (footer != null) Padding(padding: EdgeInsets.fromLTRB(14, 0, 14, bottom + 10), child: footer),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ loading

typedef DataBuilder = Widget Function(BuildContext context, Json data, Future<void> Function() reload);

/// Loads data, shows a placeholder or an error, and can ask again every few seconds.
class LoadView extends StatefulWidget {
  const LoadView({super.key, required this.load, required this.builder, this.every = 0, this.onFresh, this.watch});

  final Future<Json> Function() load;
  final DataBuilder builder;
  final int every; // seconds; 0 = load once
  final void Function(Json before, Json now)? onFresh;
  final Object? watch; // loads again when this value changes

  @override
  State<LoadView> createState() => _LoadViewState();
}

class _LoadViewState extends State<LoadView> {
  Json? _data;
  ApiException? _error;
  Timer? _timer;
  int _latest = 0;

  @override
  void initState() {
    super.initState();
    app.refresh.addListener(_load);
    if (widget.every > 0) {
      _timer = Timer.periodic(Duration(seconds: widget.every), (_) {
        final visible = ModalRoute.of(context)?.isCurrent ?? true;
        if (_data != null && visible && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) {
          _load(quiet: true);
        }
      });
    }
    _load();
  }

  @override
  void didUpdateWidget(LoadView old) {
    super.didUpdateWidget(old);
    if (old.watch != widget.watch) _load();
  }

  @override
  void dispose() {
    app.refresh.removeListener(_load);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    final ticket = ++_latest;
    try {
      final fresh = await widget.load();
      if (!mounted || ticket != _latest) return;
      final before = _data;
      setState(() {
        _data = fresh;
        _error = null;
      });
      if (before != null) widget.onFresh?.call(before, fresh);
    } on ApiException catch (error) {
      if (!mounted || ticket != _latest || quiet) return;
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error, data = _data;
    if (error != null) {
      final signIn = error.status == 401;
      return AppPage(children: [
        const SizedBox(height: 80),
        EmptyNote(
          heading: t(signIn ? 'Sign in to see this' : 'This screen did not load'),
          text: signIn ? t('Your orders and loyalty stamps are saved to your account.') : error.message,
          button: t(signIn ? 'Sign in' : 'Try again'),
          onTap: () => signIn ? openLogin(context) : _load(),
        ),
        if (!signIn)
          Center(child: LinkButton(t('Find the server'), () => Navigator.of(context, rootNavigator: true).pushNamed('/connect'))),
      ]);
    }
    if (data == null) {
      return AppPage(children: [
        for (var i = 0; i < 5; i++)
          const Padding(padding: EdgeInsets.only(bottom: 12), child: Glass(child: SizedBox(height: 60, width: double.infinity))),
      ]);
    }
    return widget.builder(context, data, _load);
  }
}

// ------------------------------------------------------------------ navigation, toasts, sheets

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String message, {bool bad = false}) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: bad ? danger : forest,
      duration: const Duration(seconds: 3),
    ));
}

Future<T?> open<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => page));

Future<void> openLogin(BuildContext context, {int tab = 0}) {
  app.startTab = tab;
  return Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute<void>(builder: (_) => const LoginPage()));
}

/// Runs something that talks to the server and shows any problem.
Future<void> attempt(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
  } on ApiException catch (error) {
    if (error.status == 401 && context.mounted) {
      await openLogin(context);
    } else {
      toast(error.message, bad: true);
    }
  }
}

Future<T?> showSheet<T>(BuildContext context, List<Widget> Function(BuildContext context) children) => showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: darkMode ? Color.fromRGBO(0, 0, 0, .55) : Color.fromRGBO(24, 61, 44, .35),
      builder: (context) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: ColoredBox(
            color: darkMode ? Color.fromRGBO(20, 36, 28, .94) : Color.fromRGBO(244, 248, 238, .9),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 24, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// Disposes a sheet's text controllers once its closing animation is over. The sheet's future
/// completes when it starts closing, while its fields still use the controllers.
void disposeAfterSheet(List<ChangeNotifier> controllers) =>
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      for (final controller in controllers) {
        controller.dispose();
      }
    });

Future<bool> confirm(BuildContext context, String heading, String text, String yesLabel, String noLabel) async =>
    await showSheet<bool>(
      context,
      (sheet) => [
        Text(heading, style: title),
        gap(8),
        Text(text, style: soft),
        gap(18),
        BigButton(yesLabel, () => Navigator.pop(sheet, true)),
        gap(10),
        BigButton(noLabel, () => Navigator.pop(sheet, false), ghost: true),
      ],
    ) ??
    false;

// ------------------------------------------------------------------ small pieces

SizedBox gap(double size) => SizedBox(height: size, width: size);

class BigButton extends StatelessWidget {
  const BigButton(this.label, this.onTap, {super.key, this.ghost = false, this.color, this.icon});
  final String label;
  final VoidCallback? onTap;
  final bool ghost;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          backgroundColor: ghost ? veil(.65) : forest,
          foregroundColor: color ?? (ghost ? forest : cream),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontFamily: 'Poppins', fontSize: 15, fontWeight: FontWeight.w600),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: Icon(icon, size: 20)),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ]),
      );
}

/// A button that waits for the server and shows the error above itself.
class SubmitButton extends StatefulWidget {
  const SubmitButton(this.label, this.work, {super.key});
  final String label;
  final Future<void> Function() work;
  @override
  State<SubmitButton> createState() => _SubmitButtonState();
}

class _SubmitButtonState extends State<SubmitButton> {
  bool _busy = false;
  String _error = '';

  Future<void> _go() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.work();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(_error, style: small.copyWith(color: danger, fontWeight: FontWeight.w500)),
          ),
        BigButton(_busy ? t('One moment…') : widget.label, _busy ? null : _go),
      ]);
}

class LinkButton extends StatelessWidget {
  const LinkButton(this.label, this.onTap, {super.key});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(foregroundColor: forest, padding: EdgeInsets.symmetric(horizontal: 4)),
        child: Text(label,
            style: TextStyle(
                fontFamily: 'Poppins',
                fontWeight: FontWeight.w600,
                fontSize: 13,
                decoration: TextDecoration.underline,
                decorationColor: sage,
                decorationThickness: 2)),
      );
}

class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, this.label, this.onTap, {super.key, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => Glass(
        radius: 23,
        padding: EdgeInsets.zero,
        child: SizedBox(
          width: 44,
          height: 44,
          child: IconButton(tooltip: label, onPressed: onTap, icon: Icon(icon, size: 20, color: color ?? forest)),
        ),
      );
}

class DarkRound extends StatelessWidget {
  const DarkRound(this.icon, this.label, this.onTap, {super.key});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: label,
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          backgroundColor: forest,
          foregroundColor: cream,
          disabledBackgroundColor: faint,
          disabledForegroundColor: moss,
          fixedSize: const Size(44, 44),
        ),
      );
}

class BackBar extends StatelessWidget {
  const BackBar(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Row(children: [
        RoundButton(Icons.arrow_back_rounded, t('Back'), () => Navigator.maybePop(context)),
        gap(10),
        Expanded(child: Text(text, style: title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]);
}

class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.heading, required this.text, this.button, this.onTap});
  final String heading;
  final String text;
  final String? button;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
        child: Column(children: [
          brand('assets/mark.png', width: 60),
          gap(14),
          Text(heading, style: title, textAlign: TextAlign.center),
          gap(6),
          Text(text, style: soft, textAlign: TextAlign.center),
          if (button != null) ...[gap(18), BigButton(button!, onTap)],
        ]),
      );
}

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.background, this.color, this.dot}) : _kind = 0;
  const Tag.dark(this.text, {super.key})
      : background = null,
        color = null,
        dot = null,
        _kind = 1;
  const Tag.red(this.text, {super.key})
      : background = null,
        color = null,
        dot = null,
        _kind = 2;
  final String text;
  final Color? background;
  final Color? color;
  final Color? dot;
  final int _kind; // 0 plain, 1 dark, 2 red: their colours depend on light or dark mode

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
            color: background ?? [sage.withValues(alpha: .5), forest, danger.withValues(alpha: .12)][_kind],
            borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot != null)
            Container(
                width: 7,
                height: 7,
                margin: const EdgeInsetsDirectional.only(end: 5),
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          Text(text,
              style: TextStyle(fontSize: 12, height: 1.5, fontWeight: FontWeight.w500, color: color ?? [forest, cream, danger][_kind])),
        ]),
      );
}

Widget openTag(dynamic isOpen) => yes(isOpen) ? Tag(t('Open'), dot: profitColor) : Tag.red(t('Closed'));

Widget tags(List<Widget?> items) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: items.whereType<Widget>().toList()),
    );

Widget? kcal(Json product) => product['calories'] == null ? null : Tag(t('{n} kcal', {'n': product['calories']}));

class Rating extends StatelessWidget {
  const Rating(this.value, {super.key, this.count});
  final dynamic value;
  final dynamic count;
  @override
  Widget build(BuildContext context) => n(value) == 0
      ? Text(t('No ratings yet'), style: soft)
      : Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.star_rounded, size: 17, color: starColor),
          Text(' ${n(value).toStringAsFixed(1)}', style: small.copyWith(fontWeight: FontWeight.w600)),
          if (count != null) Text(' ($count)', style: soft),
        ]);
}

Widget starLine(dynamic rating) => Semantics(
      label: plural(rating, 'star'),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++) Icon(Icons.star_rounded, size: 17, color: i <= n(rating) ? starColor : faint),
      ]),
    );

class Emoji extends StatelessWidget {
  const Emoji(this.emoji, {super.key, this.size = 56});
  final dynamic emoji;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: veil(.6), borderRadius: BorderRadius.circular(size * .31)),
          child: Text('$emoji', style: TextStyle(fontSize: size * .5, height: 1.2)),
        ),
      );
}

/// Loyalty stamps: the logo, filled in one by one.
class Stamps extends StatelessWidget {
  const Stamps(this.have, this.need, {super.key, this.size = 28});
  final dynamic have;
  final dynamic need;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        label: t('{have} of {need}', {'have': n(have), 'need': plural(n(need), 'stamp')}),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < n(need); i++)
            Image.asset('assets/mark.png',
                width: size, height: size * 1.235, excludeFromSemantics: true, color: i < n(have) ? forest : faint),
        ]),
      );
}

class OrderSteps extends StatelessWidget {
  const OrderSteps(this.status, {super.key});
  final dynamic status;
  @override
  Widget build(BuildContext context) {
    const steps = ['pending', 'preparing', 'ready', 'collected'];
    final at = steps.indexOf('$status');
    if (at < 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        for (var i = 0; i < 4; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(end: i < 3 ? 5 : 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: i == at && at < 3
                    ? LinearProgressIndicator(minHeight: 7, color: forest, backgroundColor: faint)
                    : Container(height: 7, color: i <= at ? forest : faint),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Pill buttons where one choice is active.
class Segment extends StatelessWidget {
  const Segment(this.options, this.value, this.onPick, {super.key});
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) => Glass(
        radius: 99,
        padding: const EdgeInsets.all(4),
        child: Row(children: [
          for (final option in options.entries)
            Expanded(
              child: Semantics(
                selected: option.key == value,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(option.key),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: option.key == value ? forest : null, borderRadius: BorderRadius.circular(99)),
                    child: Text(option.value,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: option.key == value ? cream : forest)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class Toggle extends StatelessWidget {
  const Toggle(this.value, this.onChanged, {super.key, required this.label});
  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: Switch(
          value: value,
          onChanged: onChanged,
          thumbColor: const WidgetStatePropertyAll<Color>(Colors.white),
          trackOutlineColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
          trackColor: WidgetStateProperty.resolveWith<Color>(
              (states) => states.contains(WidgetState.selected) ? profitColor : ink(.33)),
        ),
      );
}

class Field extends StatelessWidget {
  const Field(this.label, this.controller,
      {super.key, this.hint, this.keyboard, this.hidden = false, this.lines = 1, this.maxLength, this.onSubmit});
  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboard;
  final bool hidden;
  final int lines;
  final int? maxLength;
  final VoidCallback? onSubmit;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: small.copyWith(fontWeight: FontWeight.w500, fontSize: 14)),
          gap(6),
          Semantics(
            label: label,
            child: TextField(
              controller: controller,
              obscureText: hidden,
              autocorrect: lines > 1,
              keyboardType: keyboard,
              maxLines: lines,
              maxLength: maxLength,
              onSubmitted: onSubmit == null ? null : (_) => onSubmit!(),
              decoration: InputDecoration(hintText: hint, counterText: ''),
            ),
          ),
        ]),
      );
}

/// Glass panel whose rows are separated by thin lines.
class Lines extends StatelessWidget {
  const Lines(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Glass(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: ink(.12)))),
              child: children[i],
            ),
        ]),
      );
}

Widget amountRow(String label, String amount, {TextStyle? style}) => Row(children: [
      Expanded(child: Text(label, style: style)),
      gap(12),
      Text(amount, style: style ?? bold),
    ]);

Widget section(String text, {Widget? action}) => Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 12),
      child: Row(children: [Expanded(child: Text(text, style: title)), if (action != null) action]),
    );

List<Widget> spaced(Iterable<Widget> items) => [
      for (final item in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: item),
    ];

/// Switches between English and Arabic. The layout turns right to left with Arabic.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key});
  @override
  Widget build(BuildContext context) => Glass(
        radius: 23,
        padding: EdgeInsets.zero,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Tooltip(
            message: arabic ? 'English' : 'العربية',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => app.setLanguage(arabic ? 'en' : 'ar'),
              child: Center(
                child: Text(arabic ? 'EN' : 'ع',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: forest, height: 1.2)),
              ),
            ),
          ),
        ),
      );
}

/// Switches between light and dark colours.
class ThemeButton extends StatelessWidget {
  const ThemeButton({super.key});
  @override
  Widget build(BuildContext context) => RoundButton(
      darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
      t(darkMode ? 'Light mode' : 'Dark mode'),
      () => app.setDark(!darkMode));
}

/// Cards side by side when there is room: one column on a phone, more on a tablet or the web.
class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({super.key, required this.children, this.minTileWidth = 300, this.spacing = 14});
  final List<Widget> children;
  final double minTileWidth;
  final double spacing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = ((box.maxWidth + spacing) / (minTileWidth + spacing)).floor().clamp(1, 4);
        if (columns == 1) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final child in children) Padding(padding: EdgeInsets.only(bottom: spacing), child: child),
          ]);
        }
        return Column(children: [
          for (var start = 0; start < children.length; start += columns)
            Padding(
              padding: EdgeInsets.only(bottom: spacing),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = start; i < start + columns; i++) ...[
                    if (i > start) SizedBox(width: spacing),
                    Expanded(child: i < children.length ? children[i] : const SizedBox.shrink()),
                  ],
                ]),
              ),
            ),
        ]);
      });
}

/// Fades and slides a card in when it first appears; later cards follow a moment after.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    final delay = 55 * index.clamp(0, 8);
    final total = 320 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, 18 * (1 - value)), child: child),
      ),
    );
  }
}

/// Text typed by the trucks (descriptions), which is usually English: it keeps its own reading
/// direction, so its full stop stays at the end, and still lines up with the chosen language.
class DataText extends StatelessWidget {
  const DataText(this.text, {super.key, this.style, this.maxLines});
  final String text;
  final TextStyle? style;
  final int? maxLines;
  @override
  Widget build(BuildContext context) => Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        textDirection: directionOf(text),
        textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
      );
}
