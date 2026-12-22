import 'package:budget/social/models/friendship.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/social_data_source.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

class FriendsPage extends StatefulWidget {
  const FriendsPage({
    this.dataSource,
    this.currentUserId,
    super.key,
  });

  final SocialDataSource? dataSource;
  final String? currentUserId;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  Future<(List<Friendship>, Map<String, String>)>? _future;

  SocialDataSource get _repo => widget.dataSource ?? defaultSocialDataSource;
  String get _me => widget.currentUserId ?? authService.currentUserId ?? '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = _loadFriends();
    });
  }

  String _statusText(Friendship f, String me) {
    switch (f.status) {
      case FriendStatus.accepted:
        return "Friend";
      case FriendStatus.pending:
        return f.requestedBy == me ? "Request sent" : "Wants to be friends";
      case FriendStatus.blocked:
        return "Blocked";
    }
  }

  Future<void> _accept(String friendshipId) async {
    try {
      await _repo.respondToFriendRequest(friendshipId, FriendStatus.accepted);
      if (mounted) _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't accept: $e")),
        );
      }
    }
  }

  /// Declining a friend request removes the pending row instead of blocking (`F-012`).
  Future<void> _decline(String friendshipId) async {
    try {
      await _repo.removeFriendship(friendshipId);
      if (mounted) _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't decline: $e")),
        );
      }
    }
  }

  Future<(List<Friendship>, Map<String, String>)> _loadFriends() async {
    final List<Friendship> friends = await _repo.listFriendships();
    final String me = _me;
    final List<String> ids = friends.map((f) => f.otherUser(me)).toList();
    final List<Profile> profiles = await _repo.getProfiles(ids);
    return (friends, {for (final p in profiles) p.id: p.displayName});
  }

  bool get _outlined => appStateSettings["outlinedIcons"] == true;

  Future<void> _addFriend() async {
    final added = await openBottomSheet(
      context,
      PopupFramework(
        title: "Add friend",
        child: _AddFriendForm(dataSource: _repo, currentUserId: _me),
      ),
    );
    if (added == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "Friends",
      backButton: true,
      horizontalPaddingConstrained: true,
      actions: [
        IconButton(
          tooltip: "Add friend",
          onPressed: _addFriend,
          icon: Icon(_outlined
              ? Icons.person_add_outlined
              : Icons.person_add_alt_1_rounded),
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: FutureBuilder<(List<Friendship>, Map<String, String>)>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snap.hasError) {
                return SocialMessage(
                  text: "Couldn't load friends.\n${snap.error}",
                  action: Button(
                      label: "Retry", expandedLayout: false, onTap: _reload),
                );
              }
              final friends = snap.data?.$1 ?? [];
              final names = snap.data?.$2 ?? {};
              final me = _me;
              if (friends.isEmpty) {
                return SocialMessage(
                  text:
                      "No friends yet. Add someone by their handle to split expenses.",
                  action: Button(
                      label: "Add friend",
                      expandedLayout: false,
                      onTap: _addFriend),
                );
              }
              return Column(
                children: [
                  for (final f in friends)
                    ListTile(
                      leading: Icon(_outlined
                          ? Icons.person_outline
                          : Icons.person_rounded),
                      title: TextFont(
                        text: names[f.otherUser(me)] ?? "Friend",
                        fontSize: 16,
                      ),
                      subtitle: TextFont(
                        text: _statusText(f, me),
                        fontSize: 13,
                      ),
                      trailing: (f.status == FriendStatus.pending &&
                              f.requestedBy != me)
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: "Accept",
                                  icon: Icon(_outlined
                                      ? Icons.check_outlined
                                      : Icons.check_rounded),
                                  onPressed: () => _accept(f.id),
                                ),
                                IconButton(
                                  tooltip: "Decline",
                                  icon: Icon(_outlined
                                      ? Icons.close_outlined
                                      : Icons.close_rounded),
                                  onPressed: () => _decline(f.id),
                                ),
                              ],
                            )
                          : null,
                    ),
                  const SizedBox(height: 40),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Add-friend flow: look up a profile by handle, then send a request.
class _AddFriendForm extends StatefulWidget {
  const _AddFriendForm({
    required this.dataSource,
    required this.currentUserId,
  });

  final SocialDataSource dataSource;
  final String currentUserId;

  @override
  State<_AddFriendForm> createState() => _AddFriendFormState();
}

class _AddFriendFormState extends State<_AddFriendForm> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  Profile? _found;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
    });
    try {
      final p = await widget.dataSource.findProfileByHandle(_controller.text);
      if (!mounted) return;
      if (p != null && p.id == widget.currentUserId) {
        setState(() {
          _found = null;
          _error = "You cannot add yourself as a friend.";
        });
        return;
      }
      setState(() {
        _found = p;
        if (p == null) _error = "No user found with that handle.";
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    if (_found == null) return;
    if (_found!.id == widget.currentUserId) {
      setState(() => _error = "You cannot add yourself as a friend.");
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.dataSource.sendFriendRequest(_found!.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextInput(
          labelText: "Friend's handle",
          controller: _controller,
          autoFocus: true,
          onSubmitted: (_) => _search(),
        ),
        if (_found != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextFont(
              text: "Found: ${_found!.displayName} (@${_found!.handle})",
              fontSize: 15,
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextFont(
              text: _error!,
              fontSize: 14,
              maxLines: 3,
              textColor: Theme.of(context).colorScheme.error,
            ),
          ),
        const SizedBox(height: 16),
        Button(
          label: _busy
              ? "Please wait…"
              : (_found == null ? "Search" : "Send request"),
          expandedLayout: true,
          onTap: () {
            if (_busy) return;
            if (_found == null) {
              _search();
            } else {
              _add();
            }
          },
        ),
      ],
    );
  }
}
