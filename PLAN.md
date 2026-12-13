# Qalb Chats

1. Build a local Flutter demo for Android and iOS. Start locked, authenticate through the phone, and lock from any conversation or on loss of focus. Use fictional contacts and keep demo messages in memory.
2. Test privacy on real devices. Check the app switcher, keyboard, notification previews, interrupted unlock and cold starts. Measure tap to covered screen in release builds with a target of under 100 ms at the 95th percentile.
3. Prototype end-to-end encryption on two phones using a maintained protocol implementation. Verify identity changes, offline delivery, lost devices and recovery. Reject plaintext fallback. Keep message bodies and keys out of logs and notifications.
4. Provision an isolated AWS development environment using CDK. Use Cognito for accounts, API Gateway and Lambda for contact permissions, DynamoDB for ciphertext and AppSync Events for delivery. Check authorization on both send and subscribe.
5. Start with mutual invitations. Add exact username lookup with discovery off by default, rate limits, blocking, muting and user-selected reports. Review age-appropriate defaults before enabling discovery.
6. Test reconnects, duplicate delivery, account deletion, crash recovery and device key revocation before a closed beta. Verify that server data cannot reveal message text.
