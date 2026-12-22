// One meal: its own page, its reviews, sharing its link, its QR code and scanning QR codes.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'group.dart' show GroupPage, groupCodeFromLink;
import '../api.dart';
import '../ui.dart';
import 'cards.dart';

/// The meal id in a shared link or QR code, or null when it is not a Pick & Bite meal.
/// Understands the website link (…/index.php?page=meal&product_id=12) and the app link (pickandbite://meal/12).
int? mealIdFromLink(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null) return null;
  final id = uri.scheme == 'pickandbite' && uri.host == 'meal'
      ? int.tryParse(uri.pathSegments.isEmpty ? '' : uri.pathSegments.first)
      : uri.queryParameters['page'] == 'meal'
          ? int.tryParse(uri.queryParameters['product_id'] ?? '')
          : null;
  return id != null && id > 0 ? id : null;
}

/// The receipt and its pickup code in a receipt's QR code (pickandbite://pickup/21/715752), or null.
({int receiptId, String code})? pickupFromLink(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || uri.scheme != 'pickandbite' || uri.host != 'pickup' || uri.pathSegments.length != 2) return null;
  final id = int.tryParse(uri.pathSegments[0]), code = uri.pathSegments[1];
  if (id == null || id <= 0 || !RegExp(r'^\d{6}$').hasMatch(code)) return null;
  return (receiptId: id, code: code);
}

String pickupLink(dynamic receiptId, dynamic code) => 'pickandbite://pickup/$receiptId/$code';

/// QR codes stay dark green on white in dark mode too, so every scanner can read them.
const qrInk = Color(0xFF183D2C);

/// Browsers allow the camera and the share sheet only on secure pages: https, or this computer itself.
/// The web app opened on an iPhone from http://<computer>/pickandbite/ is not one.
bool get secureWeb => kIsWeb && (Uri.base.scheme == 'https' || const {'localhost', '127.0.0.1'}.contains(Uri.base.host));

/// The camera can scan on phones, on a Mac and in a browser on a secure page, not on Windows.
bool get canScan =>
    kIsWeb ? secureWeb : {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform);

/// Whether the phone's share sheet can open; otherwise links are copied.
bool get canShare => !kIsWeb || secureWeb;

Future<void> openMeal(BuildContext context, dynamic productId) => open<void>(context, MealPage(n(productId).toInt()));

/// Opens the phone's share sheet with the meal's link. Copies the link where there is no share sheet.
Future<void> shareMeal(BuildContext context, {required dynamic name, required dynamic truckName, required String url}) async {
  if (!canShare) return copyLink(url);
  final box = context.findRenderObject() as RenderBox?;
  final text = '${t('{meal} from {truck} on Pick & Bite', {'meal': name, 'truck': truckName})}\n$url';
  try {
    await SharePlus.instance.share(ShareParams(
      text: text,
      subject: '$name',
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  } catch (_) {
    await copyLink(url);
  }
}

Future<void> copyLink(String url) async {
  await Clipboard.setData(ClipboardData(text: url));
  toast(t('Link copied'));
}

/// The meal's QR code, big enough to scan from a printout or another screen.
Future<void> showMealQr(BuildContext context, {required dynamic name, required dynamic truckName, required String url}) =>
    showSheet<void>(
      context,
      (sheet) => [
        Text('$name', style: title, textAlign: TextAlign.center),
        Text(t('From {truck}', {'truck': truckName}), style: soft, textAlign: TextAlign.center),
        gap(16),
        Center(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
            child: Semantics(
              label: t('QR code for {meal}', {'meal': name}),
              image: true,
              child: QrImageView(
                data: url,
                size: 230,
                backgroundColor: Colors.white,
                eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: qrInk),
                dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: qrInk),
              ),
            ),
          ),
        ),
        gap(12),
        Text(t('Scan it with a phone camera, or with Scan in the app, to open this meal.'),
            style: soft, textAlign: TextAlign.center),
        gap(4),
        SelectableText(url, style: small, textAlign: TextAlign.center),
        gap(16),
        Row(children: [
          Expanded(
            child: Builder(
              builder: (button) => BigButton(t('Share link'),
                  () => shareMeal(button, name: name, truckName: truckName, url: url), icon: Icons.ios_share_rounded),
            ),
          ),
          gap(10),
          Expanded(child: BigButton(t('Copy link'), () => copyLink(url), ghost: true, icon: Icons.link_rounded)),
        ]),
      ],
    );

// ------------------------------------------------------------------ the meal's page

class MealPage extends StatelessWidget {
  const MealPage(this.productId, {super.key});
  final int productId;

  @override
  Widget build(BuildContext context) => LoadView(
        load: () => app.get('meal', {'product_id': '$productId'}),
        builder: (context, data, reload) => _MealView(productId, data, reload),
      );
}

