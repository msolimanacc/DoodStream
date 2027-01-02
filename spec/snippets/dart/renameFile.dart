import 'dart:io';

import 'package:doodstream_sdk/doodstream_sdk.dart';

Future<void> main() async {
  final apiKey = Platform.environment['DOODSTREAM_API_KEY'];
  if (apiKey == null || apiKey.isEmpty) {
    throw StateError('DOODSTREAM_API_KEY must be set');
  }
  final client = DoodStreamClient.fromApiKey(apiKey);
  try {
    final ok = await client.files.rename('FILE_CODE', 'New Video Title');
    print(ok);
  } finally {
    client.close();
  }
}
