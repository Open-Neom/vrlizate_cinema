import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vrlizate_cinema/vrlizate_cinema.dart';

void main() {
  group('VrYoutubeAccountService (YouTube Data API v3 for Stereo VR Cinema)', () {
    test('fetches channel, subscriptions, uploads, likes, playlists, and search with TTL cache', () async {
      var callCount = 0;
      final service = VrYoutubeAccountService(
        httpGet: (uri, headers) async {
          callCount++;
          expect(headers['Authorization'], 'Bearer test-token');
          switch (uri.path) {
            case '/youtube/v3/channels':
              return (
                statusCode: 200,
                body: jsonEncode({
                  'items': [
                    {
                      'id': 'UC_ME_123',
                      'snippet': {
                        'title': 'Emmanuel VR',
                        'customUrl': '@emmanuelvr',
                        'thumbnails': {
                          'high': {'url': 'https://img.example/me.jpg'},
                        },
                      },
                      'contentDetails': {
                        'relatedPlaylists': {'likes': 'LL', 'uploads': 'UU_ME_123'},
                      },
                    },
                  ],
                }),
              );
            case '/youtube/v3/subscriptions':
              return (
                statusCode: 200,
                body: jsonEncode({
                  'items': [
                    {
                      'snippet': {
                        'title': 'NASA 360',
                        'description': 'Space in 360',
                        'resourceId': {'channelId': 'UC_NASA_99'},
                        'thumbnails': {
                          'medium': {'url': 'https://img.example/nasa.jpg'},
                        },
                      },
                    },
                  ],
                }),
              );
            case '/youtube/v3/playlistItems':
              expect(uri.queryParameters['playlistId'], 'UU_NASA_99');
              return (
                statusCode: 200,
                body: jsonEncode({
                  'items': [
                    {
                      'snippet': {
                        'title': 'ISS Spacewalk 360° VR',
                        'videoOwnerChannelTitle': 'NASA 360',
                        'resourceId': {'videoId': 'dQw4w9WgXcQ'},
                        'thumbnails': {
                          'high': {'url': 'https://img.example/iss.jpg'},
                        },
                      },
                    },
                    {
                      'snippet': {
                        'title': 'Private video',
                        'resourceId': {'videoId': 'hidden00001'},
                      },
                    },
                  ],
                }),
              );
            case '/youtube/v3/videos':
              return (
                statusCode: 200,
                body: jsonEncode({
                  'items': [
                    {
                      'id': 'abc12345678',
                      'snippet': {
                        'title': 'Short Film 4K',
                        'channelTitle': 'Blender Studio',
                      },
                      'contentDetails': {'duration': 'PT1H05M09S'},
                    },
                  ],
                }),
              );
            case '/youtube/v3/playlists':
              return (
                statusCode: 200,
                body: jsonEncode({
                  'items': [
                    {
                      'id': 'PL_CINEMA_1',
                      'snippet': {'title': 'Películas VR'},
                      'contentDetails': {'itemCount': 14},
                    },
                  ],
                }),
              );
            case '/youtube/v3/search':
              return (
                statusCode: 200,
                body: jsonEncode({
                  'items': [
                    {
                      'id': {'videoId': 'vr180vid001'},
                      'snippet': {
                        'title': 'Tokyo Walk VR180',
                        'channelTitle': 'Japan VR',
                      },
                    },
                  ],
                }),
              );
            default:
              return (statusCode: 404, body: '{}');
          }
        },
      );

      final channel = await service.fetchMyChannel('test-token');
      expect(channel?.title, 'Emmanuel VR');
      expect(channel?.likesPlaylistId, 'LL');

      // Second call hits cache without extra HTTP traffic.
      await service.fetchMyChannel('test-token');
      expect(callCount, 1);

      final subs = await service.fetchSubscriptions('test-token');
      expect(subs, hasLength(1));
      expect(subs.first.uploadsPlaylistId, 'UU_NASA_99');

      final uploads = await service.fetchChannelUploads(
        'test-token',
        channelId: subs.first.channelId,
      );
      expect(uploads, hasLength(1)); // Private video filtered cleanly
      expect(uploads.first.isVr360Hint, isTrue);

      final likes = await service.fetchLikedVideos('test-token');
      expect(likes.single.durationLabel, '1:05:09');

      final playlists = await service.fetchMyPlaylists('test-token');
      expect(playlists.single.itemCount, 14);

      final search = await service.searchVideos(
        'test-token',
        query: 'Tokyo',
        vr360Only: true,
      );
      expect(search.single.videoId, 'vr180vid001');
      expect(search.single.isVr360Hint, isTrue);
    });

    test('surfaces actionable Spanish error when YouTube Data API v3 is not enabled', () async {
      final service = VrYoutubeAccountService(
        httpGet: (_, _) async => (
          statusCode: 403,
          body: '{"error":{"errors":[{"reason":"accessNotConfigured"}]}}',
        ),
      );
      await expectLater(
        () => service.fetchSubscriptions('tok'),
        throwsA(
          isA<VrYoutubeApiException>().having(
            (e) => e.kind,
            'kind',
            VrYoutubeApiErrorKind.apiDisabled,
          ),
        ),
      );
    });
  });
}
