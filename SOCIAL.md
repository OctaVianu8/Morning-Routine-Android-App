# Friends & streaks — backend contract

Firebase project `morningglory-e997e` (Blaze plan). Firestore region `eur3`,
Cloud Functions region `europe-west1`. Sign-in is optional: the app works
fully offline without an account. Android only for now; iOS later without push.

This file is the contract between the Firestore rules / Cloud Functions
(`firebase/`) and the app (`lib/services/social/`). Change both together.

## Collections

| Path | Fields | Written by | Read by |
| --- | --- | --- | --- |
| `users/{uid}` | `displayName` (1–40 chars), `friendCode`, `createdAt` | owner | owner + accepted friends + the other member of a pending request |
| `codes/{code}` | `uid` | owner, create only (never update) | any signed-in user (`get` only, no `list`) |
| `status/{uid}` | `displayName`, `streak` (int ≥ 0), `best` (int ≥ 0), `todayDone` (bool), `day` (`YYYY-MM-DD`, the owner's local date), `publicHabits` (list ≤ 30 of `{id, title, icon, done}`), `updatedAt` (server timestamp) | owner | owner + accepted friends |
| `tokens/{uid}` | `tokens` (list ≤ 10 FCM tokens), `updatedAt` | owner | owner (functions use the Admin SDK) |
| `backups/{uid}` | `rev` (≤ 64 chars, new with every save), `data` (JSON text ≤ 1,000,000 chars), `savedAt` (server timestamp) | owner | owner |
| `friendships/{pairId}` | `members` ([uidA, uidB] sorted), `requester`, `requesterName`, `status` (`pending`/`accepted`), `createdAt` | members (see rules) | members |
| `nudges/{fromUid}_{toUid}` | `from`, `to`, `lastSentAt` | Cloud Function only | `from` |

- `pairId` = the two uids sorted ascending and joined with `_`.
- Friend codes: `MG-` + 4 characters from `23456789ABCDEFGHJKLMNPQRSTUVWXYZ`
  (no 0/O/1/I). Clients normalise input to upper case and add `MG-` if missing.
- Private habits are never shown to friends. They are in `backups/{uid}` if the user turned the backup on.
- `publicHabits` holds only habits the
  user marked public; their `done` is for `day`.

## Rules (must hold; tested against the emulator)

- Nothing is readable or writable when signed out.
- `users/{uid}`, `status/{uid}`, `tokens/{uid}`: only `uid` writes its own doc,
  with field and type validation; no other fields.
- `friendships`: create only by a member, as `requester`, with
  `status == 'pending'`, both members distinct, doc id == pairId, and no
  existing doc. Update only by the non-requester member, only `status`
  pending → accepted. Delete by either member (decline, cancel, unfriend).
  Members may `list` friendships where `members` array-contains their uid.
- A friend's `status` and `users` doc are readable only while an accepted
  friendship exists (`users` also while a request between the two is pending).
- `nudges`: no client writes at all.

## Cloud Functions (callable, region europe-west1)

- `sendNudge({to})` → `{result, retryAt?}` where `result` is one of
  `sent`, `cooldown`, `friendDone`, `notFriends`, `noDevices`.
  Checks auth, an accepted friendship, that the friend's `status.todayDone`
  is false for the friend's `day`, and a **4-hour cooldown per (from, to)
  pair** in a transaction on `nudges/{from}_{to}`; extra calls inside the
  window return `cooldown` with `retryAt` and send nothing. Sends an FCM
  notification (title "<name> nudged you", body "Your routine is waiting.")
  to every token in `tokens/{to}`, data `{type: 'nudge', from}`; removes
  tokens FCM reports as invalid. `noDevices` still starts the cooldown.
  Android notification channel: `friend_nudges` (the app creates it at start).
  `retryAt` is epoch milliseconds.
- `deleteAccount()` → `{ok: true}`. Deletes `users`, `codes`, `status`,
  `tokens`, `backups` of the caller, every friendship containing the caller, every nudge
  from/to the caller, then the Auth user.

## App notification ids

Nudges shown while the app is in the foreground use local-notification ids
60000–60999 (habit reminders ≥ 100000, evening 50000–50006).
