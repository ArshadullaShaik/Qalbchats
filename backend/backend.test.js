const test = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { registerHooks } = require('node:module');
const { App } = require('aws-cdk-lib');
const { Template } = require('aws-cdk-lib/assertions');
const { createStack } = require('./stack');
const { handle } = require('./handler');

const alice = randomUUID(), bob = randomUUID(), eve = randomUUID();
const message = { peer: bob, id: randomUUID(), type: 2, body: Buffer.alloc(80, 0x33).toString('base64') };

function request(sub, routeKey, input) {
  return {
    routeKey,
    requestContext: { authorizer: { jwt: { claims: { sub, token_use: 'access' } } } },
    ...(routeKey.startsWith('GET') ? { queryStringParameters: input } : { body: JSON.stringify(input) }),
  };
}

// Exercise the actual SDK commands against just the two conditions used in this table.
function fixture() {
  const rows = new Map();
  const hints = [];
  const key = row => row.pk + '/' + row.sk;
  const db = {
    async send({ input }) {
      if (input.Key) return { Item: rows.get(key(input.Key)) };
      if (input.KeyConditionExpression) {
        const all = [...rows.values()].filter(row => row.pk === input.ExpressionAttributeValues[':pk']);
        return { Items: all };
      }
      for (const operation of input.TransactItems) {
        const item = operation.Put ?? operation.ConditionCheck;
        const current = rows.get(key(item.Key ?? item.Item));
        if (!item.ConditionExpression) continue;
        const allowed = item.ConditionExpression === 'attribute_not_exists(pk)' ? !current :
          item.ConditionExpression === '#state = :state' && current?.state === item.ExpressionAttributeValues[':state'];
        if (!allowed) throw Object.assign(new Error(), {
          name: 'TransactionCanceledException', CancellationReasons: [{ Code: 'ConditionalCheckFailed' }],
        });
      }
      for (const { Put } of input.TransactItems) if (Put) rows.set(key(Put.Item), Put.Item);
    },
  };
  const call = (sub, route, data) => handle(request(sub, route, data), db, peer => hints.push(peer));
  return { call, rows, hints };
}

test('only the recipient may accept, read and receive notifications', async () => {
  const { call, hints } = fixture();
  assert.equal((await call(alice, 'POST /messages', message)).statusCode, 409);
  assert.equal((await call(alice, 'POST /invite', { peer: bob })).statusCode, 204);
  assert.deepEqual(JSON.parse((await call(bob, 'GET /contacts')).body).items, [{ peer: alice, state: 'received' }]);
  assert.equal((await call(alice, 'POST /accept', { peer: bob })).statusCode, 409);
  assert.equal((await call(eve, 'POST /accept', { peer: alice })).statusCode, 409);
  assert.equal((await call(alice, 'POST /messages', message)).statusCode, 409);
  assert.equal((await call(bob, 'POST /accept', { peer: alice })).statusCode, 204);
  assert.equal((await call(alice, 'POST /messages', message)).statusCode, 204);
  assert.equal((await call(alice, 'POST /messages', message)).statusCode, 409);
  assert.equal((await call(eve, 'GET /inbox', { peer: alice })).statusCode, 403);
  assert.deepEqual(JSON.parse((await call(alice, 'GET /inbox', { peer: bob })).body).items, []);
  const { items } = JSON.parse((await call(bob, 'GET /inbox', { peer: alice })).body);
  assert.equal(items.length, 1);
  assert.equal(items[0].body, message.body);
  assert.deepEqual(hints, [bob, alice, bob]);
});

test('blocking ends both directions and a new invitation cannot override it', async () => {
  const { call, hints } = fixture();
  await call(alice, 'POST /invite', { peer: bob });
  await call(bob, 'POST /accept', { peer: alice });
  assert.equal((await call(bob, 'POST /block', { peer: alice })).statusCode, 204);
  for (const [sub, peer] of [[alice, bob], [bob, alice]]) {
    assert.equal((await call(sub, 'POST /invite', { peer })).statusCode, 409);
    assert.equal((await call(sub, 'POST /accept', { peer })).statusCode, 409);
    assert.equal((await call(sub, 'POST /messages', { ...message, peer })).statusCode, 409);
    assert.equal((await call(sub, 'GET /inbox', { peer })).statusCode, 403);
  }
  assert.deepEqual(hints, [bob, alice]);
});

