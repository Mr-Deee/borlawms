# BorlaWMS 2.0 — partner app redesign

Green, white and khaki throughout: Bricolage Grotesque headings, Manrope body, paper-khaki backgrounds and frosted "liquid glass" panels. It shares a design language with the Borla client app, so the two feel like one brand.

## What's new

| Area | What changed |
|---|---|
| **Onboarding** | Four illustrated story slides (jobs, fleet, earnings, recycling and bins), drawn in code. No stock images. |
| **Sign-up / sign-in** | One screen with email or Google. No password is stored in the database any more. It routes to the right home for each account type. |
| **Account types** | Collector (WMS), Recycler, Bin seller and **Fleet manager / partnerships (new)**. Each card has a short "how it works". The setup wizard asks only what that type needs. |
| **Collector home** | Full-screen map with a radar while online and a big Online/Offline switch. **Online stays on when the app is closed** unless *Profile → Stay online when the app is closed* is switched off. |
| **Job offers** | Full-screen offer with a 25-second ring, its own tone, distance, ETA and fare, and slide-to-accept. Accepting uses a database transaction, so two collectors can never win the same job. |
| **Job flow** | Steps: *To pickup → Arrived → Loading → Payment*. The animated route line is the same one the client app uses. **The job cannot be closed until payment is settled.** If the customer says they paid cash, the collector must slide to confirm receiving it. A MoMo or wallet payment closes on its own once it clears. |
| **Recycling** | A feed of listings filtered by material and sorted by distance, with Accept → Collect. Collect captures a **photo of the items, the weight (kg) and the agreed amount** (rate × kg, editable) and how it was paid. Company owners manage **trucks and pickers**. |
| **Bin sales** | Stock grid with add, edit, delete, price, quantity and photo. Size presets run from a bag to 1,100 L. **Outlets** (pinned on a map, with landmark, GPS and hours) are where customers find you. Orders move through *New → Confirmed → On the way → Delivered & paid*, and stock is reduced automatically. |
| **Fleet manager** | "The yard" overview, vehicles waiting for a driver, a driver leaderboard and the latest jobs. **Team screen:** add a tricycle or truck, add its driver (a 6-letter code shared by WhatsApp or SMS), or switch on **"Borla, find a driver"** for a vehicle with no driver (this writes to `DriverRequests`). |
| **Earnings** | Every job is logged with amount, duration and **customer first name only**. There is a monthly overview for each type: vs last month, projection, 6-month bars, kg for recyclers, units for bin sellers, and a per-driver breakdown for fleet owners. |
| **Bookings** | Scheduled pickups and customer plans, with accept, directions and complete-with-payment. The old bug where the wrong client was notified is gone, because the server sends the push now. |
| **Profile & menu** | Photo, editable details, payout account (MTN, Telecel or AirtelTigo), settings, reviews, and join or leave a team. The menu changes with the account type and shows the engraved © mLabs line. |

## Setup steps

1. `flutter pub get`. The dependencies were trimmed: unused or paid packages were removed, and `audioplayers`, `http` and `package_info_plus` were added.
2. **Cloud Functions** live in `borla_app/clientnotifications/index.js`. Deploy them with `firebase deploy --only functions`. New functions:
   - `joinFleet` and `leaveFleet` (callable): link a driver or picker to an owner.
   - `onScheduledStatusChange`, `onRecycleStatusChange` and `onBinOrderStatusChange`: push the customer at each stage.
   - `onBinOrderCreated`: pings the seller.
   - Job offers now ring on the `borla_offer` channel with the Borla tone.
   - Scheduled broadcasts go only to collectors, not to sellers, recyclers or fleet owners.
3. **Database rules.** Merge `borla_app/database.rules.borla-additions.json`. It now:
   - allows the assigned collector to set `payment/status = 'paid'`;
   - adds `Fleets`, `FleetInvites`, `DriverRequests`, `WMS/$uid/earnings` and `WMS/$uid/payout`.

   If your existing `WMS/$uid` rule grants write to the owner, the deeper `fleet: false` line cannot take that back. Firebase rules only add permissions, so tighten the parent rule if you want `fleet` to be writable by the server only.
4. **iOS tones (optional).** Add `assets/sounds/offer.wav` to the Runner target as `borla_offer.wav`. Until then iOS uses the default sound.
5. **Android channels** are created in `MainActivity.kt`. If you are testing over an old install, uninstall it first, because Android caches channel sounds.

## Removed

- Old screens: 36 files that are now unused, including the signin/signup pages, the old homepage, newRequestScreen, CollectFareDialog, Requests, RecyclePage, BinSalesPage, WMSBINS, Profilepage, CustomDrawer and the old push service.
- `assets/firebase_service_account.json` (a private key that shipped inside the APK). **Rotate this key in Google Cloud.**
- The service-account code path in `assistantmethods.dart` and the paid Google Directions calls in `configMaps.dart`.

## Not yet verified

There was no Flutter SDK in the build environment. Every Dart file passed a syntax parse, and every import resolves, but the app has not been compiled or run. Expect a few small analyzer fixes on the first `flutter run`.
