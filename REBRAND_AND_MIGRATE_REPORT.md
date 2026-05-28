# Splice Rebranding & Migration Report

## I. Executive Summary
This document serves as the comprehensive record for the rebranding of "Cashew" to **"Splice"** and the strategic restriction of supported languages. It consolidates the implementation details, asset integration steps, and final verification results.

## II. Rebranding Implementation (Deep Dive)

### A. Core Identity Updates
The core application identity was updated across the entire codebase.
1.  **Project Metadata**:
    - `pubspec.yaml`: Updated `name` and `description`.
    - `README.md`: Updated project title and documentation references.
    - `lib/main.dart`: Updated `MaterialApp` title and global keys to "Splice".
    - `lib/widgets/showChangelog.dart`: Added "App rename to Splice" entry.

2.  **Hardcoded String Replacement**:
    - Performed a global search and replace for "Cashew" -> "Splice" in `lib/` and `assets/`.
    - **Key Files Modified**:
        - `lib/pages/homePage/homePage.dart`
        - `lib/widgets/importCSV.dart` & `lib/widgets/exportCSV.dart`
        - `lib/pages/autoTransactionsPageEmail.dart`
        - `lib/services/group_invite_service.dart` (Updated default Invite URL)
        - `lib/widgets/ratingPopup.dart`

3.  **Product & Subscription IDs**:
    - **File**: `lib/pages/premiumPage.dart`
    - **Action**: Renamed internal product IDs to match new branding:
        - `cashew.pro.yearly` -> `splice.pro.yearly`
        - `cashew.pro.monthly` -> `splice.pro.monthly`
        - `cashew.pro.lifetime` -> `splice.pro.lifetime`
    - **URLs**: Updated subscription management URLs (Play Store/App Store) to reflect new SKUs.

### B. Platform Configuration
Platform-specific files were manually configured to ensure the app appears as "Splice" on devices and app stores.

1.  **Android (`android/app/src/main`)**:
    - `AndroidManifest.xml`:
        - Updated `android:label` to "Splice".
        - Updated Deep Link hosts to `spliceapp.web.app` and `splice.app`.
    - `build.gradle`: Verified `applicationId` (remains `com.budget.tracker_app` to preserve existing user install base).

2.  **iOS (`ios/Runner`)**:
    - `Info.plist`: Updated `CFBundleDisplayName` and `CFBundleName` to "Splice".
    - `Runner.entitlements`: Updated Associated Domains to `applinks:spliceapp.web.app`.
    - `project.pbxproj`: Updated internal project references.

3.  **Web (`web/`)**:
    - `index.html`: Updated `<title>`, `<meta>` tags (OG/Twitter cards) to "Splice".
    - `manifest.json`: Updated PWA `name` and `short_name`.

### C. Asset Integration
New premium branding assets were generated and integrated.
- **Visual Identity**: Deep Navy, Platinum Silver, Electric Blue palette.
- **Assets Generated**:
    - **Logo**: Abstract "S" knot symbol.
    - **Banner**: Sleek, dark-mode financial visualization.
- **Integration Steps**:
    - `assets/icon/icon.png`: Replaced with new logo.
    - `web/assets/preview.png`: Replaced with new banner.
    - **Launcher Icons**: Executed `flutter_launcher_icons` to generate:
        - Adaptive Android icons (`mipmap-*`).
        - Web icons (`Icon-192.png`, `Icon-512.png`).

---

## III. Implementation Plan: Restricting Supported Languages

### Goal
Optimize the app by restricting supported languages to English and major Indian languages, removing maintenance overhead for unsupported locales.

### Target Languages
- **English**: `en`
- **Indian Languages**: Hindi (`hi`), Bengali (`bn`), Gujarati (`gu`), Malayalam (`ml`), Marathi (`mr`), Tamil (`ta`), Telugu (`te`), Urdu (`ur`).

### Implementation Changes

#### 1. Codebase Configuration
- **[languageMap.dart](../../budget/lib/struct/languageMap.dart)**: 
    - Updated `supportedLocales` map.
    - Removed keys for German, French, Spanish, etc.

#### 2. Translations Database
- **[translations.csv](../../budget/assets/translations/translations.csv)**: 
    - **Action**: Pruned columns for unsupported languages.
    - **Result**: CSV now contains only `key` + 9 supported language columns.
- **[generate-translations.py](../../budget/assets/translations/generate-translations.py)**:
    - Modified to skip downloading from Google Sheets (preserving local edits).
    - Executed to regenerate all JSON files in `assets/translations/generated/`.

---

## IV. Verification & Audit

### A. Automated Checks
1.  **Global Grep Search**:
    - **Query**: "Cashew"
    - **Scope**: Entire project directory.
    - **Result**: Zero relevant functional instances found.
        - *Note*: Instances in `audit_translations.py` and `restrict_languages.py` paths were deliberately ignored as they refer to the root directory name.
2.  **Asset Generation Log**:
    - Confirmed successful execution of `flutter_launcher_icons`.
    - Verified presence of new icon files in `android/app/src/main/res/`.

### B. Manual Validation
1.  **Translation Audit**:
    - Reviewed `translations.csv` to ensure "Cashew" was replaced by "Splice" in all target languages.
2.  **Configuration Review**:
    - Verified `Runner.entitlements` contains correct `applinks`.
    - Verified `AndroidManifest.xml` contains correct `android:host`.
    - Verified `pubspec.yaml` description syntax is valid.

## V. Conclusion
The "Splice" rebranding is **production-ready**. 
- The app identity is consistent across all platforms.
- Deep links and product IDs have been migrated.
- Language support has been successfully optimized.
- New premium assets are in place.
