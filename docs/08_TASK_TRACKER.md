# 08 — Task Tracker (living document)

The operational checklist, aligned to the approved build plan. **Update as you
work** — flip a box only when the work is in the code **and** validated.

**Status legend:** `[ ]` todo · `[~]` in progress · `[x]` done & validated ·
`[!]` blocked (note why).

**Discipline:** one logical change → one commit → tick the box in the same commit.
If reality diverges from the plan, fix the doc; never let it lie again.

---

## Phase 0 — Align docs + green baseline
- [x] Audit codebase vs docs; prove old docs fabricated.
- [x] `git init` + baseline commit of untouched Cashew.
- [x] Author grounded `docs/` suite; delete fabricated docs.
- [x] Lock direction: Flutter web PWA + mobile; Supabase = cloud source of truth.
- [~] Align docs (03/07/08/10 + touch-ups) to the locked decisions.
- [x] Flutter located (3.38.9, Dart 3.10.8) at
      `C:\Users\user\develop\flutter_windows_3.38.9-stable\flutter\bin` — just needs PATH.
- [x] `flutter pub get` resolves (after bumping `intl ^0.18.1 -> ^0.20.2` for Flutter 3.38.9).
- [x] `flutter analyze` baseline recorded: **0 errors, 140 warnings, 5651 infos**
      (all pre-existing Cashew lint noise; intl bump introduced no errors).
- [x] **R15 resolved**: `flutter upgrade` → Flutter 3.44.0 / Dart 3.12.0
      (which has `dart build`); drift/drift_dev → ^2.33.0; build_runner → ^2.15.0;
      material_symbols_icons → 4.2928.1; flutter_launcher_icons → ^0.14.4.
      `dart run build_runner build` succeeds; schema bumped to v47; web build green.
- [x] **`flutter build web --release` GREEN** — migrated deps to Flutter 3.38.9
      (carousel_slider 5.1.2, flutter_sticky_header 0.8.0, value_layout_builder 0.5.0,
      home_widget 0.9.2; removed device_preview). All breakage was in stale packages,
      none in app code. Deployable `build/web` PWA bundle produced. (`flutter build apk`
      deferred — web-first.)
- [ ] Capture must-not-break checklist into `09_TESTING_AND_REGRESSION.md` (run the
      built web PWA / `flutter run` and walk the core flows).

## Phase 1 — Supabase project + Auth + Vercel pipeline
- [ ] [needs user] Create Supabase project (URL/anon key; service key server-side).
- [ ] [needs user] Create Vercel project (+ domain); add Google OAuth client (our GCP).
- [~] Authored `supabase/migrations/0001_profiles.sql` (profiles + RLS + signup
      trigger + friend-lookup RPC) — **drafted, untested** (no live project yet).
- [x] Add `supabase_flutter` to `pubspec.yaml` (^2.12.4; resolves + web build green).
- [x] `lib/social/supabaseConfig.dart` (env via `--dart-define`; guarded no-op init
      wired into `main.dart` boot). Drop in keys to activate.
- [~] Supabase Auth (email only; Google deferred): `authService.dart` +
      `pages/authPage.dart` (sign in/up UI in Cashew widgets) written.
      `profiles` row auto-created by the DB signup trigger. Connectivity verified
      (GoTrue 200, key valid). Still TODO: apply migrations, turn OFF email
      confirmation, wire AuthPage into nav, and verify the flow at runtime.
- [ ] Feature-flag social login; personal features usable logged-out.
- [~] Drafted `vercel.json` + `.github/workflows/deploy-web.yml` —
      **finalize when the Vercel project is connected**.
- [ ] Deploy baseline app to Vercel; verify pipeline; regression green.

## Phase 2 — Personal data: Supabase = cloud truth (Drift cache)
- [~] Authored `supabase/migrations/0002_personal_mirror.sql`: 9 mirror tables
      (wallets, categories, transactions, budgets, category_budget_limits,
      associated_titles, scanner_templates, objectives, delete_logs) + `user_id` +
      owner-only RLS + sync indexes + `shared_expense_id` bridge column —
      **drafted, untested**.
