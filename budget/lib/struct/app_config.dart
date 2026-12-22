import 'dart:async';

import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/struct/logging.dart';
import 'package:flutter/foundation.dart';

/// Parsed semantic version supporting optional `-prerelease` and `+build`
/// metadata (e.g., `5.4.3+416` or `1.2.0-beta.1`).
class SemanticVersion implements Comparable<SemanticVersion> {
  const SemanticVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.preRelease = const <String>[],
    this.buildMetadata,
  });

  final int major;
  final int minor;
  final int patch;
  final List<String> preRelease;
  final String? buildMetadata;

  static final RegExp _pattern = RegExp(
    r'^\s*v?(\d+)\.(\d+)(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?\s*$',
  );

  /// Parses [raw] into a [SemanticVersion], returning `null` if malformed.
  static SemanticVersion? tryParse(String? raw) {
    if (raw == null) return null;
    final Match? match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    final int? major = int.tryParse(match.group(1) ?? '');
    final int? minor = int.tryParse(match.group(2) ?? '');
    final int patch =
        match.group(3) == null ? 0 : (int.tryParse(match.group(3)!) ?? -1);
    if (major == null || minor == null || patch < 0) return null;
    final String? preRaw = match.group(4);
    final List<String> pre = preRaw == null || preRaw.isEmpty
        ? const <String>[]
        : preRaw.split('.');
    return SemanticVersion(
      major: major,
      minor: minor,
      patch: patch,
      preRelease: pre,
      buildMetadata: match.group(5),
    );
  }

  /// Stable integer weight (`major * 1_000_000 + minor * 1_000 + patch`) so
  /// changelog comparisons preserve monotonic ordering without failing on `+build`.
  int toMonotonicInt() => major * 1000000 + minor * 1000 + patch;

  @override
  int compareTo(SemanticVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    if (preRelease.isEmpty && other.preRelease.isEmpty) return 0;
    if (preRelease.isEmpty) return 1;
    if (other.preRelease.isEmpty) return -1;
    final int minLen = preRelease.length < other.preRelease.length
        ? preRelease.length
        : other.preRelease.length;
    for (int i = 0; i < minLen; i++) {
      final String a = preRelease[i];
      final String b = other.preRelease[i];
      if (a == b) continue;
      final int? aNum = int.tryParse(a);
      final int? bNum = int.tryParse(b);
      if (aNum != null && bNum != null) return aNum.compareTo(bNum);
      if (aNum != null) return -1;
      if (bNum != null) return 1;
      return a.compareTo(b);
    }
    return preRelease.length.compareTo(other.preRelease.length);
  }

  @override
  String toString() {
    final String pre = preRelease.isEmpty ? '' : '-${preRelease.join('.')}';
    final String build = buildMetadata == null ? '' : '+$buildMetadata';
    return '$major.$minor.$patch$pre$build';
  }
}

/// Row returned from Supabase `public.app_config`.
class AppConfigRecord {
  const AppConfigRecord({
    required this.platform,
    required this.minVersion,
    required this.latestVersion,
  });

  final String platform;
  final String minVersion;
  final String latestVersion;

  factory AppConfigRecord.fromJson(Map<String, dynamic> json) {
    return AppConfigRecord(
      platform: (json['platform'] ?? '').toString().trim(),
      minVersion: (json['min_version'] ?? '').toString().trim(),
      latestVersion: (json['latest_version'] ?? '').toString().trim(),
    );
  }
}

enum AppVersionUrgency {
  upToDate,
  updateAvailable,
  updateRequired,
}

class AppVersionStatus {
  const AppVersionStatus({
    required this.urgency,
    required this.currentVersion,
    this.minVersion,
    this.latestVersion,
  });

  final AppVersionUrgency urgency;
  final String currentVersion;
  final String? minVersion;
  final String? latestVersion;

  bool get needsPrompt => urgency != AppVersionUrgency.upToDate;
}

/// Injected data source interface for fetching platform app-config metadata.
abstract interface class AppConfigDataSource {
  Future<AppConfigRecord?> fetchPlatformConfig(String platform);
}

/// Reads `public.app_config` from Supabase when initialized; returns `null` when
/// offline or when backend keys are omitted.
class SupabaseAppConfigDataSource implements AppConfigDataSource {
  const SupabaseAppConfigDataSource({
    this.timeout = const Duration(seconds: 6),
  });

  final Duration timeout;

  @override
  Future<AppConfigRecord?> fetchPlatformConfig(String platform) async {
    if (!isSupabaseReady) return null;
    try {
      final dynamic row = await supabase
          .from('app_config')
          .select('platform, min_version, latest_version')
          .eq('platform', platform)
          .maybeSingle()
          .timeout(timeout);
      if (row is Map<String, dynamic>) {
        return AppConfigRecord.fromJson(row);
      }
      if (row is Map) {
        return AppConfigRecord.fromJson(Map<String, dynamic>.from(row));
      }
      return null;
    } catch (e) {
      logDebug('AppConfig fetch skipped: $e');
      return null;
    }
  }
}

/// Evaluates whether the running app meets `min_version` or trails `latest_version`.
class AppConfigChecker {
  const AppConfigChecker({required this.dataSource});

  final AppConfigDataSource dataSource;

  static String currentPlatformKey({bool? isWebOverride}) {
    final bool web = isWebOverride ?? kIsWeb;
    if (web) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }

  /// Evaluates [config] synchronously against [currentVersion].
  static AppVersionStatus evaluateVersion({
    required String currentVersion,
    required AppConfigRecord? config,
  }) {
    final SemanticVersion? current = SemanticVersion.tryParse(currentVersion);
    if (current == null || config == null) {
      return AppVersionStatus(
        urgency: AppVersionUrgency.upToDate,
        currentVersion: currentVersion,
      );
    }

    final SemanticVersion? minVer =
        SemanticVersion.tryParse(config.minVersion);
    final SemanticVersion? latestVer =
        SemanticVersion.tryParse(config.latestVersion);

    if (minVer != null && current.compareTo(minVer) < 0) {
      return AppVersionStatus(
        urgency: AppVersionUrgency.updateRequired,
        currentVersion: currentVersion,
        minVersion: config.minVersion,
        latestVersion: config.latestVersion,
      );
    }

    if (latestVer != null && current.compareTo(latestVer) < 0) {
      return AppVersionStatus(
        urgency: AppVersionUrgency.updateAvailable,
        currentVersion: currentVersion,
        minVersion: config.minVersion,
        latestVersion: config.latestVersion,
      );
    }

    return AppVersionStatus(
      urgency: AppVersionUrgency.upToDate,
      currentVersion: currentVersion,
      minVersion: config.minVersion,
      latestVersion: config.latestVersion,
    );
  }

  Future<AppVersionStatus> check({
    required String currentVersion,
    String? platform,
  }) async {
    final String resolvedPlatform = platform ?? currentPlatformKey();
    AppConfigRecord? config;
    try {
      config = await dataSource.fetchPlatformConfig(resolvedPlatform);
    } catch (e) {
      logDebug('AppConfig check failed safely: $e');
      config = null;
    }
    return evaluateVersion(
      currentVersion: currentVersion,
      config: config,
    );
  }
}
