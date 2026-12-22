import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/social/pages/authPage.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Returns `true` when the browser persistence reminder should be rendered:
/// only on Web when not signed in to cloud sync and not yet dismissed.
bool shouldShowWebPersistenceBanner({
  required bool isWeb,
  required bool isSignedIn,
  required bool dismissed,
}) {
  return isWeb && !isSignedIn && !dismissed;
}

/// Non-blocking banner on Web warning Safari/WebKit and local-only users that
/// browser IndexedDB storage can be evicted if untouched (e.g. Safari 7-day ITP)
/// and offering a direct path to Spendwise Cloud Sign-In or manual backup.
class WebPersistenceNoticeBanner extends StatefulWidget {
  const WebPersistenceNoticeBanner({
    super.key,
    this.forceShowForTest,
    this.isSignedInOverride,
    this.onSignInTap,
  });

  final bool? forceShowForTest;
  final bool? isSignedInOverride;
  final VoidCallback? onSignInTap;

  @override
  State<WebPersistenceNoticeBanner> createState() =>
      _WebPersistenceNoticeBannerState();
}

class _WebPersistenceNoticeBannerState
    extends State<WebPersistenceNoticeBanner> {
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _dismissed = appStateSettings["dismissedWebItpWarning"] == true;
  }

  bool get _isSignedIn {
    if (widget.isSignedInOverride != null) {
      return widget.isSignedInOverride!;
    }
    if (!isSupabaseReady) return false;
    return supabase.auth.currentUser != null;
  }

  void _dismiss() {
    setState(() {
      _dismissed = true;
    });
    if (widget.forceShowForTest == null) {
      updateSettings(
        "dismissedWebItpWarning",
        true,
        pagesNeedingRefresh: const <int>[],
        updateGlobalState: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool show = shouldShowWebPersistenceBanner(
      isWeb: widget.forceShowForTest ?? kIsWeb,
      isSignedIn: _isSignedIn,
      dismissed: _dismissed,
    );
    if (!show) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsetsDirectional.only(
        bottom: 13,
        start: 13,
        end: 13,
      ),
      child: Container(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 15,
          vertical: 14,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadiusDirectional.circular(15),
          color: getColor(context, "lightDarkAccentHeavyLight"),
          boxShadow: boxShadowCheck(boxShadowGeneral(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 22,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      TextFont(
                        text: "Local browser storage only",
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        maxLines: 2,
                      ),
                      SizedBox(height: 4),
                      TextFont(
                        text:
                            "Safari and some browsers clear local web storage after 7 days of inactivity. Sign in to sync or export a backup regularly.",
                        fontSize: 13.5,
                        maxLines: 4,
                      ),
                    ],
                  ),
                ),
                Tappable(
                  borderRadius: 100,
                  color: Colors.transparent,
                  onTap: _dismiss,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: getColor(context, "textLight"),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Button(
                    label: "Sign in to sync",
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    fontSize: 14,
                    onTap: () {
                      if (widget.onSignInTap != null) {
                        widget.onSignInTap!();
                      } else {
                        pushRoute(context, const AuthPage());
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Tappable(
                  borderRadius: 10,
                  color: Colors.transparent,
                  onTap: _dismiss,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: TextFont(
                      text: "Dismiss",
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      textColor: getColor(context, "textLight"),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
