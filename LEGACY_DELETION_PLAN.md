# Legacy Deletion Plan

This plan captures legacy code paths that still exist after the Firebase -> Supabase migration and can be removed in a controlled sequence.

## Scope

- Identify stale compatibility layers and wrappers that cause confusion.
- Remove only after call sites are migrated or feature flags are disabled.

## Candidates

### 1. Shared budget compatibility layer (high cleanup value)

- [budget/lib/struct/shareBudget.dart](../../budget/lib/struct/shareBudget.dart)
- [budget/lib/pages/sharedBudgetSettings.dart](../../budget/lib/pages/sharedBudgetSettings.dart)

Current state:
- Functions are deprecated no-op stubs.
- Legacy screen remains imported in live pages.

Known imports/callers:
- [budget/lib/pages/addBudgetPage.dart](../../budget/lib/pages/addBudgetPage.dart#L9)
- [budget/lib/pages/addBudgetPage.dart](../../budget/lib/pages/addBudgetPage.dart#L242)
- [budget/lib/pages/addBudgetPage.dart](../../budget/lib/pages/addBudgetPage.dart#L1269)
- [budget/lib/pages/addTransactionPage.dart](../../budget/lib/pages/addTransactionPage.dart#L12)
- [budget/lib/widgets/budgetContainer.dart](../../budget/lib/widgets/budgetContainer.dart#L3)

Recommended action:
1. Remove imports and routes to `SharedBudgetSettings`.
2. Replace `shareBudget(...)` call sites with group flow or remove branch.
3. Delete both files after compile and route validation.

### 2. Google-named Supabase wrappers (medium cleanup value)

- [budget/lib/widgets/accountAndBackup.dart](../../budget/lib/widgets/accountAndBackup.dart#L68)
- [budget/lib/widgets/accountAndBackup.dart](../../budget/lib/widgets/accountAndBackup.dart#L92)
- [budget/lib/widgets/accountAndBackup.dart](../../budget/lib/widgets/accountAndBackup.dart#L137)
- [budget/lib/widgets/accountAndBackup.dart](../../budget/lib/widgets/accountAndBackup.dart#L150)

Known call sites:
- [budget/lib/pages/addTransactionPage.dart](../../budget/lib/pages/addTransactionPage.dart#L4153)
- [budget/lib/pages/onBoardingPage.dart](../../budget/lib/pages/onBoardingPage.dart#L466)

Recommended action:
1. Rename wrappers to neutral names (`signInCloud`, `signOutCloud`) or inline Supabase calls.
2. Remove dead drive-specific methods (`getDriveFiles`, `chooseBackup`) after call-site migration.

### 3. Locale fallback logic for removed locales (low-medium cleanup value)

- [budget/lib/struct/languageMap.dart](../../budget/lib/struct/languageMap.dart#L50)
- [budget/lib/struct/languageMap.dart](../../budget/lib/struct/languageMap.dart#L53)

Current state:
- `supportedLocales` only contains: en, hi, bn, gu, ml, mr, ta, te, ur.
- Special-case checks still reference `zh_Hant` and `pt_PT` keys.

Recommended action:
1. Remove dead branch checks for unsupported locale keys.
2. Keep only language-code normalization path.

## Safety Sequence

1. Remove imports and route entries first.
2. Migrate call sites to current Supabase/group flows.
3. Run `flutter analyze` and focused widget smoke tests.
4. Delete files only after no references remain.

## Completion Criteria

- No references to `shareBudget`, `SharedBudgetSettings`, `signInGoogle`, `signOutGoogle`, `getDriveFiles`, or `chooseBackup` in `budget/lib`.
- No unsupported locale key branches in `languageMap.dart`.
- Navigation paths compile and run without fallback stubs.
