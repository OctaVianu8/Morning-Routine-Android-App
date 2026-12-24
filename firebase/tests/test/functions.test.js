'use strict';
const assert = require('assert');
const { initializeTestEnvironment } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, Timestamp } = require('firebase/firestore');
const nudge = require('../../functions/nudge');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-morningglory';
const AUTH = process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099';
const FN = (process.env.FUNCTIONS_EMULATOR_HOST || '127.0.0.1:5001');
const pid = (x, y) => (x < y ? `${x}_${y}` : `${y}_${x}`);

async function signUp(name) {
  const res = await fetch(`http://${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ email: `${name}-${Date.now()}@example.com`, password: 'password123' }),
  });
  const j = await res.json();
  return { uid: j.localId, token: j.idToken };
}

async function call(fn, data, token) {
  const res = await fetch(`http://${FN}/${PROJECT}/europe-west1/${fn}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify({ data }),
  });
  return res.json();
}

describe('pure helpers', () => {
  it('pairId sorts', () => assert.strictEqual(nudge.pairId('b', 'a'), 'a_b'));
  it('invalidTokens picks dead tokens only', () => {
    const bad = nudge.invalidTokens(['t1', 't2', 't3', 't4'], [
      { success: true },
      { success: false, error: { code: 'messaging/registration-token-not-registered' } },
      { success: false, error: { code: 'messaging/invalid-argument' } },
      { success: false, error: { code: 'messaging/internal-error' } },
    ]);
    assert.deepStrictEqual(bad, ['t2', 't3']);
  });
  it('isCurrentDay accepts today, rejects stale', () => {
    const now = Date.UTC(2026, 11, 1, 12, 0);
    assert(nudge.isCurrentDay('2026-12-01', now));
    assert(!nudge.isCurrentDay('2026-11-28', now));
    assert(!nudge.isCurrentDay(undefined, now));
  });
});

