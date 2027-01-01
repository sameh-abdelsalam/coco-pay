# CoCo Pay app

Flutter, Android 8 and later. iPhone is not supported: it lets no app read SMS.

- `lib/link/`: linking the phone to a store with a one-time code (QR, or the dashboard's button).
- `lib/reader/message.dart`: finds the amount, the transaction number and the sender's mobile in any wallet or bank message.
- `lib/reader/background.dart`: reads the chosen senders' messages all the time and sends what it found.
- `lib/setup/`: consent, permissions and the trusted senders.
- `lib/demo.dart`: the trial without a store; nothing leaves the phone.
- `lib/language.dart`: every text in Arabic and English, by the phone's language.
- `android/.../CocoService.kt`, `SmsReceiver.kt`: the always-on service and the SMS queue.

The message itself never leaves the phone: only the amount, the last 4 digits of the transaction number and of the sender's mobile, the sender's name and the time.

- `test/phone.mjs`, `test/walk.mjs`: the installed app on an Android emulator with real SMS (`.github/workflows/app.yml`).
- `store/`: the Google Play listing, pictures and `sign.sh`.

```
flutter analyze
flutter test
flutter build apk --release
```
