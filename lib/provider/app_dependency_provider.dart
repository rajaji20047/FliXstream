import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../constants/api_constants.dart';
import '../models/occasional_theme.dart';
import '../preferences/app_dependency_preferences.dart';
import '../services/kaveri_service.dart';

class AppDependencyProvider extends ChangeNotifier {
  final AppDependencies _preferences = AppDependencies();
  final math.Random _random = math.Random();

  List<String> _flixquestApiInstances = const <String>[];
  List<String> get flixquestAPIInstances =>
      List<String>.unmodifiable(_flixquestApiInstances);

  /// The instance this launch settled on, and the list it was picked from.
  /// One launch uses one host end to end: picking per access could straddle
  /// two hosts inside a single session (and land some launches on a dead
  /// fallback). A new list re-picks on the next access.
  String? _pickedFlixquestApiInstance;
  List<String> _pickedFromInstances = const <String>[];

  void _resetPickedFlixquestApiInstance() {
    _pickedFlixquestApiInstance = null;
    _pickedFromInstances = const <String>[];
  }

  String _pickFlixquestApiInstance() {
    final instances = _flixquestApiInstances;
    if (instances.length == 1) return instances.first;
    final picked = _pickedFlixquestApiInstance;
    if (picked != null &&
        listEquals(_pickedFromInstances, instances) &&
        instances.contains(picked)) {
      return picked;
    }
    final chosen = instances[_random.nextInt(instances.length)];
    _pickedFlixquestApiInstance = chosen;
    _pickedFromInstances = List<String>.unmodifiable(instances);
    return chosen;
  }

  String _flixquestAPIUrl = flixquestApiUrl;
  String get configuredFlixquestAPIURL => _flixquestAPIUrl.trim().isNotEmpty
      ? _flixquestAPIUrl.trim()
      : flixquestApiUrl;
  String get flixquestAPIURLV2 => configuredFlixquestAPIURL;

  String get flixquestAPIURL {
    if (_flixquestApiInstances.isNotEmpty) {
      return _pickFlixquestApiInstance();
    }
    return _flixquestAPIUrl.trim().isNotEmpty
        ? _flixquestAPIUrl.trim()
        : flixquestApiUrl;
  }

  String _flixQuestLogo = 'default';
  String get flixQuestLogo => _flixQuestLogo;

  bool _displayWatchNowButton = true;
  bool get displayWatchNowButton => _displayWatchNowButton;

  bool _displayDownloadButton = true;
  bool get displayDownloadButton => _displayDownloadButton;

  bool _displayLiveTV = true;
  bool get displayLiveTV => _displayLiveTV;

  /// Kaveri (Live TV sports): the operator host Remote Config points at,
  /// and its kill-switch. Both are read live by the service, so flipping
  /// the flag hides the provider without an app restart.
  String _kaveriApiHost = KaveriService.defaultApiHost;
  String get kaveriApiHost => _kaveriApiHost;

  bool _kaveriEnabled = true;
  bool get kaveriEnabled => _kaveriEnabled;

  /// Remote Config has been applied at least once this session, from the
  /// values stored on the device or a fetch.
  bool _remoteConfigApplied = false;
  bool get remoteConfigApplied => _remoteConfigApplied;

  void markRemoteConfigApplied() {
    if (_remoteConfigApplied) return;
    _remoteConfigApplied = true;
    notifyListeners();
  }

  bool _isForcedUpdate = false;
  bool get isForcedUpdate => _isForcedUpdate;

  String _latestAppVersion = '';
  String get latestAppVersion => _latestAppVersion;

  int _latestBuildNumber = 0;
  int get latestBuildNumber => _latestBuildNumber;

  int _minimumBuildNumber = 0;
  int get minimumBuildNumber => _minimumBuildNumber;

  String _appDownloadUrl = '';
  String get appDownloadUrl => _appDownloadUrl;

  /// Split-APK links keyed by ABI; see [AppUpdateService.resolveDownloadUrl].
  Map<String, String> _abiDownloadUrls = const {};
  Map<String, String> get abiDownloadUrls => _abiDownloadUrls;

  String _changeLog = '';
  String get changeLog => _changeLog;

  String _tmdbProxy = '';
  String get tmdbProxy => _tmdbProxy;

  /// The Telegram channel Home invites people to join; null hides the invite.
  Uri? _telegramChannelUrl;
  Uri? get telegramChannelUrl => _telegramChannelUrl;

