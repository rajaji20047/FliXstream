import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../flixquest_main.dart';
import '../../services/auth_session_controller.dart';
import '../../tv/app/tv_home_shell.dart';
import '../../tv/platform/device_presentation.dart';
import '../../tv/screens/tv_landing_screen.dart';
import '../common/landing_screen.dart';

class UserState extends StatelessWidget {
  const UserState({
    required this.devicePresentation,
    super.key,
  });

  final DevicePresentation devicePresentation;

  @override
  Widget build(BuildContext context) {
    final authSession = AuthSessionController.instance..initialize();
    return AuthStateRouter(
      userIdListenable: authSession.userId,
      builder: (context, isAuthenticated) {
        // JioFix: Firebase is now wired with a real project, so the auth
        // gate follows the actual session. Signed-out users land on the
        // login screen; guests and signed-in users go straight home.
        return presentationShellFor(
          devicePresentation: devicePresentation,
          isAuthenticated: isAuthenticated,
        );
      },
    );
  }
}

class AuthStateRouter extends StatelessWidget {
  const AuthStateRouter({
    required this.userIdListenable,
    required this.builder,
    super.key,
  });

  final ValueListenable<String?> userIdListenable;
  final Widget Function(BuildContext context, bool isAuthenticated) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: userIdListenable,
      builder: (context, userId, _) => KeyedSubtree(
        key: ValueKey(userId ?? 'signed-out'),
        child: builder(context, userId != null),
      ),
    );
  }
}

Widget presentationShellFor({
  required DevicePresentation devicePresentation,
  required bool isAuthenticated,
}) {
  return switch ((devicePresentation, isAuthenticated)) {
    (DevicePresentation.television, true) => const TvHomeShell(),
    (DevicePresentation.television, false) => const TvLandingScreen(),
    (DevicePresentation.handheld, true) => const FlixQuestHomePage(),
    (DevicePresentation.handheld, false) => const LandingScreen(),
  };
}
