'use strict';
const fs = require('fs');
const path = require('path');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, query, where, getDocs, serverTimestamp, Timestamp } = require('firebase/firestore');

const A = 'aaaa', B = 'bbbb', C = 'cccc';
const pid = (x, y) => (x < y ? `${x}_${y}` : `${y}_${x}`);
let env;

const habit = { id: 'h1', title: 'Run', icon: 'run', done: true };
const statusDoc = (over = {}) => ({
  displayName: 'Ann', streak: 3, best: 5, todayDone: false, day: '2026-12-01',
  publicHabits: [habit], updatedAt: serverTimestamp(), ...over,
});
const friendshipDoc = (requester, other, over = {}) => ({
  members: [requester, other].sort(), requester, requesterName: 'Ann',
  status: 'pending', createdAt: serverTimestamp(), ...over,
});

async function seed(fn) {
  await env.withSecurityRulesDisabled(async (ctx) => fn(ctx.firestore()));
}
const seedFriendship = (x, y, status, requester = x) => seed((db) =>
  setDoc(doc(db, 'friendships', pid(x, y)), friendshipDoc(requester, y === requester ? x : y, { status })));

describe('firestore rules', () => {
  before(async () => {
    const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080').split(':');
    env = await initializeTestEnvironment({
      projectId: 'demo-morningglory-rules',
      firestore: { host, port: Number(port), rules: fs.readFileSync(path.join(__dirname, '../../firestore.rules'), 'utf8') },
    });
  });
  after(() => env.cleanup());
  beforeEach(() => env.clearFirestore());

  const as = (uid) => env.authenticatedContext(uid).firestore();
  const anon = () => env.unauthenticatedContext().firestore();

  it('denies everything when signed out', async () => {
    await seed((db) => setDoc(doc(db, 'users', A), { displayName: 'Ann', friendCode: 'MG-AAAA', createdAt: Timestamp.now() }));
    await assertFails(getDoc(doc(anon(), 'users', A)));
    await assertFails(setDoc(doc(anon(), 'users', A), { displayName: 'x', friendCode: 'MG-AAAA', createdAt: Timestamp.now() }));
    await assertFails(getDoc(doc(anon(), 'codes', 'MG-AAAA')));
    await assertFails(getDoc(doc(anon(), 'status', A)));
    await assertFails(getDocs(query(collection(anon(), 'friendships'), where('members', 'array-contains', A))));
  });

  describe('backups', () => {
    const good = (over = {}) => ({ rev: '1-2', data: '{}', savedAt: serverTimestamp(), ...over });
    const at = (uid, who = uid) => doc(as(who), 'backups', uid);
    it('only the owner reads, writes and deletes, not even a friend', async () => {
      await seedFriendship(A, B, 'accepted');
      await assertSucceeds(getDoc(at(A)));
      await assertSucceeds(setDoc(at(A), good()));
      await assertSucceeds(setDoc(at(A), good({ rev: '3-4' })));
      await assertFails(getDoc(at(A, B)));
      await assertFails(setDoc(at(A, B), good()));
      await assertFails(deleteDoc(at(A, B)));
      await assertFails(getDoc(doc(anon(), 'backups', A)));
      await assertFails(getDocs(collection(as(A), 'backups')));
      await assertSucceeds(deleteDoc(at(A)));
    });
    it('rejects invalid documents', async () => {
      await assertFails(setDoc(at(A), good({ extra: 1 })));
      await assertFails(setDoc(at(A), good({ data: 5 })));
      await assertFails(setDoc(at(A), good({ rev: 'x'.repeat(65) })));
      await assertFails(setDoc(at(A), good({ savedAt: Timestamp.fromMillis(0) })));
      await assertFails(setDoc(at(A), { rev: '1', data: '{}' }));
      await assertFails(setDoc(at(A), good({ data: 'x'.repeat(1000001) })));
    });
  });

  describe('users', () => {
    const good = () => ({ displayName: 'Ann', friendCode: 'MG-7K2P', createdAt: serverTimestamp() });
    it('owner writes valid doc, others cannot', async () => {
      await assertSucceeds(setDoc(doc(as(A), 'users', A), good()));
      await assertFails(setDoc(doc(as(B), 'users', A), good()));
    });
    it('rejects invalid fields', async () => {
      await assertFails(setDoc(doc(as(A), 'users', A), { ...good(), displayName: '' }));
      await assertFails(setDoc(doc(as(A), 'users', A), { ...good(), displayName: 'x'.repeat(41) }));
      await assertFails(setDoc(doc(as(A), 'users', A), { ...good(), friendCode: 'MG-0000' }));
      await assertFails(setDoc(doc(as(A), 'users', A), { ...good(), extra: 1 }));
      await assertFails(setDoc(doc(as(A), 'users', A), { displayName: 'Ann', friendCode: 'MG-7K2P' }));
    });
    it('owner reads; stranger cannot; friend can (pending and accepted)', async () => {
      await seed((db) => setDoc(doc(db, 'users', A), { displayName: 'Ann', friendCode: 'MG-7K2P', createdAt: Timestamp.now() }));
      await assertSucceeds(getDoc(doc(as(A), 'users', A)));
      await assertFails(getDoc(doc(as(B), 'users', A)));
      await seedFriendship(A, B, 'pending');
      await assertSucceeds(getDoc(doc(as(B), 'users', A)));
      await assertFails(getDoc(doc(as(C), 'users', A)));
      await seedFriendship(A, B, 'accepted');
      await assertSucceeds(getDoc(doc(as(B), 'users', A)));
    });
  });

  describe('codes', () => {
    it('get allowed, list denied, create only own uid, no update', async () => {
      await assertSucceeds(setDoc(doc(as(A), 'codes', 'MG-7K2P'), { uid: A }));
      await assertFails(setDoc(doc(as(B), 'codes', 'MG-8K2P'), { uid: A }));
      await assertSucceeds(getDoc(doc(as(B), 'codes', 'MG-7K2P')));
      await assertFails(getDocs(collection(as(B), 'codes')));
      await assertFails(setDoc(doc(as(A), 'codes', 'MG-7K2P'), { uid: A }));
      await assertFails(updateDoc(doc(as(A), 'codes', 'MG-7K2P'), { uid: B }));
      await assertFails(deleteDoc(doc(as(B), 'codes', 'MG-7K2P')));
      await assertSucceeds(deleteDoc(doc(as(A), 'codes', 'MG-7K2P')));
    });
  });

  describe('status', () => {
    it('owner writes valid doc only', async () => {
      await assertSucceeds(setDoc(doc(as(A), 'status', A), statusDoc()));
      await assertFails(setDoc(doc(as(B), 'status', A), statusDoc()));
      await assertFails(setDoc(doc(as(A), 'status', A), statusDoc({ streak: -1 })));
      await assertFails(setDoc(doc(as(A), 'status', A), statusDoc({ streak: 1.5 })));
      await assertFails(setDoc(doc(as(A), 'status', A), statusDoc({ todayDone: 'yes' })));
      await assertFails(setDoc(doc(as(A), 'status', A), statusDoc({ day: 'today' })));
      await assertFails(setDoc(doc(as(A), 'status', A), statusDoc({ extra: 1 })));
      await assertFails(setDoc(doc(as(A), 'status', A), statusDoc({ updatedAt: Timestamp.fromMillis(1000) })));
      await assertFails(setDoc(doc(as(A), 'status', A), statusDoc({ publicHabits: Array(31).fill(habit) })));
      await assertSucceeds(setDoc(doc(as(A), 'status', A), statusDoc({ publicHabits: Array(30).fill(habit) })));
    });
    it('friend reads only when accepted', async () => {
      await seed((db) => setDoc(doc(db, 'status', A), { displayName: 'Ann', streak: 1, best: 1, todayDone: false, day: '2026-12-01', publicHabits: [], updatedAt: Timestamp.now() }));
      await assertFails(getDoc(doc(as(B), 'status', A)));
      await seedFriendship(A, B, 'pending');
      await assertFails(getDoc(doc(as(B), 'status', A)));
      await assertFails(getDoc(doc(as(A), 'status', B)));
      await seedFriendship(A, B, 'accepted');
      await assertSucceeds(getDoc(doc(as(B), 'status', A)));
      await assertSucceeds(getDoc(doc(as(A), 'status', A)));
      await assertFails(getDoc(doc(as(C), 'status', A)));
    });
  });

  describe('tokens', () => {
    it('owner only with validation', async () => {
      const t = (tokens) => ({ tokens, updatedAt: serverTimestamp() });
      await assertSucceeds(setDoc(doc(as(A), 'tokens', A), t(['x'])));
      await assertSucceeds(getDoc(doc(as(A), 'tokens', A)));
      await assertFails(getDoc(doc(as(B), 'tokens', A)));
      await assertFails(setDoc(doc(as(B), 'tokens', A), t(['x'])));
      await assertFails(setDoc(doc(as(A), 'tokens', A), t(Array(11).fill('x'))));
      await assertFails(setDoc(doc(as(A), 'tokens', A), { tokens: 'x', updatedAt: serverTimestamp() }));
    });
  });

  describe('friendships', () => {
    it('create: only as requester, pending, id == pairId', async () => {
      await assertSucceeds(setDoc(doc(as(A), 'friendships', pid(A, B)), friendshipDoc(A, B)));
    });
    it('create rejects impersonation, wrong id, accepted, self, outsiders', async () => {
      await assertFails(setDoc(doc(as(A), 'friendships', pid(A, B)), friendshipDoc(B, A)));
      await assertFails(setDoc(doc(as(A), 'friendships', 'wrong'), friendshipDoc(A, B)));
      await assertFails(setDoc(doc(as(A), 'friendships', pid(A, B)), friendshipDoc(A, B, { status: 'accepted' })));
      await assertFails(setDoc(doc(as(A), 'friendships', pid(A, A)), friendshipDoc(A, A, { members: [A, A] })));
      await assertFails(setDoc(doc(as(C), 'friendships', pid(A, B)), friendshipDoc(A, B)));
      await assertFails(setDoc(doc(as(A), 'friendships', pid(A, B)), { ...friendshipDoc(A, B), extra: 1 }));
    });
    it('create cannot overwrite an existing doc', async () => {
      await seedFriendship(A, B, 'accepted');
      await assertFails(setDoc(doc(as(A), 'friendships', pid(A, B)), friendshipDoc(A, B)));
    });
    it('non-requester accepts; requester cannot self-accept', async () => {
      await seedFriendship(A, B, 'pending', A);
      await assertFails(updateDoc(doc(as(A), 'friendships', pid(A, B)), { status: 'accepted' }));
      await assertFails(updateDoc(doc(as(C), 'friendships', pid(A, B)), { status: 'accepted' }));
      await assertFails(updateDoc(doc(as(B), 'friendships', pid(A, B)), { status: 'accepted', requester: B }));
      await assertFails(updateDoc(doc(as(B), 'friendships', pid(A, B)), { status: 'bogus' }));
      await assertSucceeds(updateDoc(doc(as(B), 'friendships', pid(A, B)), { status: 'accepted' }));
      await assertFails(updateDoc(doc(as(B), 'friendships', pid(A, B)), { status: 'accepted' }));
    });
    it('either member deletes, outsiders cannot', async () => {
      await seedFriendship(A, B, 'accepted');
      await assertFails(deleteDoc(doc(as(C), 'friendships', pid(A, B))));
      await assertSucceeds(deleteDoc(doc(as(B), 'friendships', pid(A, B))));
    });
    it('members-only list query works; others get nothing/denied', async () => {
      await seedFriendship(A, B, 'pending', A);
      await seedFriendship(A, C, 'accepted', C);
      const q = (uid, status) => query(collection(as(uid), 'friendships'),
        where('members', 'array-contains', uid), ...(status ? [where('status', '==', status)] : []));
      const all = await assertSucceeds(getDocs(q(A)));
      if (all.size !== 2) throw new Error(`expected 2, got ${all.size}`);
      const acc = await assertSucceeds(getDocs(q(A, 'accepted')));
      if (acc.size !== 1) throw new Error(`expected 1, got ${acc.size}`);
      await assertFails(getDocs(query(collection(as(B), 'friendships'), where('members', 'array-contains', A))));
      await assertFails(getDocs(collection(as(B), 'friendships')));
    });
  });

  describe('nudges', () => {
    it('clients cannot write; sender can read', async () => {
      await assertFails(setDoc(doc(as(A), 'nudges', `${A}_${B}`), { from: A, to: B, lastSentAt: serverTimestamp() }));
      await seed((db) => setDoc(doc(db, 'nudges', `${A}_${B}`), { from: A, to: B, lastSentAt: Timestamp.now() }));
      await assertFails(updateDoc(doc(as(A), 'nudges', `${A}_${B}`), { lastSentAt: serverTimestamp() }));
      await assertFails(deleteDoc(doc(as(A), 'nudges', `${A}_${B}`)));
      await assertSucceeds(getDoc(doc(as(A), 'nudges', `${A}_${B}`)));
      await assertFails(getDoc(doc(as(B), 'nudges', `${A}_${B}`)));
    });
  });
});
