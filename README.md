# Qalb Chats

Flutter prototype for Android and iOS. The demo inbox, [encryption experiment](#encryption-experiment) and [AWS development stack](backend/README.md) are separate. See [the build plan](PLAN.md).

## Try the local demo

Run `flutter pub get`, then `flutter run` with a connected device that has a screen lock configured. Unlock with the phone's own prompt, open a sample conversation and send a local message. Tap the padlock to return to the lock screen.

Anyone who can authenticate on the phone can unlock this demo. Locking clears the draft and returns to the inbox after authentication. Sent messages remain in memory until the app process restarts. Use fictional text. The demo has no network delivery, account system or encrypted storage.

## Verify changes

Run `flutter analyze` and `flutter test`. The widget tests inject authentication outcomes. Use `flutter devices` to find device IDs for the following tests.

## Lock timing

Run five on-device checks in debug mode, then measure 50 cycles in profile mode.

```sh
flutter test integration_test/lock_test.dart --no-pub -d DEVICE_ID
flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/lock_test.dart -d DEVICE_ID
```

Both checks substitute successful authentication, focus the editor and set a test draft. Profile mode checks that the 95th percentile from simulated tap through the Flutter frame is under 100 ms. See `build/integration_response_data.json` for the result. Verify actual screen and keyboard dismissal separately with high-speed video on a physical device running `flutter run --release -d DEVICE_ID`.

On both platforms test cold start, biometric success, cancellation, missing credentials and an interruption during unlock. With a draft open, switch apps, check the recent-app preview, then immediately return. Check the first visible frame for old content. Verify the inbox stays locked, then authenticate and reopen the conversation. Only sent messages should remain.

Android 13 and later opt out of recent-app screenshots. Older Android versions use a secure window, which also restricts screenshots and casting. iOS covers the window while the scene is inactive. These native paths need verification on phones.

## Encryption experiment

Run `flutter test test/encryption_test.dart test/exchange_test.dart` for offline tests or `flutter test integration_test/encryption_test.dart -d DEVICE_ID` to run both endpoints on one phone.

For two separate development phones, start each command in its own terminal from the repository root. Keep both test apps in the foreground. Start the second build once the first app launches.

```sh
flutter run --debug --no-pub -d PHONE_A -t test_driver/phone.dart --vmservice-out-file=.dart_tool/sender.vm
flutter run --debug --no-pub -d PHONE_B -t test_driver/phone.dart --vmservice-out-file=.dart_tool/recipient.vm
```

Run `dart run test_driver/pair.dart` in a third terminal. Each phone generates its own temporary keys. The trusted development computer relays public pairing data, an encrypted test request and an encrypted reply. The recipient checks the first sender against the identity supplied by the computer. Keep the VM connection files private. Stop both test apps with `q` and restart them before repeating. Use `flutter run -t lib/main.dart` to restore the demo.

This test uses [libsignal_protocol_dart 0.8.2](https://pub.dev/packages/libsignal_protocol_dart/versions/0.8.2) as a development dependency. Review licensing and security before distribution. Restart loses keys and trust decisions. Independent identity verification, protected session storage, device revocation and recovery are still pending.
