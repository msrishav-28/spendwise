# Spendwise Architecture Reference

[![Database: Drift v48 + SQLite](https://img.shields.io/badge/Local%20DB-Drift%20v48%20%7C%20FK%20Enabled-2E7D32)](https://drift.simonbinder.eu/)
[![Backend: Postgres 17 RLS + RPC](https://img.shields.io/badge/Backend-Postgres%2017%20%7C%20Forced%20RLS-3ECF8E?logo=supabase&logoColor=white)](https://supabase.com/)
[![Security: Minor Units + Optimistic Locks](https://img.shields.io/badge/Money-Integer%20Minor%20Units-0175C2)](https://en.wikipedia.org/wiki/ISO_4217)

Spendwise V1 pairs an offline-first Flutter client (`spendwise`, GPL-3.0) with a decoupled, clean-slate Supabase backend (`spendwise-backend`, MIT) designed to serve V1 (Web + Android), V2 (Material 3 Expressive), and V3 (iOS) without backend schema rewrites or user data migrations.

---

## High-Level System Boundaries

```mermaid
flowchart LR
    subgraph Client["spendwise Client (GPL-3.0, Web & Android)"]
        Pages["Pages & Widgets (Cashew UI + Social DI UI)"]
        Drift["Local Drift DB (Schema v48, Secondary Indexes, PRAGMA foreign_keys = ON)"]
        Guards["DbImportGuard / OrphanAudit / PreviewDatabaseSession"]
        Math["Pure Math & Safety (CurrencyMath, RecurrenceMath, ReportingFilters, CsvSafety)"]
        SyncMod["RuntimePersonalSyncCoordinator + PersonalSyncEngine + Outbox"]
        SocialRepo["SocialRepository & ExpenseRepository (SocialDataSource)"]
    end

    subgraph Edge["Edge Delivery & Auth Protection"]
        CFPages["Cloudflare Pages (_headers must-revalidate + CSP + _redirects SPA)"]
        Turnstile["Cloudflare Turnstile CAPTCHA"]
        Resend["Resend Auth SMTP"]
    end

    subgraph Backend["spendwise-backend (MIT, Supabase Postgres 17)"]
        Profiles["public.profiles (1:1 auth.users + deleted_at anonymization)"]
        PersonalTbl["personal_* Normalized Tables (amount_minor, server_seq, version)"]
        SocialRPC["SECURITY DEFINER RPCs (0003 + 0007 + delete_my_account)"]
        SocialTbl["friendships, groups, group_members, group_invites, shared_expenses, expense_payers, expense_splits, settlements, activity"]
        Receipts["Private storage.buckets ('receipts', 5 MiB, group-scoped RLS)"]
        EdgeFn["fx-sync Edge Function -> public.fx_rates & public.app_config"]
    end

    CFPages --> Pages
    Pages --> Drift
    Pages --> Math
    Pages --> SyncMod
    Pages --> SocialRepo
    Drift --> Guards
    SyncMod --> PersonalTbl
    SocialRepo --> SocialRPC
    SocialRepo --> Receipts
    SocialRPC --> SocialTbl
    SocialRPC --> Profiles
    EdgeFn --> Pages
    Turnstile --> Profiles
    Resend --> Profiles
```

---

## 1. Local Database Integrity (Drift Schema `v48`)

Local storage uses SQLite via Drift on Android and `DriftWebStorage` (`IndexedDB` / scoped fallback) on Web, with strict integrity boundaries:

- **Schema Migrations (`v46 -> v47 -> v48`):** Tracked JSON snapshots in `budget/drift_schemas/` and generated step-by-step migration helpers in `budget/lib/database/schema_versions.dart`. `v47` adds `Transactions.sharedExpenseId`; `v48` deduplicates `(budget_fk, category_fk)` rows, adds hot secondary indexes across `transactions`, `categories`, `budgets`, `associated_titles`, and `objectives`, creates `UNIQUE(budget_fk, category_fk)`, and enables `PRAGMA foreign_keys = ON`.
- **Non-Destructive Startup:** Startup never runs destructive category/title pruning; `OrphanAudit` inspects integrity non-destructively.
- **Validated Backup Import & Reset (`DbImportGuard`, `clearStoredDb`):** Native and Web database imports require the `"SQLite format 3\0"` header, temp-file `PRAGMA integrity_check`, and core table presence before swapping storage. Native swaps close Drift and clear `-wal`/`-shm` sidecars; Web operations close temporary storage handles in `try/finally` and scope `localStorage` clears strictly to `moor_db_str_db` alongside IndexedDB resets (`clearStoredDb()`).
- **Preview Mode Isolation:** Demo/preview runs inside an ephemeral in-memory `PreviewDatabaseSession`, never touching live primary keys (`"0"`, `"10"`, `"11"`) or `DeleteLogs`.
- **Atomic Cascades & Undo Hygiene:** `deleteWallet`, `deleteCategory`, `deleteObjective`, and `createOrUpdateTransaction` run inside `transaction(...)` blocks, detaching surviving transfer partners (`pairedTransactionFk = null`), stripping stale `pairedTransactionFk` from `recentlyDeletedTransactions` undo snapshots, and committing DB delete logs before recording undo state.

---

## 2. Incremental Personal Cloud Sync (`PersonalSyncEngine`)

Legacy `.sqlite` full-blob storage sync (`personalSync.dart` / `processSyncLogs`) is completely retired in favor of normalized per-entity delta sync against `0001_core_profiles_and_personal.sql` tables (`personal_wallets`, `personal_categories`, `personal_transactions`, `personal_budgets`, `personal_category_budget_limits`, `personal_associated_titles`, `personal_objectives`).

```mermaid
sequenceDiagram
    participant Caller as "main.dart / AuthPage"
    participant Coord as "RuntimePersonalSyncCoordinator"
    participant Bridge as "DriftLocalLedgerBridge"
    participant Outbox as "SharedPrefsOutboxStore"
    participant Engine as "PersonalSyncEngine"
    participant Remote as "SupabasePersonalSyncDataSource"

    Caller->>Coord: syncPersonalLedgerNow(confirmAccountSwitch)
    Coord->>Bridge: Check boundUserId
    opt Same User or Unbound
        Coord->>Bridge: seedOutboxFromLocalChanges(outbox, clock)
        Bridge->>Outbox: Queue dirty Drift rows & DeleteLogs since last scan
    end
    Coord->>Engine: syncNow() (single-flight mutex)
    alt Account Switched (boundUserId != authClient.currentUserId)
        Engine->>Caller: confirmAccountSwitch(previousUserId, nextUserId)
        Caller-->>Engine: true (must match current session)
        Engine->>Bridge: wipePersonalDataForAccountSwitch()
    end
    loop Pull Deltas (server_seq > lastServerSeq, ascending)
        Engine->>Remote: pullChanges(userId, sinceServerSeq, limit=200)
        Remote-->>Engine: SyncPullBatch (parents fetched on demand if needed)
        Engine->>Bridge: applyRemoteRecord (InsertMode.insertOrIgnore + conditional update or delete)
        Engine->>Bridge: setLastServerSeq(pullWatermark)
    end
    loop Push Outbox (parents before children, deletes reversed)
        Engine->>Remote: pushMutation(userId, mutation with baseVersion & idempotency_key)
        alt Success (200/201)
            Remote-->>Engine: applied + authoritative SyncRecord
            Engine->>Bridge: applyRemoteRecord (skips overwrite if local edit changed mid-flight)
            Engine->>Outbox: markAcked
        else Optimistic Lock Conflict (23505 duplicate or PGRST116 0-row version mismatch)
            Remote-->>Engine: conflict + authoritative SyncRecord
            Engine->>Bridge: applyRemoteRecord
            Engine->>Outbox: markAcked
        else Rejected (invalid currency / non-finite amount)
            Remote-->>Engine: rejected
            Engine->>Outbox: markFailedAttempt
        end
    end
```

---

## 3. Social Ledger & Postgres Security Model (`0002`–`0007`)

All public social tables enable `FORCE ROW LEVEL SECURITY` and default to `SELECT`-only grants for `authenticated`. Multi-table and state-transition writes pass exclusively through `SECURITY DEFINER` Postgres RPCs (`SET search_path = public, pg_temp`):

```mermaid
flowchart TD
    Auth["auth.users"] --> ProfileTrigger["handle_new_user() -> public.profiles"]
    SocialUI["Social UI Pages (AuthPage, FriendsPage, GroupsListPage, GroupDetailsPage, AddSharedExpensePage, ExpenseDetailsPage)"] --> RPC["Authenticated RPC Layer (0003, 0004, 0007)"]

    RPC --> Replay["private.replay(actor, idempotency_key) + private.lock_group()"]
    Replay --> GroupOps["create_group, rename_group, add_group_member, create_group_invite, accept_group_invite, remove_or_leave_group"]
    Replay --> FriendOps["respond_to_friend_request, remove_friendship (keyed by canonical user_a < user_b)"]
    Replay --> ExpenseOps["create_shared_expense, update_shared_expense, update_expense_details, delete_shared_expense, create_settlement"]
    ExpenseOps --> Triggers["Deferrable Constraint Triggers: SUM(expense_payers) = total_minor = SUM(expense_splits)"]

    RPC --> BalanceQuery["get_group_balances(p_group_id) -> Per-currency balances"]
    RPC --> AccountDelete["delete_my_account() -> Purge personal data + Storage files, keep anonymized group history"]
```

### Key Social Guarantees

- **Zero-Tolerance Minor-Unit Sums:** Expenses store `total_minor bigint` paired with uppercase ISO-4217 currency codes. Database constraint triggers verify at commit that both `expense_payers` and `expense_splits` independently sum to `total_minor`.
- **Per-Currency Isolation:** `get_group_balances` and client `simplifyDebts` group amounts strictly by currency (`USD`, `EUR`, `JPY`, etc.) — distinct currencies never offset or sum together.
- **Receipt Privacy:** `ReceiptImageProcessor` resizes receipts under `300 KB` and strips EXIF metadata before uploading to `<group_id>/<expense_id>/<uuid>.<ext>` inside the private `receipts` Storage bucket (`5 MiB` cap, membership-gated read/upload, creator/owner delete, followed by versioned `update_expense_details` RPC).
- **Scoped Realtime:** Realtime subscriptions (`watchGroupExpenses`) are opened only on the active group screen, filter `deleted_at is null`, and unsubscribe cleanly on widget disposal.

---

## 4. Money, FX & Recurrence Rules

1. **Integer Minor Units:** Backend and social calculations convert decimal inputs strictly using `CurrencyMath` and an explicit ISO-4217 exponent map (`0`, `2`, `3`). Cross-repo parity is verified against `spendwise-backend/tests/golden/golden_tests.json`.
2. **Fail-Closed FX Conversion:** `currencyFunctions.dart` refreshes rates from `public.fx_rates` with a 5-second timeout and positive finite validation (falling back only to validated JSON quotes). Unknown, zero, negative, `NaN`, or `Infinity` FX rates raise `CurrencyMathException` rather than falling back silently to `1:1`; wallet balance transfers pre-validate FX rates before committing both legs inside `database.transaction(...)`.
3. **Recurrence & Reporting Accuracy:** Monthly/yearly recurrence clamps day-of-month (`Jan 31 + 1 month -> Feb 28/29`), checks `endDate` inclusively by calendar day, resets `createdAnotherFutureTransaction` on unpay, preserves recursive `pairedTransactionFk` links, and strips `sharedExpenseId` on transaction duplication. Reporting filters use half-open day ranges `[start, end)`, `RegExp.escape`, exact budget-exclusion checks, and per-category `(title, categoryFk)` deduplication.
