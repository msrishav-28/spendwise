# 03 — Target Architecture

> Supersedes the earlier "keep local-first + Google Drive sync, migrate personal
> later" draft. Locked decisions: **single Flutter codebase → Web PWA on Vercel +
> mobile**; **Supabase is the cloud source of truth for personal AND social
> data**; **Drift/IndexedDB is the local offline cache** the UI reads/writes;
> **Firebase is removed entirely**. See the approved build plan and
> [`10_DECISIONS_AND_RISKS.md`](10_DECISIONS_AND_RISKS.md).

## Guiding constraint

**The UI keeps reading/writing the local Drift database (no rewrite of ~113K LOC).
Supabase becomes the durable, multi-device source of truth behind it.** A sync
service mirrors Drift ⇄ Supabase, replacing the old Google-Drive sync. The app
still works **offline** (PWA + local Drift); the network is needed to *sync* and
for *social* features, not to use personal finance.

## High-level picture

```
        Flutter app (Web PWA on Vercel + Android/iOS — ONE codebase)
  UI: existing Cashew screens (unchanged)        New social screens (lib/social/pages)
        │ reads/writes                                  │
        ▼                                               ▼
  Drift FinanceDatabase (local offline cache) ── socialMirror (Drift, offline cache)
        │   delta sync (repurposed engine)              │  Realtime + fetch
        ▼                                               ▼
  ┌──────────────────────────── Supabase (owned) ─────────────────────────────┐
  │ Auth (email + Google) · Postgres + RLS · Realtime · Storage · Edge fns      │
  │  personal mirror tables (owner-only RLS)   social tables (group-scoped RLS)  │
  └──────────────────────────────────────────────────────────────────────────────┘
```

## Domains

### Personal domain — Drift cache, Supabase truth
- The UI continues to call `database.xxx()` against the local Drift
  `FinanceDatabase`. **Call sites do not change.**
- A new **`personalSync`** service makes Supabase the cloud system of record:
  - **Push:** the existing delta queries `getAllNewWallets/Categories/Budgets/
    CategoryBudgetLimits/Transactions/AssociatedTitles/ScannerTemplates/Objectives
    (lastSynced)` + `getAllNewDeleteLogs(lastSynced)` → `upsert`/soft-delete into
    Supabase (scoped to `user_id`).
  - **Pull:** Supabase rows changed since `lastSynced` → build `SyncLog`s →
    `database.processSyncLogs(...)` (the **existing** apply path).
  - This **repurposes the proven Google-Drive sync engine** in
    `lib/struct/syncClient.dart`; only the transport changes (Drive → Supabase).
- **Google-Drive auto-sync is retired** once Supabase parity is verified. Manual
  export/import (`exportDB.dart`) is kept as a local backup convenience.

### Social domain — Supabase truth, Drift mirror
- Authoritative store is **Supabase Postgres** (groups, members, friendships,
  shared expenses, splits, settlements, comments, activity), group-scoped RLS.
- `SocialRepository` wraps the Supabase client; a **Drift mirror**
  (`socialMirror.dart`) caches social data for offline display; writes go to
  Supabase and the mirror updates from Realtime + fetch; an **outbox** queues
  offline writes.

## The bridge: shared expense → personal ledger

When a shared expense is created:
1. The expense + splits are written to **Supabase** (visible to group members via RLS).
2. The **payer** gets a normal local Drift **`Transaction`** for the amount they
   actually paid (their real cash outflow) — so budgets, net worth, reports stay
   correct — linked via a new nullable **`sharedExpenseId`** column (additive
   Drift migration).
3. **Net "who owes whom"** is *derived* (not duplicated) and surfaced through
   Cashew's existing **credit/debt** model (`tables.dart:48–54`) + loan objectives.

> Source-of-truth rule: **Supabase owns "who owes whom"; the local Drift
> transaction owns "what left my wallet".** Never store the same editable money
> fact as two independent copies.

## Auth model
- **Supabase Auth** is the only identity provider (email/password + Google OAuth).
- Personal features are fully usable **offline / logged-out** against local Drift.
  On first login the local DB is bound to the account and pushed up once
  (first-login migration); thereafter sync keeps devices consistent.
- **Firebase Auth + Firestore are removed.** The legacy Firestore "shared budgets"
  feature is superseded by the new social layer; its code paths are routed to the
  new system, then `firebase_*` deps + `recaptcha_enterprise_flutter` are deleted
  once nothing imports them.

## Offline & conflict strategy
- **Reads:** always from the local Drift cache; refresh + subscribe (Realtime)
  when online.
- **Writes offline:** applied to Drift immediately; queued (delete-logs +
  `dateTimeModified` for personal; outbox for social) and flushed on reconnect.
  Idempotent via stable PKs / `upsert`.
- **Conflicts:** last-write-wins on `dateTimeModified`/`updated_at` (the model the
  existing sync engine already assumes). Monetary invariants (a split sums to the
  expense total) are enforced **server-side** by a Postgres trigger.

## Web / PWA / Vercel
- Cashew already ships a Flutter Web PWA target (`budget/web/` with
  `index.html`, `manifest.json`, service worker, `sql-wasm.wasm`). We **keep** it
  and change the host: build `flutter build web --release --web-renderer canvaskit
  --no-tree-shake-icons` → deploy the static `budget/build/web` to **Vercel**
  (`vercel.json` SPA rewrite to `/index.html`; `--dart-define` injects Supabase
  config at build; GitHub Action builds + deploys, since Vercel's image lacks
  Flutter).
- The same codebase still builds Android/iOS. Mobile-only features (auto-import
  notification listener, home widgets, native biometrics/IAP, push) remain
  `kIsWeb`-gated and simply absent on web (already the case in Cashew).

## Configuration & secrets
- `SUPABASE_URL` / `SUPABASE_ANON_KEY` injected via `--dart-define`, read in a
  single `lib/social/supabaseConfig.dart` (+ committed `.example`). Anon key is
  public-by-design — **RLS is the real boundary**. Service-role key is server-only
  (Edge Functions / CI). `.gitignore` blocks `supabase_config.dart` / `.env`.

## New code layout (additive — do not bloat god-files)
```
budget/lib/social/
  supabaseConfig.dart
  models/        Profile, Friend, Group, GroupMember, SharedExpense, Split, Settlement, Activity
  repository/    personalSync.dart, socialRepository.dart, splitEngine.dart,
                 balanceCalculator.dart, outbox.dart
  pages/         FriendsPage, GroupsListPage, GroupDetailsPage, AddSharedExpensePage,
                 SettleUpPage, ExpenseDetailsPage
budget/lib/database/socialMirror.dart   # Drift mirror tables (additive schema bump)
budget/supabase/migrations/*.sql        # forward-only, each with RLS + test
vercel.json + .github/workflows/deploy-web.yml
```
The only edits to existing files are **additive** (a nav entry, the nullable
`sharedExpenseId` column, a settings feature-flag, swapping the sync transport in
`syncClient.dart`).
