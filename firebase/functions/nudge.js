'use strict';

// Minimum time between two nudges from one sender to one friend.
// Keep in sync with kNudgeCooldown in lib/services/social/social_models.dart.
const NUDGE_COOLDOWN_MS = 4 * 60 * 60 * 1000;

const INVALID_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-argument',
  'messaging/invalid-registration-token',
]);

function pairId(a, b) {
  return a < b ? `${a}_${b}` : `${b}_${a}`;
}

// Tokens whose send failed with a "this token is dead" error.
function invalidTokens(tokens, responses) {
  const bad = [];
  responses.forEach((r, i) => {
    if (!r.success && r.error && INVALID_TOKEN_CODES.has(r.error.code)) {
      bad.push(tokens[i]);
    }
  });
  return bad;
}

function pad(n) {
  return String(n).padStart(2, '0');
}

// The friend's `day` is their local date, which the server cannot know
// exactly. Local dates span UTC-12..UTC+14, so a day inside that span counts
// as "today"; anything older (a stale status) does not.
function isCurrentDay(day, nowMs) {
  if (typeof day !== 'string') return false;
  for (let h = -12; h <= 14; h++) {
    const d = new Date(nowMs + h * 3600 * 1000);
    const s = `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
    if (s === day) return true;
  }
  return false;
}

module.exports = { NUDGE_COOLDOWN_MS, pairId, invalidTokens, isCurrentDay };