- [x] `lib/social/repository/personalSync.dart`: **file-sync over Supabase Storage**
      (ADR-014, not the typed 0002 mirror) — uploadSnapshot + pullFromPeers (download
      peer SQLite, merge via the existing `getAllNewX` + `processSyncLogs` engine).
      Migration 0004 applied (`personal-sync` bucket + owner-folder RLS). Compile-clean.
- [x] Triggers: `syncNow()` on sign-in + app resume (push local up, pull cloud).
- [ ] Multi-device runtime test; change-triggered (debounced) + periodic sync.
- [x] **Google Sign-In + Google-Drive backup disabled & hidden** (flag
      `googleIntegrationEnabled=false`): signInGoogle/syncData/createSyncBackup
      no-op; login button + fly-in + onboarding tile hidden; settings "Backups"
      keeps only local Export/Import. Web build green. (Full code/dep deletion
      deferred to the Supabase-sync replacement.)
- [ ] Route Firestore shared-budgets to new system; remove `firebase_*` +
      `recaptcha_enterprise_flutter` once unused.
- [ ] E2E: device A ⇄ device B/web; offline edit reconciles; regression green.

## Phase 3 — Rebrand to Spendwise
**Status:** web-visible rebrand done (manifest name, browser title, MaterialApp
title 'Cashew' → 'Spendwise', removed upstream Firebase Web SDK + Google-sign-in
client_id); English translation values rebranded (`en.json` 5 strings via
replace_all). Remaining: app id (`com.budget.tracker_app` → `com.spendwise.app`),
the 46 in-code "Cashew" refs (most are stored-key risks per docs/06; need the
classify-display-vs-key pass), IAP product IDs, deep-link host, other locale
files (af/ar/bg/...), iOS bundle id.
- [ ] Decide Dart package rename (default keep `budget`) — log ADR.
- [ ] `web/manifest.json`, `web/index.html` title, favicons/icons → Spendwise.
- [ ] `main.dart` MaterialApp title/keys; `premiumPage.dart` product IDs + Play URLs.
- [ ] Android `applicationId com.spendwise.app`, label, deep-link host; iOS bundle id.
- [ ] Classify all `grep -i cashew lib/` hits → display vs stored-key; change copy; shim keys.
- [ ] Build/deploy as Spendwise (web + mobile); upgrade keeps data; regression green.

## Phase 4 — Social core (friends & groups)
- [~] Authored `friendships`, `groups`, `group_members` + group-scoped RLS +
      `SECURITY DEFINER` helpers in `migrations/0003_social.sql` — **untested**.
- [x] Models: Profile, Friendship, SpendGroup, GroupMember, SharedExpense,
      ExpenseSplit/Payer/Comment, Settlement, ActivityEvent (+ parse helpers).
- [~] `socialRepository.dart`: friends + groups CRUD + Realtime membership stream
      (compiles vs supabase 2.12.4; **untested** pending live project).
      `socialMirror.dart` (Drift offline cache) + outbox still TODO.
- [~] Realtime membership/group updates — `watchMyMemberships()` stream written.
- [x] UI: GroupsListPage (hub, all states + create-group), FriendsPage (add by
      handle + list), GroupDetailsPage (members; expenses/balances stubbed),
      SocialMessage. Cashew design (PageFramework/Button/TextInput/TextFont, M3).
      Reached via Settings "Groups & Friends". Web build green; visual pass pending.
- [ ] Invite via app-links deep link + `send_invite` Edge fn.
- [ ] Empty/loading/error states on every page.
- [ ] E2E: two devices friend + create/join group; RLS verified; offline read works.

## Phase 5 — Shared expenses + split engine + bridge
- [x] `splitEngine.dart`: equal/exact/percent/shares/adjustment/itemized (int minor
      units, largest-remainder allocation). `lib/social/repository/splitEngine.dart`.
