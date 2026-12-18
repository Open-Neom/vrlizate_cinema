import 'dart:convert';
import 'dart:io';

import 'vr_youtube_http_stub.dart';
export 'vr_youtube_http_stub.dart' show VrYoutubeHttpGet, VrYoutubeHttpResponse;

/// Native `dart:io` HTTP GET transport for YouTube Data API v3 calls.
Future<VrYoutubeHttpResponse> defaultYoutubeHttpGet(
  Uri uri,
  Map<String, String> headers,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(uri);
    headers.forEach(request.headers.set);
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    return (statusCode: response.statusCode, body: body);
  } finally {
    client.close(force: false);
  }
}
