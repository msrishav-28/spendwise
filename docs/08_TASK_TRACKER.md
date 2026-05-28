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
- [ ] [needs Flutter] Install SDK; `cd budget && flutter pub get`.
- [ ] [needs Flutter] `dart run build_runner build --delete-conflicting-outputs`.
- [ ] [needs Flutter] `flutter analyze` — record baseline issue count.
- [ ] [needs Flutter] `flutter build web --release` + `flutter build apk --debug` → green.
- [ ] Capture must-not-break checklist into `09_TESTING_AND_REGRESSION.md`.

## Phase 1 — Supabase project + Auth + Vercel pipeline
- [ ] [needs user] Create Supabase project (URL/anon key; service key server-side).
- [ ] [needs user] Create Vercel project (+ domain); add Google OAuth client (our GCP).
- [ ] Author `supabase/migrations/00_profiles.sql` (+ RLS + test). *(can start now)*
- [ ] Add `supabase_flutter` to `pubspec.yaml`.
- [ ] `lib/social/supabaseConfig.dart` + `.example` (env via `--dart-define`).
- [ ] Supabase Auth (email + Google); create `profiles` row on signup.
- [ ] Feature-flag social login; personal features usable logged-out.
- [ ] `vercel.json` (SPA rewrite, headers) + `.github/workflows/deploy-web.yml`. *(can start now)*
- [ ] Deploy baseline app to Vercel; verify pipeline; regression green.

## Phase 2 — Personal data: Supabase = cloud truth (Drift cache)
- [ ] `supabase/migrations/02_personal.sql`: mirror tables (wallets, categories,
      transactions, budgets, category_budget_limits, associated_titles,
      scanner_templates, objectives, delete_log) + `user_id` + owner-only RLS + tests. *(can start now)*
- [ ] `lib/social/repository/personalSync.dart`: push (`getAllNewX` + delete logs →
      upsert) / pull (changed rows → `processSyncLogs`); reuse `syncClient.dart` logic.
- [ ] First-login migration: push existing local DB up once.
- [ ] Optional Realtime on own rows for live multi-device.
- [ ] Retire Google-Drive auto-sync; keep manual export/import.
- [ ] Route Firestore shared-budgets to new system; remove `firebase_*` +
      `recaptcha_enterprise_flutter` once unused.
- [ ] E2E: device A ⇄ device B/web; offline edit reconciles; regression green.

## Phase 3 — Rebrand to Spendwise
- [ ] Decide Dart package rename (default keep `budget`) — log ADR.
- [ ] `web/manifest.json`, `web/index.html` title, favicons/icons → Spendwise.
- [ ] `main.dart` MaterialApp title/keys; `premiumPage.dart` product IDs + Play URLs.
- [ ] Android `applicationId com.spendwise.app`, label, deep-link host; iOS bundle id.
- [ ] Classify all `grep -i cashew lib/` hits → display vs stored-key; change copy; shim keys.
- [ ] Build/deploy as Spendwise (web + mobile); upgrade keeps data; regression green.

## Phase 4 — Social core (friends & groups)
- [ ] Migrations + RLS + tests: `profiles` (if not in P1), `friendships`, `groups`, `group_members`.
- [ ] Models: Profile, Friend, Group, GroupMember.
- [ ] `socialRepository.dart` (CRUD + streams); `socialMirror.dart` (Drift) + outbox.
- [ ] Realtime membership/group updates.
- [ ] UI: FriendsPage, GroupsListPage, GroupDetailsPage shells (Cashew design).
- [ ] Invite via app-links deep link + `send_invite` Edge fn.
- [ ] Empty/loading/error states on every page.
- [ ] E2E: two devices friend + create/join group; RLS verified; offline read works.

## Phase 5 — Shared expenses + split engine + bridge
- [ ] `splitEngine.dart`: equal/exact/percent/shares/adjustment/itemized (int minor units).
- [ ] Unit + property tests: `Σ owed == total` for all modes/inputs.
- [ ] Migrations + RLS: `shared_expenses`, `expense_splits`, `expense_payers`.
- [ ] Sum-to-total trigger + test.
- [ ] AddSharedExpensePage (reuse `selectAmount` + `billSplitter` for itemized).
- [ ] Multi-payer; multi-currency expense (reuse `currencyFunctions`).
- [ ] Bridge: payer local `Transaction` + nullable `sharedExpenseId` (additive Drift migration).
- [ ] Edit/delete reconciles linked local transaction.
- [ ] E2E: each split mode; reciprocal balances; personal ledger reflects.

## Phase 6 — Balances, settle-up, simplify, activity, extras
- [ ] `group_balances` view/RPC; per-friend; per-currency; `balanceCalculator.dart` + tests.
- [ ] SettleUpPage (full/partial) → `settlements` (+RLS).
- [ ] `simplify_group_debts` RPC + client mirror + tests.
- [ ] Activity feed + `activity` writes; comments (`expense_comments`).
- [ ] Receipts → Supabase Storage `receipts` (reuse `uploadAttachment`).
- [ ] Notifications: `notify_activity` Edge fn + local notifications.
- [ ] Recurring shared expenses via `upcomingTransactionsFunctions`.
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

### Change log
- `2026-05-28` — Suite created; baseline committed; fabricated docs removed.
- `2026-05-28` — Plan approved (Flutter web PWA + mobile; Supabase cloud source of
  truth + Drift cache; full Firebase removal; Vercel). Docs realigned. Phase 0
  doc-alignment in progress; toolchain steps blocked on Flutter install.
