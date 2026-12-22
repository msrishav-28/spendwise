/// Spendwise — Supabase client configuration.
///
/// URL + anon key are injected at BUILD TIME via `--dart-define` and are never
/// committed. The anon key is public-by-design (it ships in the client); Row-
/// Level-Security is the real security boundary. See `docs/SETUP.md` and
/// `docs/04_SUPABASE_BACKEND.md`.
///
/// Local build / run:
///   flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
/// Web/CI build: the same defines are passed by `.github/workflows/deploy-web.yml`.
///
/// IMPORTANT: when no keys are provided the app must remain fully usable offline
/// (personal finance on local Drift). [initializeSupabase] is a safe no-op in
/// that case and never throws — Supabase only powers the social + cloud-sync
/// layer, which simply stays disabled until configured.
library;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String supabaseUrl =
    String.fromEnvironment('SUPABASE_URL', defaultValue: '');
const String supabaseAnonKey =
    String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');

/// True when both build-time keys were supplied.
bool get isSupabaseConfigured =>
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

bool _initialized = false;

/// True only after [initializeSupabase] succeeded; guard all client access with this.
bool get isSupabaseReady => _initialized;

/// Initialize the Supabase client if configured. Safe to call unconditionally:
/// it's a no-op (and never throws) when keys are absent, so app boot is never
/// blocked or crashed by missing/invalid backend config.
Future<void> initializeSupabase() async {
  if (_initialized || !isSupabaseConfigured) return;
  try {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
    _initialized = true;
  } catch (e) {
    // Never let a backend init failure crash startup; social features simply
    // stay disabled. (Personal finance is local-first and works without it.)
    if (kDebugMode) {
      debugPrint('Supabase initialize failed; social features disabled: $e');
    }
  }
}

/// The Supabase client. Only valid after a successful [initializeSupabase];
/// callers must check [isSupabaseReady] first.
SupabaseClient get supabase => Supabase.instance.client;
