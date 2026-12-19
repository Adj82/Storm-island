import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, getDoc, deleteDoc, collection, query, where, getDocs, limit, Timestamp } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-stormbound',
  firestore: { rules: readFileSync('firestore.rules', 'utf8'), host: '127.0.0.1', port: 8080 },
});
const fixtures = JSON.parse(readFileSync('fixtures.json', 'utf8'));

function shift(m, by) {
  if (!m) return m;
  const r = structuredClone(m);
  for (const k of ['createdAt', 'deadline', 'updatedAt', 'startedAt']) if (r[k]) r[k] += by;
  if (r.at) r.at = r.at.map((t) => t + by);
  r.seen = Object.fromEntries(Object.entries(r.seen).map(([u, t]) => [u, t + by]));
  // the app adds this Timestamp when it makes the room (firestore_store.dart, roomKeptFor)
  r.expireAt = Timestamp.fromMillis(r.createdAt + 400 * 86400e3);
  return r;
}
async function seed(code, data) {
  await env.withSecurityRulesDisabled(async (c) => {
    const ref = doc(c.firestore(), 'rooms', code);
    await deleteDoc(ref);
    if (data) await setDoc(ref, data);
  });
}
const as = (uid, provider = 'google.com') =>
  env.authenticatedContext(uid, { firebase: { sign_in_provider: provider } }).firestore();
let pass = 0, failures = [];
async function check(name, fn, expectOk) {
  try { await (expectOk ? assertSucceeds(fn()) : assertFails(fn())); pass++; }
  catch (e) { failures.push(`${name}: ${e.message.split('\n')[0]}`); }
}

// 1. Every write the app makes is allowed.
for (const [i, f] of fixtures.entries()) {
  const by = Date.now() - f.now;
  await seed(f.code, shift(f.before, by));
  await check(`#${i} ${f.label} by ${f.uid}`, () => setDoc(doc(as(f.uid), 'rooms', f.code), shift(f.after, by)), true);
}

// 2. Cheating is refused.
const pick = (label, n = 0) => fixtures.filter((f) => f.label === label)[n];
async function denied(name, f, uid, mutate, before = f.before, provider) {
  const by = Date.now() - f.now;
  await seed(f.code, shift(before, by));
  const after = shift(f.after, by);
  mutate(after, by);
  await check(name, () => setDoc(doc(as(uid, provider), 'rooms', f.code), after), false);
}
const own = pick('own move', 5);
const ownSeat = own.after.movers.at(-1);
const other = own.after.seatUids.find((u, i) => u && i !== ownSeat);
await denied('move for another seat before time is up', own, other, () => {});
await denied('stranger moves', own, 'mallory', () => {});
await denied('rewriting an earlier move', own, own.uid, (a) => { a.actions[0] = a.actions[1]; });
await denied('two moves at once', own, own.uid, (a) => { a.actions.push(a.actions.at(-1)); a.movers.push(ownSeat); });
await denied('changing the seed mid-match', own, own.uid, (a) => { a.seed += 1; });
await denied('setting someone else as seen', own, own.uid, (a, by) => { a.seen[other] = Date.now(); });
await denied('a move dated far in the future', own, own.uid, (a) => { a.at[a.at.length - 1] = Date.now() + 3600e3; });
await denied('a move sent for someone else marked as their own', own, other, (a) => { a.proxy[a.proxy.length - 1] = 0; });
await denied('an own move marked as sent by someone else', own, own.uid, (a) => { a.proxy[a.proxy.length - 1] = 2; });
await denied('moving the room\'s deletion date', own, own.uid, (a) => { a.expireAt = Timestamp.fromMillis(a.createdAt + 4000 * 86400e3); });
await denied('a very long move', own, own.uid, (a) => { a.actions[a.actions.length - 1] = 'x'.repeat(201); });
const chat = pick('quick chat', 1);
await denied('saying something for someone else', chat, chat.uid, (a) => { a.say.ben = 'nice@1'; });
await denied('a long message', chat, chat.uid, (a) => { a.say[chat.uid] = 'x'.repeat(200); });
await denied('chat sneaks in a move', chat, chat.uid, (a) => { a.actions.push(a.actions.at(-1)); a.movers.push(0); });
const bot = pick('host adds bot');
await denied('non-host adds a bot to a private room', bot, 'ana', (a) => { a.host = 'host'; });
const start = pick('host starts');
await denied('non-host starts a private room', start, 'ana', () => {});
const join = pick('join private');
await denied('joining as someone else', join, 'mallory', () => {});
await denied('joining a private room and kicking someone', pick('join private', 1), 'ben', (a) => {
  const i = a.seatUids.indexOf('ana'); a.seatUids.splice(i, 1); a.names.splice(i, 1); a.bots.splice(i, 1);
  a.members = a.members.filter((u) => u !== 'ana'); delete a.seen.ana;
});
const ends = pick('host ends match');
await denied('non-host ends the match', ends, 'q2', () => {});
await denied('host ends the match and names a winner', ends, ends.uid, (a) => { a.winner = 0; });
const qjoin = pick('quick join');
await denied('joining a Quick Match and removing everyone else', qjoin, 'mallory', (a) => {
  a.seatUids = ['mallory']; a.names = ['M']; a.bots = [false]; a.members = ['mallory']; a.host = 'mallory';
  a.seen = { mallory: Date.now() };
}, qjoin.after);
await denied('joining a Quick Match and starting it at once', qjoin, 'mallory', (a, by) => {
  a.seatUids.push('mallory'); a.names.push('M'); a.bots.push(false); a.members.push('mallory');
  a.seen.mallory = Date.now(); a.status = 'playing'; a.seed = 12345; a.startedAt = Date.now(); a.deadline = Date.now() + 90000;
}, qjoin.after);
await denied('joining a private room and renaming the host', join, join.uid, (a) => { a.names[0] = 'rude'; });
await denied('a guest account joins a room', join, join.uid, () => {}, undefined, 'anonymous');
const create = pick('create private');

await denied('creating a room for someone else', create, 'mallory', () => {});
await denied('creating a room with a match already in it', create, create.uid, (a) => { a.status = 'playing'; });

// 3. Reading.
{
  const f = pick('quick join'); const by = Date.now() - f.now;
  await seed(f.code, shift(f.after, by));
  const p = pick('join private'); await seed(p.code, shift(p.after, Date.now() - p.now));
  await check('anyone signed in opens a room by code', () => getDoc(doc(as('x'), 'rooms', p.code)), true);
  await check('signed-out cannot read', () => getDoc(doc(env.unauthenticatedContext().firestore(), 'rooms', p.code)), false);
  await check('Quick Match lists waiting public rooms', () => getDocs(query(collection(as('x'), 'rooms'), where('private', '==', false), where('status', '==', 'lobby'), limit(20))), true);
  await check('private rooms cannot be listed', () => getDocs(query(collection(as('x'), 'rooms'), where('private', '==', true))), false);
  await check('rooms cannot be deleted', () => deleteDoc(doc(as(p.uid), 'rooms', p.code)), false);
}

console.log(`${pass} passed, ${failures.length} failed`);
for (const f of failures) console.log('FAIL ' + f);
await env.cleanup();
process.exit(failures.length ? 1 : 0);
