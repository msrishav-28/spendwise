# 05 — Splitwise Feature Parity & Mapping

> Goal: match Splitwise's feature set, implemented **natively inside Cashew's
> design**, reusing existing systems wherever possible. Status legend: 🟥 not
> started (all items today) → 🟧 in progress → 🟩 done & validated. Keep this
> column honest; the granular task breakdown lives in
> [`08_TASK_TRACKER.md`](08_TASK_TRACKER.md).

## Parity matrix

| # | Splitwise feature | Spendwise plan | Reuses (existing Cashew) | Status |
|---|-------------------|----------------|--------------------------|:--:|
| 1 | Sign up / log in | Supabase Auth (email + Google) | existing Google Sign-In | 🟥 |
| 2 | Add friends | `friendships` table + Friends page | `pageFramework`, contact-style list rows | 🟥 |
| 3 | Friend net balance | derived from splits/settlements | credit/debt views, `countNumber` | 🟥 |
| 4 | Create group | `groups` + `group_members` | add-page pattern (`addBudgetPage` style) | 🟥 |
| 5 | Group types/icons | `group_type`, `emoji_icon` | `iconObjects`, emoji/icon picker | 🟥 |
| 6 | Invite members | `send_invite` Edge fn + deep link | existing app-links handler | 🟥 |
| 7 | Add shared expense | `shared_expenses` + `expense_splits` | `addTransactionPage` UI components, `selectAmount` | 🟥 |
| 8 | Split **equally** | splitEngine equal | `billSplitter` even-split logic | 🟥 |
| 9 | Split by **exact amounts** | splitEngine exact | `selectAmount` inputs | 🟥 |
| 10 | Split by **percentages** | splitEngine percent | `billSplitter` percent (`SplitPerson.percent`) | 🟥 |
| 11 | Split by **shares** | splitEngine shares | numeric steppers | 🟥 |
| 12 | Split by **adjustment** | splitEngine adjustment | amount inputs | 🟥 |
| 13 | **Itemized** split | per-line items → splits | **`billSplitter.dart` reused directly** | 🟥 |
| 14 | Multiple payers | `expense_payers` | multi-row amount entry | 🟥 |
| 15 | Multi-currency expenses | `currency` per expense + FX | `currencyFunctions.dart`, exchange rates page | 🟥 |
| 16 | Group balances | `group_balances` view/RPC | credit/debt summary widgets | 🟥 |
| 17 | **Settle up** (full/partial) | `settlements` | add-transaction flow, credit/debt | 🟥 |
| 18 | **Simplify debts** | RPC + `balanceCalculator` | — (new pure algorithm) | 🟥 |
| 19 | Activity feed | `activity` table + page | `activityPage.dart` pattern, list framework | 🟥 |
| 20 | Comments on expenses | `expense_comments` | text input, list rows | 🟥 |
| 21 | Receipts/attachments | Supabase Storage `receipts` | `uploadAttachment.dart`, `image_picker` | 🟥 |
| 22 | Recurring shared expense | flag + scheduler | `upcomingTransactionsFunctions.dart` | 🟥 |
| 23 | Notifications/reminders | `notify_activity` + local notifs | `initializeNotifications.dart` | 🟥 |
| 24 | Expense edit/delete history | soft-delete + activity log | delete-log concept from sync engine | 🟥 |
| 25 | Reflect share in personal ledger | bridge → local `Transaction` | credit/debt + `objectiveLoanFk` | 🟥 |
| 26 | Offline support | Drift mirror + outbox | local-first DB patterns | 🟥 |
| 27 | Export group / settle report | CSV | `exportCSV.dart` | 🟥 |

## Split algorithms (precise spec — implement in `splitEngine.dart`, unit-tested)

Given `total` (cents int internally to avoid float error) and participants:

- **Equal:** `base = total ÷ n` (integer); distribute the remainder `total − base·n`
  one cent at a time to participants in a deterministic order (e.g. by user id).
  Sum is guaranteed to equal `total`.
- **Exact:** each participant's `owed = exact_amount`; validate
  `Σ exact = total` (reject otherwise client-side; trigger enforces server-side).
- **Percent:** `owed_i = round(total · percent_i / 100)`; validate `Σ percent = 100`;
  distribute rounding remainder deterministically.
- **Shares:** `owed_i = round(total · share_i / Σ shares)`; remainder distributed.
- **Adjustment:** `owed_i = equalShare + adjustment_i`; require `Σ adjustment = 0`
  (Splitwise semantics: adjustments redistribute, not inflate). Validate
  `Σ owed = total`.
- **Itemized:** sum per-participant line-item shares (each line uses one of the
  above modes); the existing `billSplitter` data model feeds this.

**Money rule:** all split math runs in integer minor units; convert to
`numeric(14,2)` only at the persistence boundary. Property test: for any mode and
any inputs, `Σ owed == total` exactly.

## Balance & settle-up semantics

- A user's **net** in a context = `(amount they paid) − (amount they owe) +
  (settlements received) − (settlements sent)`, per currency.
- Multi-currency balances are kept **per currency** (do not silently sum across
  currencies); show converted totals using the existing exchange-rate system but
  store native currency.
- **Settle up** records a `settlement` from debtor→creditor; partial settlements
  allowed; the net recomputes. Optionally creates a personal transaction in each
  user's ledger (a transfer/credit-debt entry) so it reflects in personal cash flow.

## Personal-ledger bridge (the differentiator)

When member *M* is part of a shared expense:
- If *M* is the **payer**: create a local personal `Transaction` for the amount
  *M* actually paid (real outflow), tagged with the Supabase `sharedExpenseId`.
- *M*'s **net owed/owing** surfaces via the credit/debt + balance views (derived,
  not a second editable copy of the money).
- Editing/deleting the shared expense reconciles the linked local transaction
  via `sharedExpenseId`.

This keeps budgets, net worth, and reports correct **without** a parallel
ledger — see [`03_ARCHITECTURE.md`](03_ARCHITECTURE.md) "the bridge".

## UI surface (all using existing design)

- **Entry point:** a new top-level nav destination ("Groups" / "Split"),
  registered in the existing navigation framework — visually identical to other
  destinations.
- **Pages (new files under `lib/social/pages/`):** FriendsPage, GroupsListPage,
  GroupDetailsPage (balances + activity tabs), AddSharedExpensePage,
  SettleUpPage, ExpenseDetailsPage (comments).
- **Components:** reuse `pageFramework`, `popupFramework`, `selectAmount`,
  `tappableTextEntry`, `settingsContainers`, `button`, `fab`, `transactionEntry`
  styling, color system. No new theme tokens.

## Explicit non-parity (out of scope now)

- Real-money payment rails (UPI/PayPal/Venmo) — settle-up only records an
  out-of-band payment for now.
- Splitwise Pro-only extras (receipt OCR scanning, currency-conversion charts,
  search across all expenses) — backlog, not first release.
- Importing data from the real Splitwise service.
