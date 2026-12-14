# Qalb local relay

Node.js and MongoDB with transactions. The Flutter inbox still uses device storage.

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

For a private Wi-Fi test, run `HOST=192.168.31.50 npm start` with your Mac's current Wi-Fi address. Use that address in client requests. Keep MongoDB on localhost and use fictional data while HTTP is unencrypted.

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

Use fictional data on loopback only. The relay checks the experiment's envelope format (type 2 or 3, canonical Base64, 64 bytes or more, initial byte 0x33). Only the receiving client can verify the ciphertext. Reads exclude messages after seven days. MongoDB removes expired records asynchronously. Device pairing, end-to-end encryption in the app, public sign-in and TLS are still pending.
