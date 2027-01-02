import 'dart:io';

import 'package:doodstream_sdk/doodstream_sdk.dart';

Future<void> main() async {
  final apiKey = Platform.environment['DOODSTREAM_API_KEY'];
  if (apiKey == null || apiKey.isEmpty) {
    throw StateError('DOODSTREAM_API_KEY must be set');
  }
  final client = DoodStreamClient.fromApiKey(apiKey);
  try {
    final added = await client.remoteUpload.add(
      'https://example.org/video.mp4',
      folderId: '0',
      newTitle: 'Sample Video',
    );
    print(added.fileCode);
  } finally {
    client.close();
  }
}
