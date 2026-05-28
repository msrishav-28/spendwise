# Restricting Supported Languages

## Goal
Restrict the application's supported languages to English and major Indian languages, removing all others as requested.

## Target Languages
- **English**: `en`
- **Hindi**: `hi`
- **Bengali**: `bn`
- **Gujarati**: `gu`
- **Malayalam**: `ml`
- **Marathi**: `mr`
- **Tamil**: `ta`
- **Telugu**: `te`
- **Urdu**: `ur`

## Proposed Changes

### 1. Codebase Configuration
#### [MODIFY] [languageMap.dart](file:///c:/Users/user/Documents/Github%202/cashew/budget/lib/struct/languageMap.dart)
- Update `supportedLocales` map to only include the target languages.

### 2. Assets
#### [MODIFY] [translations.csv](file:///c:/Users/user/Documents/Github%202/cashew/budget/assets/translations/translations.csv)
- Remove columns corresponding to unsupported languages.
- Keep columns: `key`, `en`, `hi`, `bn`, `gu`, `ml`, `mr`, `ta`, `te`, `ur`.
- **Note**: Will use a Python script to robustly parse and rewrite the CSV to avoid encoding/formatting issues.

## Verification Plan
### Automated
- Run the python script to verify only target columns remain.
- Check `languageMap.dart` content.

### Manual
- Launch app (if possible) and check language selection menu transparency.
