# Qalb local relay

Node.js and MongoDB with transactions. The default Flutter build uses device storage. The Wi-Fi build supports two phones.

## Run locally

From this directory, point the server at a local MongoDB replica set. For a disposable native setup, run the following in one terminal with MongoDB installed.

```sh
mongod --dbpath "$(mktemp -d)" --bind_ip 127.0.0.1 --port 27843 --replSet qalb
```

In a second terminal initialize only the fresh replica, install dependencies, run the tests and start the server.

```sh
export MONGO_URI='mongodb://127.0.0.1:27843/?directConnection=true&replicaSet=qalb'
mongosh --quiet 'mongodb://127.0.0.1:27843/?directConnection=true' --eval 'rs.initiate({_id:"qalb",members:[{_id:0,host:"localhost:27843"}]})'
npm ci
TEST_MONGO_URI="$MONGO_URI" npm test
npm start
```

Without `TEST_MONGO_URI`, the database and WebSocket test skips. It creates and drops only its own randomly named test database. The server defaults to database `qalb` on port 27017 and listens on `127.0.0.1:8080` unless configured otherwise.

## Two-phone test

The current Mac has an ignored `.wifi/` directory containing its development certificate, private key, build settings and local replica data. Keep the private key on the Mac. Use only fictional accounts and messages. This test database is separate from Docker.

To restart after shutdown, run each command in its own terminal from the project root. The first two processes must stay running. Skip commands for services already running.

```sh
mongod --dbpath backend/.wifi/db --logpath backend/.wifi/mongo.log --bind_ip 127.0.0.1 --port 27843 --replSet qalb
```

```sh
MONGO_URI='mongodb://127.0.0.1:27843/?directConnection=true&replicaSet=qalb' QALB_TLS=backend/.wifi HOST=192.168.31.50 PORT=8443 MONGO_DB=qalb_wifi node backend/main.js
```

```sh
flutter test --dart-define-from-file=backend/.wifi/build.json test/wifi_test.dart
flutter build apk --debug --dart-define-from-file=backend/.wifi/build.json
```

The configuration uses QALB_HOST (host and port) and QALB_CERT (Base64 of the public PEM file). Rebuild both phones if the address or certificate changes. The current certificate expires January 13, 2027.

1. On each phone, sign in with a different username. Turn on **Account → Wi-Fi test**, then **Allow invitations**.
2. Unlock Chats and tap the add-person icon. Search the other username and tap **Invite**.
3. On the recipient phone, open Contacts and tap **Accept**, then **Message**. Refresh contacts if needed.

Reconnect Wi-Fi test after each login. Switching it off hides the name from lookup. Signing out alone leaves discovery preferences in place. The first device to register a name holds its credential. Reinstalling after clearing data can lose access.

The TLS-only `POST /device` endpoint enrolls or authenticates a test device. `POST /discovery` sets visibility. `GET /lookup?name=...` requires an exact visible name. The Wi-Fi client uses type 4 envelopes with X25519, HKDF and AES-GCM, and fetches both directions with `both=1`. This prototype trusts the relay for public keys and lacks independent verification and forward secrecy.

## Test identities

In another terminal set the same `MONGO_URI`. Issue one 15-minute token per fictional user. The command creates the account if needed. Anyone with database access can issue credentials, so keep this development database private.

```sh
export MONGO_URI='mongodb://127.0.0.1:27843/?directConnection=true&replicaSet=qalb'
alice=$(node main.js issue 11111111-1111-4111-8111-111111111111)
bob=$(node main.js issue 22222222-2222-4222-8222-222222222222)
curl -fsS -H "Authorization: Bearer $alice" http://127.0.0.1:8080/contacts
```

## API

Every request uses an `Authorization: Bearer TOKEN` header. Use lowercase UUIDs and JSON request bodies.

| Request | Input | Result |
| --- | --- | --- |
| GET /contacts | Optional cursor | Contact states |
| POST /invite | peer | Creates a pending invitation to a provisioned user |
| POST /accept | peer | Only the recipient can accept |
| POST /block | peer | Denies messaging and inbox reads in both directions |
| POST /messages | peer, id, type, body | Stores one envelope after mutual acceptance |
| GET /inbox | peer, optional cursor | Incoming envelopes from that peer |
| GET /events | Native WebSocket upgrade | Current user's change hints until token expiry |

Pages contain up to 50 items. Follow the returned cursor. IDs sort lexically, so refresh from the first page and deduplicate by ID after reconnecting. A successful write returns 204. Retry with the same message ID to prevent duplicate storage. A 409 can also indicate an invalid contact state.

The WebSocket sends only `{"changed":true}`. Refresh contacts and inbox after subscribing and on hints. Hints can coalesce. A single server process supports up to four sockets per user and limits HTTP requests globally to 10 per second with a burst of 20.

For the separate Signal experiment, the relay checks the envelope format (type 2 or 3, canonical Base64, 64 bytes or more, initial byte 0x33). Only the receiving client can verify the ciphertext. Reads exclude messages after seven days. MongoDB removes expired records asynchronously. Production sign-in, verified device pairing and Signal integration are pending.
