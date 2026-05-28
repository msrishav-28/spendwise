# 07 — Roadmap

Mirrors the approved build plan. Phased so **every phase ends buildable and
non-regressed** (gated by [`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md)).
Granular tasks: [`08_TASK_TRACKER.md`](08_TASK_TRACKER.md). Effort is relative, not
a deadline. Nothing below is built yet.

---

## Phase 0 — Align docs + green baseline
- [x] Audit; git baseline commit; grounded `docs/` suite.
- [~] Align docs to the locked decisions (web-PWA/Vercel, Supabase-as-source-of-
      truth, full Firebase removal) — this update.
- [ ] Toolchain: install Flutter; `flutter pub get`; `build_runner build`;
      `flutter analyze` (record baseline); `flutter build web --release` +
      `flutter build apk --debug` → green builds.
- [ ] Capture the must-not-break regression checklist.

**Exit:** web + apk build green; docs aligned; checklist captured.

## Phase 1 — Supabase project + Auth + Vercel pipeline
- Create owned Supabase project + Vercel project (user-provided).
- Add `supabase_flutter`; `lib/social/supabaseConfig.dart` (env via `--dart-define`).
- Supabase Auth (email + Google); `profiles` table + RLS.
- Auth UI behind a feature flag; personal features usable logged-out.
- **Vercel CD:** GitHub Action builds Flutter web → deploys `budget/build/web`;
  `vercel.json` SPA rewrite. Deploy the baseline app first to prove the pipeline.

**Exit:** baseline app live on Vercel; account creation works against our Supabase;
existing features pass the checklist.

## Phase 2 — Personal data: Supabase = cloud truth (Drift cache)
- Postgres personal mirror tables (per Drift entity) + owner-only RLS + tests.
- `personalSync.dart`: repurpose the delta-sync engine (push `getAllNewX` + delete
  logs; pull → `processSyncLogs`) against Supabase.
- First-login migration (push existing local DB up once).
- Retire Google-Drive auto-sync (keep manual export/import).
- Begin Firebase teardown (route Firestore shared-budgets to the new system; then
  remove `firebase_*` + `recaptcha_enterprise_flutter`).

**Exit:** edit on device A appears on device B/web; offline edits reconcile; no
Drive/Firebase dependency for personal sync; checklist green.

## Phase 3 — Rebrand Cashew → Spendwise
- Web/PWA assets (`web/manifest.json`, `index.html`, icons), MaterialApp
  title/keys, app id `com.spendwise.app`, label, deep-link host, IAP product IDs.
- Classify the 46 brand strings (display vs stored-key); change copy, shim keys.

**Exit:** builds/deploys as Spendwise on web + mobile; upgrade preserves data.

## Phase 4 — Social core (friends & groups)
- Migrations + RLS + tests: `friendships`, `groups`, `group_members`.
- Models + `SocialRepository` + Drift mirror + outbox + Realtime.
- UI shells (Cashew design): Friends, GroupsList, GroupDetails; invite via deep link.

**Exit:** two devices friend + create/join a group (RLS-enforced); offline read works.

## Phase 5 — Shared expenses + split engine + ledger bridge
- `splitEngine.dart` (all 6 modes, integer minor units) + property tests.
- Migrations + RLS: `shared_expenses`, `expense_splits`, `expense_payers` +
  sum-to-total trigger.
- AddSharedExpensePage (reuse `selectAmount` + `billSplitter`).
- Bridge: payer local `Transaction` + nullable `sharedExpenseId`; net via credit/debt.

**Exit:** any split mode; reciprocal balances correct cross-device; personal ledger
reflects; edit/delete reconciles.

## Phase 6 — Balances, settle-up, simplify, activity, extras
- `group_balances` view/RPC + `balanceCalculator.dart`; per-currency.
- SettleUpPage; `simplify_group_debts` RPC; activity feed + comments; receipts
  (Supabase Storage); notifications; recurring shared expenses; CSV export.

**Exit:** full lifecycle across devices, multi-currency, reflected in personal ledgers.

## Phase 7 — Hardening & ship
- RLS coverage tests (no cross-user leakage) — release-blocking.
- Secret hygiene; premium server-validation decision; fix transparent release
  `ErrorWidget`; remove stray `print()`s; perf + a11y on new pages.
- Web: production Vercel domain + PWA polish + deep-link verification files.
- Mobile: release signing + store listings + IAP + privacy policy.

**Exit:** signed mobile releases + production web PWA; full regression + E2E pass.

---

## Later / optional (post-launch)
- Web push / Stripe-based web monetization (since native push/IAP are mobile-only).
- Receipt OCR, advanced reports, recurring-shared automation polish.
- Opportunistic refactor of god-files (`tables.dart`, `addTransactionPage.dart`).
