const http = require('node:http');
const { randomBytes, createHash } = require('node:crypto');
const { MongoClient } = require('mongodb');
const { WebSocketServer, WebSocket } = require('ws');
const { api, isUUID } = require('./handlers');

const uri = process.env.MONGO_URI || 'mongodb://127.0.0.1:27017/?directConnection=true&replicaSet=qalb';
const client = new MongoClient(uri, { serverSelectionTimeoutMS: 5000, socketTimeoutMS: 5000 });
const db = client.db(process.env.MONGO_DB || 'qalb');
const sockets = new WebSocketServer({ noServer: true, maxPayload: 1024 });
const listeners = new Map(); // user ID -> set of connected devices

// Enforce uniqueness and expiry in MongoDB.
async function createIndexes() {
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
  console.log(token);
}

// Shared by HTTP and WebSocket requests. Allow a burst of 20, then refill 10 per second.
let credits = 20;
let last = performance.now();
async function authenticate(req) {
  const now = performance.now();
  credits = Math.min(20, credits + (now - last) / 100);
  last = now;
  if (credits < 1) return { status: 429 };
  credits--;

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
    await issue(process.argv[3]);
    return client.close();
  }
  if (process.argv.length !== 2) throw new Error('Usage: node main.js [issue USER_UUID]');
  const server = http.createServer({ requestTimeout: 8000, maxHeaderSize: 8192 }, serveHTTP);
  server.on('upgrade', events);
  const port = Number(process.env.PORT || 8080);
  server.listen(port, '127.0.0.1', () => console.log(`Qalb Node demo at http://127.0.0.1:${port}`));
}

main().catch(async error => {
  console.error('Startup failed:', error.name, 'Check MongoDB, MONGO_URI and the command arguments.');
  await client.close();
  process.exitCode = 1;
});
