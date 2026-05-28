# 08 — Task Tracker (living document)

This is the operational checklist. **Update it as you work** — flip a box only
when the work is in the code **and** validated. Don't batch "done"s.

**Status legend:** `[ ]` todo · `[~]` in progress · `[x]` done & validated ·
`[!]` blocked (note why).

**Discipline:** one logical change → one commit → tick the box in the same
commit. If reality diverges from the plan, fix the doc, don't silently drift.

---

## Phase 0 — Foundation & safety
- [x] Audit codebase vs docs; prove docs were fabricated.
- [x] `git init` + baseline commit of untouched Cashew.
- [x] Author grounded `docs/` suite.
- [x] Delete fabricated root + `ARCHIVE/` docs (recoverable via baseline commit).
- [ ] Install Flutter SDK; `cd budget && flutter pub get`.
- [ ] `flutter analyze` — record current warning/error count as baseline.
- [ ] `dart run build_runner build` (Drift codegen) succeeds.
- [ ] `flutter build apk --debug` succeeds → **green baseline**.
- [ ] Run app; capture must-not-break checklist into `09_TESTING_AND_REGRESSION.md`.

## Phase 1 — Own the backend & identity
- [ ] Create Supabase project (record ref/URL/anon key; service key stored server-side only).
- [ ] Create our GCP/Firebase project; register debug + release signing SHA-1.
- [ ] Add `supabase_flutter` to `pubspec.yaml`; `flutter pub get`.
- [ ] `lib/social/supabaseConfig.dart` — client init via `--dart-define`; add `.example`.
- [ ] Replace `firebase_options.dart` + `google-services.json` with our project's config.
- [ ] Verify Google Sign-In + Drive sync still work under our project (don't regress).
- [ ] Supabase Auth: email/password + Google; `profiles` row on signup.
- [ ] Feature-flag the social login; personal features usable logged-out.
- [ ] Commit; regression checklist passes.

## Phase 2 — Rebrand to Spendwise
- [ ] Decide Dart package rename (default: keep `budget`) — log ADR.
- [ ] `applicationId` → `com.spendwise.app`; iOS bundle id; remove gradle `// TODO`.
- [ ] `AndroidManifest.xml`: label, package, deep-link host → spendwise.app.
- [ ] iOS `Info.plist`: display name + bundle id.
- [ ] `main.dart`: MaterialApp `title` + keys → Spendwise.
- [ ] `premiumPage.dart`: product IDs + Play URLs → `spendwise.pro.*`.
- [ ] Classify all `grep -i cashew lib/` hits → display vs stored-key.
- [ ] Change display copy; shim/keep stored keys (no data loss on upgrade).
- [ ] Replace `README.md` (Spendwise + link to docs/).
- [ ] Build/install as Spendwise; verify upgrade keeps existing data; regression passes.

## Phase 3 — Social core (friends & groups)
- [ ] Migration: `profiles` (+RLS) — write & test policies.
- [ ] Migration: `friendships` (+RLS, canonical-order constraint) — test.
- [ ] Migration: `groups`, `group_members` (+RLS member-scoped) — test.
- [ ] Dart models: Profile, Friend, Group, GroupMember.
- [ ] `SocialRepository`: friends/groups CRUD + streams.
- [ ] Drift mirror tables (`socialMirror.dart`) + offline outbox.
- [ ] Realtime subscription for membership/group changes.
- [ ] UI: FriendsPage, GroupsListPage, GroupDetailsPage shells (Cashew design).
- [ ] Invite flow via existing app-links deep link + `send_invite` Edge fn.
- [ ] Empty/loading/error states on every new page.
- [ ] E2E: two devices friend + create/join group; RLS verified; offline read works.

## Phase 4 — Shared expenses & split engine
- [ ] `splitEngine.dart`: equal/exact/percent/shares/adjustment/itemized (int minor units).
- [ ] Unit + property tests: `Σ owed == total` for all modes/inputs.
- [ ] Migration: `shared_expenses`, `expense_splits`, `expense_payers` (+RLS).
- [ ] Balance-invariant trigger (splits sum to total) + test.
- [ ] AddSharedExpensePage reusing `selectAmount` + `billSplitter` for itemized.
- [ ] Multi-payer entry; multi-currency expense (reuse `currencyFunctions`).
- [ ] **Bridge:** payer local `Transaction` + add nullable `sharedExpenseId` (additive Drift migration).
- [ ] Edit/delete expense reconciles linked local transaction.
- [ ] E2E: each split mode; reciprocal balances correct; personal ledger reflects.

## Phase 5 — Balances, settle-up, simplify, activity
- [ ] `group_balances` view/RPC; per-friend balances; per-currency.
- [ ] `balanceCalculator.dart` (client) + tests.
- [ ] SettleUpPage (full/partial) → `settlements` (+RLS).
- [ ] `simplify_group_debts` RPC + client mirror + tests.
- [ ] Activity feed page + `activity` writes; comments (`expense_comments`).
- [ ] Receipts → Supabase Storage `receipts` bucket (reuse `uploadAttachment`).
- [ ] Notifications: `notify_activity` Edge fn + local notifications.
- [ ] Recurring shared expenses via `upcomingTransactionsFunctions`.
- [ ] CSV export of group/settle report (reuse `exportCSV`).
- [ ] E2E: full lifecycle across devices, multi-currency, settle reflected in ledgers.

## Phase 6 — Hardening & ship
- [ ] RLS coverage tests (no cross-user leakage) — sign-off required.
- [ ] Secret hygiene audit; decide premium server-side validation.
- [ ] Remove/guard stray `print()`s; fix transparent release `ErrorWidget` (`main.dart:143–146`).
- [ ] Performance pass (Realtime sub lifecycle, list virtualization on social pages).
- [ ] Accessibility + responsive check on new pages.
- [ ] Store listings, privacy policy, deep-link verification files.
- [ ] Release signing config (`key.properties` + keystore, kept out of git).
- [ ] Signed release build; beta with real users.

## Cross-cutting / continuous
- [ ] Keep regression checklist green at every phase boundary.
- [ ] Update `10_DECISIONS_AND_RISKS.md` whenever a non-obvious choice is made.
- [ ] No new design tokens; reuse Cashew components (`11_CONVENTIONS.md`).

---

### Change log
- `2026-05-28` — Suite created; baseline committed; fabricated docs removed.
  Phase 0 items 1–4 done; awaiting toolchain to establish green build.
