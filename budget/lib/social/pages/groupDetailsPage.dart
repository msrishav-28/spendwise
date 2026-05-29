import 'package:budget/social/models/group.dart';
import 'package:budget/social/repository/socialRepository.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// A group's detail screen. v1: shows members. Shared expenses, balances, and
/// settle-up are built on top of this next (expenseRepository is ready).
class GroupDetailsPage extends StatefulWidget {
  const GroupDetailsPage({required this.group, super.key});
  final SpendGroup group;

  @override
  State<GroupDetailsPage> createState() => _GroupDetailsPageState();
}

class _GroupDetailsPageState extends State<GroupDetailsPage> {
  Future<List<GroupMember>>? _members;

  @override
  void initState() {
    super.initState();
    _members = socialRepository.listMembers(widget.group.id);
  }

  bool get _outlined => appStateSettings["outlinedIcons"] == true;

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: widget.group.name,
      backButton: true,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TextFont(
                    text: "Members", fontSize: 18, fontWeight: FontWeight.bold),
                const SizedBox(height: 4),
                FutureBuilder<List<GroupMember>>(
                  future: _members,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (snap.hasError) {
                      return SocialMessage(
                          text: "Couldn't load members.\n${snap.error}");
                    }
                    final members = snap.data ?? [];
                    return Column(
                      children: [
                        for (final m in members)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(_outlined
                                ? Icons.person_outline
                                : Icons.person_rounded),
                            title: TextFont(
                              text: m.role == MemberRole.owner
                                  ? "Owner"
                                  : "Member",
                              fontSize: 15,
                            ),
                            subtitle:
                                TextFont(text: m.userId, fontSize: 11, maxLines: 1),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
                const TextFont(
                    text: "Expenses & balances",
                    fontSize: 18,
                    fontWeight: FontWeight.bold),
                const SizedBox(height: 8),
                TextFont(
                  text:
                      "Shared expenses, splitting, and settle-up are built next "
                      "on this group (the split engine, balance calculator, and "
                      "expense repository are ready and tested).",
                  fontSize: 14,
                  maxLines: 5,
                  textColor: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
