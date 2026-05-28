# 03 — Target Architecture

## Guiding constraint

**Personal data stays local-first (Drift/SQLite). Supabase powers the social
layer.** The app must remain fully usable offline for personal finance; the
network is only required for shared/social features and (optionally, later)
cross-device personal sync.

## High-level picture

```
┌───────────────────────────── Flutter app (Spendwise) ─────────────────────────────┐
│                                                                                    │
│  UI (existing Cashew widgets + new social pages, same design language)             │
│        │                         │                                                 │
│        ▼                         ▼                                                 │
│  Personal domain            Social domain                                          │
│  (existing)                 (new)                                                  │
│        │                         │                                                 │
│        ▼                         ▼                                                 │
│  Drift FinanceDatabase     SocialRepository  ──────────┐                           │
│  (SQLite, offline)         (groups, friends, splits)   │                           │
│        │                         │                     │                           │
│        │                    local cache (Drift mirror tables, offline-friendly)    │
│        │                         │                     │                           │
└────────┼─────────────────────────┼─────────────────────┼──────────────────────────┘
         │                         │                     │
   Google Drive sync         Supabase client        Realtime channel
   (existing, personal)      (Postgres + Auth)       (group updates)
         │                         │                     │
         ▼                         ▼                     ▼
   user's own Drive          ┌──────────────── Supabase (owned) ───────────────┐
   appDataFolder             │ Auth · Postgres (RLS) · Realtime · Storage       │
                             └──────────────────────────────────────────────────┘
```

## Domains

### Personal domain (existing, unchanged in Phase 1)
- `FinanceDatabase` (Drift) remains the system of record for wallets,
  transactions, categories, budgets, objectives, etc.
- Google-Drive sync (`syncClient.dart`) keeps working for personal cross-device
  sync. **We do not rip it out in early phases** — that would risk breaking a
  working feature. Migrating personal sync to Supabase is an *optional later
  phase* (see [`07_ROADMAP.md`](07_ROADMAP.md)).

### Social domain (new)
- Authoritative store is **Supabase Postgres** (groups, members, friendships,
  shared expenses, splits, settlements, comments, activity).
- A thin **`SocialRepository`** wraps the Supabase client and exposes Dart
  models + streams to the UI.
- A **local Drift mirror** of social data (read-cache tables) lets the social
  screens render offline and feel instant; writes go to Supabase and the mirror
  is updated from Realtime + on-demand fetches.

## The bridge: shared expense → personal ledger

This is the heart of the integration. When a shared expense is created:

1. The expense + its splits are written to **Supabase** (authoritative, visible
   to group members under RLS).
2. For the **payer**, a normal personal **`Transaction`** is created in Drift for
   the full amount actually paid (their real cash outflow) — so budgets, net
   worth, and reports stay correct.
3. The **amounts owed between members** are represented using Cashew's existing
   credit/debt concept. Per-friend and per-group **net balances** are derived
   (computed) rather than stored as duplicate truth, to avoid drift between the
   two systems.

> Design rule: **Supabase is the source of truth for "who owes whom".** The local
> personal transaction is the source of truth for "what left my wallet". We never
> store the same fact in both places as independent editable copies.

Linking: store the Supabase `shared_expense_id` on the corresponding local
transaction (new nullable column, additive migration) so we can reconcile,
edit, and delete cleanly in both directions.

## Auth model

- **Supabase Auth** becomes the identity provider for the social layer
  (email/password + Google OAuth; reuse the Google Sign-In the app already has).
- A user can use 100% of personal features **without** signing in. Signing in is
  required only to use friends/groups.
- The legacy Firebase Auth path is retained only as long as the legacy
  Google-Drive sync needs Google credentials; once/if personal sync moves to
  Supabase, Firebase can be removed entirely (tracked as a later phase). Until
  then, **do not delete** `firebaseAuthGlobal.dart` / `shareBudget.dart` (the
  fabricated `LEGACY_DELETION_PLAN.md` was wrong to call them dead — they are
  live).

## Offline & conflict strategy (social)

- **Reads:** always render from the local mirror; refresh from Supabase +
  subscribe to Realtime when online.
- **Writes while offline:** queued as pending operations (outbox table in
  Drift), flushed when connectivity returns. Each op is idempotent (client-
  generated UUID primary keys, `upsert` semantics).
- **Conflicts:** last-write-wins per field using `updated_at`, except monetary
  totals which are validated server-side (a split must sum to the expense total;
  enforced by a Postgres `CHECK`/trigger — see
  [`04_SUPABASE_BACKEND.md`](04_SUPABASE_BACKEND.md)).

## Configuration & secrets

- Supabase URL + anon key are **public by design** (anon key is safe client-side
  *because* RLS protects the data) but must still be injected, not hardcoded into
  source that's confusing to rotate. Use `--dart-define`
  (`String.fromEnvironment`) read in a single `lib/struct/supabaseConfig.dart`,
  with a committed `.example` and the real values supplied at build time.
- The **service-role key never ships in the app** — server-only (Edge Functions /
  CI).
- See [`11_CONVENTIONS.md`](11_CONVENTIONS.md) and the `.gitignore` entries for
  `supabase_config.dart` / `.env`.

## New code layout (additive — do not bloat god-files)

```
budget/lib/
  social/
    supabaseConfig.dart        # client init + env
    models/                    # Friend, Group, GroupMember, SharedExpense, Split, Settlement, Activity
    repository/
      socialRepository.dart    # CRUD + streams over Supabase
      splitEngine.dart         # pure split-math (unit-tested)
      balanceCalculator.dart   # derive net balances; debt simplification
      outbox.dart              # offline write queue
    pages/                     # GroupsListPage, GroupDetailsPage, AddSharedExpensePage, FriendsPage, SettleUpPage, ActivityPage
    widgets/                   # reuse Cashew widgets; only add social-specific composites
  database/
    socialMirror.dart          # Drift mirror tables for offline social cache (new file)
```

Rationale: keep the social feature in its own subtree so it's reviewable,
testable in isolation, and never forces edits into `tables.dart` /
`addTransactionPage.dart`. The only edits to existing files are **additive**
(e.g., a nullable `sharedExpenseId` column, a nav entry, a settings toggle).
