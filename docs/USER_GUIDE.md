# Spendwise User Guide

[![Platform: Web PWA](https://img.shields.io/badge/Platform-Web%20PWA%20(Chromium%20%7C%20Firefox%20%7C%20Safari)-F38020?logo=cloudflarepages&logoColor=white)](https://pages.cloudflare.com/)
[![Platform: Android](https://img.shields.io/badge/Platform-Android%20APK%20(Target%20SDK%2036)-3DDC84?logo=android&logoColor=white)](https://developer.android.com/)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](../LICENSE)

Spendwise combines full offline personal budgeting with multi-currency group and 1:1 shared expense tracking. You can use all personal finance features immediately without creating an account, or sign in when you want cloud sync and group splitting.

---

## Core Capabilities

| Feature Area | What You Can Do |
| :--- | :--- |
| **Personal Accounts & Ledger** | Track multiple accounts (wallets) in distinct currencies, categorize income and expenses with subcategories, and use the built-in amount calculator. |
| **Budgets, Goals & Recurring** | Set percentage or absolute category budgets, inspect past budget periods via Budget History, track savings goals/loans, and manage recurring subscriptions with accurate month-end clamping. |
| **Cloud Account & Incremental Sync** | Sign in with email/password to sync accounts, categories, transactions, budgets, limits, smart titles, and goals across Web and Android. Switching accounts prompts before clearing the prior account's local ledger. |
| **Friends & Groups** | Find friends by handle, accept or decline incoming requests, create groups, share invite links (`accept_group_invite`), or add members directly (group owners). |
| **Shared Expenses & Balances** | Split bills by **Equal**, **Exact**, **Percent**, **Shares**, **Adjustment**, or **Itemized** amounts with multiple payers, strict per-currency balances, debt simplification, comments, and receipts. |
| **Backups, CSV & App Lock** | Export/import formula-safe CSV files, back up and restore validated `.sqlite` databases, and protect the app with resume-triggered biometric locking. |

---

## Local Mode vs. Cloud Sync & Account Switching

```mermaid
flowchart TD
    Launch["Open Spendwise (Web or Android)"] --> SignedIn{"Signed into Spendwise Account?"}
    SignedIn -- "No" --> LocalMode["All personal finance features run offline on local device storage"]
    LocalMode --> WebBrowser{"Using Web Browser?"}
    WebBrowser -- "Yes" --> Banner["Non-blocking browser persistence notice warns Safari/WebKit users about 7-day idle eviction and links to Cloud Sign-In or Export"]
    WebBrowser -- "No (Android)" --> DoneLocal["Data persists locally in app SQLite storage"]

    SignedIn -- "Yes" --> OwnerCheck{"Matches previous signed-in user on this device?"}
    OwnerCheck -- "No (Account Changed)" --> ConfirmSwitch["Confirmation prompt asks whether to clear the previous user's local ledger and outbox"]
    ConfirmSwitch -- "Cancel" --> StaySafe["Sync stops and existing local data stays intact"]
    ConfirmSwitch -- "Confirm" --> Wipe["Local ledger tables, outbox, and sequence cursor are wiped cleanly"]
    Wipe --> SyncCycle
    OwnerCheck -- "Yes or Fresh Device" --> SyncCycle["Pull newer server updates by sequence number, then push queued local edits/deletions"]
    SyncCycle --> Ready["Personal ledger synced, Friends and Groups unlocked"]
```

---

## Step-by-Step Usage Workflows

### 1. Personal Budgeting (Offline-First)

1. Add your primary account (wallet) and currency on first launch.
2. Record transactions with categories, subcategories, notes, or recurring schedules.
3. Open any budget to view current spending or open **Budget History** to compare past periods.
4. Enable **App Lock (Biometrics)** in Settings if you want the app to re-lock automatically whenever you leave and return to Spendwise.

### 2. Cloud Account, Email Confirmation & Manual Sync

1. Open **Settings -> Spendwise Account** to create an account or sign in.
2. If email verification is required by your deployment, confirm your email using the verification screen before syncing.
3. Automatic sync runs when the app resumes; you can also trigger **Sync Now** manually inside **Spendwise Account**.
4. Choosing **Delete Account** permanently removes your cloud personal ledger and owned receipt files while anonymizing historical shared expenses under `"Deleted User"` so group totals remain accurate.

### 3. Friends, Groups & Invite Links

1. Open the **Friends** tab, search for a friend by their handle, and send a request.
2. Incoming requests let you **Accept** or **Decline** cleanly (declining removes the request without blocking the sender).
3. Open the **Groups** tab to create a group. Inside a group, owners can **Add Member** by handle or generate an **Invite Link** (`create_group_invite`) with an expiry and usage limit.
4. You can leave a group cleanly once your per-currency balances in that group are settled to zero (sole owners with remaining members must promote another owner first).

### 4. Splitting Expenses, Receipts & Settlements

```mermaid
flowchart LR
    AddExp["Add Expense"] --> Mode["Choose Split Mode (Equal / Exact / Percent / Shares / Adjustment / Itemized)"]
    Mode --> Save["Atomic RPC verifies SUM(payers) = total = SUM(splits) in minor units"]
    Save --> Bridge["Optional personal-ledger bridge records payer's outflow locally"]
    Save --> Details["Open Expense Details"]
    Details --> Comment["Post comments"]
    Details --> Receipt["Upload receipt (resized under 300 KB, EXIF metadata stripped)"]
    Details --> Rename["Creator edits description or removes receipt"]
```

- **Multi-Currency Safety:** Balances in different currencies (for example, `USD`, `EUR`, and `JPY`) are tracked and settled per currency so totals are never combined at a fake `1:1` rate.
- **Receipt Privacy:** Uploaded receipt images are resized below `300 KB`, re-encoded with camera/GPS EXIF metadata stripped, and stored in a private group-scoped bucket.

### 5. Backups, Restores & CSV Import

- **SQLite Backup & Restore:** Export a full `.sqlite` backup from **Settings -> Backup & Restore**. When importing a file, Spendwise validates the SQLite header, database integrity (`PRAGMA integrity_check`), and core tables before replacing local data so invalid files cannot wipe your records.
- **CSV Export & Import:** Exported CSV text prefixes spreadsheet formula characters (`=`, `+`, `-`, `@`) safely. CSV imports support US (`1,234.56`), European (`1.234,56`), and accounting negative (`($10.25)`) number formats inside an atomic transaction.
- **Preview / Demo Mode:** Trying Preview Mode runs inside an isolated in-memory database so your real accounts, transactions, and deletion history are never modified.
