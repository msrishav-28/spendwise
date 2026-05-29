import 'package:budget/social/models/parse.dart';

/// A user profile (1:1 with Supabase `auth.users`). Mirrors `public.profiles`
/// (see budget/supabase/migrations/0001_profiles.sql).
class Profile {
  final String id; // uuid == auth.users.id
  final String handle;
  final String displayName;
  final String? avatarUrl;
  final String defaultCurrency;

  const Profile({
    required this.id,
    required this.handle,
    required this.displayName,
    this.avatarUrl,
    this.defaultCurrency = 'USD',
  });

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        id: asString(json['id']),
        handle: asString(json['handle']),
        displayName: asString(json['display_name']),
        avatarUrl: asStringOrNull(json['avatar_url']),
        defaultCurrency: asString(json['default_currency']).isEmpty
            ? 'USD'
            : asString(json['default_currency']),
      );

  /// For inserts/updates. `id` is set from the authenticated user, not sent here
  /// unless explicitly upserting.
  Map<String, dynamic> toJson() => {
        'id': id,
        'handle': handle,
        'display_name': displayName,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
        'default_currency': defaultCurrency,
      };

  Profile copyWith({
    String? handle,
    String? displayName,
    String? avatarUrl,
    String? defaultCurrency,
  }) =>
      Profile(
        id: id,
        handle: handle ?? this.handle,
        displayName: displayName ?? this.displayName,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      );
}