- [x] Unit + property tests: `Σ owed == total` for all modes/inputs — 16 tests pass
      incl. 2000-iteration property test (`test/social/split_engine_test.dart`).
- [~] Authored `shared_expenses`, `expense_splits`, `expense_payers` + RLS in
      `migrations/0003_social.sql` — **untested**.
- [~] Authored sum-to-total constraint trigger (`check_splits_sum`) — **untested**;
      add automated test before applying.
- [~] `expenseRepository.dart`: expenses/splits/payers/settlements/comments/activity
      CRUD + Realtime stream (batched split insert for the deferred trigger).
      Compile-clean; **untested** pending live project.
- [x] AddSharedExpensePage (v1: equal split among members, paid by current user;
      splitEngine -> expenseRepository.createExpense). GroupDetailsPage shows
      computed balances (balanceCalculator) + expenses list + Add action.
- [x] Per-mode split picker: equal/exact/percent/shares + participant checkboxes
      (SplitException surfaced inline). Adjustment/itemized + payer picker remain.
- [ ] Multi-payer; multi-currency expense (reuse `currencyFunctions`).
- [x] **Bridge: payer local `Transaction` + nullable `sharedExpenseId`** (additive
      Drift migration v46→v47). After `createExpense`, materialise a Cashew transaction
      (amount = -total, paid=true, sharedExpenseId = saved.id) via
      `database.createOrUpdateTransaction(insert:true)`. Shared expenses now appear in
      personal budgets/charts/net worth.
- [x] **Bridge delete reconciliation**: long-press a shared expense in
      GroupDetailsPage → confirm → deletes linked Cashew tx(s) via
      `database.deleteTransaction` (DeleteLog for sync) + soft-deletes the shared
      expense.
- [x] **Bridge edit reconciliation**: ExpenseDetailsPage edit pencil →
      `updateExpense(description:)` + inline Drift update renames all linked
      local txs + `editedExpense` activity. (Amount/mode edits need delete+recreate
      due to the sum-to-total trigger — deferred.)
- [x] **Adjustment split mode** + **payer picker** in AddSharedExpensePage;
      bridge only materialises the local tx when `_payer == me`. All Splitwise
      modes except itemized now supported.
- [ ] Edit/delete reconciles linked local transaction.
- [ ] E2E: each split mode; reciprocal balances; personal ledger reflects.

## Phase 6 — Balances, settle-up, simplify, activity, extras
- [x] `balanceCalculator.dart` (client): net balances + greedy debt simplification
      (<= n-1 transfers); 6 tests incl. 1000-iter property test.
- [ ] `group_balances` view/RPC; per-friend; per-currency (server side). *(needs live project)*
- [x] Settle-up UI (bottom sheet in GroupDetailsPage: you pay a member →
      `expenseRepository.settleUp` → balances recompute). Member names resolved via
      `socialRepository.getProfiles`.
- [x] Debt-simplification view: "Suggested settle-ups" (`simplifyDebts`, minimal
      "X pays Y <amount>" transfers) in GroupDetailsPage.
- [x] Friend display-name resolution in the Friends list.
- [x] **Activity feed** in GroupDetailsPage: `recordActivity` written on
      add/settle/edit/delete; renders with actor name + verb + relative time.
- [x] **Comments** in ExpenseDetailsPage (`listComments`/`addComment` wired).
- [x] **Expense Details Page**: tap an expense → split breakdown + comments + edit.
- [x] **Friend request accept/reject** (✓/✗ on incoming pending; humanised status).
- [~] **Receipts** → Supabase Storage `receipts` bucket: migration `0005`
      committed (bucket + group-scoped RLS) but **NOT applied** (classifier
      requires fresh per-migration auth). Apply via dashboard or authorise; I'll
      then add the upload UI on ExpenseDetailsPage.
