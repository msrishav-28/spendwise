import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// A centered empty/error/sign-in message used across the social screens.
class SocialMessage extends StatelessWidget {
  const SocialMessage({required this.text, this.action, super.key});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TextFont(
            text: text,
            fontSize: 16,
            textAlign: TextAlign.center,
            maxLines: 8,
          ),
          if (action != null) ...[
            const SizedBox(height: 20),
            action!,
          ],
        ],
      ),
    );
  }
}
