'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp, FieldValue } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const { getMessaging } = require('firebase-admin/messaging');
const { NUDGE_COOLDOWN_MS, pairId, invalidTokens, isCurrentDay } = require('./nudge');

initializeApp();
const db = getFirestore();

const REGION = 'europe-west1';

function requireAuth(request) {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in first.');
  }
  return request.auth.uid;
}

exports.sendNudge = onCall({ region: REGION }, async (request) => {
  const from = requireAuth(request);
  const to = request.data && request.data.to;
  if (typeof to !== 'string' || to.length === 0 || to.length > 128 || to === from) {
    throw new HttpsError('invalid-argument', 'Missing or invalid "to".');
  }

  const friendship = await db.doc(`friendships/${pairId(from, to)}`).get();
  if (!friendship.exists || friendship.get('status') !== 'accepted') {
    return { result: 'notFriends' };
  }

  const status = await db.doc(`status/${to}`).get();
  if (status.exists && status.get('todayDone') === true &&
      isCurrentDay(status.get('day'), Date.now())) {
    return { result: 'friendDone' };
  }

  // Cooldown check + claim in one transaction, so concurrent calls can't both pass.
  const nudgeRef = db.doc(`nudges/${from}_${to}`);
  const claim = await db.runTransaction(async (tx) => {
    const snap = await tx.get(nudgeRef);
    const now = Date.now();
    if (snap.exists) {
      const last = snap.get('lastSentAt');
      const lastMs = last && last.toMillis ? last.toMillis() : 0;
      if (now - lastMs < NUDGE_COOLDOWN_MS) {
        return { ok: false, retryAt: lastMs + NUDGE_COOLDOWN_MS };
      }
    }
    tx.set(nudgeRef, {
      from,
      to,
      lastSentAt: Timestamp.fromMillis(now),
    });
    return { ok: true, retryAt: now + NUDGE_COOLDOWN_MS };
  });
  if (!claim.ok) {
    return { result: 'cooldown', retryAt: claim.retryAt };
  }

  const tokenDoc = await db.doc(`tokens/${to}`).get();
  const tokens = tokenDoc.exists ? (tokenDoc.get('tokens') || []).filter((t) => typeof t === 'string' && t) : [];
  if (tokens.length === 0) {
    return { result: 'noDevices', retryAt: claim.retryAt };
  }

  const fromUser = await db.doc(`users/${from}`).get();
  const name = (fromUser.exists && fromUser.get('displayName')) || 'A friend';

  let response;
  try {
    response = await getMessaging().sendEachForMulticast({
      tokens,
      notification: { title: `${name} nudged you`, body: 'Your routine is waiting.' },
      data: { type: 'nudge', from },
      android: { priority: 'high', notification: { channelId: 'friend_nudges' } },
    });
  } catch (e) {
    console.error('FCM send failed', e);
    return { result: 'noDevices', retryAt: claim.retryAt };
  }

  const bad = invalidTokens(tokens, response.responses);
  if (bad.length > 0) {
    await db.doc(`tokens/${to}`).update({ tokens: FieldValue.arrayRemove(...bad) });
  }
  if (response.successCount === 0) {
    return { result: 'noDevices', retryAt: claim.retryAt };
  }
  return { result: 'sent', retryAt: claim.retryAt };
});

exports.deleteAccount = onCall({ region: REGION }, async (request) => {
  const uid = requireAuth(request);

  const refs = ['users', 'codes', 'status', 'tokens', 'backups'].map((c) => db.doc(`${c}/${uid}`));
  // The code doc id is the user's friend code, not the uid: look it up.
  const user = await db.doc(`users/${uid}`).get();
  const code = user.exists ? user.get('friendCode') : null;
  if (typeof code === 'string' && code) refs.push(db.doc(`codes/${code}`));
  const codesByUid = await db.collection('codes').where('uid', '==', uid).get();
  codesByUid.forEach((d) => refs.push(d.ref));

  const friendships = await db.collection('friendships').where('members', 'array-contains', uid).get();
  friendships.forEach((d) => refs.push(d.ref));
  const sent = await db.collection('nudges').where('from', '==', uid).get();
  sent.forEach((d) => refs.push(d.ref));
  const received = await db.collection('nudges').where('to', '==', uid).get();
  received.forEach((d) => refs.push(d.ref));

  const writer = db.bulkWriter();
  for (const ref of refs) writer.delete(ref);
  await writer.close();

  try {
    await getAuth().deleteUser(uid);
  } catch (e) {
    if (e.code !== 'auth/user-not-found') throw e;
  }
  return { ok: true };
});
