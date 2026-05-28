# 09 — Testing, Validation & Regression

The prime directive is **don't break Cashew**. This doc defines how we prove that
at every step.

## Toolchain commands (run from `budget/`)

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # Drift codegen
flutter analyze                                             # static analysis
flutter test                                                # unit/widget tests
flutter build apk --debug                                   # build sanity
flutter run                                                 # manual smoke
```

> NOTE: the dev environment used for the audit did **not** have Flutter on PATH,
> so no build/analyze/test has been run yet. **Phase 0 must establish a green
> baseline build before any code change.** Record the baseline `flutter analyze`
> output so we can tell new issues from pre-existing ones.

## Test layers

1. **Pure logic unit tests (highest value, add first).**
   - `splitEngine.dart` — every mode; **property test**: for random
     totals/participants, `Σ owed == total` exactly (integer minor units).
   - `balanceCalculator.dart` — netting + debt simplification correctness
     (simplified set must preserve every pairwise net within a currency).
   - Currency/rounding helpers.
2. **Repository tests** — `SocialRepository` against a local Supabase (CLI) or a
   fake; verify CRUD + offline outbox flush + idempotent upserts.
3. **RLS security tests (non-negotiable).** Using two test users, assert:
   - User B **cannot** read User A's groups/expenses/profiles they don't share.
   - Non-members get zero rows from every social table.
   - A removed member loses access.
   A failure here is a data-leak of financial info → treat as release-blocking.
4. **Widget tests** for new social pages — empty/loading/error states render.
5. **Migration tests** — Drift additive migration upgrades a populated old DB
   without data loss; Supabase migrations apply cleanly forward.

## Must-not-break regression checklist (capture real results in Phase 0)

Run these manually after every phase; all must still work:

- [ ] App launches (cold start) without crash; first frame renders.
- [ ] Create/edit/delete a **transaction**; amount math correct.
- [ ] Create a **wallet/account**, switch wallets, multi-currency totals correct.
- [ ] Create/edit a **budget**; spent/remaining correct; shared-budget screens open.
- [ ] **Categories** add/edit/reorder; icons render.
- [ ] **Objectives** (incl. loan objectives) create + progress.
- [ ] **Credit/debt** transactions create and net correctly.
- [ ] **Local bill-splitter** still works (we extend it, not replace it).
- [ ] Home **dashboard** charts (pie, line, heatmap, net worth) render with data.
- [ ] **CSV import/export** round-trips.
- [ ] **Search / filters** on transactions.
- [ ] **Recurring / upcoming** transactions fire.
- [ ] **Supabase sign-in + cloud sync** (replaces Google-Drive sync from Phase 2);
      data round-trips across two devices/browsers on one account.
- [ ] **Manual export/import** (`exportDB.dart`) still works as local backup.
- [ ] **Biometric lock** gates entry.
- [ ] **Language switching** works; no missing-key crashes.
- [ ] **Premium** screen + entitlement state unchanged.
- [ ] **Home-screen widgets** still update.
- [ ] App resumes from background without data loss.

## Data-safety gates (specific to this project)

- **No destructive Drift migrations.** Only additive columns/tables; never
  reorder/rename existing migration steps in `schema_versions.dart`. Test upgrade
  from a real populated DB.
- **No silent rename of stored keys / backup filename prefixes** during rebrand
  (see [`06_REBRAND_PLAN.md`](06_REBRAND_PLAN.md)).
- **RLS before data.** Never create a social table without its RLS policy and
  test in the same migration/PR.
- **Secrets never committed.** CI/`grep` check for `AIza`, service-role keys,
  `.env` before each commit.

## Web / PWA / Vercel verification (from Phase 1)

- `flutter build web --release --web-renderer canvaskit --no-tree-shake-icons`
  succeeds; `budget/build/web` deploys to a Vercel preview on every push.
- App loads on the Vercel URL; SPA deep routes resolve (rewrite to `/index.html`).
- **PWA:** installable (manifest + service worker); loads **offline** (cached
  shell + local Drift/IndexedDB data); `sql-wasm.wasm` served with correct headers.
- Supabase config is injected at build via `--dart-define` (no secrets in the bundle
  beyond the public anon key).
- Mobile-only features are absent (not broken) on web — confirm graceful `kIsWeb`
  degradation, no console errors.

## CI (to set up in Phase 1)

GitHub Actions on every push: `flutter pub get` → `build_runner` → `analyze` →
`test` → `build apk --debug` → `build web --release` → deploy `build/web` to
Vercel. RLS tests run against an ephemeral Supabase.

## Definition of "validated" (what lets you tick a box)

A task is done only when: code merged, relevant tests pass, `flutter analyze`
shows no **new** errors, the affected regression items still pass, and (for
social/data tasks) the RLS/migration tests pass.
