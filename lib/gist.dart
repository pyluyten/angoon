import 'dart:convert';
import 'dart:io';

import 'notes.dart';

const defaultGistUrl = 'https://api.github.com/gists';

Uri? gistUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      value.contains(RegExp(r'\s'))) {
    return null;
  }
  return uri;
}

String gistPayload(Note note) => jsonEncode({
  'public': false,
  'files': {
    note.filename.split('/').last: {'content': note.markdown},
  },
});

Future<Uri> createGist(String endpoint, Note note, String token) async {
  final uri = gistUri(endpoint);
  if (uri == null || token.trim().isEmpty) throw const FormatException();
  final client = HttpClient()..userAgent = 'Angoon';
  Future<Uri> send() async {
    final request = await client.postUrl(uri);
    request.followRedirects = false;
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
    request.add(utf8.encode(gistPayload(note)));
    final response = await request.close();
    if (response.statusCode != 201) {
      throw HttpException(
        'Gist request failed (HTTP ${response.statusCode}). Check the API URL and token permissions.',
      );
    }
    final data = jsonDecode(await response.transform(utf8.decoder).join());
    final url = data is Map ? data['html_url'] : null;
    final link = url is String ? gistUri(url) : null;
    if (link == null) throw const FormatException();
    return link;
  }

  try {
    return await send().timeout(const Duration(seconds: 30));
  } finally {
    client.close(force: true);
  }
}
