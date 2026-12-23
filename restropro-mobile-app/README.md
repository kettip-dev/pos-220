# POS AllKh — White-Label Customer Mobile App (Flutter iOS & Android)

A single white-label Flutter codebase that compiles a branded **Pickup & Delivery** ordering app for any restaurant running **POS AllKh**.

## Features Included (v1)
- **White-Label Branding**: Configured per restaurant via `--dart-define-from-file=brands/<store>.json` (app name, API base URL, store code, accent color, Google Maps key).
- **Menu & Modifiers**: Categories, search, live sold-out badges, variants, add-ons, special instructions.
- **Pickup & Delivery**:
  - Pickup prep time + Scheduled future time slots (Cambodia UTC+7).
  - Delivery via **Google Maps** pin-drop + saved customer addresses + server-side distance fee tiers & max radius enforcement.
- **Phone + OTP Auth**: Guest browsing freely; phone OTP verification at checkout via tenant PlasGate SMS (auto-links to POS `customers` record).
- **Payments**: Pay on Pickup / Cash on Delivery (COD) + **ABA PayWay KHQR** & ABA Mobile deeplink (with Sandbox test confirm).
- **Live Order Tracking**: Real-time **Socket.IO** + **Firebase (FCM)** push notifications synced directly with POS AllKh & Kitchen Display System (KDS).

---

## 1. Local Setup (Android & iOS)

1. Install **Flutter SDK (3.24+)** and verify with `flutter doctor`.
2. Generate platform folders (`android/` and `ios/`) inside `restropro-mobile-app/`:
   ```bash
   cd restropro-mobile-app
   flutter create . --platforms=android,ios --org app.allkh.pos
   flutter pub get
   ```
3. **Configure Google Maps API Key**:
   - **Android** (`android/app/src/main/AndroidManifest.xml`):
     ```xml
     <meta-data
       android:name="com.google.android.geo.API_KEY"
       android:value="YOUR_GOOGLE_MAPS_API_KEY" />
     ```
   - **iOS** (`ios/Runner/AppDelegate.swift`):
     ```swift
     GMSServices.provideAPIKey("YOUR_GOOGLE_MAPS_API_KEY")
     ```
4. **Configure Firebase Push Notifications (FCM)** (same Firebase project configured in POS AllKh Super Admin):
   - Place `google-services.json` in `android/app/`
   - Place `GoogleService-Info.plist` in `ios/Runner/`
5. **Configure Restaurant Brand JSON**:
   - In POS AllKh Web → **Settings → Mobile App Ordering**, copy the **Store Code**, enable Mobile App Ordering, set store coordinates (`lat`/`lng`), and save.
   - Update `brands/demo_restaurant.json` (or create `brands/my_brand.json`):
     ```json
     {
       "APP_NAME": "Mike's Burger House",
       "API_BASE_URL": "https://pos.allkh.app",
       "STORE_CODE": "<copied-store-code>",
       "PRIMARY_COLOR": "#E11D48",
       "GOOGLE_MAPS_API_KEY": "YOUR_KEY"
     }
     ```
6. **Run on Android Emulator / Physical Device**:
   ```bash
   flutter run --dart-define-from-file=brands/demo_restaurant.json
   ```
   *(Note: Use `http://10.0.2.2:3000` for Android Emulator talking to localhost backend, or your LAN IP e.g. `http://192.168.1.50:3000` for a physical phone.)*

---

## 2. Building Release Artifacts (Android & iOS)

### Android APK / App Bundle (Google Play)
```bash
flutter build appbundle --release --dart-define-from-file=brands/my_brand.json
```

### iOS IPA (Apple App Store / TestFlight)
iOS builds require macOS + Xcode (locally on a Mac, or via **Codemagic** / **GitHub Actions `macos-latest`** runner):
```bash
flutter build ipa --release --dart-define-from-file=brands/my_brand.json
```
