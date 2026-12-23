# POS AllKh — Staff App (Cashier & Waiter), Flutter

Android/iOS app for restaurant staff. It talks to the same backend as the web POS
(`restropro-saas-backend-main`, `/api/v1`) and signs in with the same staff accounts.

## What it does

**Sign in** with a POS AllKh username/password. The app reads the account's permissions:
- `POS` scope (or admin) → **Cashier** mode
- `WAITER` scope → **Waiter** mode
- both → pick a mode after sign-in (switch any time from the ⋮ menu)
- Staff outside their rostered shift are asked for a manager PIN (same rule as the web).

**Cashier**
- *New sale*: menu with categories, search, sold-out badges, variants, add-ons, kitchen notes.
- Dine-in / Takeaway / Delivery, table picker, fixed discount.
- *Send, pay later* (`/pos/create-order`) or *Pay now* (`/pos/create-order-and-invoice`).
- Payment: cash with quick amounts, USD + riel received and change in both, card/KHQR with
  reference, split tender across several methods.
- Receipt screen; auto-prints to the default receipt printer configured in
  Settings → Printers (through `/pos/printers/:id/print`, i.e. your print agent / network printer).
- *Tables*: live floor, open a table to add items, serve, cancel, or **Collect payment**.
- *Open orders*: every unpaid ticket, tap to settle (`/orders/complete-and-pay-order`).

**Waiter**
- *Tables*: live floor (busy/free, items ready, items cooking, guest requests), “My tables”
  filter when table assignments are set. Open a table → New order / Add items → Send to kitchen.
- *Pickup*: food the kitchen marked ready; serve one item or all ready items.
- *Requests*: guest calls from the QR menu (water, bill…) → “On it” → “Done”.
- Screens refresh every 10–15 s, and on pull-down.

> Placing orders uses `/pos/create-order`, which the backend only allows for the **POS** scope.
> Give waiter accounts both **POS** and **WAITER** if they should take orders on the phone.
> A waiter-only account can still see tables, serve food and handle requests.

> If *Settings → Register* enforces open register sessions, open a register on the web POS
> first; the app shows “The register is closed” otherwise.

## Run it

Requires Flutter 3.27 or newer.

```bash
cd restropro-staff-app
flutter pub get

# Android emulator, backend on this PC (docker compose up)
flutter run --dart-define-from-file=brands/local_android.json

# Real phone on the same Wi-Fi: change the server on the login screen
# (tap the address under "Sign in") to http://<your PC LAN IP>:3000

# Production
flutter run --dart-define-from-file=brands/production.json
```

Release builds:

```bash
flutter build apk --release --dart-define-from-file=brands/production.json
flutter build appbundle --release --dart-define-from-file=brands/production.json
flutter build ipa --release --dart-define-from-file=brands/production.json   # macOS only
```

`brands/*.json` sets `APP_NAME`, `API_BASE_URL` and `PRIMARY_COLOR`. Edit
`brands/production.json` to your real server address.

## Code map

```
lib/
  main.dart                 providers + routing (login → mode → home)
  core/api.dart             Dio client, Bearer token, auto refresh on 401
  core/staff_api.dart       every backend call the app makes
  core/receipt_printer.dart ESC/POS receipt bytes
  models/                   menu, cart + totals (same maths as POSPage), orders, receipt
  state/                    session (auth/roles), pos_data (/pos/init), cart
  screens/                  login, mode picker, home, order, cart, payment, receipt,
                            tables, table detail, open orders, pickup, requests
test/totals_test.dart       tax / service charge / discount maths
```

## In-app updates (Android)

Phones and tablets check `<POS address>/staff-app/latest.json` when the app opens (and
from ⋮ → Check for updates). When a higher build is there, staff tap **Update** and the app
downloads the APK and opens Android's installer. Saved data stays, as long as every release
is built on the same computer (same signing key).

Publish a release from this folder:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\release.ps1 -Notes "What changed"
```

One-time server setup: `docker-compose.prod.yml` mounts `./staff-app-releases` into the
frontend container and `default.conf` serves it at `/staff-app/`. Deploy those once; after
that a release needs no web rebuild. New phones can download
`<POS address>/staff-app/POSAllKh-Staff.apk`.