class _MealView extends StatelessWidget {
  const _MealView(this.productId, this.data, this.reload);
  final int productId;
  final Json data;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) {
    final product = Map<String, dynamic>.from(data['product'] as Map);
    final truck = Map<String, dynamic>.from(data['truck'] as Map);
    final summary = Map<String, dynamic>.from(data['summary'] as Map);
    final reviews = rows(data['reviews']);
    final mine = data['my_review'] is Map ? Map<String, dynamic>.from(data['my_review'] as Map) : null;
    final url = '${data['share_url']}';
    final available = yes(product['is_available']), isOpen = yes(truck['is_open']);
    final shopper = app.role == 'user' || app.role == 'guest';
    final reason = !isOpen
        ? t('This truck is closed right now.')
        : !available
            ? t('This item is sold out right now.')
            : null;

    return AppPage(
      onRefresh: reload,
      children: [
        Stack(children: [
          FoodImage(product, cuisine: truck['cuisine'], truckEmoji: truck['emoji'], size: 200, wide: true),
          PositionedDirectional(
              top: 12, start: 12, child: RoundButton(Icons.arrow_back_rounded, t('Back'), () => Navigator.maybePop(context))),
          PositionedDirectional(
            top: 12,
            end: 12,
            child: Row(children: [
              if (shopper) ...[_FavoriteButton(productId, yes(data['favorite']), key: ValueKey(data['favorite'])), gap(8)],
              RoundButton(Icons.qr_code_2_rounded, t('QR code'),
                  () => showMealQr(context, name: product['name'], truckName: truck['name'], url: url)),
              gap(8),
              Builder(
                builder: (button) => RoundButton(Icons.ios_share_rounded, t('Share link'),
                    () => shareMeal(button, name: product['name'], truckName: truck['name'], url: url)),
              ),
            ]),
          ),
        ]),
        gap(16),
        Text('${product['name']}', style: headline),
        gap(2),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: LinkButton(t('From {truck}', {'truck': truck['name']}), () => openTruck(context, truck['truck_id'])),
        ),
        if ('${product['description'] ?? ''}'.isNotEmpty) ...[gap(4), DataText('${product['description']}')],
        tags([
          Tag(t('${product['category']}')),
          if (yes(data['best'])) Tag.dark(t('Best seller')),
          ...dietTags(product),
          kcal(product),
          openTag(truck['is_open']),
          if (!available) Tag.red(t('Sold out')),
        ]),
        gap(14),
        Row(children: [
          Expanded(child: Text(egp(product['price']), style: big.copyWith(fontSize: 28))),
          Rating(summary['avg_rating'], count: n(summary['total_reviews']) > 0 ? summary['total_reviews'] : null),
        ]),
        if (shopper) ...[
          if (reason != null) ...[gap(8), Text(reason, style: small.copyWith(color: danger))],
          gap(14),
          BigButton(t('Add to cart'), reason != null ? null : () => addToCart(context, product['product_id']),
              icon: Icons.add_shopping_cart_rounded),
        ],
        section(t('Reviews of this meal')),
        RatingSummary(summary),
        gap(14),
        if (yes(data['can_review']))
          BigButton(mine == null ? t('Rate this meal') : t('Edit your review'),
              () => mealReviewSheet(context, product, mine), icon: Icons.star_outline_rounded)
        else if (app.role == 'guest')
          Glass(
            child: Row(children: [
              Expanded(child: Text(t('Sign in to rate meals you have collected.'), style: small)),
              LinkButton(t('Sign in'), () {
                app.pendingMeal = productId; // reopens this page after signing in
                openLogin(context);
              }),
            ]),
          )
        else if (app.role == 'user')
          Text(t('You can rate this meal after you collect it.'), style: soft),
        gap(16),
        if (reviews.isEmpty)
          EmptyNote(heading: t('No reviews yet'), text: t('Be the first to rate this meal after you collect it.')),
        ...spaced(reviews.map((review) => ReviewTile(review))),
      ],
    );
  }
}