  /// Takes an `https://t.me/...` link (or a `tg:` one); anything else, empty
  /// included, turns the invite off.
  void setTelegramChannelUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    final valid = uri != null &&
        (((uri.scheme == 'https' || uri.scheme == 'http') &&
                uri.host.isNotEmpty) ||
            uri.scheme == 'tg');
    final url = valid ? uri : null;
    if (_telegramChannelUrl == url) return;
    _telegramChannelUrl = url;
    notifyListeners();
  }

  OccasionalThemeCatalog _occasionalThemeCatalog =
      const OccasionalThemeCatalog.disabled();
  String _selectedOccasionalThemeId = 'automatic';
  bool _occasionalThemeEnabled = true;
  bool _occasionalEffectsEnabled = true;
  bool _ambientModeEnabled = false;
  int _nextAmbientScopeId = 0;
  final Map<int, Color?> _ambientScopes = <int, Color?>{};
  int _nextEffectSuppressionId = 0;
  final Set<int> _effectSuppressionScopes = <int>{};
  Timer? _occasionalThemeBoundaryTimer;

  OccasionalThemeCatalog get occasionalThemeCatalog => _occasionalThemeCatalog;
  String get selectedOccasionalThemeId => _selectedOccasionalThemeId;
  bool get occasionalThemeEnabled => _occasionalThemeEnabled;
  bool get occasionalEffectsEnabled => _occasionalEffectsEnabled;
  bool get ambientModeEnabled => _ambientModeEnabled;
  Color? get activeAmbientColor {
    if (!_ambientModeEnabled || activeOccasionalTheme != null) return null;
    for (final color in _ambientScopes.values.toList().reversed) {
      if (color != null) return color;
    }
    return null;
  }

  List<OccasionalTheme> get availableOccasionalThemes =>
      _occasionalThemeCatalog.activeThemes
          .where((theme) => theme.userSelectable)
          .toList(growable: false);
  OccasionalTheme? get activeOccasionalTheme => !_occasionalThemeEnabled
      ? null
      : _occasionalThemeCatalog.resolve(
          selectedThemeId: _selectedOccasionalThemeId,
        );
  bool get shouldShowOccasionalEffects {
    final theme = activeOccasionalTheme;
    return theme != null &&
        _occasionalThemeCatalog.effectsEnabled &&
        _occasionalEffectsEnabled &&
        _effectSuppressionScopes.isEmpty &&
        theme.effect.enabled &&
        theme.effect.type != OccasionalEffectType.none;
  }

  /// Beta93 item 4: snow caps on glass chrome show only while falling
  /// snow is active — the same gate as the overlay (theme active, effects
  /// on, no player suppression), narrowed to the snow effect type.
  bool get showSnowCaps =>
      shouldShowOccasionalEffects &&
      activeOccasionalTheme?.effect.type == OccasionalEffectType.snow;

  String get effectiveLogoUrl {
    final occasionalLogo = activeOccasionalTheme?.logoUrl.trim() ?? '';
    if (occasionalLogo.isNotEmpty) return occasionalLogo;
    return _flixQuestLogo == 'default' ? '' : _flixQuestLogo.trim();
  }

  Future<void> getFQUrl() async {
    final instances = await _preferences.getFQInstances();
    final url = await _preferences.getFQURL();
    _flixquestApiInstances = instances
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    _resetPickedFlixquestApiInstance();
    _flixquestAPIUrl = url.trim().isNotEmpty ? url.trim() : flixquestApiUrl;
    notifyListeners();
  }

  set flixquestAPIURL(String value) {
    final normalized = value.trim().isEmpty ? flixquestApiUrl : value.trim();
    if (_flixquestAPIUrl == normalized) return;
    _flixquestAPIUrl = normalized;
    _preferences.setFlixquestAPIUrl(normalized);
    notifyListeners();
  }

  set flixquestAPIInstances(List<String> values) {
    final normalized = values
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (listEquals(_flixquestApiInstances, normalized)) return;
    _flixquestApiInstances = normalized;
    _resetPickedFlixquestApiInstance();
    _preferences.setFlixquestAPIInstances(normalized);
    notifyListeners();
  }

  void setFlixquestApiConfig({
    List<String>? instances,
    String? url,
  }) {
    var changed = false;
    if (instances != null) {
      final normalizedInstances = instances
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      if (!listEquals(_flixquestApiInstances, normalizedInstances)) {
        _flixquestApiInstances = normalizedInstances;
        _resetPickedFlixquestApiInstance();
        _preferences.setFlixquestAPIInstances(normalizedInstances);
        changed = true;
      }
    }
    if (url != null) {
      final normalizedUrl = url.trim().isEmpty ? flixquestApiUrl : url.trim();
      if (_flixquestAPIUrl != normalizedUrl) {
        _flixquestAPIUrl = normalizedUrl;
        _preferences.setFlixquestAPIUrl(normalizedUrl);
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> getFlixQuestLogo() async {
    flixQuestLogo = await _preferences.getFlixQuestLogo();
  }

  set flixQuestLogo(String value) {
    final normalized = value.trim().isEmpty ? 'default' : value.trim();
    if (_flixQuestLogo == normalized) return;
    _flixQuestLogo = normalized;
    _preferences.setFlixQuestUrl(normalized);
    notifyListeners();
  }

  set displayWatchNowButton(bool value) {
    _displayWatchNowButton = value;
    notifyListeners();
  }

  set displayDownloadButton(bool value) {
    _displayDownloadButton = value;
    notifyListeners();
  }

  set displayLiveTV(bool value) {
    _displayLiveTV = value;
    notifyListeners();
  }

  set kaveriApiHost(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty || _kaveriApiHost == normalized) return;
    _kaveriApiHost = normalized;
    notifyListeners();
  }

  set kaveriEnabled(bool value) {
    if (_kaveriEnabled == value) return;
    _kaveriEnabled = value;
    notifyListeners();
  }

  set isForcedUpdate(bool value) {
    _isForcedUpdate = value;
    notifyListeners();
  }

  Future<void> getUpdateConfiguration() async {
    final config = _preferences.getUpdateConfiguration();
    _isForcedUpdate = config['forced'] as bool;
    _latestAppVersion = config['latestVersion'] as String;
    _latestBuildNumber = config['latestBuild'] as int;
    _minimumBuildNumber = config['minimumBuild'] as int;
    _appDownloadUrl = config['downloadUrl'] as String;
    _abiDownloadUrls = config['abiDownloadUrls'] as Map<String, String>;
    _changeLog = config['changeLog'] as String;
    notifyListeners();
  }

  void setUpdateConfiguration({
    required bool forced,
    required String latestVersion,
    required int latestBuild,
    required int minimumBuild,
    required String downloadUrl,
    Map<String, String> abiDownloadUrls = const {},
    required String changeLog,
  }) {
    final normalizedVersion = latestVersion.trim();
    final normalizedDownloadUrl = downloadUrl.trim();
    final normalizedAbiUrls = Map<String, String>.unmodifiable({
      for (final entry in abiDownloadUrls.entries)
        if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
    });
    if (_isForcedUpdate == forced &&
        _latestAppVersion == normalizedVersion &&
        _latestBuildNumber == latestBuild &&
        _minimumBuildNumber == minimumBuild &&
        _appDownloadUrl == normalizedDownloadUrl &&
        mapEquals(_abiDownloadUrls, normalizedAbiUrls) &&
        _changeLog == changeLog) {
      return;
    }
    _isForcedUpdate = forced;
    _latestAppVersion = normalizedVersion;
    _latestBuildNumber = latestBuild;
    _minimumBuildNumber = minimumBuild;
    _appDownloadUrl = normalizedDownloadUrl;
    _abiDownloadUrls = normalizedAbiUrls;
    _changeLog = changeLog;
    _preferences.setUpdateConfiguration(
      forced: forced,
      latestVersion: normalizedVersion,
      latestBuild: latestBuild,
      minimumBuild: minimumBuild,
      downloadUrl: normalizedDownloadUrl,
      abiDownloadUrls: normalizedAbiUrls,
      changeLog: changeLog,
    );
    notifyListeners();
  }

  Future<void> getTmdbProxy() async {
    tmdbProxy = await _preferences.getTmdbProxy();
  }

  set tmdbProxy(String value) {
    _tmdbProxy = value;
    _preferences.setTmdbProxy(value);
    notifyListeners();
  }

  Future<void> getOccasionalTheme({bool preserveSelection = false}) async {
    // No enabled cached catalog — first launch, or a remote catalog that
    // was never published — means the built-in seasons, not no seasons.
    // An explicit remote catalog arriving later still takes over through
    // applyRemoteOccasionalTheme, including an explicit disable.
    _occasionalThemeCatalog = OccasionalThemeCatalog.withBuiltInFallback(
      OccasionalThemeCatalog.fromJsonString(
        await _preferences.getOccasionalTheme(),
      ),
    );
    _selectedOccasionalThemeId =
        (await _preferences.getOccasionalThemeSelection()).trim().toLowerCase();
    _occasionalThemeEnabled = await _preferences.getOccasionalThemeEnabled();
    _occasionalEffectsEnabled =
        await _preferences.getOccasionalEffectsEnabled();
    if (!preserveSelection) _normalizeOccasionalThemeSelection(persist: true);
    _scheduleOccasionalThemeBoundary();
    notifyListeners();
  }

  Future<void> getAmbientMode() async {
    _ambientModeEnabled = await _preferences.getAmbientModeEnabled();
    notifyListeners();
  }

  set ambientModeEnabled(bool value) {
    if (_ambientModeEnabled == value) return;
    _ambientModeEnabled = value;
    _preferences.setAmbientModeEnabled(value);
    notifyListeners();
  }

  int pushAmbientScope() {
    final id = ++_nextAmbientScopeId;
    _ambientScopes[id] = null;
    return id;
  }

  void updateAmbientScope(int id, Color color) {
    if (!_ambientScopes.containsKey(id) || _ambientScopes[id] == color) return;
    _ambientScopes[id] = color;
    notifyListeners();
  }

  void popAmbientScope(int id) {
    if (!_ambientScopes.containsKey(id)) return;
    final wasActive = activeAmbientColor;
    _ambientScopes.remove(id);
    if (wasActive == activeAmbientColor) return;
    notifyListeners();
  }

  int suppressOccasionalEffects() {
    final id = ++_nextEffectSuppressionId;
    final wasSuppressed = _effectSuppressionScopes.isNotEmpty;
    _effectSuppressionScopes.add(id);
    if (!wasSuppressed) notifyListeners();
    return id;
  }

  void releaseOccasionalEffectsSuppression(int id) {
    if (!_effectSuppressionScopes.remove(id)) return;
    if (_effectSuppressionScopes.isEmpty) notifyListeners();
  }

  set occasionalThemeCatalog(OccasionalThemeCatalog value) =>
      applyOccasionalThemeCatalog(value);

  /// Provider switches may temporarily omit a theme the user chose. Resolve
  /// the current catalog normally while keeping that preference for its return.
  void applyOccasionalThemeCatalog(OccasionalThemeCatalog value,
      {bool preserveSelection = false}) {
    _occasionalThemeCatalog = value;
    _preferences.setOccasionalTheme(value.toJsonString());
    if (!preserveSelection) _normalizeOccasionalThemeSelection(persist: true);
    _scheduleOccasionalThemeBoundary();
    notifyListeners();
  }

  /// Applies a remotely supplied catalog only when it is structurally valid.
  /// Invalid updates leave the persisted/active catalog untouched so built-in
  /// occasion presets continue to provide the fallback experience.
  bool applyRemoteOccasionalTheme(String json) {
    final catalog = OccasionalThemeCatalog.tryFromJsonString(json);
    if (catalog == null) return false;
    occasionalThemeCatalog = catalog;
    return true;
  }

  void selectOccasionalTheme(String id) {
    final normalized = id.trim().toLowerCase();
    if (normalized != 'automatic' &&
        !availableOccasionalThemes.any((theme) => theme.id == normalized)) {
      return;
    }
    if (_selectedOccasionalThemeId == normalized) return;
    _selectedOccasionalThemeId = normalized;
    _preferences.setOccasionalThemeSelection(normalized);
    notifyListeners();
  }

  set occasionalThemeEnabled(bool value) {
    if (_occasionalThemeEnabled == value) return;
    _occasionalThemeEnabled = value;
    _preferences.setOccasionalThemeEnabled(value);
    notifyListeners();
  }

  set occasionalEffectsEnabled(bool value) {
    if (_occasionalEffectsEnabled == value) return;
    _occasionalEffectsEnabled = value;
    _preferences.setOccasionalEffectsEnabled(value);
    notifyListeners();
  }

  void _normalizeOccasionalThemeSelection({required bool persist}) {
    final valid = _selectedOccasionalThemeId == 'automatic' ||
        (_occasionalThemeCatalog.allowUserSelection &&
            availableOccasionalThemes
                .any((theme) => theme.id == _selectedOccasionalThemeId));
    if (valid) return;
    _selectedOccasionalThemeId = 'automatic';
    if (persist) {
      _preferences.setOccasionalThemeSelection('automatic');
    }
  }

  void _scheduleOccasionalThemeBoundary() {
    _occasionalThemeBoundaryTimer?.cancel();
    final now = DateTime.now().toUtc();
    DateTime? boundary;
    for (final theme in _occasionalThemeCatalog.themes) {
      if (!theme.enabled) continue;
      DateTime? candidate;
      if (theme.startsAt != null && now.isBefore(theme.startsAt!.toUtc())) {
        candidate = theme.startsAt!.toUtc();
      } else if (theme.isActiveAt(now) && theme.endsAt != null) {
        candidate = theme.endsAt!.toUtc().add(
              const Duration(milliseconds: 1),
            );
      }
      if (candidate != null &&
          (boundary == null || candidate.isBefore(boundary))) {
        boundary = candidate;
      }
    }
    if (boundary == null) return;
    _occasionalThemeBoundaryTimer = Timer(boundary.difference(now), () {
      _normalizeOccasionalThemeSelection(persist: true);
      _scheduleOccasionalThemeBoundary();
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _occasionalThemeBoundaryTimer?.cancel();
    super.dispose();
  }
}
