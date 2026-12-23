# MorningGlory 1.5: how hard a limit is to change

**In one line:** the preset says how much you allow, and the new strictness says how hard it is to back out.

## Three levels, chosen per limit
1. **Flexible:** change it any time. This is how every limit works today.
2. **Firm:** an easier change waits until midnight. 20 pushups for 5 more minutes still works.
3. **Locked:** no extra minutes. An easier change needs 50 pushups on camera, and then works at once.

## Rules
- "Easier" means more minutes or opens, fewer blocked hours, removing an app or site, turning off "asks why", lowering the strictness, or deleting the limit.
- Stricter changes always work at once. A change that is both counts as easier.
- A waiting change (Firm, or Locked without pushups) shows on the limit as "From tomorrow: ...", with **Cancel**.
- **Undo** right after adding a limit still works, so a mistaken tap doesn't trap you.
- If you can't do pushups (injury, broken camera), a Locked change goes through after 3 days instead.

## What you see
- Every limit shows both: "Balanced · Flexible", "Block · Locked". Your own rules show as "Custom · Firm".
- Setup stays at two taps, because each preset brings a strictness: Light and Balanced are Flexible, Strict and Block are Firm.
- You choose Locked yourself, with a short explanation first. Limits you already have stay Flexible.

## Limits of this
- It can't stop you from turning off Accessibility, changing the date or uninstalling the app.
- A website block covers only the sites you list, in supported browsers. Only Chrome is confirmed so far.

## How I'd build it
1. A tested function decides whether a change is easier. Presets, editor, delete and weekly review all go through it.
2. The app applies a waiting change the first time it is opened after midnight. Until then the old limit stays.
3. The 50 pushups reuse the existing pushup camera screen.
4. Finish and merge 1.4 first. Then build 1.5.0 on its own branch and test it on your phone.
