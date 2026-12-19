// Firestore rules test for accounts: profiles, usernames, friends, friend requests, invites.
// Each allowed case makes the same writes as lib/account/firestore_account_store.dart.
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, getDocs, deleteDoc, updateDoc, collection, query, where, orderBy, limit,
  runTransaction, writeBatch, increment, documentId,
} from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-stormbound',
  firestore: { rules: readFileSync('firestore.rules', 'utf8'), host: '127.0.0.1', port: 8080 },
});
await env.clearFirestore();

const dbs = new Map();
const google = (uid) => {
  if (!dbs.has(uid)) dbs.set(uid, env.authenticatedContext(uid, { firebase: { sign_in_provider: 'google.com' } }).firestore());
  return dbs.get(uid);
};
const guest = (uid) => env.authenticatedContext(uid, { firebase: { sign_in_provider: 'anonymous' } }).firestore();
let pass = 0; const failures = [];
async function check(name, fn, ok) {
  try { await (ok ? assertSucceeds(fn()) : assertFails(fn())); pass++; }
  catch (e) { failures.push(`${name}: ${e.message.split('\n')[0]}`); }
}
const now = Date.now();
const profile = (name, username) => ({ name, username, photo: '', played: 0, won: 0, lastSeen: now, createdAt: now });

// The app's first save: claim the username and write the profile in one transaction.
const createProfile = (db, uid, p) => runTransaction(db, async (tx) => {
  const claim = doc(db, 'usernames', p.username);
  const s = await tx.get(claim);
  if (s.exists()) throw new Error('taken');
  tx.set(claim, { uid });
  tx.set(doc(db, 'profiles', uid), p);
});

// ---- Profiles and usernames ----
await check('Ana makes a profile', () => createProfile(google('ana'), 'ana', profile('Ana', 'ana_1')), true);
await check('Ben makes a profile', () => createProfile(google('ben'), 'ben', profile('Ben', 'ben_2')), true);
await check('Cy makes a profile', () => createProfile(google('cy'), 'cy', profile('Cy', 'cy_3')), true);
await check('a guest cannot make a profile', () => createProfile(guest('gus'), 'gus', profile('Gus', 'gus_4')), false);
await check('a profile with a username someone else holds', () => setDoc(doc(google('mal'), 'profiles', 'mal'), profile('Mal', 'ana_1')), false);
await check('a profile for someone else', () => runTransaction(google('mal'), async (tx) => {
  tx.set(doc(google('mal'), 'usernames', 'mal_5'), { uid: 'mal' });
  tx.set(doc(google('mal'), 'profiles', 'ana'), profile('Mal', 'mal_5'));
}), false);
await check('taking a held username', () => setDoc(doc(google('mal'), 'usernames', 'ana_1'), { uid: 'mal' }), false);
await check('a bad username', () => setDoc(doc(google('mal'), 'usernames', 'Bad Name'), { uid: 'mal' }), false);
await check('a profile starting with wins', () => runTransaction(google('mal'), async (tx) => {
  tx.set(doc(google('mal'), 'usernames', 'mal_6'), { uid: 'mal' });
  tx.set(doc(google('mal'), 'profiles', 'mal'), { ...profile('Mal', 'mal_6'), played: 50, won: 50 });
}), false);
await check('renaming yourself', () => runTransaction(google('ana'), async (tx) => {
  await tx.get(doc(google('ana'), 'usernames', 'ana_1'));
  tx.update(doc(google('ana'), 'profiles', 'ana'), { name: 'Ana B', username: 'ana_1', photo: '' });
}), true);
await check('changing your username', () => runTransaction(google('ana'), async (tx) => {
  await tx.get(doc(google('ana'), 'usernames', 'ana_x'));
  tx.set(doc(google('ana'), 'usernames', 'ana_x'), { uid: 'ana' });
  tx.delete(doc(google('ana'), 'usernames', 'ana_1'));
  tx.update(doc(google('ana'), 'profiles', 'ana'), { name: 'Ana B', username: 'ana_x', photo: '' });
}), true);
await check('editing someone else', () => updateDoc(doc(google('ben'), 'profiles', 'ana'), { name: 'Ha' }), false);
await check('agreeing to new Terms', () => updateDoc(doc(google('ana'), 'profiles', 'ana'), { termsVersion: '2026-12-19.2', termsAt: now }), true);
await check('a junk consent record', () => updateDoc(doc(google('ana'), 'profiles', 'ana'), { termsVersion: 'x'.repeat(40), termsAt: 'yes' }), false);
await check('presence', () => updateDoc(doc(google('ana'), 'profiles', 'ana'), { lastSeen: now + 1000 }), true);
// Finished rooms to count: Ana won ROOM01 (seat 1), Ben won ROOM02; ROOM03 is still running.
const room = (status, winner) => ({ status, winner, seatUids: ['ben', 'ana', ''], members: ['ben', 'ana'],
  actions: Array(40).fill('{}') });
