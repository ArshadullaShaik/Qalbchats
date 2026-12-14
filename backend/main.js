const tls = process.env.QALB_TLS;
const http = require(tls ? 'node:https' : 'node:http');
const { readFileSync } = require('node:fs');
const { randomBytes, createHash, randomUUID } = require('node:crypto');
const { MongoClient } = require('mongodb');
const { WebSocketServer, WebSocket } = require('ws');
const { api, isUUID, readJSON } = require('./handlers');

const uri = process.env.MONGO_URI || 'mongodb://127.0.0.1:27017/?directConnection=true&replicaSet=qalb';
const client = new MongoClient(uri, { serverSelectionTimeoutMS: 5000, socketTimeoutMS: 5000 });
const db = client.db(process.env.MONGO_DB || 'qalb');
const sockets = new WebSocketServer({ noServer: true, maxPayload: 1024 });
const listeners = new Map(); // user ID -> set of connected devices

// Enforce uniqueness and expiry in MongoDB.
async function createIndexes() {
  await db.collection('users').createIndex({ name: 1 }, { unique: true, sparse: true });
  await db.collection('contacts').createIndex({ owner: 1, peer: 1 }, { unique: true });
  await db.collection('messages').createIndex({ owner: 1, peer: 1, id: 1 }, { unique: true });
  for (const name of ['sessions', 'messages']) {
    await db.collection(name).createIndex({ expires: 1 }, { expireAfterSeconds: 0 });
  }
}

function digest(token) {
  return createHash('sha256').update(token).digest();
}

// Local development command only. Store the hash, then print the token once.
async function issue(user) {
  if (!isUUID(user)) throw new Error('Expected a lowercase user UUID');
  const token = randomBytes(32).toString('base64url');
  await db.collection('users').updateOne(
    { _id: user }, { $setOnInsert: { created: new Date() } }, { upsert: true },
  );
  await db.collection('sessions').insertOne({
    _id: digest(token), user, expires: new Date(Date.now() + 15 * 60_000),
  });
  return token;
}

// Shared by HTTP and WebSocket requests. Allow a burst of 20, then refill 10 per second.
let credits = 20;
let last = performance.now();
function allowRequest() {
  const now = performance.now();
  credits = Math.min(20, credits + (now - last) / 100);
  last = now;
  if (credits < 1) return false;
  credits--;
  return true;
}

// Development only. A random device credential binds a username to its first phone.
async function device(req, res) {
  const data = await readJSON(req);
  const name = data?.name;
  if (typeof name !== 'string' || !/^[a-z0-9_.]{1,30}$/.test(name) ||
      name.startsWith('.') || name.endsWith('.') || name.includes('..') ||
      ![data.secret, data.key].every(s => typeof s === 'string' && /^[A-Za-z0-9+/]{43}=$/.test(s))) {
    return res.writeHead(400).end();
  }
  const user = await db.collection('users').findOneAndUpdate(
    { name, credential: digest(data.secret), key: data.key },
    { $setOnInsert: { _id: randomUUID(), created: new Date(), visible: false } },
    { upsert: true, returnDocument: 'after' },
  );
  const token = await issue(user._id);
  res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({
    id: user._id, token, visible: user.visible,
  }));
}

async function authenticate(req) {

  const auth = req.headers.authorization || '';
  if (!auth.startsWith('Bearer ')) return { status: 401 };
  const session = await db.collection('sessions').findOne({
    _id: digest(auth.slice(7)), expires: { $gt: new Date() },
  });
  return session || { status: 401 };
}

// Identity comes from the token, never from the request body.
async function serveHTTP(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  try {
    if (!allowRequest()) return res.writeHead(429).end();
    if (tls && req.method === 'POST' && req.url === '/device') return await device(req, res);
    const session = await authenticate(req);
    if (session.status) return res.writeHead(session.status).end();
    await api(db, req, res, session.user, notify);
  } catch (error) {
    res.writeHead(error.code === 11000 ? 409 : 503).end();
  }
}

// Node sends WebSocket upgrades to a separate callback.
async function events(req, socket, head) {
  const reject = status => socket.end('HTTP/1.1 ' + status + ' ' + http.STATUS_CODES[status] + '\r\nConnection: close\r\n\r\n');
  socket.on('error', () => socket.destroy());
  try {
    if (!allowRequest()) return reject(429);
    const { user, expires, status } = await authenticate(req);
    if (status) return reject(status);
    if (req.url !== '/events' || req.headers.origin) return reject(403);
    const devices = listeners.get(user) || new Set();
    if (devices.size >= 4) return reject(429);

    sockets.handleUpgrade(req, socket, head, ws => {
      devices.add(ws);
      listeners.set(user, devices);
      const timer = setTimeout(() => ws.terminate(), expires.getTime() - Date.now());
      ws.on('message', () => ws.terminate()); // Notifications flow out only.
      ws.on('error', () => ws.terminate());
      ws.on('close', () => {
        clearTimeout(timer);
        devices.delete(ws);
        if (!devices.size) listeners.delete(user);
      });
    });
  } catch {
    reject(503);
  }
}

// Send a hint. The recipient fetches the actual messages through GET /inbox.
function notify(user) {
  for (const ws of listeners.get(user) || []) {
    if (ws.readyState !== WebSocket.OPEN) continue;
    if (ws.bufferedAmount > 4096) ws.terminate();
    else ws.send('{"changed":true}');
  }
}

async function main() {
  await client.connect();
  await createIndexes();
  if (process.argv[2] === 'issue') {
    console.log(await issue(process.argv[3]));
    return client.close();
  }
  if (process.argv.length !== 2) throw new Error('Usage: node main.js [issue USER_UUID]');
  const config = { requestTimeout: 8000, maxHeaderSize: 8192 };
  if (tls) {
    config.cert = readFileSync(tls + '/cert.pem');
    config.key = readFileSync(tls + '/key.pem');
  }
  const server = http.createServer(config, serveHTTP);
  server.on('upgrade', events);
  const port = Number(process.env.PORT || 8080);
  const host = process.env.HOST || '127.0.0.1';
  server.listen(port, host, () => console.log(`Qalb server running at ${tls ? 'https' : 'http'}://${host}:${server.address().port}`));
}

main().catch(async error => {
  console.error('Startup failed:', error.name, 'Check MongoDB, MONGO_URI and the command arguments.');
  await client.close();
  process.exitCode = 1;
});
