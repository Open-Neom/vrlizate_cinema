import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'vr_youtube_http_stub.dart'
    if (dart.library.io) 'vr_youtube_http_io.dart';

/// Official Google OAuth 2.0 read-only scope for browsing a signed-in user's
/// YouTube subscriptions, liked videos, playlists, and search inside VR Cinema.
const String kVrYoutubeReadonlyScope =
    'https://www.googleapis.com/auth/youtube.readonly';

enum VrYoutubeApiErrorKind {
  unauthorized,
  apiDisabled,
  quotaExceeded,
  network,
  unknown,
}

@immutable
class VrYoutubeApiException implements Exception {
  const VrYoutubeApiException({
    required this.kind,
    required this.messageEs,
    this.statusCode,
  });

  final VrYoutubeApiErrorKind kind;
  final String messageEs;
  final int? statusCode;

  @override
  String toString() => 'VrYoutubeApiException($kind, $statusCode): $messageEs';
}

@immutable
class VrYoutubeChannelProfile {
  const VrYoutubeChannelProfile({
    required this.channelId,
    required this.title,
    this.customUrl,
    this.thumbnailUrl,
    this.likesPlaylistId,
    this.uploadsPlaylistId,
  });

  final String channelId;
  final String title;
  final String? customUrl;
  final String? thumbnailUrl;
  final String? likesPlaylistId;
  final String? uploadsPlaylistId;
}

@immutable
class VrYoutubeSubscription {
  const VrYoutubeSubscription({
    required this.channelId,
    required this.title,
    this.thumbnailUrl,
    this.description = '',
  });

  final String channelId;
  final String title;
  final String? thumbnailUrl;
  final String description;

  /// YouTube channel uploads playlist (`UC...` -> `UU...`), letting VR Cinema
  /// list a channel's newest videos for 1 quota unit instead of 100.
  String? get uploadsPlaylistId =>
      channelId.startsWith('UC') && channelId.length > 2
      ? 'UU${channelId.substring(2)}'
      : null;
}

@immutable
class VrYoutubePlaylist {
  const VrYoutubePlaylist({
    required this.playlistId,
    required this.title,
    this.thumbnailUrl,
    this.itemCount = 0,
  });

  final String playlistId;
  final String title;
  final String? thumbnailUrl;
  final int itemCount;
}

@immutable
class VrYoutubeVideoItem {
  const VrYoutubeVideoItem({
    required this.videoId,
    required this.title,
    required this.channelTitle,
    this.channelId,
    this.thumbnailUrl,
    this.publishedAt,
    this.durationLabel,
    this.isVr360Hint = false,
  });

  final String videoId;
  final String title;
  final String channelTitle;
  final String? channelId;
  final String? thumbnailUrl;
  final DateTime? publishedAt;
  final String? durationLabel;

  /// True when the video's title/metadata indicates 360° or VR180 playback.
  final bool isVr360Hint;

  String get watchUrl => 'https://www.youtube.com/watch?v=$videoId';

  static bool inferVr360Hint(String title, [String description = '']) {
    final text = '$title $description'.toLowerCase();
    return text.contains('360°') ||
        text.contains('360 vr') ||
        text.contains('vr 360') ||
        text.contains('vr180') ||
        text.contains('vr 180') ||
        text.contains('180°') ||
        text.contains('360 video');
  }
}

class _CacheEntry<T> {
  _CacheEntry(this.value, this.expiresAt);
  final T value;
  final DateTime expiresAt;
}

/// Authenticated **YouTube Data API v3** client designed for **VRlizate Stereo
/// Cinema** so users sign in once with their active smartphone Google account
/// (`google_sign_in` + [kVrYoutubeReadonlyScope]) and browse Subscriptions,
/// Liked Videos, Playlists, and Search in Dual-Eye VR without WebView OAuth
/// blocks (`403 disallowed_useragent`).
class VrYoutubeAccountService {
  VrYoutubeAccountService({
    VrYoutubeHttpGet? httpGet,
    DateTime Function()? clock,
    this.cacheTtl = const Duration(minutes: 5),
  }) : _httpGet = httpGet ?? defaultYoutubeHttpGet,
       _clock = clock ?? DateTime.now;

  static const String _apiHost = 'www.googleapis.com';
  static const String _apiBasePath = '/youtube/v3';

  final VrYoutubeHttpGet _httpGet;
  final DateTime Function() _clock;
  final Duration cacheTtl;

  final Map<String, _CacheEntry<Object>> _cache = <String, _CacheEntry<Object>>{};

  void clearCache() => _cache.clear();

