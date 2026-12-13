const { DynamoDBClient } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient, GetCommand, QueryCommand, TransactWriteCommand } = require('@aws-sdk/lib-dynamodb');
const { SignatureV4 } = require('@smithy/signature-v4');
const { Sha256 } = require('@aws-crypto/sha256-js');

const database = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const TableName = process.env.TABLE;
const signer = new SignatureV4({
  service: 'appsync', region: process.env.AWS_REGION,
  credentials: database.config.credentials, sha256: Sha256,
});

async function notify(recipient) {
  const host = process.env.EVENTS_HOST;
  const body = JSON.stringify({ channel: `/inbox/${recipient}`, events: ['{"changed":true}'] });
  const { headers } = await signer.sign({
    method: 'POST', protocol: 'https:', hostname: host, path: '/event',
    headers: { host, 'content-type': 'application/json' }, body,
  });
  const response = await fetch(`https://${host}/event`, {
    method: 'POST', headers, body, signal: AbortSignal.timeout(1500), redirect: 'error',
  });
  if (!response.ok || (await response.json()).failed?.length) throw new Error('Notification failed');
}

function uuid(value) {
  return typeof value === 'string' && /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(value);
}

function packet({ id, type, body }) {
  if (!uuid(id) || ![2, 3].includes(type) || typeof body !== 'string' || body.length > 16384) return false;
  const bytes = Buffer.from(body, 'base64');
  // The receiver must authenticate the packet. The relay only recognizes its envelope.
  return bytes.length >= 64 && bytes[0] === 0x33 && bytes.toString('base64') === body;
}

const contact = (owner, peer) => ({ pk: `contacts#${owner}`, sk: peer });
const mailbox = (owner, sender) => `inbox#${owner}#${sender}`;
const absent = { ConditionExpression: 'attribute_not_exists(pk)' };
const hasState = state => ({
  ConditionExpression: '#state = :state',
  ExpressionAttributeNames: { '#state': 'state' },
  ExpressionAttributeValues: { ':state': state },
});

function changes(route, self, data) {
  const { peer, id, type, body } = data;
  const mine = contact(self, peer);
  const theirs = contact(peer, self);
  const put = (Item, condition) => ({ Put: { TableName, Item, ...condition } });
  switch (route) {
    case 'POST /invite':
      return [put({ ...mine, state: 'sent' }, absent), put({ ...theirs, state: 'received' }, absent)];
    case 'POST /accept':
      return [put({ ...mine, state: 'accepted' }, hasState('received')),
              put({ ...theirs, state: 'accepted' }, hasState('sent'))];
    case 'POST /block':
      return [put({ ...mine, state: 'blocked' }), put({ ...theirs, state: 'blocked' })];
    case 'POST /messages': {
      if (!packet(data)) return;
      const createdAt = Date.now();
      return [
        ...[mine, theirs].map(Key => ({ ConditionCheck: { TableName, Key, ...hasState('accepted') } })),
        put({ pk: mailbox(peer, self), sk: id, type, body, createdAt,
              expiresAt: Math.floor(createdAt / 1000) + 7 * 86400 }, absent),
      ];
    }
  }
}

function reply(statusCode, data) {
  return {
    statusCode, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
    body: data ? JSON.stringify(data) : '',
  };
}

async function handle(event, db, publish) {
  const claims = event.requestContext?.authorizer?.jwt?.claims;
  if (claims?.token_use !== 'access' || !uuid(claims.sub)) return reply(401);
  const self = claims.sub;
  const route = event.routeKey;
  try {
    if (route === 'GET /contacts' || route === 'GET /inbox') {
      const inbox = route === 'GET /inbox';
      const query = event.queryStringParameters ?? {};
      const { peer, cursor } = query;
      if (Object.keys(query).some(k => k !== 'cursor' && !(inbox && k === 'peer')) ||
          (cursor !== undefined && !uuid(cursor)) || (inbox && (!uuid(peer) || peer === self))) return reply(400);
      if (inbox) {
        const record = await db.send(new GetCommand({ TableName, Key: contact(self, peer), ConsistentRead: true }));
        if (record.Item?.state !== 'accepted') return reply(403);
      }
      const pk = inbox ? mailbox(self, peer) : `contacts#${self}`;
      const page = await db.send(new QueryCommand({
        TableName, KeyConditionExpression: 'pk = :pk', ExpressionAttributeValues: { ':pk': pk },
        ConsistentRead: true, Limit: 50, ExclusiveStartKey: cursor ? { pk, sk: cursor } : undefined,
      }));
      const items = inbox
        ? page.Items.filter(row => row.expiresAt * 1000 > Date.now())
            .map(({ sk, type, body, createdAt }) => ({ id: sk, type, body, createdAt }))
        : page.Items.map(({ sk, state }) => ({ peer: sk, state }));
      return reply(200, { items, cursor: page.LastEvaluatedKey?.sk });
    }

    if (event.isBase64Encoded || typeof event.body !== 'string' || event.body.length > 17000) return reply(400);
    let data;
    try { data = JSON.parse(event.body); } catch { return reply(400); }
    if (!uuid(data?.peer) || data.peer === self) return reply(400);
    const fields = route === 'POST /messages' ? ['peer', 'id', 'type', 'body'] : ['peer'];
    if (Object.keys(data).some(k => !fields.includes(k))) return reply(400);
    const TransactItems = changes(route, self, data);
    if (!TransactItems) return reply(400);
    await db.send(new TransactWriteCommand({ TransactItems }));
    if (route !== 'POST /block') {
      // The write is durable. Clients also refresh on reconnect if a hint is missed.
      try { await publish(data.peer); } catch { console.warn('Inbox hint unavailable'); }
    }
    return reply(204);
  } catch (error) {
    if (error.name === 'TransactionCanceledException' &&
        error.CancellationReasons?.some(reason => reason.Code === 'ConditionalCheckFailed')) {
      return reply(409);
    }
    return reply(503);
  }
}

exports.handler = event => handle(event, database, notify);
exports.handle = handle;
