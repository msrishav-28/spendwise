# 04 — Supabase Backend

> Status: **PLANNED. Nothing here is built yet.** This is the design we will
> implement. Supabase holds **two** kinds of data: the **social** schema (below)
> and a **personal mirror** of the local Drift tables (Phase 2) — because Supabase
> is the cloud source of truth and Drift is the offline cache (see
> [`03_ARCHITECTURE.md`](03_ARCHITECTURE.md) and the "Personal mirror" section).

## Project setup

1. Create a Supabase project **owned by us** (org: Spendwise). Record project
   ref, URL, anon key, service-role key (server-only).
2. Enable Auth providers: Email/Password + Google OAuth (reuse the existing
   Google Sign-In client we set up under our own GCP project during rebrand).
3. Store DB schema as versioned SQL migrations in `supabase/migrations/`
   (managed via the Supabase CLI). Never click-edit schema in the dashboard
   without a corresponding migration file.
4. App reads `SUPABASE_URL` / `SUPABASE_ANON_KEY` via `--dart-define`
   (`lib/social/supabaseConfig.dart`). Service-role key is **never** in the app.

## Identity

`auth.users` is Supabase's built-in table. We add a public **`profiles`** row
per user (1:1) for display name, handle, avatar, default currency.

## Personal mirror tables (Phase 2)

A 1:1 mirror of the **synced** Drift entities, so Supabase is the durable
multi-device store and Drift is the offline cache. One Postgres table per entity:
`wallets`, `categories`, `transactions`, `budgets`, `category_budget_limits`,
`associated_titles`, `scanner_templates`, `objectives`, and `delete_log`
(the exact set the existing sync engine already deltas in
`lib/struct/syncClient.dart`). Each table:
- keeps the existing Drift columns (generate the list from `tables.dart`);
- adds `user_id uuid not null references auth.users(id)` + `updated_at timestamptz`;
- uses the Drift primary key (a text/UUID `*Pk`) as the PK so client upserts are
  idempotent;
- soft-deletes are represented via the mirrored `delete_log` (matching the local
  model), not hard deletes.

**RLS (owner-only):** every personal table has
`using (user_id = auth.uid()) with check (user_id = auth.uid())`. A user can only
ever read/write their own rows — tested. The sync service
(`personalSync.dart`) push/pulls strictly within `auth.uid()`.

> Money columns: the legacy Drift tables store amounts as `double`; the mirror
> keeps the same representation for those existing tables to avoid a risky
> migration (ADR-006). Only **new** social split math uses integer minor units /
> `numeric(14,2)`.

## Schema (DDL) — social layer

All tables use `uuid` primary keys (client-generatable for offline writes),
`created_at`/`updated_at timestamptz`, and soft-delete via `deleted_at` where
edits/undo matter. Money is stored as **`numeric(14,2)`** (never float) plus a
3-letter `currency` code, mirroring Cashew's multi-currency model.

