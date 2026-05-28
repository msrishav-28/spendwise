# Supabase Migration & Group Features Walkthrough

I have successfully migrated the backend logic from Firebase to Supabase and implemented the foundational Group functionalities.

## Changes Overview

### 1. Supabase Integration
- **Removed Firebase**: All Firebase dependencies (`cloud_firestore`, `firebase_auth`, `firebase_remote_config`) and legacy code (`firebase_options.dart`, `firebaseAuthGlobal.dart`) have been removed.
- **Added Supabase**: Integrated `supabase_flutter` for Authentication, Database, and Storage.
- **Manager**: Created `SupabaseManager` in `lib/database/supabase_manager.dart` to handle client initialization and authentication state.
- **Cleanup**: Refactored `accountAndBackup.dart` to remove all legacy Google Drive and Google Sign-In code. Updated `tables.dart` comments. Stubbed `shareBudget.dart`. Verified `pubspec.yaml` is clean of Google dependencies. Removed project-level config files (`.firebaserc`, `firebase.json`, `google-services.json`) and Android build plugins.

### 2. Group Features
- **Backend Logic**: Created `SupabaseGroups` in `lib/database/supabase_groups.dart` handling:
    - Group Creation (`createGroup`)
    - Member Management (`inviteMember`)
    - Shared Expenses (`addSharedExpense`, `getSharedExpenses`)
    - Debt Settlement (`settleDebt`)
- **UI**: Replaced legacy group pages with:
    - `GroupsListPage`: Lists user's groups and allows creating new ones.
    - `GroupDetailsPage`: Shows group expenses, balances (calculated net owned/owed), and allows inviting members.

### 3. Data Migration & Sync
- **Migration Tool**: Added "Migrate Local Data to Cloud" button in `AccountsPage` which uploads existing Drift (local SQL) data to Supabase.
- **Sync Logic**: Implemented `syncData` in `lib/database/supabase_sync_personal.dart` for bidirectional synchronization of:
    - Wallets
    - Categories
    - Transactions
- **Storage**: Updated `uploadAttachment.dart` to use Supabase Storage buckets.

### 4. Configuration & Security
- **Schema**: Created `supabase_schema.sql` in the root directory. Includes:
    - **Tables**: Definitions for all personal and group tables.
    - **RLS Policies**: Robust Row-Level Security policies ensuring strict data isolation for personal data and member-only access for groups.
    - **Helper Functions**: `is_group_member` function to simplify security logic.
- **Credentials**: Updated `lib/database/supabase_manager.dart` with placeholders for `SUPABASE_URL` and `ANON_KEY`.

## Verification Steps

1.  **Supabase Setup**:
    - Create a project on [supabase.com](https://supabase.com).
    - Run the SQL from `supabase_schema.sql` in Supabase SQL Editor.
    - Copy URL and Anon Key to `lib/database/supabase_manager.dart`.

2.  **Run Application**:
    - `flutter run`
    - Verify app launches without Firebase errors.

3.  **Test Migration**:
    - Go to Settings -> Accounts -> "Migrate Local Data to Cloud".
    - Confirm data appears in Supabase `wallets`, `categories`, `transactions` tables.

4.  **Test Groups & Balances**:
    - Go to "Groups" tab and create a Group.
    - Invite a member (by email).
    - Add an expense with splits.
    - **Verify Balances**: Check the "Balances" card in Group Details to see who owes who.
    - Verify changes in Supabase `groups` and `shared_expenses` tables.

## Next Steps
- Verify the Schema meets all advanced use cases (e.g. detailed repeating transactions).
- Polish UI for Group Balances visualization.
