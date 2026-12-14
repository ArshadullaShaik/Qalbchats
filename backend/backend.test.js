const test = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { spawn, execFileSync } = require('node:child_process');
const { once } = require('node:events');
const { MongoClient } = require('mongodb');
const { WebSocket } = require('ws');

const alice = randomUUID(), bob = randomUUID(), eve = randomUUID();
const mongo = process.env.TEST_MONGO_URI;

test('HTTP, MongoDB and WebSocket relay', { skip: !mongo && 'Set TEST_MONGO_URI to a local replica set' }, async () => {
  const dbName = 'qalb_test_' + randomUUID().replaceAll('-', '');
  const port = 28080;
  const env = { ...process.env, MONGO_URI: mongo, MONGO_DB: dbName, PORT: String(port) };
  const token = user => execFileSync(process.execPath, ['main.js', 'issue', user], { env, encoding: 'utf8' }).trim();
  const a = token(alice), b = token(bob), e = token(eve);
  const client = new MongoClient(mongo);
  const child = spawn(process.execPath, ['main.js'], { env, stdio: ['ignore', 'pipe', 'pipe'] });
  const url = `http://127.0.0.1:${port}`;
  let socket;
  try {
    await Promise.race([once(child.stdout, 'data'), once(child, 'exit').then(() => { throw Error('server exited'); })]);
    const call = async (token, path, status, data) => {
      const response = await fetch(url + path, {
        method: data ? 'POST' : 'GET',
        headers: { Authorization: `Bearer ${token}` },
        body: data && JSON.stringify(data),
      });
      assert.equal(response.status, status, path);
      return status === 200 ? response.json() : undefined;
    };
    await call('wrong', '/contacts', 401);
    socket = new WebSocket(`ws://127.0.0.1:${port}/events`, { headers: { Authorization: `Bearer ${b}` } });
    await once(socket, 'open');
    const hint = once(socket, 'message');
    await call(a, '/invite', 204, { peer: bob });
    assert.deepEqual(JSON.parse((await hint)[0]), { changed: true });
    assert.deepEqual(await call(b, '/contacts', 200), { items: [{ peer: alice, state: 'received' }] });
    await call(a, '/accept', 409, { peer: bob });
    await call(b, '/accept', 204, { peer: alice });
    const message = { peer: bob, id: randomUUID(), type: 2, body: Buffer.alloc(80, 51).toString('base64') };
    await call(a, '/messages', 400, { ...message, body: 'plain text' });
    await call(a, '/messages', 400, { ...message, sender: eve });
    await call(a, '/messages', 204, message);
    await call(a, '/messages', 409, message);
    assert.equal((await call(b, `/inbox?peer=${alice}`, 200)).items[0].body, message.body);
    await call(e, `/inbox?peer=${alice}`, 403);
    await call(b, '/block', 204, { peer: alice });
    await call(a, '/messages', 409, { ...message, id: randomUUID() });
    await call(b, `/inbox?peer=${alice}`, 403);
  } finally {
    socket?.terminate();
    child.kill();
    await once(child, 'exit').catch(() => {});
    await client.connect();
    await client.db(dbName).dropDatabase();
    await client.close();
  }
});
