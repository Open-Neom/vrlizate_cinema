/// Response record returned by [VrYoutubeHttpGet].
typedef VrYoutubeHttpResponse = ({int statusCode, String body});

/// Injectable HTTP GET transport used by `VrYoutubeAccountService`.
typedef VrYoutubeHttpGet =
    Future<VrYoutubeHttpResponse> Function(
      Uri uri,
      Map<String, String> headers,
    );

/// Web/unsupported stub; hosts may supply a custom [VrYoutubeHttpGet].
Future<VrYoutubeHttpResponse> defaultYoutubeHttpGet(
  Uri uri,
  Map<String, String> headers,
) async {
  throw UnsupportedError(
    'Provide a custom VrYoutubeHttpGet transport on platforms without dart:io.',
  );
}
