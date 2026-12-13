# Qalb Chats

## Lock timing

With a physical device connected, run `flutter test integration_test/lock_test.dart --release -d DEVICE_ID`. The test substitutes successful authentication and checks 50 lock cycles with a focused draft. It measures a simulated tap through completion of the Flutter frame. Confirm actual display timing separately with high-speed video, including keyboard dismissal. The target is under 100 ms at the 95th percentile.

Check the app switcher while a conversation is open. Android 13 and later opt out of recent-app screenshots. Older Android versions use a secure window, which also restricts screenshots and casting. iOS covers the window while the scene is inactive. These native paths need verification on phones.

A Flutter messaging prototype for Android and iOS. See [the build plan](PLAN.md).

## Try the local demo

Run `flutter pub get`, then `flutter run` with a connected device that has a screen lock configured. Unlock with the phone's own prompt, open a sample conversation and send a local message. Tap the padlock to return to the lock screen.

Anyone who can authenticate on the phone can unlock this demo. The lock clears the draft and returns to the inbox after authentication. Sent messages remain in memory until the app process restarts. Use fictional text. There is no network delivery, account system or encrypted storage yet.

## Verify changes

Run `flutter analyze` and `flutter test`. The widget tests inject authentication outcomes. On both platforms separately, test biometric success, cancellation, missing device credentials and interruption while unlocking. With the keyboard visible, switch apps and inspect the recent-app preview before returning. Verify the inbox stays locked after returning. Record any exposed frame as a privacy issue.
# Qalbchats