await env.withSecurityRulesDisabled(async (c) => {
  await setDoc(doc(c.firestore(), 'rooms', 'ROOM01'), room('over', 1));
  await setDoc(doc(c.firestore(), 'rooms', 'ROOM02'), room('over', 0));
  await setDoc(doc(c.firestore(), 'rooms', 'ROOM03'), room('playing', -1));
});
const count = (uid, code, won, extra = {}) => runTransaction(google(uid), async (tx) => {
  const ref = doc(google(uid), 'users', uid, 'matches', code);
  await tx.get(ref);
  tx.set(ref, { won, at: now, players: ['Ana', 'Ben', 'Bot'], with: ['ana', 'ben'] });
  tx.update(doc(google(uid), 'profiles', uid), { played: increment(1), won: increment(won ? 1 : 0), lastMatch: code, ...extra });
});
await check('counting a match', () => count('ana', 'ROOM01', true), true);
await check('counting the same match again', () => count('ana', 'ROOM01', true), false);
await check('counting a win in a match you lost', () => count('ana', 'ROOM02', true), false);
await check('counting a match still running', () => count('ana', 'ROOM03', false), false);
await check('counting a match that never was', () => count('ana', 'NOROOM', true), false);
await check('Cy counts a match he was not in', () => count('cy', 'ROOM02', false), false);
await check('a win with no match behind it', () => updateDoc(doc(google('ana'), 'profiles', 'ana'),
  { played: increment(1), won: increment(1), lastMatch: 'FAKE01' }), false);
await check('counting a lost match', () => count('ana', 'ROOM02', false), true);
await check('deleting a counted match to count it again', () => deleteDoc(doc(google('ana'), 'users', 'ana', 'matches', 'ROOM01')), false);
await check('a photo from Google', () => updateDoc(doc(google('ana'), 'profiles', 'ana'),
  { photo: 'https://lh3.googleusercontent.com/a/abc=s96-c' }), true);
await check('a photo from anywhere else', () => updateDoc(doc(google('ana'), 'profiles', 'ana'),
  { photo: 'https://tracker.example/pixel.gif' }), false);
await check('a photo dressed up as Google', () => updateDoc(doc(google('ana'), 'profiles', 'ana'),
  { photo: 'https://googleusercontent.com.tracker.example/x.png' }), false);
