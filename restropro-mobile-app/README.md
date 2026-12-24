# POS AllKh customer app (Flutter, Android and iOS)

Pickup and delivery ordering for the customers of a restaurant on POS AllKh. One build serves one business and all of its branches.

## What it does

- **Branches**: lists the branches with opening hours and distance. With a single branch the list is skipped.
- **Menu**: categories, search, sizes, extras, sold-out dishes, favourites, most ordered dishes, Khmer and English.
- **Ordering**: pickup or delivery, now or a later time slot, delivery address on a map (OpenStreetMap, no key needed).
- **Sign-in**: phone number and a 6-digit code from Telegram. Guests can browse and fill the cart. One sign-in works at every branch.
- **Prices**: riel first, dollars beside it, at the exchange rate of the branch.
- **Points and discounts**: earn and spend loyalty points, automatic offers and promo codes, all from the POS settings. Points belong to one branch.
- **Set menus and food labels**: combo choices, allergens, halal, vegetarian and spicy, as set in the POS.
- **Payment**: at the counter, cash to the driver, or KHQR / ABA Mobile.
- **Orders**: live status, cancel before the restaurant accepts, order again, 1 to 5 star rating.
- **Account**: name, addresses, points, language, delete account.

## Set up

1. **Server**: set `TELEGRAM_GATEWAY_TOKEN` in the server's environment file (token from https://gateway.telegram.org). Never put it in this app or in Git. Without it the server falls back to the restaurant's own SMS account.
2. **POS AllKh web, Settings, Mobile App Ordering**: turn it on for each branch, set its location and hours, and copy the store code of one branch.
3. **Branches**: a branch is listed when it belongs to the same business group and has Mobile App Ordering turned on.
4. **Brand file**: put the store code in `brands/production.json`, or copy that file for another restaurant.
5. **Privacy policy**: add `PRIVACY_POLICY_URL` to the brand file. Both app stores need it; the link shows on the Account page.
6. **Push messages (optional)**: add `android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist` from the Firebase project. Android also needs the Google services Gradle plugin. Without them the app works, and order status updates while it is open.

## Run

```bash
flutter pub get
flutter run --dart-define-from-file=brands/local_android.json
```

The Android emulator reaches a server on the same computer at `http://10.0.2.2:3000`; a real phone needs the computer's network address.

## Build

```bash
flutter build apk --release --dart-define-from-file=brands/production.json
flutter build appbundle --release --dart-define-from-file=brands/production.json   # Google Play
flutter build ipa --release --dart-define-from-file=brands/production.json         # on a Mac
```

A demo build that sits beside the real app on the same Android phone (its own app ID and name):

```bash
flutter build apk --release --dart-define-from-file=brands/<demo>.json -P appIdSuffix=.demo -P appLabel="POS AllKh Demo"
```

Release builds are signed with the debug key until a signing config is added in `android/app/build.gradle.kts`. Google Play needs a real one.

## Check

```bash
flutter analyze
flutter test
```

`test/l10n_test.dart` fails when a text has no Khmer translation in `lib/l10n/km.dart`.