  T? _readCache<T>(String key) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (_clock().isAfter(entry.expiresAt)) {
      _cache.remove(key);
      return null;
    }
    return entry.value as T;
  }

  void _writeCache<T extends Object>(String key, T value) {
    _cache[key] = _CacheEntry<Object>(value, _clock().add(cacheTtl));
  }

  /// Fetches the signed-in user's own YouTube channel summary.
  Future<VrYoutubeChannelProfile?> fetchMyChannel(String accessToken) async {
    const cacheKey = 'my_channel';
    final cached = _readCache<VrYoutubeChannelProfile>(cacheKey);
    if (cached != null) return cached;

    final json = await _getJson(
      '/channels',
      {'part': 'snippet,contentDetails', 'mine': 'true'},
      accessToken,
    );
    final items = json['items'];
    if (items is! List || items.isEmpty) return null;
    final first = items.first;
    if (first is! Map) return null;
    final snippet = first['snippet'] is Map ? first['snippet'] as Map : const {};
    final content = first['contentDetails'] is Map
        ? first['contentDetails'] as Map
        : const {};
    final related = content['relatedPlaylists'] is Map
        ? content['relatedPlaylists'] as Map
        : const {};
    final profile = VrYoutubeChannelProfile(
      channelId: (first['id'] as String?) ?? '',
      title: (snippet['title'] as String?) ?? 'Mi Canal YouTube',
      customUrl: snippet['customUrl'] as String?,
      thumbnailUrl: _bestThumbnail(snippet['thumbnails']),
      likesPlaylistId: related['likes'] as String?,
      uploadsPlaylistId: related['uploads'] as String?,
    );
    _writeCache(cacheKey, profile);
    return profile;
  }

  /// Lists channels the user is subscribed to (ordered by recent activity).
  Future<List<VrYoutubeSubscription>> fetchSubscriptions(
    String accessToken, {
    int maxResults = 25,
  }) async {
    final cacheKey = 'subs_$maxResults';
    final cached = _readCache<List<VrYoutubeSubscription>>(cacheKey);
    if (cached != null) return cached;

    final json = await _getJson(
      '/subscriptions',
      {
        'part': 'snippet',
        'mine': 'true',
        'order': 'relevance',
        'maxResults': '${maxResults.clamp(1, 50)}',
      },
      accessToken,
    );
    final items = json['items'];
    if (items is! List) return const <VrYoutubeSubscription>[];
    final out = <VrYoutubeSubscription>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final snippet = raw['snippet'] is Map ? raw['snippet'] as Map : const {};
      final resource = snippet['resourceId'] is Map
          ? snippet['resourceId'] as Map
          : const {};
      final channelId = (resource['channelId'] as String?)?.trim() ?? '';
      if (channelId.isEmpty) continue;
      out.add(
        VrYoutubeSubscription(
          channelId: channelId,
          title: (snippet['title'] as String?)?.trim() ?? 'Canal',
          thumbnailUrl: _bestThumbnail(snippet['thumbnails']),
          description: (snippet['description'] as String?)?.trim() ?? '',
        ),
      );
    }
    _writeCache(cacheKey, out);
    return out;
  }

  /// Lists the newest videos uploaded by a subscribed channel (1 quota unit).
  Future<List<VrYoutubeVideoItem>> fetchChannelUploads(
    String accessToken, {
    required String channelId,
    int maxResults = 12,
  }) async {
    final uploadsId = channelId.startsWith('UC') && channelId.length > 2
        ? 'UU${channelId.substring(2)}'
        : channelId;
    return fetchPlaylistVideos(
      accessToken,
      playlistId: uploadsId,
      maxResults: maxResults,
    );
  }

  /// Lists videos the user has liked on YouTube (`myRating=like`).
  Future<List<VrYoutubeVideoItem>> fetchLikedVideos(
    String accessToken, {
    int maxResults = 25,
  }) async {
    final cacheKey = 'liked_$maxResults';
    final cached = _readCache<List<VrYoutubeVideoItem>>(cacheKey);
    if (cached != null) return cached;

    final json = await _getJson(
      '/videos',
      {
        'part': 'snippet,contentDetails',
        'myRating': 'like',
        'maxResults': '${maxResults.clamp(1, 50)}',
      },
      accessToken,
    );
    final items = json['items'];
    if (items is! List) return const <VrYoutubeVideoItem>[];
    final out = <VrYoutubeVideoItem>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final id = (raw['id'] as String?)?.trim() ?? '';
      if (id.isEmpty) continue;
      final snippet = raw['snippet'] is Map ? raw['snippet'] as Map : const {};
      final details = raw['contentDetails'] is Map
          ? raw['contentDetails'] as Map
          : const {};
      final title = (snippet['title'] as String?)?.trim() ?? 'Video';
      final desc = (snippet['description'] as String?) ?? '';
      out.add(
        VrYoutubeVideoItem(
          videoId: id,
          title: title,
          channelTitle: (snippet['channelTitle'] as String?)?.trim() ?? '',
          channelId: snippet['channelId'] as String?,
          thumbnailUrl: _bestThumbnail(snippet['thumbnails']),
          publishedAt: DateTime.tryParse(
            (snippet['publishedAt'] as String?) ?? '',
          ),
          durationLabel: formatIsoDuration(details['duration'] as String?),
          isVr360Hint:
              details['projection'] == '360' ||
              VrYoutubeVideoItem.inferVr360Hint(title, desc),
        ),
      );
    }
    _writeCache(cacheKey, out);
    return out;
  }

  /// Lists the user's own YouTube playlists.
  Future<List<VrYoutubePlaylist>> fetchMyPlaylists(
    String accessToken, {
    int maxResults = 25,
  }) async {
    final cacheKey = 'playlists_$maxResults';
    final cached = _readCache<List<VrYoutubePlaylist>>(cacheKey);
    if (cached != null) return cached;

    final json = await _getJson(
      '/playlists',
      {
        'part': 'snippet,contentDetails',
        'mine': 'true',
        'maxResults': '${maxResults.clamp(1, 50)}',
      },
      accessToken,
    );
    final items = json['items'];
    if (items is! List) return const <VrYoutubePlaylist>[];
    final out = <VrYoutubePlaylist>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final id = (raw['id'] as String?)?.trim() ?? '';
      if (id.isEmpty) continue;
      final snippet = raw['snippet'] is Map ? raw['snippet'] as Map : const {};
      final details = raw['contentDetails'] is Map
          ? raw['contentDetails'] as Map
          : const {};
      out.add(
        VrYoutubePlaylist(
          playlistId: id,
          title: (snippet['title'] as String?)?.trim() ?? 'Lista',
          thumbnailUrl: _bestThumbnail(snippet['thumbnails']),
          itemCount: (details['itemCount'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    _writeCache(cacheKey, out);
    return out;
  }

  /// Lists videos inside any YouTube playlist (user playlist or channel `UU...` uploads).
  Future<List<VrYoutubeVideoItem>> fetchPlaylistVideos(
    String accessToken, {
    required String playlistId,
    int maxResults = 25,
  }) async {
    final cacheKey = 'pl_${playlistId}_$maxResults';
    final cached = _readCache<List<VrYoutubeVideoItem>>(cacheKey);
    if (cached != null) return cached;

    final json = await _getJson(
      '/playlistItems',
      {
        'part': 'snippet',
        'playlistId': playlistId,
        'maxResults': '${maxResults.clamp(1, 50)}',
      },
      accessToken,
    );
    final items = json['items'];
    if (items is! List) return const <VrYoutubeVideoItem>[];
    final out = <VrYoutubeVideoItem>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final snippet = raw['snippet'] is Map ? raw['snippet'] as Map : const {};
      final resource = snippet['resourceId'] is Map
          ? snippet['resourceId'] as Map
          : const {};
      final id = (resource['videoId'] as String?)?.trim() ?? '';
      if (id.isEmpty) continue;
      final title = (snippet['title'] as String?)?.trim() ?? 'Video';
      if (title == 'Private video' || title == 'Deleted video') continue;
      final desc = (snippet['description'] as String?) ?? '';
      out.add(
        VrYoutubeVideoItem(
          videoId: id,
          title: title,
          channelTitle:
              (snippet['videoOwnerChannelTitle'] as String?)?.trim() ??
              (snippet['channelTitle'] as String?)?.trim() ??
              '',
          channelId:
              snippet['videoOwnerChannelId'] as String? ??
              snippet['channelId'] as String?,
          thumbnailUrl: _bestThumbnail(snippet['thumbnails']),
          publishedAt: DateTime.tryParse(
            (snippet['publishedAt'] as String?) ?? '',
          ),
          isVr360Hint: VrYoutubeVideoItem.inferVr360Hint(title, desc),
        ),
      );
    }
    _writeCache(cacheKey, out);
    return out;
  }

  /// Searches YouTube videos directly inside VR Cinema (cached per query).
  Future<List<VrYoutubeVideoItem>> searchVideos(
    String accessToken, {
    required String query,
    bool vr360Only = false,
    int maxResults = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <VrYoutubeVideoItem>[];
    final effectiveQuery = vr360Only && !trimmed.toLowerCase().contains('360')
        ? '$trimmed 360 VR'
        : trimmed;
    final cacheKey = 'search_${vr360Only}_${effectiveQuery.toLowerCase()}';
    final cached = _readCache<List<VrYoutubeVideoItem>>(cacheKey);
    if (cached != null) return cached;

    final json = await _getJson(
      '/search',
      {
        'part': 'snippet',
        'type': 'video',
        'videoEmbeddable': 'true',
        'maxResults': '${maxResults.clamp(1, 25)}',
        'q': effectiveQuery,
      },
      accessToken,
    );
    final items = json['items'];
    if (items is! List) return const <VrYoutubeVideoItem>[];
    final out = <VrYoutubeVideoItem>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final idMap = raw['id'] is Map ? raw['id'] as Map : const {};
      final id = (idMap['videoId'] as String?)?.trim() ?? '';
      if (id.isEmpty) continue;
      final snippet = raw['snippet'] is Map ? raw['snippet'] as Map : const {};
      final title = (snippet['title'] as String?)?.trim() ?? 'Video';
      final desc = (snippet['description'] as String?) ?? '';
      out.add(
        VrYoutubeVideoItem(
          videoId: id,
          title: title,
          channelTitle: (snippet['channelTitle'] as String?)?.trim() ?? '',
          channelId: snippet['channelId'] as String?,
          thumbnailUrl: _bestThumbnail(snippet['thumbnails']),
          publishedAt: DateTime.tryParse(
            (snippet['publishedAt'] as String?) ?? '',
          ),
          isVr360Hint:
              vr360Only || VrYoutubeVideoItem.inferVr360Hint(title, desc),
        ),
      );
    }
    _writeCache(cacheKey, out);
    return out;
  }

  /// Parses an ISO-8601 YouTube duration (e.g. `PT12M34S`) into `12:34`.
  static String? formatIsoDuration(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    final match = RegExp(r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$').firstMatch(
      iso,
    );
    if (match == null) return null;
    final h = int.tryParse(match.group(1) ?? '') ?? 0;
    final m = int.tryParse(match.group(2) ?? '') ?? 0;
    final s = int.tryParse(match.group(3) ?? '') ?? 0;
    final ss = s.toString().padLeft(2, '0');
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:$ss';
    }
    return '$m:$ss';
  }

  Future<Map<String, dynamic>> _getJson(
    String endpoint,
    Map<String, String> query,
    String accessToken,
  ) async {
    final token = accessToken.trim();
    if (token.isEmpty) {
      throw const VrYoutubeApiException(
        kind: VrYoutubeApiErrorKind.unauthorized,
        messageEs: 'Inicia sesión con tu cuenta de Google para acceder a YouTube.',
      );
    }
    final uri = Uri.https(_apiHost, '$_apiBasePath$endpoint', query);
    final ({int statusCode, String body}) response;
    try {
      response = await _httpGet(uri, {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      });
    } catch (_) {
      throw const VrYoutubeApiException(
        kind: VrYoutubeApiErrorKind.network,
        messageEs: 'Sin conexión a YouTube. Revisa tu Wi-Fi o datos móviles.',
      );
    }

    if (response.statusCode == 401) {
      throw VrYoutubeApiException(
        kind: VrYoutubeApiErrorKind.unauthorized,
        statusCode: 401,
        messageEs: 'Tu sesión de YouTube expiró. Vuelve a vincular tu cuenta Google.',
      );
    }

    if (response.statusCode == 403) {
      final lower = response.body.toLowerCase();
      if (lower.contains('quotaexceeded')) {
        throw const VrYoutubeApiException(
          kind: VrYoutubeApiErrorKind.quotaExceeded,
          statusCode: 403,
          messageEs: 'Se alcanzó la cuota diaria de YouTube Data API v3.',
        );
      }
      if (lower.contains('accessnotconfigured') ||
          lower.contains('has not been used') ||
          lower.contains('disabled')) {
        throw const VrYoutubeApiException(
          kind: VrYoutubeApiErrorKind.apiDisabled,
          statusCode: 403,
          messageEs:
              'Activa «YouTube Data API v3» en Google Cloud Console (proyecto vrlizate-3d) para listar tus suscripciones y favoritos.',
        );
      }
      throw const VrYoutubeApiException(
        kind: VrYoutubeApiErrorKind.unauthorized,
        statusCode: 403,
        messageEs: 'Faltan permisos de lectura de YouTube en tu cuenta Google.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw VrYoutubeApiException(
        kind: VrYoutubeApiErrorKind.unknown,
        statusCode: response.statusCode,
        messageEs: 'Error de YouTube API (HTTP ${response.statusCode}).',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const VrYoutubeApiException(
        kind: VrYoutubeApiErrorKind.unknown,
        messageEs: 'Respuesta inesperada de YouTube API.',
      );
    }
    return decoded;
  }

  static String? _bestThumbnail(Object? raw) {
    if (raw is! Map) return null;
    for (final key in const ['high', 'medium', 'default', 'standard']) {
      final item = raw[key];
      if (item is Map && item['url'] is String) {
        return item['url'] as String;
      }
    }
    return null;
  }
}