await updateDoc(doc(google('ana'), 'profiles', 'ana'), { photo: '' });
await check('claiming a username your profile does not use', () => setDoc(doc(google('ben'), 'usernames', 'squat_1'), { uid: 'ben' }), false);
await check('changing username but keeping the old one', () => runTransaction(google('cy'), async (tx) => {
  await tx.get(doc(google('cy'), 'usernames', 'cy_new'));
  tx.set(doc(google('cy'), 'usernames', 'cy_new'), { uid: 'cy' });
  tx.update(doc(google('cy'), 'profiles', 'cy'), { name: 'Cy', username: 'cy_new', photo: '' });
}), false);
await check('freeing the username your profile still uses', () => deleteDoc(doc(google('ben'), 'usernames', 'ben_2')), false);
await check('picking an emblem', () => runTransaction(google('ana'), async (tx) => {
  await tx.get(doc(google('ana'), 'usernames', 'ana_x'));
  tx.update(doc(google('ana'), 'profiles', 'ana'), { name: 'Ana B', username: 'ana_x', photo: '', emblem: 'volcano' });
}), true);
await check('a huge emblem', () => updateDoc(doc(google('ana'), 'profiles', 'ana'), { emblem: 'x'.repeat(100) }), false);
await check('a match with ten players', () => setDoc(doc(google('ana'), 'users', 'ana', 'matches', 'ROOM02'),
  { won: false, at: now, players: Array(10).fill('x'), with: [] }), false);
await check('reading your match history', () => getDocs(query(collection(google('ana'), 'users', 'ana', 'matches'), orderBy('at', 'desc'), limit(20))), true);
await check('reading someone else\'s history', () => getDocs(collection(google('ben'), 'users', 'ana', 'matches')), false);
await check('adding ten wins at once', () => updateDoc(doc(google('ana'), 'profiles', 'ana'), { played: increment(10), won: increment(10) }), false);
await check('a guest cannot read profiles', () => getDoc(doc(guest('gus'), 'profiles', 'ana')), false);
await check('signed-out cannot read profiles', () => getDoc(doc(env.unauthenticatedContext().firestore(), 'profiles', 'ana')), false);
await check('username search', () => getDocs(query(collection(google('ben'), 'profiles'),
  where('username', '>=', 'an'), where('username', '<', 'an'), orderBy('username'), limit(20))), true);
await check('listing every profile', () => getDocs(collection(google('ben'), 'profiles')), false);

// ---- Friend requests and friends ----
// The names on a request must be the real ones from both profiles.
const real = { ana: ['Ana B', 'ana_x'], ben: ['Ben', 'ben_2'], cy: ['Cy', 'cy_3'], gus: ['Gus', 'gus_4'], nobody: ['N', 'nobody'] };
const req = (from, to) => ({ from, to, fromName: real[from][0], fromUsername: real[from][1], fromPhoto: '',
  toName: real[to][0], toUsername: real[to][1], createdAt: now });
await check('a request under someone else\'s name', () => setDoc(doc(google('cy'), 'friendRequests', 'cy_ben'),
  { ...req('cy', 'ben'), fromName: 'Ana B', fromUsername: 'ana_x' }), false);
