import 'package:budget/social/models/friendship.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/socialRepository.dart';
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
  const FriendsPage({super.key});

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  Future<(List<Friendship>, Map<String, String>)>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() => _future = _loadFriends());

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

  Future<void> _respond(String friendshipId, FriendStatus status) async {
    try {
      await socialRepository.respondToFriendRequest(friendshipId, status);
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Couldn't respond: $e")));
      }
    }
  }

  Future<(List<Friendship>, Map<String, String>)> _loadFriends() async {
    final friends = await socialRepository.listFriendships();
    final me = authService.currentUserId ?? '';
    final ids = friends.map((f) => f.otherUser(me)).toList();
    final profiles = await socialRepository.getProfiles(ids);
    return (friends, {for (final p in profiles) p.id: p.displayName});
  }

  bool get _outlined => appStateSettings["outlinedIcons"] == true;

  Future<void> _addFriend() async {
    final added = await openBottomSheet(
      context,
      PopupFramework(title: "Add friend", child: const _AddFriendForm()),
    );
    if (added == true) _reload();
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
              final me = authService.currentUserId ?? '';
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
                                  onPressed: () => _respond(
                                      f.id, FriendStatus.accepted),
                                ),
                                IconButton(
                                  tooltip: "Decline",
                                  icon: Icon(_outlined
                                      ? Icons.close_outlined
                                      : Icons.close_rounded),
                                  onPressed: () => _respond(
                                      f.id, FriendStatus.blocked),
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
  const _AddFriendForm();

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
      final p = await socialRepository.findProfileByHandle(_controller.text);
      setState(() {
        _found = p;
        if (p == null) _error = "No user found with that handle.";
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    if (_found == null) return;
    setState(() => _busy = true);
    try {
      await socialRepository.sendFriendRequest(_found!.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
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