describe('cloud functions (emulator)', () => {
  let env;
  const seed = async (fn) => { let out; await env.withSecurityRulesDisabled(async (ctx) => { out = await fn(ctx.firestore()); }); return out; };
  const todayUtc = () => new Date().toISOString().slice(0, 10);
  const friends = (a, b, status = 'accepted') => seed((db) => setDoc(doc(db, 'friendships', pid(a, b)),
    { members: [a, b].sort(), requester: a, requesterName: 'A', status, createdAt: Timestamp.now() }));
  const status = (uid, todayDone, day = todayUtc()) => seed((db) => setDoc(doc(db, 'status', uid),
    { displayName: 'x', streak: 1, best: 1, todayDone, day, publicHabits: [], updatedAt: Timestamp.now() }));

  before(async () => {
    const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080').split(':');
    env = await initializeTestEnvironment({ projectId: PROJECT, firestore: { host, port: Number(port) } });
  });
  after(() => env.cleanup());

  describe('sendNudge', () => {
    it('rejects unauthenticated', async () => {
      const r = await call('sendNudge', { to: 'x' });
      assert.strictEqual(r.error.status, 'UNAUTHENTICATED');
    });
    it('notFriends without accepted friendship', async () => {
      const a = await signUp('a'), b = await signUp('b');
      assert.strictEqual((await call('sendNudge', { to: b.uid }, a.token)).result.result, 'notFriends');
      await friends(a.uid, b.uid, 'pending');
      assert.strictEqual((await call('sendNudge', { to: b.uid }, a.token)).result.result, 'notFriends');
    });
    it('friendDone when friend already finished today', async () => {
      const a = await signUp('a'), b = await signUp('b');
      await friends(a.uid, b.uid);
      await status(b.uid, true);
      assert.strictEqual((await call('sendNudge', { to: b.uid }, a.token)).result.result, 'friendDone');
    });
    it('noDevices without tokens but starts cooldown; second call is cooldown with retryAt', async () => {
      const a = await signUp('a'), b = await signUp('b');
      await friends(a.uid, b.uid);
      await status(b.uid, false);
      const t0 = Date.now();
      const r1 = (await call('sendNudge', { to: b.uid }, a.token)).result;
      assert.strictEqual(r1.result, 'noDevices');
      const r2 = (await call('sendNudge', { to: b.uid }, a.token)).result;
      assert.strictEqual(r2.result, 'cooldown');
      assert(r2.retryAt > t0 + 3.9 * 3600 * 1000 && r2.retryAt < t0 + 4.1 * 3600 * 1000);
      // the reverse direction has its own cooldown
      const r3 = (await call('sendNudge', { to: a.uid }, b.token)).result;
      assert.strictEqual(r3.result, 'noDevices');
    });
    it('allows a new nudge once the cooldown has passed', async () => {
      const a = await signUp('a'), b = await signUp('b');
      await friends(a.uid, b.uid);
      await seed((db) => setDoc(doc(db, 'nudges', `${a.uid}_${b.uid}`),
        { from: a.uid, to: b.uid, lastSentAt: Timestamp.fromMillis(Date.now() - 4.1 * 3600 * 1000) }));
      assert.strictEqual((await call('sendNudge', { to: b.uid }, a.token)).result.result, 'noDevices');
    });
  });

  describe('deleteAccount', () => {
    it('rejects unauthenticated', async () => {
      assert.strictEqual((await call('deleteAccount', {})).error.status, 'UNAUTHENTICATED');
    });
    it('removes all of the caller data and the auth user', async () => {
      const a = await signUp('a'), b = await signUp('b'), c = await signUp('c');
      const code = 'MG-DEL2';
      await seed(async (db) => {
        await setDoc(doc(db, 'users', a.uid), { displayName: 'A', friendCode: code, createdAt: Timestamp.now() });
        await setDoc(doc(db, 'codes', code), { uid: a.uid });
        await setDoc(doc(db, 'tokens', a.uid), { tokens: [], updatedAt: Timestamp.now() });
        await setDoc(doc(db, 'backups', a.uid), { rev: 'r', data: '{}', savedAt: Timestamp.now() });
        await setDoc(doc(db, 'backups', c.uid), { rev: 'r', data: '{}', savedAt: Timestamp.now() });
        await setDoc(doc(db, 'users', c.uid), { displayName: 'C', friendCode: 'MG-KEEP', createdAt: Timestamp.now() });
      });
      await status(a.uid, false);
      await friends(a.uid, b.uid);
      await friends(c.uid, b.uid);
      await seed(async (db) => {
        await setDoc(doc(db, 'nudges', `${a.uid}_${b.uid}`), { from: a.uid, to: b.uid, lastSentAt: Timestamp.now() });
        await setDoc(doc(db, 'nudges', `${b.uid}_${a.uid}`), { from: b.uid, to: a.uid, lastSentAt: Timestamp.now() });
        await setDoc(doc(db, 'nudges', `${c.uid}_${b.uid}`), { from: c.uid, to: b.uid, lastSentAt: Timestamp.now() });
      });
      assert.deepStrictEqual((await call('deleteAccount', {}, a.token)).result, { ok: true });
      const gone = [['users', a.uid], ['codes', code], ['status', a.uid], ['tokens', a.uid], ['backups', a.uid],
        ['friendships', pid(a.uid, b.uid)], ['nudges', `${a.uid}_${b.uid}`], ['nudges', `${b.uid}_${a.uid}`]];
      const kept = [['users', c.uid], ['backups', c.uid], ['friendships', pid(c.uid, b.uid)], ['nudges', `${c.uid}_${b.uid}`]];
      for (const [col, id] of gone) assert(!(await seed((db) => getDoc(doc(db, col, id)))).exists(), `${col}/${id} should be gone`);
      for (const [col, id] of kept) assert((await seed((db) => getDoc(doc(db, col, id)))).exists(), `${col}/${id} should remain`);
      const lookup = await fetch(`http://${AUTH}/identitytoolkit.googleapis.com/v1/accounts:lookup?key=fake`, {
        method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ localId: [a.uid] }),
      });
      assert(!(await lookup.json()).users, 'auth user should be gone');
    });
  });
});