await check('Ana asks Ben', () => setDoc(doc(google('ana'), 'friendRequests', 'ana_ben'), req('ana', 'ben')), true);
await check('a guest cannot ask', () => setDoc(doc(guest('gus'), 'friendRequests', 'gus_ben'), req('gus', 'ben')), false);
await check('asking in someone else\'s name', () => setDoc(doc(google('cy'), 'friendRequests', 'ana_cy'), req('ana', 'cy')), false);
await check('asking someone with no profile', () => setDoc(doc(google('ana'), 'friendRequests', 'ana_nobody'), req('ana', 'nobody')), false);
await check('Ben sees requests to him', () => getDocs(query(collection(google('ben'), 'friendRequests'), where('to', '==', 'ben'))), true);
await check('Cy cannot list requests to Ben', () => getDocs(query(collection(google('cy'), 'friendRequests'), where('to', '==', 'ben'))), false);
await check('Ben checks for a request that is not there', () => getDoc(doc(google('ben'), 'friendRequests', 'cy_ben')), true);
await check('Cy cannot make himself Ben\'s friend', () => setDoc(doc(google('cy'), 'users', 'ben', 'friends', 'cy'), { since: now }), false);
await check('Ana cannot accept her own request', () => {
  const db = google('ana');
  return writeBatch(db).set(doc(db, 'users', 'ben', 'friends', 'ana'), { since: now })
    .set(doc(db, 'users', 'ana', 'friends', 'ben'), { since: now }).delete(doc(db, 'friendRequests', 'ana_ben')).commit();
}, false);
await check('Ben accepts', () => {
  const db = google('ben');
  return writeBatch(db).set(doc(db, 'users', 'ben', 'friends', 'ana'), { since: now })
    .set(doc(db, 'users', 'ana', 'friends', 'ben'), { since: now }).delete(doc(db, 'friendRequests', 'ana_ben')).commit();
}, true);
await check('asking a friend again', () => setDoc(doc(google('ana'), 'friendRequests', 'ana_ben'), req('ana', 'ben')), false);
await check('Ana reads her friends', () => getDocs(collection(google('ana'), 'users', 'ana', 'friends')), true);
await check('Cy cannot read Ana\'s friends', () => getDocs(collection(google('cy'), 'users', 'ana', 'friends')), false);
await check('friends\' profiles by id', () => getDocs(query(collection(google('ana'), 'profiles'), where(documentId(), 'in', ['ben', 'cy']), limit(30))), true);
await check('Cy asks Ana, then withdraws', async () => {
  await setDoc(doc(google('cy'), 'friendRequests', 'cy_ana'), req('cy', 'ana'));
  await deleteDoc(doc(google('cy'), 'friendRequests', 'cy_ana'));
}, true);
await check('Cy asks Ben, Ben declines', async () => {
  await setDoc(doc(google('cy'), 'friendRequests', 'cy_ben'), req('cy', 'ben'));
  await deleteDoc(doc(google('ben'), 'friendRequests', 'cy_ben'));
}, true);

// ---- Invites ----
const inv = (from, to) => ({ from, to, fromName: real[from][0], room: 'ABC123', createdAt: now });
await check('an invite under another name', () => setDoc(doc(google('ana'), 'invites', 'ana_ben'), { ...inv('ana', 'ben'), fromName: 'Ben' }), false);
await check('Ana invites her friend Ben', () => setDoc(doc(google('ana'), 'invites', 'ana_ben'), inv('ana', 'ben')), true);
await check('a newer invite replaces it', () => setDoc(doc(google('ana'), 'invites', 'ana_ben'), { ...inv('ana', 'ben'), room: 'XYZ789' }), true);
await check('Cy cannot invite Ben (not friends)', () => setDoc(doc(google('cy'), 'invites', 'cy_ben'), inv('cy', 'ben')), false);
await check('Ben lists his invites', () => getDocs(query(collection(google('ben'), 'invites'), where('to', '==', 'ben'))), true);
await check('Ben dismisses it', () => deleteDoc(doc(google('ben'), 'invites', 'ana_ben')), true);

// ---- Ending a friendship and deleting an account ----
await check('Ben removes Ana', () => {
  const db = google('ben');
  return writeBatch(db).delete(doc(db, 'users', 'ben', 'friends', 'ana')).delete(doc(db, 'users', 'ana', 'friends', 'ben')).commit();
}, true);
await check('Cy cannot delete Ana\'s profile', () => deleteDoc(doc(google('cy'), 'profiles', 'ana')), false);
await check('Ana deletes her account data', () => {
  const db = google('ana');
  return writeBatch(db).delete(doc(db, 'profiles', 'ana')).delete(doc(db, 'users', 'ana', 'matches', 'ROOM01'))
    .delete(doc(db, 'users', 'ana', 'matches', 'ROOM02')).delete(doc(db, 'usernames', 'ana_x')).commit();
}, true);

console.log(`accounts: ${pass} passed, ${failures.length} failed`);
for (const f of failures) console.log('FAIL ' + f);
await env.cleanup();
process.exit(failures.length ? 1 : 0);
