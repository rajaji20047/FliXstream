import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flixquest/models/app_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flixquest/constants/app_theme_mode.dart';
import 'constants/theme_data.dart';
import 'functions/function.dart';
import 'provider/app_dependency_provider.dart';
import 'provider/recently_watched_provider.dart';
import 'provider/settings_provider.dart';
import 'screens/user/user_state.dart';
import 'widgets/occasional_effect_overlay.dart';
import 'widgets/app_presentation.dart';
import 'provider/bookmark_provider.dart';
import 'provider/named_lists_provider.dart';
import 'provider/offline_download_provider.dart';
import 'provider/wellness_provider.dart';
import 'services/app_navigator.dart';
import 'services/deep_link_dispatcher.dart';
import 'services/home_widget_service.dart';
import 'services/tmdb_connectivity.dart';
import 'mobile/app/mobile_shell.dart';
import 'mobile/app/mobile_update_gate.dart';
import 'tv/platform/device_presentation.dart';
import 'tv/navigation/tv_back_key_guard.dart';
import 'tv/widgets/tv_update_gate.dart';

class FlixQuest extends StatefulWidget {
  const FlixQuest(
      {required this.settingsProvider,
      required this.recentProvider,
      required this.bookmarkProvider,
      required this.namedListsProvider,
      required this.appDependencyProvider,
      required this.devicePresentation,
      super.key});

  final SettingsProvider settingsProvider;
  final RecentProvider recentProvider;
  final BookmarkProvider bookmarkProvider;
  final NamedListsProvider namedListsProvider;
  final AppDependencyProvider appDependencyProvider;
  final DevicePresentation devicePresentation;

  @override
  State<FlixQuest> createState() => _FlixQuestState();
}

