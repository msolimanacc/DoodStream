import 'dart:io';

import 'package:doodstream_sdk/doodstream_sdk.dart';
import 'package:doodstream_sdk/doodstream_sdk_io.dart';

Future<void> main() async {
  final apiKey = Platform.environment['DOODSTREAM_API_KEY'];
  if (apiKey == null || apiKey.isEmpty) {
    throw StateError('DOODSTREAM_API_KEY must be set');
  }
  final client = DoodStreamClient.fromApiKey(apiKey);
  try {
    final uploaded = await client.upload.uploadFileFromPath(
      'video.mp4',
      folderId: '0',
    );
    print(uploaded.fileCode);
  } finally {
    client.close();
  }
}
