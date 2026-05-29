import 'package:budget/functions.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/pages/authPage.dart';
import 'package:budget/social/pages/friendsPage.dart';
import 'package:budget/social/pages/groupDetailsPage.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/socialRepository.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';

/// The social hub: the groups you share expenses in. Reachable once signed in.
class GroupsListPage extends StatefulWidget {
  const GroupsListPage({super.key, this.backButton = true});
  final bool backButton;

  @override
  State<GroupsListPage> createState() => _GroupsListPageState();
}

class _GroupsListPageState extends State<GroupsListPage> {
  Future<List<SpendGroup>>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    if (isSupabaseConfigured && authService.isSignedIn) {
      setState(() => _future = socialRepository.listGroups());
    } else {
      setState(() => _future = null);
    }
  }

  bool get _outlined => appStateSettings["outlinedIcons"] == true;

  Future<void> _createGroup() async {
    final controller = TextEditingController();
    final created = await openBottomSheet(
      context,
      PopupFramework(
        title: "New group",
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextInput(
              labelText: "Group name",
              controller: controller,
              autoFocus: true,
            ),
            const SizedBox(height: 16),
            Button(
              label: "Create",
              expandedLayout: true,
              onTap: () async {
                final name = controller.text.trim();
                if (name.isEmpty) return;
                await socialRepository.createGroup(name: name);
                if (mounted) Navigator.of(context).pop(true);
              },
            ),
          ],
        ),
      ),
    );
    if (created == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "Groups",
      backButton: widget.backButton,
      horizontalPaddingConstrained: true,
      actions: [
        if (isSupabaseConfigured && authService.isSignedIn) ...[
          IconButton(
            tooltip: "Friends",
            onPressed: () async {
              await pushRoute(context, const FriendsPage());
            },
            icon: Icon(_outlined ? Icons.people_outline : Icons.people_rounded),
          ),
          IconButton(
            tooltip: "New group",
            onPressed: _createGroup,
            icon: Icon(_outlined ? Icons.add_outlined : Icons.add_rounded),
          ),
        ],
      ],
      slivers: [
        SliverToBoxAdapter(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (!isSupabaseConfigured) {
      return const SocialMessage(
        text: "Cloud accounts aren't configured in this build.",
      );
    }
    if (!authService.isSignedIn) {
      return SocialMessage(
        text: "Sign in to create groups and split expenses with friends.",
        action: Button(
          label: "Sign in",
          expandedLayout: false,
          onTap: () async {
            final ok = await pushRoute(context, const AuthPage());
            if (ok == true) _reload();
          },
        ),
      );
    }
    return FutureBuilder<List<SpendGroup>>(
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
            text: "Couldn't load your groups.\n${snap.error}",
            action: Button(
              label: "Retry", expandedLayout: false, onTap: _reload),
          );
        }
        final groups = snap.data ?? [];
        if (groups.isEmpty) {
          return SocialMessage(
            text: "No groups yet. Create one to start splitting expenses.",
            action: Button(
              label: "New group", expandedLayout: false, onTap: _createGroup),
          );
        }
        return Column(
          children: [
            for (final g in groups)
              ListTile(
                leading: Text(g.emojiIcon ?? "👥",
                    style: const TextStyle(fontSize: 24)),
                title: TextFont(text: g.name, fontSize: 17, fontWeight: FontWeight.bold),
                subtitle: TextFont(text: g.groupType.name, fontSize: 13),
                trailing: Icon(_outlined
                    ? Icons.chevron_right_outlined
                    : Icons.chevron_right_rounded),
                onTap: () async {
                  await pushRoute(context, GroupDetailsPage(group: g));
                  _reload();
                },
              ),
            const SizedBox(height: 40),
          ],
        );
      },
    );
  }
}
