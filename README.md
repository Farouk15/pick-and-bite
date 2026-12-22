# Pick & Bite, Flutter version

The same app and screens as before, written in Dart. It uses the same PHP backend (`msa-pickup` with the API).

## Run it

1. **Install Flutter** (once): https://docs.flutter.dev/get-started/install. In Android Studio open **Settings > Plugins**,
   install **Flutter** (it adds **Dart** too) and restart. Run `flutter doctor` in Command Prompt to see what is missing.
2. **Extract this folder** to a short path without spaces or `&`, such as `C:\pick_and_bite`.
3. **Double-click `setup.bat`** (once). It creates the Android files that match your Flutter version.
   It keeps all the files in this folder.
4. **Start Apache and MySQL** in XAMPP and check that `http://localhost/msa-pickup/mobile/` opens.
5. In Android Studio choose **File > Open**, select the folder, pick your device and press **Run**.

**The app finds the server by itself.** In the emulator and in Chrome there is nothing to set up.
On a real phone, use the same Wi-Fi as the computer. When you change Wi-Fi, double-click `find_computer.bat`
and press Run again, because your computer then gets a new address.

Quickest first test, no emulator needed: `flutter run -d chrome`

To make an APK: `flutter build apk`. You find it in `build/app/outputs/flutter-apk/app-release.apk`.

**Database created before December 2026?** Run `msa-pickup/migrations/2026-12-15_truck_prep_minutes.sql` once
in phpMyAdmin (it adds each truck's "ready in" minutes). Also run `msa-pickup/migrations/2026-12-17_product_reviews.sql`
once (it adds meal reviews), then `msa-pickup/migrations/2026-12-17_app_features.sql` (notes, pickup codes, promos,
favourites, diet tags, photos), then `msa-pickup/migrations/2026-12-18_wallet_groups_issues.sql` (wallet, group orders,
problem reports). A fresh import of `MSA-PickUp.sql` already has all of them.

## On an iPhone (web app with a Home Screen icon)

Without a Mac the app cannot be installed on an iPhone as an iOS app, so it also runs as a web app from your computer.

1. Build it and copy it into XAMPP (run in this folder; `MSYS_NO_PATHCONV=1` only matters in Git Bash):
   ```
   flutter build web --release --base-href /pickandbite/ --no-web-resources-cdn
   ```
   then copy everything in `build\web` into `C:\xampp\htdocs\pickandbite` (keep its `.htaccess`).
2. Put the iPhone on the **same Wi-Fi** as the computer, open **Safari** and go to `http://<computer's Wi-Fi address>/pickandbite/`
   (for example `http://192.168.1.13/pickandbite/`; `ipconfig` shows the address).
3. Tap **Share** > **Add to Home Screen** > **Add**. The Pick & Bite icon opens the app full screen.

The web app finds the server by itself (the same computer it was opened from). On plain `http` Safari allows no camera
and no share sheet, so the **Scan** button is hidden and **Share** copies the link instead; phone notifications only
come in the Android app. Everything else works the same, Arabic included.

## Meal links, QR codes and meal reviews

- Tap a dish to open its own page. The **QR** and **Share** buttons at the top show its QR code or open the phone's share sheet.
  Truck admins find a QR button next to each item on their **Menu** tab, to print for the truck.
- The link is `http://<your computer>/msa-pickup/index.php?page=meal&product_id=12`. It opens the meal on the website, which
  has an **Open in the Pick & Bite app** button (`pickandbite://meal/12`). The **Scan** button on Home opens the meal straight in the app.
- The link uses your computer's Wi-Fi address, so it works on phones on the same Wi-Fi. To use another address (for example
  a hosted domain), set `PUBLIC_BASE_URL` in `msa-pickup/config/config.php`.
- A student can rate a meal after collecting it: stars, an optional comment, one review per meal (rating again replaces it).

## More features

**Students**
- **Favourites:** the heart on a meal's page. Favourites show on the For you tab.
- **Item notes:** "Add a note" under each cart item ("no onions"). The truck sees it on the order.
- **Order again:** on a finished receipt and on each past order in Me. It refills the cart.
- **Pickup QR:** an open receipt shows a QR code and a 6-digit code. The truck scans it to hand the order over.
- **"Your order is ready" notifications:** the app checks every 10 seconds while it is running (also in the background
  until Android stops the app). Tapping the notification opens the receipt. Real push would need Firebase.
- **Promo codes and happy hours** at checkout. A happy hour applies by itself; the better discount wins.
- **Busy trucks:** "ready in" grows with the orders ahead of you, and the truck page shows how many are waiting.
- **Diet filters** on a restaurant page: Vegetarian, Spicy, Under 500 kcal.
- **Spending:** Me shows money spent in total and this month, calories this month, and every month of the last year.
  Cancelled orders don't count.
- **Top spenders:** a button under the spending shows the 10 students who spent the most, this month or all time, with a
  podium for the top 3. Students see first names and an initial ("Omar K.") and their own place; the super admin
  (button on Campus overview) sees full names and university IDs.