class _FlixQuestState extends State<FlixQuest>
    with ChangeNotifier, WidgetsBindingObserver {
  Timer? _widgetRefreshDebounce;
  StreamSubscription<List<ConnectivityResult>>? _tmdbNetworkSubscription;

  final Connectivity _connectivity = Connectivity();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WellnessProvider.instance.addListener(_scheduleLocalWidgetRefresh);
    widget.bookmarkProvider.addListener(_scheduleLocalWidgetRefresh);
    TmdbConnectivity.instance.proxyUrlSource =
        () => widget.appDependencyProvider.tmdbProxy;
    unawaited(_checkTmdb());
    _tmdbNetworkSubscription = _connectivity.onConnectivityChanged.listen(
      (results) {
        final available =
            results.any((result) => result != ConnectivityResult.none);
        TmdbConnectivity.instance.updateNetworkAvailability(available);
        if (available) unawaited(_checkTmdb());
      },
      onError: (Object _) {},
    );
    fileDelete();
    // Local notification permission only (was requested at the end of the
    // removed Remote Config init); no remote services involved.
    unawaited(requestNotificationPermissions());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DeepLinkDispatcher.onAppReady();
      unawaited(_refreshHomeWidgets());
    });
  }

  Future<void> _checkTmdb({bool networkChanged = false}) =>
      TmdbConnectivity.instance.check(
        widget.appDependencyProvider.tmdbProxy,
        networkChanged: networkChanged,
      );

  void _scheduleLocalWidgetRefresh() {
    _widgetRefreshDebounce?.cancel();
    _widgetRefreshDebounce = Timer(const Duration(seconds: 3), () {
      unawaited(HomeWidgetService.instance.refreshLocal(
        wellness: WellnessProvider.instance,
        bookmarks: widget.bookmarkProvider,
      ));
    });
  }

  Future<void> _refreshHomeWidgets() => HomeWidgetService.instance.refreshAll(
        settings: widget.settingsProvider,
        dependencies: widget.appDependencyProvider,
        wellness: WellnessProvider.instance,
        bookmarks: widget.bookmarkProvider,
      );

  @override
  void didChangePlatformBrightness() {
    // The only mode that follows the device is 'system': a system theme
    // change while the app is running rebuilds so the resolved theme
    // (read fresh from the platform dispatcher in the build below) flips
    // between light and dark. Manual Light/Dark/AMOLED choices ignore it.
    if (widget.settingsProvider.appTheme == kSystemThemeMode && mounted) {
      setState(() {});
    }
    super.didChangePlatformBrightness();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      return;
    }
    DeepLinkDispatcher.onAppReady();
    unawaited(_checkTmdb());
    unawaited(_refreshHomeWidgets());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WellnessProvider.instance.removeListener(_scheduleLocalWidgetRefresh);
    widget.bookmarkProvider.removeListener(_scheduleLocalWidgetRefresh);
    _widgetRefreshDebounce?.cancel();
    _tmdbNetworkSubscription?.cancel();
    TmdbConnectivity.instance.proxyUrlSource = null;
    super.dispose();
  }

  @override
  @override
  Widget build(BuildContext context) {
    // SystemChrome.setPreferredOrientations([
    //   isTablet(context)
    //       ? DeviceOrientation.landscapeLeft
    //       : DeviceOrientation.portraitUp,
    // ]);
    return MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) {
            return widget.settingsProvider;
          }),
          ChangeNotifierProvider(create: (_) {
            return widget.recentProvider;
          }),
          ChangeNotifierProvider(create: (_) {
            return widget.bookmarkProvider;
          }),
          ChangeNotifierProvider(create: (_) {
            return widget.namedListsProvider;
          }),
          ChangeNotifierProvider(create: (_) {
            return widget.appDependencyProvider;
          }),
          ChangeNotifierProvider(
            create: (_) => OfflineDownloadProvider()..initialize(),
          ),
          ChangeNotifierProvider.value(value: WellnessProvider.instance),
        ],
        child:
            Consumer3<SettingsProvider, RecentProvider, AppDependencyProvider>(
                builder: (context, settingsProvider, recentProvider,
                    appDependencyProvider, snapshot) {
          return AppPresentation(
            settings: settingsProvider,
            detectedPresentation: widget.devicePresentation,
            navigatorKey: appNavigatorKey,
            builder: (context, devicePresentation) => DynamicColorBuilder(
              builder: (lightDynamic, darkDynamic) {
                // No MediaQuery exists above this MaterialApp, so the
                // system brightness comes from the platform dispatcher;
                // didChangePlatformBrightness above rebuilds on change.
                final resolvedThemeMode =
                    settingsProvider.resolvedAppTheme(
                  WidgetsBinding.instance.platformDispatcher.platformBrightness,
                );
                final isDarkTheme =
                    isDarkResolvedThemeMode(resolvedThemeMode);
                final palette = AppColorsList().appColors(
                  isDarkTheme,
                  customColor: settingsProvider.customAppColor > 0
                      ? settingsProvider.customAppColor
                      : null,
                );
                final selectedAppColor = palette.firstWhere(
                  (color) => color.index == settingsProvider.appColorIndex,
                  orElse: () => palette.first,
                );
                final appTheme = Styles.themeData(
                  appThemeMode: resolvedThemeMode,
                  isM3Enabled: settingsProvider.isMaterial3Enabled,
                  lightDynamicColor: lightDynamic,
                  darkDynamicColor: darkDynamic,
                  context: context,
                  appColor: selectedAppColor,
                  compactCorners:
                      devicePresentation != DevicePresentation.television,
                  occasionalTheme: appDependencyProvider.activeOccasionalTheme,
                  ambientColor: appDependencyProvider.activeAmbientColor,
                );
                unawaited(
                  HomeWidgetService.instance.syncResolvedTheme(appTheme),
                );
                final app = MaterialApp(
                  restorationScopeId: 'flixquest',
                  navigatorKey: appNavigatorKey,
                  localizationsDelegates: context.localizationDelegates,
                  supportedLocales: context.supportedLocales,
                  locale: context.locale,
                  debugShowCheckedModeBanner: false,
                  builder: (context, child) =>
                      AnnotatedRegion<SystemUiOverlayStyle>(
                    value: SystemUiOverlayStyle(
                      // Beta93 item 5: the engine sets a 25%-opaque black
                      // status-bar scrim (0x40000000) and only re-sets the
                      // colour when a Dart style supplies a non-null
                      // statusBarColor — the fork never did (except the
                      // watch page), so a dark strip sat behind the status
                      // bar on Android 14 and below (API ≤ 34; on 15+ the
                      // OS forces a transparent bar). Transparent here,
                      // with the icon brightness paired per theme so white
                      // icons never land on a light background.
                      statusBarColor: Colors.transparent,
                      statusBarIconBrightness:
                          isDarkTheme ? Brightness.light : Brightness.dark,
                      systemNavigationBarColor: Colors.transparent,
                      systemNavigationBarDividerColor: Colors.transparent,
                      systemNavigationBarIconBrightness:
                          isDarkTheme ? Brightness.light : Brightness.dark,
                      systemNavigationBarContrastEnforced: false,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (devicePresentation == DevicePresentation.television)
                          TvUpdateGate(child: child ?? const SizedBox.shrink())
                        else
                          MobileUpdateGate(
                              child: child ?? const SizedBox.shrink()),
                        // Mounted for television too, same as mobile: the
                        // overlay is non-interactive and its visibility
                        // wiring (shouldShowOccasionalEffects) already
                        // suppresses it where effects do not belong, so TV
                        // gets the seasonal effects (Diwali from Nov 6)
                        // that mobile already shows.
                        OccasionalEffectOverlay(
                          theme: appDependencyProvider.activeOccasionalTheme,
                          enabled: appDependencyProvider
                              .shouldShowOccasionalEffects,
                          visibilityListenable: appDependencyProvider,
                          visibilityResolver: () => appDependencyProvider
                              .shouldShowOccasionalEffects,
                        ),
                      ],
                    ),
                  ),
                  theme: appTheme,
                  home: UserState(
                    key: ValueKey<DevicePresentation>(devicePresentation),
                    devicePresentation: devicePresentation,
                  ),
                );
                // Wraps the app itself: it has to hear about system Backs
                // before the navigator does. Keep the wrapper mounted in both
                // modes so the navigator's home builder stays up to date.
                return TvBackKeyGuard(
                  enabled: devicePresentation == DevicePresentation.television,
                  child: app,
                );
              },
            ),
          );
        }));
  }
}

/// The phone and tablet app, under its bottom bar.
class FlixQuestHomePage extends StatelessWidget {
  const FlixQuestHomePage({
    super.key,
  });

  @override
  Widget build(BuildContext context) => const MobileShell();
}
