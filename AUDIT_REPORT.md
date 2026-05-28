# Comprehensive Codebase Audit Report

**Project:** Cashew (Splice)
**Date:** 2026-02-19
**Auditor:** Senior Agentic Developer (Antigravity)

## 1. Executive Summary

The codebase represents a mature Flutter application with a solid foundation in modern mobile development practices (Supabase, Drift, Provider). It successfully implements complex features like offline-first data, localization, and multi-user synchronization.

However, the project currently suffers from significant **technical debt** that threatens its scalability, maintainability, and reliability in a high-stakes production environment.

**Overall Rating:** B-
- **Architecture:** C+ (Solid choices, poor organization)
- **Security:** B (Standard implementation, lacks depth)
- **Code Quality:** C- (God classes, duplication, poor error handling)
- **Completeness:** A- (Feature-rich)

---

## 2. Critical Issues (Zero Tolerance Lapses)

### 2.1. "God Class" Anti-Patterns
Several files violate the Single Responsibility Principle to an extreme degree.
- **`budget/lib/pages/addTransactionPage.dart`**: ~5,200 lines. This single file handles UI rendering, form validation, complex business logic, database interaction, navigation, and haptic feedback. It is functionally unmaintainable. A change to one button requires recompiling and testing a massive dependency tree.
- **`budget/lib/database/tables.dart`**: ~7,700 lines. While generated code contributes, mixing all table definitions, enums, and type converters in one file makes schema evolution risky and difficult to track.
- **`budget/lib/functions.dart`**: ~1,500 lines. A "junk drawer" for unrelated logic—date formatting, math primitives, UI helpers, and localization logic are uniformly mixed.

### 2.2. Error Handling & Reliability
The application frequently swallows errors, leaving the user (and the developer) in the dark.
- **Pattern Found**: `try { ... } catch (e) { print(e); }`
- **Impact**: In a production environment, `print()` logs are lost. If a Supabase sync fails or a database write errors, the app continues as if nothing happened, potentially leading to **silent data loss**.
- **Location**: `SupabaseGroups.createGroup`, `SyncController.sync`, `SupabaseManager.initialize`.
- **Requirement**: Must implement a proper logging service (e.g., Sentry, Crashlytics) and user-facing error boundaries.

### 2.3. Performance: The N+1 Query Problem
- **Location**: `SyncController._syncGroupMembers`
- **Issue**: The code iterates through *every* local group and fires a separate network request to fetch members for that group.
- **Scenario**: A user with 20 groups will trigger 21 sequential network requests (1 for groups + 20 for members) every time a sync occurs. This will cause significant battery drain and slow performance on weak networks.
- **Fix**: Batch fetch all members for all user groups in a single Supabase query.

---

## 3. Architecture & Integration Review

### 3.1. Database & Sync Strategy
- **Strengths**: usage of `Drift` for local-first SQLite storage is excellent. It ensures the app works offline.
- **Weaknesses**: The sync logic is split between "Optimistic UI" (direct calls in `SupabaseGroups`) and "Background Sync" (pull only in `SyncController`).
    - There is no **Offline Operation Queue**. If a user creates a group while offline, `SupabaseGroups.createGroup` will likely fail (or hang), and there is no mechanism attempting to retry that action when connectivity returns. The current `SyncController` only *pulls* data (Read-Only Sync).

### 3.2. State Management
- **Observation**: The app uses `Provider` mixed with `setState`.
- **Issue**: `AddTransactionPage` relies heavily on `setState` for complex form data. This approach is fragile for forms of this size, leading to the massive file size and difficulty in testing isolated components.

---

## 4. Security Audit

### 4.1. Credentials
- **Status**: PASSED.
- **Observation**: Credentials are loaded via `String.fromEnvironment`, keeping secrets out of the codebase.

### 4.2. Access Control
- **Risk**: The Dart code contains very little permission validation. It relies entirely on Supabase Row Level Security (RLS).
- **Verification Needed**: Ensure RLS policies on Supabase strictly enforce that:
    1. Users can only edit transactions in wallets they own.
    2. Group members cannot remove the group owner.
    - If RLS is misconfigured, a malicious client could wipe the entire database, as the frontend code does not double-check permissions before sending delete requests.

---

## 5. UI/UX & Code Style

- **Localization**: Good use of `easy_localization`.
- **formatting**: Inconsistent. `SyncController` has good structure, while `functions.dart` is chaotic.
- **UI Logic**: Hardcoded reliance on `appStateSettings` global variable in `main.dart` and other widgets makes unit testing almost impossible without mocking the entire global state.

---

## 6. Recommendations (Prioritized)

### Priority 1: Fix Error Handling (Immediate)
Replace all `print(e)` calls in `catch` blocks with a unified `LogService.error(e, stackTrace)`. ensure the user is notified via `Snackbar` if a critical action (like "Create Group") fails.

### Priority 2: Refactor `AddTransactionPage` (High)
Break this file down immediately.
- `TransactionFormController`: Move logic out of UI.
- `TransactionTypeSelector`: Extract widget.
- `TransactionAmountInput`: Extract widget.
- Goal: Reduce file size to < 500 lines.

### Priority 3: Fix Sync Performance (High)
Rewrite `_syncGroupMembers` to use a `whereIn` clause or a join query to fetch all members for all relevant groups in one request.

### Priority 4: Implement Offline Queue (Medium)
To support true offline-first behavior for *shared* features, implement a `CommandQueue` table in Drift. Store "Create Group" actions there, and have the `SyncController` process this queue when online.

### Priority 5: Organize `functions.dart` (Low)
Split into `DateUtils.dart`, `CurrencyUtils.dart`, `UiHelpers.dart`.

---
**Signed,**
*Antigravity Agent*