- **Dark mode:** the sun/moon button at the top.
- **Chatbot (Ask tab)** understands, in English or Arabic, and mixed in one message: a budget ("under 60 EGP",
  "بأقل من ٥٠ جنيه"), vegetarian, spicy, a calorie limit ("under 500 kcal"), best rated, fastest, cheapest, what's open now,
  and "surprise me" (a random open dish, one you haven't ordered when signed in). Tags under each answer show what it
  understood. The rules are in `msa-pickup/app/Controllers/ChatbotController.php`; the website's bot uses them too.
- **Wallet (Me tab):** top up (a demo, like Visa: nothing is charged; up to 2000 EGP at a time, 5000 in the wallet),
  then choose **Wallet** at checkout to pay in one tap. History lists top ups, payments and refunds. When the truck
  cancels an order paid from the wallet, the money comes back automatically.
- **Group orders (Cart tab):** "Order with friends" moves your cart into a group and gives a 6-letter code, a link
  (`pickandbite://group/CODE`) and a QR code. Friends join with the code, the link or Scan, add their own meals and pay
  their share from their wallet. When everyone has paid, the host picks a pickup time and places one order; the truck
  sees one line per person ("For Omar"). The host can take someone out or cancel (everyone gets their share back).
- **Report a problem:** on a collected order, up to 3 days later: missing item, wrong order, food not right, late, or
  something else, with a message. The truck answers; a refund goes to the student's wallet and a notification says so.

**Truck admins**
- **Orders:** Scan a pickup (the student's receipt QR), notes and promos on each order card.
- **Stats:** customers, returning customers, average order, promos and rewards used, busiest hours, meal ratings.
- **Reviews:** truck reviews, meal reviews, or **Problems** (all problem reports).
- **Problem reports:** open ones appear at the top of Orders in red. Answer with a message and refund to the wallet
  (up to the order total), mark resolved, or reject.
- **Offers** tab (was Loyalty): the stamp target, plus promo codes and happy hours you can switch on, off or delete.
- **Menu:** a photo for each item (shown instead of the emoji), Vegetarian and Spicy switches.

Demo accounts (password `password123`): `student1@msa.edu.eg`, `admin_smash`, `superadmin`.

## What is where

| File | What it does |
|---|---|
| `lib/main.dart` | Starts the app, glass tab bar, different tabs for each role |
| `lib/api.dart` | All calls to the PHP server, sign-in, cart count (`AppState`) |
| `lib/server.dart` | Your computer's addresses, written by `find_computer.bat` |
| `lib/ui.dart` | Colors, `Glass` widget, buttons, loading and error screens |
| `lib/catalog.dart` | Browsing rules: a restaurant's own menu, its categories, searching and filtering restaurants |
| `lib/i18n.dart`, `lib/i18n_ar.dart` | English and Arabic: `t()`, the Arabic texts, Arabic counts. The **ع / EN** button switches |
| `lib/screens/home.dart` | Home: restaurants with search, cuisine chips and an Open now filter |
| `lib/screens/meal.dart` | A meal's page and reviews, sharing its link, its QR code, the QR scanner |
| `lib/screens/browse.dart` | A restaurant's page with its menu by category, best sellers, For You, reviews |
| `lib/screens/order.dart` | Cart with notes, checkout with promo codes, live receipt with pickup QR, order again |
| `lib/screens/leaderboard.dart` | Top spenders board |
| `lib/screens/wallet.dart` | Wallet card, top up, wallet history |
| `lib/screens/group.dart` | Group orders: start, join by code or link, members and shares, pay, place |
| `lib/notify.dart` | "Your order is ready" and "the truck answered your report" phone notifications |
| `lib/screens/chat.dart` | Food chatbot: writes the bot's answers in English or Arabic, example questions |
| `lib/screens/account.dart` | Connect, sign in, register, profile with spending and calories |
| `lib/screens/admin.dart` | Truck admin: orders and pickup scan, stats, menu with photos, reviews, offers |
| `lib/screens/super_admin.dart` | Super admin |
| `lib/screens/cards.dart` | Cards used on several screens |

## For your presentation

- **Glass effect:** `BackdropFilter` blurs what is behind, under a see-through white gradient. See `Glass` in `ui.dart`.
- **State:** `AppState` is a `ChangeNotifier`. When the cart or account changes, the widgets that listen redraw.
- **Live order status:** the receipt asks the server every 5 seconds (polling). It is not a push notification.
- **Packages:** `http` (server calls), `shared_preferences` (saved login), `image_picker` (Instapay screenshot),
  `qr_flutter` (draws QR codes), `mobile_scanner` (scans them), `share_plus` (share sheet), `app_links` (opens meal links),
  `flutter_local_notifications` (order ready alerts).
- **Backend:** new API actions in `ApiController` and new models (`Promo`, `Favorite`, `ProductReview`, `Wallet`,
  `GroupOrder`, `OrderIssue`). MVC, Singleton and Observer are still there.
- **Money is safe with two phones at once:** every wallet change runs in a database transaction that locks the
  student's row (`SELECT ... FOR UPDATE`), so two payments can't both spend the same balance. Each change is also a
  `WalletTransaction` row, so the balance can always be explained.
- If your spec says "no frameworks", mention that this applies to the PHP website. Flutter is a framework.