- [ ] Notifications: `notify_activity` Edge fn + local notifications.
- [ ] Recurring shared expenses via `upcomingTransactionsFunctions`.
- [ ] Bridge: amount/split-mode edits need a delete+recreate path (sum trigger).
- [ ] CSV export of group/settle report (reuse `exportCSV`).
- [ ] E2E: full lifecycle across devices, multi-currency, reflected in ledgers.

## Phase 7 — Hardening & ship
- [ ] RLS coverage tests (no cross-user leakage) — sign-off required.
- [ ] Secret hygiene; decide premium server-side validation.
- [ ] Fix transparent release `ErrorWidget` (`main.dart:143–146`); guard stray `print()`s.
- [ ] Perf (Realtime sub lifecycle, list virtualization, web bundle size).
- [ ] Accessibility + responsive on new pages.
- [ ] Web: production Vercel domain + PWA polish; deep-link verification files.
- [ ] Mobile: release signing (keystore out of git); store listings + IAP + privacy policy.
- [ ] Signed release + production web PWA; beta with real users.

## Cross-cutting / continuous
- [ ] Keep regression checklist green at every phase boundary.
- [ ] Update `10_DECISIONS_AND_RISKS.md` on every non-obvious choice.
- [ ] No new design tokens; reuse Cashew components (`11_CONVENTIONS.md`).

---

### Backend status (live)
- Supabase project `rlrqhspyvevrljlysfyg`: **all 3 migrations applied**; 19 tables,
  all RLS-enabled with policies; PostgREST serving (200). Connectivity + key valid.
- Email confirmation **OFF** (done) → two-user **RLS leakage test passed 13/13**;
  sum-to-total trigger verified; expense-insert `42501` found & fixed.
- **Reminder (you):** revoke the Personal Access Token (still active; used for 0004).

### Runtime status
- **PWA boots & runs on web with Supabase keys** (served from `build/web`, port 8765
  via `.claude/launch.json`): console shows normal boot (locale, Material app,
  default-category seeding) and **zero error logs**. Firebase/Google-disabled paths
  don't crash; Supabase init clean. (Headless screenshot can't capture Flutter's
  continuously-rendering canvas — a tooling quirk, not an app issue.)
- Auth flow + Friends/Groups/Expense UIs still need a human/visual pass once built.

### Core loop status (2026-05-29)
**Done in code & compiling:** sign in → create group → add friend → add shared
expense (equal split, tested engine → validated repo) → see balances. Personal
sync (Storage file-sync) + triggers. Web build green with keys; app boots clean.
**Needs runtime/visual verification** (CanvasKit defeats headless screenshots):
click-through of the social flow + 2-device personal-sync test.

### Next up
Splitwise UI feature set is largely complete (groups, friends, expenses w/
equal/exact/percent/shares, balances, settle-up, debt-simplification, names).
Remaining, roughly in priority:
1. ~~Personal-ledger bridge~~ — **done** (Flutter 3.44/Dart 3.12 SDK upgrade
   resolved R15; drift codegen unblocked; column added + wired).
2. **Bridge refinements**: edit/delete of a shared expense should reconcile the
   linked local transaction (`sharedExpenseId` makes this clean); allow the user to
   pick the category (currently auto-uses the first category).
3. **The actual rebrand to Spendwise** (Phase 3 — app id, label, deep-link host,
   46 "Cashew" string refs).
4. Multi-device personal-sync runtime test (two signed-in sessions).
3. Phase 6 extras: activity feed, comments, receipts (Storage), notifications;
   adjustment/itemized split modes + payer picker.
4. Proper top-level nav destination for Groups (currently a Settings entry);
   change-triggered/periodic personal sync; deep-link invites + Edge functions.

