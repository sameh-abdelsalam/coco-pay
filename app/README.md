# CoCo Pay app

Flutter, Android 8 and later. It started as the app of CoCo Orders and is being changed to work with
any CoCo Pay server (see `../PLAN.md`).

- `lib/reader/message.dart`: reads the amount and the last 4 digits from any wallet or bank message.
  For now it only tells the running reader which messages to drop in silence (balances, codes, offers,
  money out); reading the receipts with it comes in stage 3.
- Until stage 3 the app still signs in to CoCo Orders, and reads with marked templates, chosen SIMs
  and notifications.
- iPhone is not supported: it lets no app read SMS.

```
flutter analyze
flutter test
flutter build apk --release
```
