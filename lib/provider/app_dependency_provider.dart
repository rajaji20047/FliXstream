import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../constants/api_constants.dart';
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
  // Dev's current scraper host, from the official app's Firebase Remote
  // Config (flixquest_api_instances / flixquest_api_url_v2, fetched
  // 2026-12-04). The old jiofix workers are gone (HTTP 404), so without
  // this the providers list stays at the 6 hardcoded direct ones. Our
  // fork has no Remote Config, so this default is the only source — if
  // the dev moves hosts again, update it here.
  static const _defaultScraperApiUrl = 'https://scraper.flix.quest/';

  String get configuredFlixquestAPIURL {
    final configured = _flixquestAPIUrl.trim().isNotEmpty
        ? _flixquestAPIUrl.trim()
        : flixquestApiUrl.trim();
    return configured.isNotEmpty ? configured : _defaultScraperApiUrl;
  }

  String get flixquestAPIURLV2 => configuredFlixquestAPIURL;

  String get flixquestAPIURL {
    if (_flixquestApiInstances.isNotEmpty) {
      return _pickFlixquestApiInstance();
    }
    final configured = _flixquestAPIUrl.trim().isNotEmpty
        ? _flixquestAPIUrl.trim()
        : flixquestApiUrl.trim();
    return configured.isNotEmpty ? configured : _defaultScraperApiUrl;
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

  bool _ambientModeEnabled = false;
  int _nextAmbientScopeId = 0;
  final Map<int, Color?> _ambientScopes = <int, Color?>{};

  bool get ambientModeEnabled => _ambientModeEnabled;
  Color? get activeAmbientColor {
    if (!_ambientModeEnabled) return null;
    for (final color in _ambientScopes.values.toList().reversed) {
      if (color != null) return color;
    }
    return null;
  }

  String get effectiveLogoUrl =>
      _flixQuestLogo == 'default' ? '' : _flixQuestLogo.trim();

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

  Future<void> getTmdbProxy() async {
    tmdbProxy = await _preferences.getTmdbProxy();
  }

  set tmdbProxy(String value) {
    _tmdbProxy = value;
    _preferences.setTmdbProxy(value);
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
}
