# Qalb development backend

From this directory, use Node 24 or newer and run `npm ci`, `npm test` and `npm run synth`. Synthesis produces a local CloudFormation template under `cdk.out/`. It creates no AWS resources. Tests use a stand-in for DynamoDB and inspect the generated template.

The CDK stack defines a Cognito pool for administrator-created test accounts, an HTTP API, a Lambda handler, DynamoDB storage and AppSync Events. The client must supply an access token. Identity comes from its verified subject. Peer identifiers and message IDs are UUIDs.

| Request | Input | Result |
| --- | --- | --- |
| GET /contacts | Optional cursor | Contact states |
| POST /invite | peer | Creates a pending invitation |
| POST /accept | peer | Only the invited account can accept |
| POST /block | peer | Closes messaging and inbox access in both directions |
| POST /messages | peer, id, type, body | Checks mutual acceptance and stores the encrypted envelope once |
| GET /inbox | peer, optional cursor | Returns up to 50 messages from that contact |

Use a fresh message ID for each packet. The body is canonical Base64 and type is 2 or 3. The server checks the envelope shape. The receiving client must authenticate and decrypt each packet. Expired packets are excluded after seven days. Pagination uses IDs, so refresh from the beginning and deduplicate by ID after reconnecting.

The handler publishes a change hint without message content. Clients can subscribe only to their own `/inbox/USER_ID` channel. Refresh contacts and inbox on reconnect even if no hint arrives.

This is an undeployed development stack. Live AWS authorization, device pairing, account deletion and abuse controls need testing before wider use. No public discovery or self-registration is enabled. The Flutter demo has no connection to this stack.
