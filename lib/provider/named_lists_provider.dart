import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../catalog/media_item.dart';
import '../controllers/named_lists_controller.dart';
import '../models/named_list.dart';
import '../services/imdb_list_import.dart';
import '../services/tmdb_list_import.dart';

/// The user's named lists, kept on this device only. Mirrors
/// BookmarkProvider: the provider owns the in-memory copy and every
/// change goes through the store first, then reloads, so the screen
/// never shows a write that did not land.
class NamedListsProvider extends ChangeNotifier {
  NamedListsProvider({NamedListsStore? store})
      : _store = store ?? SqfliteNamedListsStore();

  final NamedListsStore _store;

  List<NamedList> _lists = [];
  List<NamedList> get lists => _lists;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  Future<void> fetchLists() async {
    _isLoading = true;
    notifyListeners();
    try {
      _lists = await _store.getLists();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Creates a list and returns it, or null for a blank name.
  Future<NamedList?> createList(String name, {String description = ''}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final list = await _store.insertList(
      trimmed,
      description: description.trim(),
    );
    await fetchLists();
    return list;
  }

  Future<void> renameList(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _store.renameList(id, trimmed);
    await fetchLists();
  }

  /// Saves a list's name and description together, as the edit dialog
  /// does. A blank name saves nothing, as a rename alone would not.
  Future<void> updateListDetails(
    String id,
    String name,
    String description,
  ) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _store.updateListDetails(id, trimmed, description.trim());
    await fetchLists();
  }

  /// Sets a list's cover (beta89 item 6): [kind] is one of the
  /// [NamedList.coverKind*] constants, [value] the TMDB image path or
  /// local file path it needs, or both null to go back to the default
  /// first-poster cover.
  Future<void> setCover(String id, {String? kind, String? value}) async {
    await _store.setCover(id, kind, value);
    await fetchLists();
  }

  Future<void> deleteList(String id) async {
    await _store.deleteList(id);
    await fetchLists();
  }

  /// Adds [item] to the list, or does nothing when it is already there.
  Future<void> addToList(String listId, MediaItem item) async {
    if (item.id < 0) return;
    await _store.insertItem(listId, NamedListItem.fromMediaItem(item));
    await fetchLists();
  }

  Future<void> removeFromList(
    String listId,
    MediaKind kind,
    int tmdbId,
  ) async {
    await _store.deleteItem(listId, kind, tmdbId);
    await fetchLists();
  }

  /// The lists [item] is already in, for the add-to-list sheet's ticks.
  List<NamedList> listsContaining(MediaItem item) => _lists
      .where(
        (list) => list.items.any(
          (entry) => entry.kind == item.kind && entry.tmdbId == item.id,
        ),
      )
      .toList(growable: false);

  NamedList? listById(String id) {
    for (final list in _lists) {
      if (list.id == id) return list;
    }
    return null;
  }

  /// Creates a list from a public TMDB list link. Throws
  /// [TmdbListImportException] for a link that is not a list, a failed
  /// fetch, or a list with no titles in it.
  Future<NamedList> importFromTmdb(
    String link, {
    String proxyUrl = '',
    Future<http.Response> Function(String url, String proxyUrl)? fetch,
  }) async {
    final listId = TmdbListImport.parseId(link);
    if (listId == null) {
      throw const TmdbListImportException(TmdbListImportError.invalidLink);
    }
    final result = await TmdbListImport.fetchList(
      listId,
      proxyUrl: proxyUrl,
      fetch: fetch,
    );
    final list = await _store.insertList(result.name);
    for (final item in result.items) {
      await _store.insertItem(list.id, item);
    }
    await fetchLists();
    return list;
  }

  /// Creates a list from a public IMDb list link. Titles that do not
  /// resolve to a TMDB id are skipped; the same
  /// [TmdbListImportException] errors report a bad link, a failed
  /// fetch, or a list with no resolvable titles in it. [fetchPageViaBrowser]
  /// loads a page in a real browser engine, used only when IMDb's bot
  /// wall turns the plain request away; the import screen supplies it.
  Future<NamedList> importFromImdb(
    String link, {
    String proxyUrl = '',
    Future<http.Response> Function(String url)? fetchPage,
    Future<String?> Function(String url)? fetchPageViaBrowser,
    Future<NamedListItem?> Function(String imdbId)? resolve,
  }) async {
    final listId = ImdbListImport.parseId(link);
    if (listId == null) {
      throw const TmdbListImportException(TmdbListImportError.invalidLink);
    }
    final result = await ImdbListImport.fetchList(
      listId,
      proxyUrl: proxyUrl,
      fetchPage: fetchPage,
      fetchPageViaBrowser: fetchPageViaBrowser,
      resolve: resolve,
    );
    final list = await _store.insertList(result.name);
    for (final item in result.items) {
      await _store.insertItem(list.id, item);
    }
    await fetchLists();
    return list;
  }

  /// Creates a list from a public TMDB or IMDb list link, routed by the
  /// link itself. Anything else throws the invalid-link error, so the
  /// import dialog needs only one entry point for both sources.
  Future<NamedList> importFromLink(
    String link, {
    String proxyUrl = '',
    Future<http.Response> Function(String url, String proxyUrl)? fetch,
    Future<http.Response> Function(String url)? fetchPage,
    Future<String?> Function(String url)? fetchPageViaBrowser,
    Future<NamedListItem?> Function(String imdbId)? resolve,
  }) async {
    if (TmdbListImport.parseId(link) != null) {
      return importFromTmdb(link, proxyUrl: proxyUrl, fetch: fetch);
    }
    if (ImdbListImport.parseId(link) != null) {
      return importFromImdb(
        link,
        proxyUrl: proxyUrl,
        fetchPage: fetchPage,
        fetchPageViaBrowser: fetchPageViaBrowser,
        resolve: resolve,
      );
    }
    throw const TmdbListImportException(TmdbListImportError.invalidLink);
  }
}
