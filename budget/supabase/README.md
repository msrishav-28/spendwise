# Supabase (Spendwise backend)

Versioned SQL migrations for the Spendwise backend (see
`docs/04_SUPABASE_BACKEND.md` and `docs/SETUP.md`).

**Status (2026-05-29):** all 3 migrations **APPLIED** to project
`rlrqhspyvevrljlysfyg` via the Management API. Verified: all 19 public tables
have **RLS enabled with policies**, and PostgREST serves them. Still pending:
the full **two-user RLS leakage test** (needs email confirmation OFF so two test
sessions can be created) and repository validation against the live data.

## Migrations (apply in order)

| File | Phase | What |
|------|:--:|------|
| `migrations/0001_profiles.sql` | 1 | `profiles` (1:1 auth.users), signup trigger, friend-lookup RPC, owner RLS |
| `migrations/0002_personal_mirror.sql` | 2 | Cloud mirror of the 9 synced Drift entities + owner-only RLS (Supabase = source of truth, Drift = cache) |
| `migrations/0003_social.sql` | 4–6 | Friends, groups, shared expenses, splits, settlements, comments, activity + group-scoped RLS + splits-sum-to-total trigger |

## Applying (once you have a project)

```bash
# one-time
supabase login
supabase link --project-ref <your-project-ref>

# bring our migrations into the CLI's expected layout, or apply directly:
supabase db push        # applies migrations/*.sql in filename order
```

> Note: the Supabase CLI normally names migrations with a timestamp prefix
> (`<UTC timestamp>_name.sql`). Our `000N_` prefixes apply in the correct
> lexicographic order; if you prefer CLI-native naming, run
> `supabase migration new <name>` and paste each file's contents in order.

## NON-NEGOTIABLE before any real data

RLS here is **security-critical and untested**. A gap leaks other users'
financial data. Before production:

1. Write two-user RLS tests (user B must get **zero rows** from every table that
   isn't theirs / a group they're not in; a removed member loses access). See
   `docs/09_TESTING_AND_REGRESSION.md`.
2. Verify the `expense_splits` sum-to-total constraint trigger rejects unbalanced
   splits.
3. Only then mark the relevant `docs/08_TASK_TRACKER.md` boxes done.

## Conventions

- Personal mirror columns are **snake_case to match Drift's generated SQLite
  column names** (minimises sync mapping). PK = the Drift `*_pk` uuid.
- Money: legacy personal tables keep `double precision` (match Drift, ADR-006);
  new social money is `numeric(14,2)`. Split math runs in integer minor units in
  Dart and only persists at the boundary.
- Balances are **derived** (views/RPC, added in Phase 6), never stored as an
  editable duplicate (ADR-005).
- Drift `DateTime` (int epoch) ⇄ Postgres `timestamptz` conversion happens in the
  Dart sync layer (`lib/social/repository/personalSync.dart`).

## Still to author (later phases)

- `group_balances` view + `simplify_group_debts` RPC (Phase 6).
- Edge Functions: `send_invite`, `notify_activity` (Phases 4/6).
- Storage bucket `receipts` + its access policies (Phase 6).