/// A heart: adds the meal to the student's favourites, shown on For you.
class _FavoriteButton extends StatefulWidget {
  const _FavoriteButton(this.productId, this.favorite, {super.key});
  final int productId;
  final bool favorite;
  @override
  State<_FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends State<_FavoriteButton> {
  late bool _favorite = widget.favorite;

  Future<void> _toggle() async {
    if (app.me == null) {
      app.pendingMeal = widget.productId; // back to this meal after signing in
      await openLogin(context);
      return;
    }
    await attempt(context, () async {
      final data = await app.post('fav_toggle', {'product_id': '${widget.productId}'});
      if (!mounted) return;
      setState(() => _favorite = yes(data['favorite']));
      toast(t(_favorite ? 'Added to your favourites' : 'Removed from your favourites'));
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
        selected: _favorite,
        child: RoundButton(_favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            t(_favorite ? 'Remove from favourites' : 'Add to favourites'), _toggle,
            color: _favorite ? danger : null),
      );
}

Future<void> mealReviewSheet(BuildContext context, Json product, Json? mine) =>
    showSheet<void>(context, (_) => [_MealReviewForm(product, mine)]);

class _MealReviewForm extends StatefulWidget {
  const _MealReviewForm(this.product, this.mine);
  final Json product;
  final Json? mine;
  @override
  State<_MealReviewForm> createState() => _MealReviewFormState();
}

class _MealReviewFormState extends State<_MealReviewForm> {
  late final _comment = TextEditingController(text: '${widget.mine?['comment'] ?? ''}');
  late int _rating = n(widget.mine?['rating']).toInt();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('How was {meal}?', {'meal': widget.product['name']}), style: title),
        gap(10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var star = 1; star <= 5; star++)
            IconButton(
              tooltip: plural(star, 'star'),
              iconSize: 38,
              onPressed: () => setState(() => _rating = star),
              icon: Icon(Icons.star_rounded, color: star <= _rating ? starColor : faint),
            ),
        ]),
        gap(6),
        Field(t('Your review (optional)'), _comment, lines: 3, maxLength: 500, hint: t('What did you like, and what could be better?')),
        SubmitButton(t('Post review'), () async {
          if (_rating == 0) throw ApiException(t('Tap a star to rate this meal.'), 0);
          final navigator = Navigator.of(context);
          await app.post('meal_review', {
            'product_id': '${widget.product['product_id']}',
            'rating': '$_rating',
            'comment': _comment.text,
          });
          navigator.pop();
          toast(t('Review posted'));
          app.reloadScreens();
        }),
      ]);
}

// ------------------------------------------------------------------ scanning

/// The camera, looking for a meal's QR code. Opens the meal as soon as it sees one.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key, this.pickups = false});

  /// For a truck: scan the QR code on a student's receipt to hand the order over.
  final bool pickups;
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  String _lastWrong = '';
  final _handled = <String>{}; // receipts already scanned here, so one code is not sent twice

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _found(BarcodeCapture capture) {
    if (_done) return;
    for (final code in capture.barcodes) {
      final text = code.rawValue ?? '';
      if (widget.pickups) {
        final pickup = pickupFromLink(text);
        if (pickup != null) {
          if (_handled.add(text)) _collect(pickup);
          return;
        }
        if (text.isNotEmpty && text != _lastWrong) {
          _lastWrong = text;
          toast(t('This is not a Pick & Bite receipt.'), bad: true);
        }
        continue;
      }
      final id = mealIdFromLink(text);
      if (id != null) {
        _done = true;
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => MealPage(id)));
        return;
      }
      final group = groupCodeFromLink(text);
      if (group != null) {
        _done = true; // a friend's group order
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => GroupPage(code: group)));
        return;
      }
      if (text.isNotEmpty && text != _lastWrong) {
        _lastWrong = text; // say it once per code, not on every frame
        toast(t('This QR code is not a Pick & Bite meal.'), bad: true);
      }
    }
  }

  /// Tells the server the order was handed over, then shows what to give the student.
  Future<void> _collect(({int receiptId, String code}) pickup) async {
    _done = true;
    try {
      final data = await app.post('admin_pickup', {'receipt_id': '${pickup.receiptId}', 'code': pickup.code});
      if (!mounted) return;
      app.reloadScreens();
      await showSheet<void>(
        context,
        (sheet) => [
          Icon(Icons.check_circle_rounded, size: 56, color: profitColor),
          gap(8),
          Text(t('Order {id} handed over', {'id': data['receipt_id']}), style: title, textAlign: TextAlign.center),
          Text('${data['student_name']}', style: soft, textAlign: TextAlign.center),
          gap(14),
          for (final item in data['items'] as List? ?? const []) Text('$item', style: bold, textAlign: TextAlign.center),
          gap(6),
          Text(egp(data['total_amount']), style: big.copyWith(fontSize: 26), textAlign: TextAlign.center),
          if (data['stamp_awarded'] == true) Text(t('Loyalty stamp added'), style: soft, textAlign: TextAlign.center),
          gap(16),
          BigButton(t('Scan the next one'), () => Navigator.pop(sheet)),
        ],
      );
    } on ApiException catch (error) {
      toast(error.message, bad: true);
    } finally {
      _done = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          Positioned.fill(
            child: MobileScanner(
              controller: _camera,
              onDetect: _found,
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    t('The camera could not start. Allow camera access for Pick & Bite in your phone settings.'),
                    style: const TextStyle(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: IgnorePointer(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(border: Border.all(color: cream, width: 3), borderRadius: BorderRadius.circular(28)),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(children: [
                Row(children: [
                  RoundButton(Icons.arrow_back_rounded, t('Back'), () => Navigator.maybePop(context)),
                  gap(10),
                  Expanded(
                      child: Text(t(widget.pickups ? 'Scan a pickup' : 'Scan a meal'), style: title.copyWith(color: Colors.white))),
                ]),
                const Spacer(),
                Glass(
                  child: Text(
                      widget.pickups
                          ? t("Point the camera at the QR code on the student's receipt.")
                          : t("Point the camera at a meal's QR code."),
                      style: small,
                      textAlign: TextAlign.center),
                ),
              ]),
            ),
          ),
        ]),
      );
}
