# Legacy and Dead Code Audit Report

> **Date:** February 5, 2026  
> **Scope:** Complete analysis of legacy patterns, dead code, and Firebase remnants

---

## Executive Summary

The codebase contains significant legacy code from a Firebase-based architecture that was migrated to Supabase. While most Firebase imports have been removed, several **critical issues** remain that will cause runtime errors or expose unused code paths.

| Priority | Count | Description |
|----------|-------|-------------|
| **Critical** | 2 | Undefined functions that will crash at runtime |
| **High** | 3 | Active Firebase code paths, full legacy modules |
| **Medium** | 5 | Stubbed functions, deprecated settings |
| **Low** | 10+ | Legacy field references, commented code |

---

## Critical Issues

### 1. Undefined `refreshGoogleSignIn()` Function

**File:** [navigationFramework.dart](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/widgets/navigationFramework.dart#L340)

```dart
// Line 340
await refreshGoogleSignIn();
```

**Problem:** This function is called but **never defined anywhere** in the codebase.  
**Impact:** Runtime crash when this code path is triggered (on 401 auth errors).  
**Fix:** Either define the function or replace with Supabase equivalent (`SupabaseManager().client.auth.refreshSession()`).

---

### 2. Undefined `firebaseGetDBInstance()` Function

**File:** [tables.dart:4360](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/database/tables.dart#L4360)

```dart
FirebaseFirestore? db = await firebaseGetDBInstance();
if (db == null) {
  return -1;
}
DocumentReference collectionRef = db.collection('budgets').doc(budget.sharedKey);
```

**Problem:** `firebaseGetDBInstance()` is not defined. The `FirebaseFirestore` type is also undefined without the firebase import.  
**Impact:** Compile-time error if this code path is reached.  
**Fix:** Remove this entire Firebase block (lines 4359-4375) or stub it out.

---

## High Priority Issues

### 3. Fully Stubbed `shareBudget.dart` Module

**File:** [shareBudget.dart](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/struct/shareBudget.dart)

**Lines:** 66 (entire file)

This file contains **11 stubbed functions** that all return `false` or empty values:

| Function | Returns |
|----------|---------|
| `shareBudget()` | Shows deprecation snackbar, returns `false` |
| `removedSharedFromBudget()` | `false` |
| `leaveSharedBudget()` | `false` |
| `addMemberToBudget()` | `false` |
| `removeMemberFromBudget()` | `false` |
| `getMembersFromBudget()` | `[]` |
| `compareSharedToCurrentBudgets()` | `false` |
| `getCloudBudgets()` | `false` |
| `sendTransactionSet()` | `false` |
| `sendTransactionAdd()` | `false` |
| `sendTransactionDelete()` | `false` |
| `syncPendingQueueOnServer()` | `false` |
| `updateTransactionOnServerAfterChangingCategoryInformation()` | `false` |

**Recommendation:** Delete this file and its import, or keep as explicit deprecation layer.

---

### 4. Legacy `sharedBudgetSettings.dart` Page (681 lines)

**File:** [sharedBudgetSettings.dart](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/pages/sharedBudgetSettings.dart)

**Problem:** This entire 681-line UI module calls stubbed functions from `shareBudget.dart`. All operations (add member, remove member, leave group) will fail silently.

**Dependencies:**
- `getMembersFromBudget()` → returns `[]`
- `addMemberToBudget()` → returns `false`
- `removeMemberFromBudget()` → returns `false`
- `removedSharedFromBudget()` → returns `false`
- `leaveSharedBudget()` → returns `false`

**Recommendation:** Archive or delete this page, or migrate to use Supabase Groups infrastructure.

---

### 5. `sharedBudgets` Setting Active but Non-Functional

**File:** [defaultPreferences.dart:178](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/struct/defaultPreferences.dart#L178)

```dart
"sharedBudgets": false,
```

This setting is checked in **24+ locations** throughout the codebase:
- `budgetPage.dart` (4 references)
- `addBudgetPage.dart` (6 references)
- `pastBudgetsPage.dart` (1 reference)
- `tables.dart` (4 references)
- `debugPage.dart` (2 references - toggle exists!)

**Problem:** If a user enables this in debug settings, they'll access non-functional shared budget features.

---

## Medium Priority Issues

### 6. Legacy `sharedKey` Field References (50+ locations)

The `sharedKey` field exists in the schema and is checked throughout:

| File | Lines Affected |
|------|----------------|
| `transactionEntryTag.dart` | 1 |
| `budgetContainer.dart` | 2 |
| `addTransactionPage.dart` | 8 |
| `budgetPage.dart` | 6 |
| `editBudgetPage.dart` | 4 |
| `pastBudgetsPage.dart` | 3 |
| `addBudgetPage.dart` | 8 |
| `tables.dart` | 15+ |

**Status:** The field is part of the schema but shared budget features are disabled.  
**Recommendation:** Keep in schema for migration compatibility, but audit all UI that branches on `sharedKey != null`.

---

### 7. Legacy `shared_old_key` Schema Column

**Files:** 
- `schema_versions.dart` (15 references)
- `tables.g.dart` (7 references)

This appears to be a migration compatibility column. Consider removing in next schema bump.

---

### 8. Deprecated Member Use Suppression (5 instances)

**Files:**
- `showDatePicker.dart` (2 instances)
- `showTimePicker.dart` (3 instances)

```dart
// ignore: deprecated_member_use
```

**Recommendation:** Update to non-deprecated APIs when upgrading Flutter.

---

### 9. Legacy `GoogleAccountLoginButton` Widget Stub

**File:** [accountAndBackup.dart:116-122](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/widgets/accountAndBackup.dart#L116)

```dart
class GoogleAccountLoginButton extends StatelessWidget {
  // ... returns SizedBox.shrink()
}
```

**Status:** Properly stubbed to prevent build errors. Can be removed when all references are cleaned up.

---

### 10. Legacy Function Wrappers in `accountAndBackup.dart`

**Functions that wrap Supabase but have legacy names:**
- `signInGoogle()` → Wraps `supabaseSignIn()`
- `signOutGoogle()` → Wraps `supabaseSignOut()`
- `getDriveFiles()` → Returns `(null, null)`
- `chooseBackup()` → Shows "handled by Supabase" snackbar
- `checkConnection()` → Returns `true` unconditionally

**Recommendation:** Rename to remove "Google" naming, or replace calls with direct Supabase calls.

---

## Low Priority Issues

### 11. Changelog References to Firebase

**File:** [showChangelog.dart](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/widgets/showChangelog.dart)

- Line 2081: "Fixed timings of batch commits to Firebase"
- Line 2134: "Added Firebase login for web"

**Status:** Historical changelog entries, no functional impact.

---

### 12. TODO Comments Requiring Action

| File | Line | Comment |
|------|------|---------|
| `autoTransactionsPageEmail.dart` | 313 | "Implement Supabase or similar for email reading" |
| `addBudgetPage.dart` | 306 | "make this work excludeAddedTransactions" |
| `tables.dart` | 505 | "if it contains certain keyword ignore these emails" |

---

### 13. Commented-Out Code Blocks to Review

| File | Description |
|------|-------------|
| `transactionFilters.dart:868` | Commented sharedBudgets logic |
| `addTransactionPage.dart:3367` | Commented sharedKey check |
| `tables.dart:364` | Commented sharedKey column definition |
| `supabase_sync_personal.dart:114` | Commented shared_key migration |

---

## Recommended Cleanup Plan

### Phase 1: Critical Fixes (Immediate)

1. **Fix `refreshGoogleSignIn()` call** in `navigationFramework.dart:340`
   - Replace with: `await SupabaseManager().client.auth.refreshSession();`

2. **Fix Firebase code in `tables.dart:4359-4375`**
   - Stub out or remove the entire `if (budget.sharedKey != null)` block

### Phase 2: Legacy Module Removal (After User Testing)

3. **Archive `sharedBudgetSettings.dart`**
   - Remove from routes if still accessible
   
4. **Consider removing `shareBudget.dart`**
   - Update all imports to use new Groups system

### Phase 3: Code Cleanup (Maintenance)

5. **Audit all `sharedKey` conditionals**
6. **Rename legacy function wrappers**
7. **Remove deprecated suppression comments**
8. **Address TODO items**

---

## Files Summary

| Category | Files |
|----------|-------|
| **Delete Candidates** | `shareBudget.dart`, `sharedBudgetSettings.dart` |
| **Need Critical Fixes** | `navigationFramework.dart`, `tables.dart` |
| **Need Review** | `accountAndBackup.dart`, `addBudgetPage.dart`, `budgetPage.dart` |
| **No Action** | `showChangelog.dart` (historical only) |

---

## Appendix: Search Commands Used

```bash
# Firebase references
grep -r "firebase" lib/ --include="*.dart"
grep -r "FirebaseFirestore" lib/ --include="*.dart"

# Legacy patterns
grep -r "sharedKey" lib/ --include="*.dart"
grep -r "sharedBudgets" lib/ --include="*.dart"
grep -r "refreshGoogleSignIn" lib/ --include="*.dart"

# Dead code indicators
grep -r "TODO" lib/ --include="*.dart"
grep -r "deprecated" lib/ --include="*.dart"
```