test('missing identity, overrides, malformed packets and plaintext fail before storage', async () => {
  const { call, rows, hints } = fixture();
  assert.equal((await handle({})).statusCode, 401);
  const idToken = request(alice, 'GET /contacts');
  idToken.requestContext.authorizer.jwt.claims.token_use = 'id';
  assert.equal((await handle(idToken)).statusCode, 401);
  assert.equal((await call(alice, 'GET /inbox', { peer: bob, owner: eve })).statusCode, 400);
  for (const bad of [
    { sender: eve }, { peer: alice }, { peer: [bob] }, { type: 1 }, { body: 'plain text' },
    { body: Buffer.from('plaintext'.repeat(20)).toString('base64') },
    { body: 'A'.repeat(16385) }, { body: message.body + '!' }, { plaintext: 'draft' }, { id: null },
  ]) assert.equal((await call(alice, 'POST /messages', { ...message, ...bad })).statusCode, 400);
  assert.equal(rows.size, 0);
  assert.deepEqual(hints, []);
});

test('inbox cursor is scoped to the caller and expired ciphertext is excluded', async () => {
  const cursor = randomUUID(), sk = randomUUID();
  const inputs = [];
  const db = { async send({ input }) {
    inputs.push(input);
    if (input.Key) return { Item: { state: 'accepted' } };
    return { Items: [{ expiresAt: 1 }], LastEvaluatedKey: { sk } };
  } };
  const response = await handle(request(alice, 'GET /inbox', { peer: bob, cursor }), db);
  assert.deepEqual(JSON.parse(response.body), { items: [], cursor: sk });
  assert.deepEqual(inputs[1].ExclusiveStartKey, { pk: `inbox#${alice}#${bob}`, sk: cursor });
  assert.equal(inputs[1].Limit, 50);
});

test('event subscriptions reject wildcard, other users and missing identities', async () => {
  const hooks = registerHooks({
    resolve(specifier, context, next) {
      if (specifier !== '@aws-appsync/utils') return next(specifier, context);
      return { shortCircuit: true, url: 'data:text/javascript,export const util = { unauthorized() { throw Error("denied") } };' };
    },
  });
  try {
    const { onSubscribe } = await import('./subscribe.mjs');
    const subscribe = (sub, path) => onSubscribe({ identity: { sub }, info: { channel: { path } } });
    subscribe(alice, `/inbox/${alice}`);
    for (const path of [`/inbox/${bob}`, '/inbox/*', `/inbox/${alice}/more`]) {
      assert.throws(() => subscribe(alice, path), /denied/);
    }
    assert.throws(() => subscribe(undefined, '/inbox/undefined'), /denied/);
  } finally {
    hooks.deregister();
  }
});

test('synthesized stack requires Cognito on every route and reserves publishing for IAM', () => {
  const template = Template.fromStack(createStack(new App()));
  const routes = Object.values(template.findResources('AWS::ApiGatewayV2::Route'));
  assert.equal(routes.length, 6);
  for (const { Properties } of routes) {
    assert.equal(Properties.AuthorizationType, 'JWT');
    assert.deepEqual(Properties.AuthorizationScopes, ['aws.cognito.signin.user.admin']);
  }
  template.hasResourceProperties('AWS::Cognito::UserPool', { AdminCreateUserConfig: { AllowAdminCreateUserOnly: true } });
  template.resourceCountIs('AWS::AppSync::ApiKey', 0);
  template.hasResourceProperties('AWS::AppSync::Api', {
    EventConfig: {
      DefaultPublishAuthModes: [{ AuthType: 'AWS_IAM' }],
      DefaultSubscribeAuthModes: [{ AuthType: 'AMAZON_COGNITO_USER_POOLS' }],
    },
  });
});
