# Qalb Chats

Flutter prototype for Android and iOS. The default inbox is local. A [Wi-Fi test build](backend/README.md#two-phone-test) uses the Node.js and MongoDB relay. The [Signal experiment](#encryption-experiment) is separate. See [the build plan](PLAN.md).

## Try the local demo

Run `flutter pub get` and `flutter run` on a device with a screen lock configured. Create a local account with a unique username and a password of 6–128 characters. Spaces at the ends do not count toward the minimum. Choose a long, unique password. Save the recovery code separately. Resetting your password rotates this code. There is no email recovery or sync.

- **Sudoku** opens after login. Select a square and a number. Use Hint, Undo or Erase, or choose another difficulty. Progress saves for the signed-in account. Starting a new puzzle replaces that save.
- **Sudoku chat shortcut** is optional at first sign-in. Choose four digits from 1–9 or skip. With no square selected, tap those digits on the keypad with less than ten seconds between taps. Dots show how many taps registered. After a mismatch or timeout, enter all four digits again. Tap the selected square again to deselect it. The shortcut requests the same device authentication as Chats and never edits a puzzle. Change or disable it in Account. Choose a sequence different from your device PIN.
- **Chats** requires device authentication. Anyone who can complete the system prompt can access the signed-in account’s chats. Switching tabs or losing focus locks Chats and discards drafts. Sample conversations such as Mira reset when leaving the tab.
- **Account** lets you opt in to invitations or sign out. To test two accounts on one phone, enable invitations on one account, sign out, and create another. Unlock Chats, tap the add-person icon, then invite the first username. Switch accounts and accept in Contacts. Messages between accepted accounts persist on this device. Blocking closes the chat in both directions.

Use fictional data. The local prototype stores account verifiers, puzzle progress, contacts and local message history using platform secure storage. It has no cross-device delivery. The separate protocol tests do not provide end-to-end encryption for this inbox.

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
