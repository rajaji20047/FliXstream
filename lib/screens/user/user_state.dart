import 'package:flutter/material.dart';

import '../../flixquest_main.dart';
import '../../tv/app/tv_home_shell.dart';
import '../../tv/platform/device_presentation.dart';

class UserState extends StatelessWidget {
  const UserState({
    required this.devicePresentation,
    super.key,
  });

  final DevicePresentation devicePresentation;

  @override
  Widget build(BuildContext context) {
    // No sign-in any more: the app always opens straight into the home
    // shell for the current device presentation.
    return presentationShellFor(
      devicePresentation: devicePresentation,
    );
  }
}

Widget presentationShellFor({
  required DevicePresentation devicePresentation,
}) {
  return switch (devicePresentation) {
    DevicePresentation.television => const TvHomeShell(),
    DevicePresentation.handheld => const FlixQuestHomePage(),
  };
}
