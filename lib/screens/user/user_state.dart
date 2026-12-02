import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../flixquest_main.dart';
import '../../preferences/app_dependency_preferences.dart';
import '../../provider/app_dependency_provider.dart';
import '../../services/app_update_service.dart';
import '../../tv/app/tv_home_shell.dart';
import '../../tv/platform/device_presentation.dart';
import '../common/update_screen.dart';

class UserState extends StatefulWidget {
  const UserState({
    required this.devicePresentation,
    super.key,
  });

  final DevicePresentation devicePresentation;

  @override
  State<UserState> createState() => _UserStateState();
}

class _UserStateState extends State<UserState> {
  PackageInfo? _packageInfo;
  bool _optionalPromptScheduled = false;
  bool _optionalPromptShown = false;

  @override
  void initState() {
    super.initState();
    if (widget.devicePresentation == DevicePresentation.handheld) {
      _loadPackageInfo();
    }
  }

  Future<void> _loadPackageInfo() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) {
      setState(() => _packageInfo = info);
    }
  }

  /// Shows a dismissible "update available" popup once per released build,
  /// for users whose update is optional (not forced).
  Future<void> _maybeShowOptionalUpdate() async {
    if (_optionalPromptShown) return;
    _optionalPromptShown = true;
    final info = _packageInfo;
    if (info == null || !mounted) return;
    final config = context.read<AppDependencyProvider>();
    final remoteBuild = AppUpdateService.effectiveBuildNumber(
      latestBuildNumber: config.latestBuildNumber,
      minimumBuildNumber: config.minimumBuildNumber,
    );
    if (remoteBuild <= 0) return;
    final prefs = AppDependencies();
    final dismissed = await prefs.getDismissedOptionalUpdateBuild();
    if (dismissed >= remoteBuild || !mounted) return;
    final updateNow = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('update_available')),
        content: Text(tr('update_available_desc')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('later')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('update_now')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    await prefs.setDismissedOptionalUpdateBuild(remoteBuild);
    if (!mounted) return;
    if (updateNow == true) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const UpdateScreen(isForced: false),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appDependency = context.watch<AppDependencyProvider>();

    if (widget.devicePresentation == DevicePresentation.handheld &&
        _packageInfo != null) {
      final isUpdateAvailable = AppUpdateService.isAvailable(
        packageInfo: _packageInfo!,
        remoteVersion: appDependency.latestAppVersion,
        latestBuildNumber: appDependency.latestBuildNumber,
        minimumBuildNumber: appDependency.minimumBuildNumber,
      );
      if (isUpdateAvailable) {
        final currentBuild =
            int.tryParse(_packageInfo!.buildNumber) ?? 0;
        // Builds below the remotely configured minimum are always forced
        // (e.g. a broken old build), while everyone else follows the
        // optional/forced flag.
        final forceRequired = AppUpdateService.isForceRequired(
          currentBuild: currentBuild,
          minimumBuildNumber: appDependency.minimumBuildNumber,
        );
        if (appDependency.isForcedUpdate || forceRequired) {
          return const UpdateScreen(isForced: true);
        }
        // Optional update: let the app open, then offer a dismissible popup.
        if (!_optionalPromptScheduled) {
          _optionalPromptScheduled = true;
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _maybeShowOptionalUpdate());
        }
      }
    }

    // No sign-in any more: the app always opens straight into the home
    // shell for the current device presentation.
    return presentationShellFor(
      devicePresentation: widget.devicePresentation,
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
