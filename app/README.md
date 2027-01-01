# CoCo Pay app

Flutter, Android 8 and later. iPhone is not supported: it lets no app read SMS.

- `lib/link/`: linking the phone to a store with a one-time code (QR, or the dashboard's button).
- `lib/reader/message.dart`: finds the amount and the last 4 digits in any wallet or bank message.
- `lib/reader/background.dart`: reads the chosen senders' messages all the time and sends what it found.
- `lib/setup/`: permissions and the trusted senders.
- `android/.../CocoService.kt`, `SmsReceiver.kt`: the always-on service and the SMS queue.

The message itself never leaves the phone: only the amount, the last 4 digits, the sender's name and the time.

```
flutter analyze
flutter test
flutter build apk --release
```
