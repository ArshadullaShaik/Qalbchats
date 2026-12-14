function isUUID(value) {
  return typeof value === 'string' && /^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(value);
}

// Check the envelope shape. Only the receiving device can verify the ciphertext.
function valid({ id, type, body }) {
  if (!isUUID(id) || ![2, 3, 4].includes(type)) return false;
  if (typeof body !== 'string' || body.length > 16384) return false;
  const bytes = Buffer.from(body, 'base64');
  const envelope = type === 4 ? bytes.length > 28 : bytes.length >= 64 && bytes[0] === 0x33;
  return envelope && bytes.toString('base64') === body;
}

async function readJSON(req) {
  let size = 0;
  const chunks = [];
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    size += chunk.length;
    if (size > 17000) {
      req.resume();
      return null;
    }
    chunks.push(chunk);
  }
  try {
    return JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    return null;
  }
}

// req is the incoming request. res is how we send the HTTP reply.
async function api(db, req, res, user, notify) {
  const url = new URL(req.url, 'http://localhost');
  const path = url.pathname;
  if (req.method === 'GET' && (path === '/contacts' || path === '/inbox')) {
    return list(db, res, user, url.searchParams, path === '/inbox');
  }
  if (req.method === 'POST' && path === '/discovery') {
    const data = await readJSON(req);
    if (typeof data?.visible !== 'boolean') return res.writeHead(400).end();
    await db.collection('users').updateOne({ _id: user }, { $set: { visible: data.visible } });
    return res.writeHead(204).end();
  }
  if (req.method === 'GET' && path === '/lookup') {
    const name = url.searchParams.get('name');
    if (!name) return res.writeHead(400).end();
    const target = await db.collection('users').findOne({ name, visible: true });
    if (!target || target._id === user || await db.collection('contacts').findOne({
      owner: user, peer: target._id, state: 'blocked',
    })) return res.writeHead(404).end();
    return res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ id: target._id }));
  }
  const actions = ['/decline', '/invite', '/accept', '/block', '/messages'];
  if (req.method !== 'POST' || !actions.includes(path)) return res.writeHead(404).end();

  const data = await readJSON(req);
  const allowed = path === '/messages' ? ['peer', 'id', 'type', 'body'] : ['peer'];
  if (url.search || !isUUID(data?.peer) || data.peer === user ||
      Object.keys(data).some(key => !allowed.includes(key)) ||
      (path === '/messages' && !valid(data))) {
    return res.writeHead(400).end();
  }

  // A transaction commits every write together or rolls them all back.
  try {
    await db.client.withSession(session =>
      session.withTransaction(() => change(db, session, path, user, data)),
    );
  } catch (error) {
    if (error instanceof Conflict) return res.writeHead(409).end();
    throw error;
  }
  notify(data.peer);
  res.writeHead(204).end();
}

class Conflict extends Error {}

async function change(db, session, path, user, data) {
  const contacts = db.collection('contacts');
  const peer = data.peer;
  const mine = { owner: user, peer };
  const theirs = { owner: peer, peer: user };

  if (path === '/invite') {
    const exists = await db.collection('users').findOne({
      _id: peer, $or: [{ visible: true }, { name: { $exists: false } }],
    }, { session });
    if (!exists) throw new Conflict();
    await contacts.insertMany([
      { ...mine, state: 'sent' },
      { ...theirs, state: 'received' },
    ], { session });
    return;
  }

  if (path === '/messages') {
    // Touch the contact so a simultaneous block conflicts with this write.
    const result = await contacts.updateOne(
      { ...mine, state: 'accepted' }, { $inc: { revision: 1 } }, { session },
    );
    if (!result.matchedCount) throw new Conflict();
    const now = Date.now();
    await db.collection('messages').insertOne({
      ...theirs, // The recipient owns the inbox entry.
      id: data.id, type: data.type, body: data.body,
      createdAt: now, expires: new Date(now + 7 * 86_400_000),
    }, { session });
    return;
  }

  // Both users have a contact row. Only the recipient can accept.
  for (const [contact, prior] of [[mine, 'received'], [theirs, 'sent']]) {
    if (path === '/decline') {
      const result = await contacts.deleteOne({ ...contact, state: prior }, { session });
      if (!result.deletedCount) throw new Conflict();
    } else if (path === '/accept') {
      const result = await contacts.updateOne(
        { ...contact, state: prior }, { $set: { state: 'accepted' } }, { session },
      );
      if (!result.matchedCount) throw new Conflict();
    } else if (path === '/block') {
      await contacts.updateOne(contact, { $set: { state: 'blocked' } }, { session, upsert: true });
    }
  }
}

async function list(db, res, user, query, inbox) {
  for (const [key, value] of query) {
    if (inbox && key === 'both' && value === '1' && query.getAll(key).length === 1) continue;
    const allowed = key === 'cursor' || (inbox && key === 'peer');
    if (!allowed || !isUUID(value) || query.getAll(key).length !== 1) {
      return res.writeHead(400).end();
    }
  }

  const filter = { owner: user };
  if (inbox) {
    const peer = query.get('peer');
    if (!peer || peer === user) return res.writeHead(400).end();
    const contact = await db.collection('contacts').findOne({ owner: user, peer, state: 'accepted' });
    if (!contact) return res.writeHead(403).end();
    if (query.get('both') === '1') {
      delete filter.owner;
      filter.$or = [{owner: user, peer}, {owner: peer, peer: user}];
      filter.type = 4;
    } else {
      filter.peer = peer;
    }
    filter.expires = { $gt: new Date() };
  }

  // Request one extra row to find out whether there is another page.
  const collection = db.collection(inbox ? 'messages' : 'contacts');
  const key = inbox ? 'id' : 'peer';
  const projection = inbox
    ? { _id: 0, id: 1, type: 1, body: 1, createdAt: 1 }
    : { _id: 0, peer: 1, state: 1 };
  if (inbox && query.has('both')) projection.peer = 1;
  if (query.has('cursor')) filter[key] = { $gt: query.get('cursor') };
  const items = await collection.find(filter, { projection }).sort({ [key]: 1 }).limit(51).toArray();
  const page = { items: items.slice(0, 50) };
  if (!inbox && page.items.length) {
    const users = await db.collection('users').find(
      { _id: { $in: page.items.map(item => item.peer) }, name: { $exists: true } },
      { projection: { name: 1, key: 1 } },
    ).toArray();
    for (const item of page.items) {
      const profile = users.find(u => u._id === item.peer);
      if (profile) {
        item.name = profile.name;
        if (item.state === 'accepted') item.key = profile.key;
      }
    }
  }
  if (items.length > 50) page.cursor = items[49][key];
  res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(page));
}

module.exports = { api, isUUID, readJSON };