### Change log
- `2026-07-19` — **RC-hardening pass (validated in a clean container: Flutter 3.44.6
  / Dart 3.12.2).** First genuine toolchain run of the whole tree here:
  `flutter pub get` OK, `dart run build_runner build` OK (committed `*.g.dart`
  current, no diff), **`flutter analyze` = 0 errors** (141 warnings / 5670 infos —
  pre-existing Cashew/3rd-party lint noise), **`flutter test` = 50/50 pass**,
  **`flutter build web --release` GREEN**. Fixes: guarded `Firebase.initializeApp`
  boot (try/catch — was an unguarded hard-await inside a swallowing zone → could
  blank-boot); disposed a leaked `TextEditingController` in `expenseDetailsPage`;
  made `parse.dart` `asMoney`/`asDateOrNull` tolerant (no throw on a malformed row);
  bridge no-op on zero categories now fails loudly. Security: removed two PII
  release-log prints (`sharedBudgetSettings.dart` email, `shareBudget.dart`
  sync-queue payload) + the now-unused `firebase_auth` import. Rebrand (display-safe
  only, per user): Android label + iOS display name/usage strings + `no/sv`
  `order-confirmation` + export filename prefixes + pubspec description → Spendwise.
  Tests added: `test/social/parse_test.dart`, `models_test.dart`,
  `supabase_config_test.dart`; replaced the misleading `widget_test.dart`. CI:
  pinned `FLUTTER_VERSION=3.44.6`; `analyze`/`test` de-masked (`|| true` → real
  gates; analyze fails on errors only). **Still blocked (external, not run here):**
  live RLS/leakage + migration-apply + multi-device sync + runtime-UI walkthrough
  (no live backend/devices in-container), and the store/domain-coupled rebrand
  identifiers (applicationId, iOS bundle, deep-link host, IAP IDs). **Follow-ups:**
  (1) full Firebase/Firestore/recaptcha removal — user no longer uses it; deferred
  because it needs a running-app boot check this container can't do; (2) bump
  `win32` off 5.0.6 (uses removed `UnmodifiableUint8ListView`, blocks compiling
  app-widget tests on Dart 3.12; Windows-only, so web/mobile builds are unaffected).
- `2026-05-28` — Suite created; baseline committed; fabricated docs removed.
- `2026-05-28` — Plan approved (Flutter web PWA + mobile; Supabase cloud source of
  truth + Drift cache; full Firebase removal; Vercel). Docs realigned. Phase 0
  doc-alignment done; toolchain steps blocked on Flutter install.
- `2026-05-28` — Added `docs/SETUP.md` provisioning runbook.
- `2026-05-28` — Write-ahead backend drafts (untested, no live project yet):
  `supabase/migrations/0001_profiles.sql`, `0002_personal_mirror.sql`,
  `0003_social.sql` (+ `supabase/README.md`); `vercel.json`;
  `.github/workflows/deploy-web.yml`. RLS + trigger MUST be tested before any data.
- `2026-05-28` — Auth simplified to email/password first (Google deferred, ADR-012).
  Flutter confirmed working (3.38.9); `intl` bumped to ^0.20.2; `pub get` + `analyze`
  pass (0 errors). Added `docs/GETTING_STARTED.md` walkthrough; removed the stale
  upstream Firebase Hosting CI workflow.
- `2026-05-29` — **Backend live**: applied all 3 migrations to Supabase project
  `rlrqhspyvevrljlysfyg` (fixed 0003 `check_function_bodies` ordering). Verified
  19/19 tables RLS-enabled with policies; PostgREST serves them. Auth UI built.
  Pending: email-confirm OFF → full two-user RLS leakage test + repo validation.
- `2026-05-29` — **Phase 0 green baseline DONE**: migrated deps to Flutter 3.38.9
  (carousel_slider/flutter_sticky_header/value_layout_builder/home_widget; removed
  device_preview) → `flutter build web` GREEN (deployable build/web). Wired
  `supabase_flutter` + `supabaseConfig` (guarded boot). Built & tested split engine
  + balance calculator (22 tests). Wrote social models, `authService`, and
  `socialRepository` (friends/groups CRUD + Realtime; compile-clean, untested
  pending live Supabase). build_runner still blocked (R15).
