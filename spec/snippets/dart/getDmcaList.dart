import 'dart:io';

import 'package:doodstream_sdk/doodstream_sdk.dart';

Future<void> main() async {
  final apiKey = Platform.environment['DOODSTREAM_API_KEY'];
  if (apiKey == null || apiKey.isEmpty) {
    throw StateError('DOODSTREAM_API_KEY must be set');
  }
  final client = DoodStreamClient.fromApiKey(apiKey);
  try {
    final items = await client.account.getDmcaList(perPage: 100, page: 1);
    print(items);
  } finally {
    client.close();
  }
}