```sql
-- 1. Profiles (1:1 with auth.users)
create table profiles (
  id           uuid primary key references auth.users(id) on delete cascade,
  handle       text unique not null,
  display_name text not null,
  avatar_url   text,
  default_currency text not null default 'USD',
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- 2. Friendships (symmetric relationship, stored once with a canonical ordering)
create table friendships (
  id         uuid primary key default gen_random_uuid(),
  user_a     uuid not null references profiles(id) on delete cascade,
  user_b     uuid not null references profiles(id) on delete cascade,
  status     text not null check (status in ('pending','accepted','blocked')),
  requested_by uuid not null references profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (user_a < user_b),                 -- canonical order, no dup pairs
  unique (user_a, user_b)
);

-- 3. Groups
create table groups (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  group_type  text not null default 'other' check (group_type in ('trip','home','couple','other')),
  emoji_icon  text,
  default_currency text not null default 'USD',
  created_by  uuid not null references profiles(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

-- 4. Group members
create table group_members (
  group_id   uuid not null references groups(id) on delete cascade,
  user_id    uuid not null references profiles(id) on delete cascade,
  role       text not null default 'member' check (role in ('owner','member')),
  joined_at  timestamptz not null default now(),
  removed_at timestamptz,
  primary key (group_id, user_id)
);

-- 5. Shared expenses (a single expense to be split)
create table shared_expenses (
  id           uuid primary key default gen_random_uuid(),
  group_id     uuid references groups(id) on delete cascade,   -- null = non-group (1:1 friend) expense
  description  text not null,
  category_emoji text,
  total_amount numeric(14,2) not null check (total_amount > 0),
  currency     text not null,
  paid_by      uuid not null references profiles(id),          -- single payer (multi-payer: see expense_payers)
  split_type   text not null check (split_type in ('equal','exact','percent','shares','adjustment','itemized')),
  expense_date timestamptz not null default now(),
  receipt_url  text,
  created_by   uuid not null references profiles(id),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz
);

-- 5b. Optional multiple payers (Splitwise supports "multiple people paid")
create table expense_payers (
  expense_id uuid not null references shared_expenses(id) on delete cascade,
  user_id    uuid not null references profiles(id),
  amount     numeric(14,2) not null check (amount >= 0),
  primary key (expense_id, user_id)
);

-- 6. Expense splits (how the total is divided per participant)
create table expense_splits (
  expense_id  uuid not null references shared_expenses(id) on delete cascade,
  user_id     uuid not null references profiles(id),
  owed_amount numeric(14,2) not null check (owed_amount >= 0),  -- final computed share
  -- raw inputs preserved for editing/recompute:
  share_units numeric,        -- for 'shares'
  percent     numeric,        -- for 'percent'
  exact_amount numeric(14,2), -- for 'exact'
  adjustment  numeric(14,2),  -- for 'adjustment'
  primary key (expense_id, user_id)
);

-- 7. Settlements (a payment recorded between two members)
create table settlements (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid references groups(id) on delete cascade,  -- null = non-group settle
  from_user  uuid not null references profiles(id),
  to_user    uuid not null references profiles(id),
  amount     numeric(14,2) not null check (amount > 0),
  currency   text not null,
  note       text,
  settled_at timestamptz not null default now(),
  created_by uuid not null references profiles(id),
  created_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (from_user <> to_user)
);

-- 8. Comments on expenses
create table expense_comments (
  id         uuid primary key default gen_random_uuid(),
  expense_id uuid not null references shared_expenses(id) on delete cascade,
  author     uuid not null references profiles(id),
  body       text not null,
  created_at timestamptz not null default now()
);

-- 9. Activity feed (denormalized event log per group/friend pair)
create table activity (
  id         uuid primary key default gen_random_uuid(),
  group_id   uuid references groups(id) on delete cascade,
  actor      uuid not null references profiles(id),
  verb       text not null,        -- 'added_expense','edited_expense','deleted_expense','settled','commented','joined'
  object_id  uuid,                 -- expense/settlement id
  summary    text not null,
  created_at timestamptz not null default now()
);
```

### Invariant: splits must sum to the total

Enforced server-side with a deferred constraint trigger: after insert/update of
`expense_splits` for an expense, `sum(owed_amount)` must equal
`shared_expenses.total_amount` (within a 1-cent tolerance for rounding). The
client `splitEngine` distributes rounding remainders deterministically; the
trigger is the backstop so a buggy client can never persist an unbalanced split.

### Balances (derived, not stored)

Net balances are computed from `expense_splits` + `expense_payers`/`paid_by` +
`settlements`. Expose as SQL **views** / RPC functions:

```sql
-- net amount user owes (negative) or is owed (positive) within a group
create view group_balances as
  -- paid - owed - settlements, grouped by (group_id, user_id, currency)
  ...;
```

Per-friend (non-group) balances are computed the same way over expenses with
`group_id is null` shared between the two users. **Debt simplification** is an
RPC (`simplify_group_debts(group_id)`) returning the minimal set of
from→to→amount transfers; pure graph algorithm, also implemented client-side in
`balanceCalculator.dart` for offline display and unit testing.

## Row-Level Security (RLS) — mandatory on every table

RLS is the real security boundary (the anon key is public). Principles:

- **profiles:** readable by anyone you share a group/friendship with; writable
  only by the owner (`id = auth.uid()`).
- **friendships:** visible to the two participants; writable per status rules.
- **groups / group_members:** visible only to members
  (`exists (select 1 from group_members gm where gm.group_id = id and gm.user_id = auth.uid() and gm.removed_at is null)`).
- **shared_expenses / expense_splits / expense_payers / expense_comments /
  settlements / activity:** visible only to members of the expense's group, or
  (for non-group expenses) the two involved users. Writable by group members;
  destructive edits restricted to the creator/owner per policy.

Every policy is written as an explicit migration and **tested** (see
[`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md) — RLS tests are
non-negotiable; a leak here exposes other users' financial data).

## Realtime

Subscribe per active group to `shared_expenses`, `expense_splits`,
`settlements`, `activity`, `expense_comments` changes → update the local mirror →
refresh UI. Unsubscribe when leaving the group screen.

## Edge Functions (server-only logic)

- `send_invite` — email/notify a friend or group invite.
- `simplify_group_debts` (or SQL RPC) — debt minimization.
- `notify_activity` — push/notification fan-out on new expense/settlement.

## Storage

Receipts → Supabase Storage bucket `receipts`, RLS-scoped to the expense's
group. App reuses `uploadAttachment.dart` patterns.

## Migration discipline

- All schema changes are forward-only SQL migration files, reviewed like code.
- The app's local Drift schema also bumps **additively** (e.g. mirror tables,
  `sharedExpenseId` column) following Cashew's existing `schema_versions.dart`
  pattern. **Never** rewrite or reorder existing Drift migrations.
