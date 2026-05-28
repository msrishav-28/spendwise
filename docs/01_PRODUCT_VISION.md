# 01 — Product Vision

## What Spendwise is

**Spendwise = Cashew (personal finance) + Splitwise (shared finance), in one app.**

Today, people use Cashew-style apps to track *their own* money and Splitwise to
track *money between people*. The two never talk to each other, so a dinner you
split with friends has to be entered twice — once in your expense tracker, once
in the splitting app. Spendwise removes that seam: a shared expense you log with
a group **also** updates your personal ledger, budgets, and net worth
automatically, and your balances with friends live next to your wallets.

## Who it's for

- **Primary:** individuals who already track personal spending and *also*
  regularly split costs (flatmates, couples, friend groups, trips, recurring
  shared subscriptions).
- **Secondary:** groups that only want the splitting features (trip groups,
  households) — Spendwise must be usable as "just a Splitwise" too.

## The two pillars

### Pillar 1 — Everything Cashew already is (preserve, do not regress)
Multi-currency wallets/accounts, transactions, categories, budgets (incl. the
existing shared-budget concept), savings **objectives** (incl. loan objectives),
net worth, subscriptions, upcoming/recurring transactions, credit/debt tracking,
the local bill-splitter calculator, the charts dashboard (pie, line, heatmap),
CSV import/export, email + notification-listener auto-transactions, home-screen
widgets, biometric lock, localization, and the premium tier. **All of this keeps
working.** See [`09_TESTING_AND_REGRESSION.md`](09_TESTING_AND_REGRESSION.md).

### Pillar 2 — Full Splitwise feature parity (new)
- **Friends** — add by email/handle, see per-friend net balance.
- **Groups** — create groups, invite members, group types (trip, home, couple,
  other), per-group balances.
- **Shared expenses** — who paid, how much, split among whom.
- **Every split mode Splitwise has:**
  - Equally
  - By exact amounts
  - By percentages
  - By shares
  - By adjustment (+/- on top of equal)
  - Itemized (reuse Cashew's existing bill-splitter UI for line items)
- **Balances** — "you owe / you are owed", per friend and per group, multi-currency.
- **Settle up** — record a payment that clears a balance (full or partial).
- **Simplify debts** — minimize the number of transactions in a group.
- **Activity feed** — chronological log of expenses, edits, settlements, comments.
- **Comments / notes** on expenses.
- **Recurring shared expenses** (e.g. monthly rent) — reuse Cashew recurring engine.
- **Reminders / notifications** — "Alex added an expense", "You owe ₹500" — reuse
  Cashew's notification system.
- **Receipts** — attach an image to a shared expense (reuse Cashew attachment upload).

The full parity matrix and the mapping of each feature onto existing Cashew
systems is in [`05_SPLITWISE_FEATURES.md`](05_SPLITWISE_FEATURES.md).

## The integration thesis (why this is more than two apps glued together)

A shared expense in a group naturally maps onto Cashew's **existing**
credit/debt model (`tables.dart:48–54`: `credit` = lent/owed, `debt` =
borrowed/owe) and **loan objectives** (`objectiveLoanFk` on transactions). When
you pay ₹1,000 for a group dinner split 4 ways:
- A normal personal **transaction** of ₹1,000 is recorded in your wallet (your
  real cash outflow).
- Your **net position** with the other 3 members (+₹750 owed to you) surfaces
  through the credit/debt + balance views.

This means shared expenses reflect in personal budgets, net worth, and reports
**without a parallel bookkeeping system**. This is the core product advantage and
the central design constraint.

## Principles

1. **Offline-capable, cloud-backed.** Supabase is the cloud source of truth for
   personal *and* social data; local Drift/IndexedDB is the offline cache the UI
   reads/writes, so the app stays fully usable without a network and syncs when
   online. Delivered as a **Web PWA on Vercel** *and* Android/iOS from one Flutter
   codebase. The app must never become unusable offline.
2. **Seamless, not bolted-on.** New screens use the existing `pageFramework`,
   `popupFramework`, color system, and settings containers. A user should not be
   able to tell which features are "new".
3. **Privacy by default.** A user's personal transactions are never shared.
   Only the explicit shared-expense rows and group membership are visible to
   group members, enforced by Row-Level-Security (not just client checks).
4. **Don't break Cashew.** Every milestone is gated by the regression checklist.
5. **No fiction.** Plans are plans; only validated code is "done".

## Non-goals (for now)

- No new visual theme / redesign (explicit user constraint).
- No real-money transfers / payment processing (settle-up only *records* that a
  payment happened out-of-band; integrating UPI/PayPal is a future consideration).
- No integration with the real splitwise.com API (we build our own social layer).
- No web-payment, no crypto, no investments — these are out of current scope.

## Definition of success

- Cashew's entire existing feature set still passes the regression checklist.
- Two real users on two devices can: become friends, create a group, add a
  shared expense with any split mode, see correct reciprocal balances, settle up,
  and have it reflected in each person's personal ledger — all enforced
  server-side by RLS.
- The app builds, installs, and runs under the **Spendwise** identity on a
  Spendwise-owned Supabase project (no dependency on the upstream author's
  Firebase project).

## Brand

Name: **Spendwise**. This is an identity/name change only — Cashew's existing
colors, typography, iconography, and layouts are retained. See
[`06_REBRAND_PLAN.md`](06_REBRAND_PLAN.md).
