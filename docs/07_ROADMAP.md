# 07 — Roadmap

Phased so that **every phase ends with a buildable, non-regressed app**. Each
phase has an exit criterion gated by the regression checklist
([`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md)). Granular tasks:
[`08_TASK_TRACKER.md`](08_TASK_TRACKER.md).

> No estimates are promised as deadlines — they're relative effort only. Nothing
> below is started.

---

## Phase 0 — Foundation & safety ✅ (in progress)
**Goal:** a safe, validated starting line.
- [x] Full code+docs audit (this suite).
- [x] `git init` + baseline commit of untouched Cashew.
- [x] Replace fabricated docs with this grounded suite.
- [ ] Confirm the toolchain: install Flutter SDK, `flutter pub get`,
      `flutter analyze`, `flutter build apk --debug` — establish a **green
      baseline build** before changing code. (Blocker if it doesn't build.)
- [ ] Record the must-not-break regression checklist from the running app.

**Exit:** app builds and runs from baseline; checklist captured.

---

## Phase 1 — Own the backend & identity
**Goal:** the app no longer depends on the upstream author's infrastructure.
- Create our **Supabase** project (Auth + empty schema) and our **GCP/Firebase**
  project for Google Sign-In (needed by legacy Drive sync until retired).
- Add `supabase_flutter` dependency + `lib/social/supabaseConfig.dart`
  (env-injected, no hardcoded secrets).
- Register our app's signing-cert SHA-1 so Google Sign-In actually works.
- Implement Supabase Auth (email + Google) behind a feature flag; personal
  features remain usable without login.

**Exit:** a user can create a Spendwise account and log in against our Supabase;
all existing Cashew features still pass the checklist; no upstream-project
dependency for new auth.

---

## Phase 2 — Rebrand to Spendwise
**Goal:** ship-able identity. Follow [`06_REBRAND_PLAN.md`](06_REBRAND_PLAN.md).
- App id, label, bundle id, deep-link host, MaterialApp title/keys.
- Reclassify the 46 brand strings (display vs stored-key) and change safely.
- New IAP product IDs (wire to new store listings later).
- Replace upstream README.

**Exit:** app builds/installs as **Spendwise** under `com.spendwise.app`; login &
existing features work; no data loss for a user upgrading (stored keys preserved).

---

## Phase 3 — Social core (friends & groups)
**Goal:** the relationship graph.
- Supabase schema migrations: `profiles`, `friendships`, `groups`,
  `group_members` + RLS + RLS tests.
- Dart models + `SocialRepository` + Drift mirror tables + offline outbox.
- UI: FriendsPage, GroupsListPage, GroupDetailsPage (shells), invites via deep
  link, Realtime membership updates.

**Exit:** two real devices can friend each other and create/join a shared group,
enforced by RLS; offline view works.

---

## Phase 4 — Shared expenses & split engine
**Goal:** the heart of Splitwise.
- `splitEngine.dart` (all 6 modes) + property tests (`Σ owed == total`).
- Supabase `shared_expenses`, `expense_splits`, `expense_payers` + balance
  invariant trigger + RLS.
- AddSharedExpensePage reusing `selectAmount`/`billSplitter`.
- **Personal-ledger bridge:** payer's local `Transaction` + `sharedExpenseId`
  link; balances surfaced via credit/debt.

**Exit:** add an expense in any split mode; reciprocal balances correct on both
devices; payer's personal ledger/budgets reflect it; edit/delete reconciles.

---

## Phase 5 — Balances, settle-up, simplify, activity
**Goal:** close the loop.
- `group_balances` view/RPC + `balanceCalculator.dart`.
- SettleUpPage (full/partial) → `settlements`.
- `simplify_group_debts` RPC + client mirror.
- Activity feed + comments; notifications via `notify_activity` + local notifs.
- Receipts via Supabase Storage.

**Exit:** full balance lifecycle works end-to-end across devices, multi-currency,
with activity log and settle-up reflected in personal ledgers.

---

## Phase 6 — Hardening & ship
**Goal:** production quality.
- Security pass (RLS coverage tests, secret hygiene, premium server validation
  decision), performance pass, remove stray `print()`s / fix the transparent
  release `ErrorWidget`, accessibility/empty/loading/error states on new pages.
- Store listings, privacy policy, deep-link verification files, release signing.
- Beta with real users.

**Exit:** signed release builds; passes full regression + new-feature E2E; store-ready.

---

## Later / optional (post-launch)
- Migrate **personal** sync from Google Drive → Supabase (then retire Firebase
  entirely and delete `firebaseAuthGlobal.dart`/`shareBudget.dart` — *only after*
  this, not before).
- Real payment-rail settle-up (UPI/PayPal).
- Receipt OCR, advanced reports, recurring-shared automation polish.
- Refactor god-files (`tables.dart`, `addTransactionPage.dart`) opportunistically.
