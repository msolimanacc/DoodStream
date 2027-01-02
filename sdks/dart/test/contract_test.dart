import 'dart:convert';
import 'dart:io';

import 'package:doodstream_sdk/doodstream_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _testKey = 'sk_test_secret_123456';

String _readFixture(String name) => File('../../spec/fixtures/$name').readAsStringSync();

DoodStreamClient _clientWithHandler(
  Future<http.Response> Function(http.Request request) handler, {
  RetryPolicy? retryPolicy,
}) {
  final mock = MockClient(handler);
  return DoodStreamClient(
    DoodStreamConfig(
      apiKey: _testKey,
      retryPolicy: retryPolicy ?? const RetryPolicy(maxRetries: 0),
    ),
    httpClient: mock,
  );
}

void main() {
  group('Canonical 33 fixtures manifest', () {
    test('manifest lists exactly 33 readable fixtures', () {
      final manifestJson = jsonDecode(_readFixture('manifest.json')) as Map<String, Object?>;
      final fixtures = (manifestJson['fixtures'] as List<Object?>).cast<Map<String, Object?>>();
      expect(fixtures, hasLength(33));
      for (final entry in fixtures) {
        final fileName = entry['file'] as String;
        expect(_readFixture(fileName), isNotEmpty, reason: 'Missing fixture $fileName');
      }
    });
  });

  group('AccountService (3 operations + quirks)', () {
    test('getInfo parses account_info.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.method, 'GET');
        expect(req.url.path, '/api/account/info');
        expect(req.url.queryParameters['key'], _testKey);
        expect(req.followRedirects, isFalse);
        return http.Response(_readFixture('account_info.json'), 200);
      });

      final info = await client.account.getInfo();
      expect(info.email, 'email@test.com');
      expect(info.balance, '0.00000');
      expect(info.storageUsed, 24186265);
      expect(info.storageLeft, 128824832615);
      expect(info.isStorageUnlimited, isFalse);
      expect(info.premiumExpire, '2025-10-24 21:00:00');
      client.close();
    });

    test('getInfo parses account_info_premium_typo_and_string_storage.json', () async {
      final client = _clientWithHandler(
        (_) async => http.Response(
          _readFixture('account_info_premium_typo_and_string_storage.json'),
          200,
        ),
      );
      final info = await client.account.getInfo();
      expect(info.storageLeft, 128824832615);
      expect(info.isStorageUnlimited, isFalse);
      expect(info.premiumExpire, '2025-10-24 21:00:00');
      client.close();
    });

    test('getInfo parses account_info_unlimited_storage.json', () async {
      final client = _clientWithHandler(
        (_) async => http.Response(_readFixture('account_info_unlimited_storage.json'), 200),
      );
      final info = await client.account.getInfo();
      expect(info.balance, '12.50000');
      expect(info.storageLeft, isNull);
      expect(info.isStorageUnlimited, isTrue);
      expect(info.premiumExpire, '2027-12-31 23:59:59');
      client.close();
    });

    test('getInfo falls back from missing, null, or empty premim_expire to premium_expire', () async {
      for (final premimEntry in [
        <String, Object?>{},
        <String, Object?>{'premim_expire': null},
        <String, Object?>{'premim_expire': ''},
      ]) {
        final body = jsonEncode({
          'msg': 'OK',
          'status': 200,
          'result': {
            'email': 'a@b.com',
            'balance': '1.00000',
            'storage_used': '10',
            'storage_left': null,
            ...premimEntry,
            'premium_expire': '2030-01-01 00:00:00',
          },
        });
        final client = _clientWithHandler((_) async => http.Response(body, 200));
        final info = await client.account.getInfo();
        expect(info.premiumExpire, '2030-01-01 00:00:00');
        expect(info.storageLeft, isNull);
        expect(info.isStorageUnlimited, isFalse);
        client.close();
      }
    });

    test('getStats parses account_stats.json with query params', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/account/stats');
        expect(req.url.queryParameters['last'], '7');
        expect(req.url.queryParameters['from_date'], '2017-08-11');
        expect(req.url.queryParameters['to_date'], '2017-08-12');
        return http.Response(_readFixture('account_stats.json'), 200);
      });
      final stats = await client.account.getStats(
        last: 7,
        fromDate: '2017-08-11',
        toDate: '2017-08-12',
      );
      expect(stats, hasLength(2));
      expect(stats.first.day, '2017-08-11');
      expect(stats.first.views, 0);
      expect(stats.first.downloads, 0);
      expect(stats.first.profitViews, '0.00000');
      expect(stats.first.profitTotal, '0.00000');
      client.close();
    });

    test('getStats normalizes account_stats_empty_object.json to []', () async {
      final client = _clientWithHandler(
        (_) async => http.Response(_readFixture('account_stats_empty_object.json'), 200),
      );
      expect(await client.account.getStats(), isEmpty);
      client.close();
    });

    test('getStats rejects non-empty object or string result', () async {
      for (final badResult in [
        {'unexpected': 1},
        'not-an-array',
      ]) {
        final body = jsonEncode({'msg': 'OK', 'status': 200, 'result': badResult});
        final client = _clientWithHandler((_) async => http.Response(body, 200));
        await expectLater(client.account.getStats(), throwsA(isA<ApiException>()));
        client.close();
      }
    });

    test('getDmcaList parses dmca_list.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/dmca/list');
        expect(req.url.queryParameters['per_page'], '100');
        expect(req.url.queryParameters['page'], '2');
        return http.Response(_readFixture('dmca_list.json'), 200);
      });
      final items = await client.account.getDmcaList(perPage: 100, page: 2);
      expect(items, hasLength(1));
      expect(items.first.fileCode, 'xxx');
      expect(items.first.folderId, '0');
      expect(items.first.reportedOn, '2017-08-11 04:30:07');
      expect(items.first.disabledOn, '2017-08-11 05:00:07');
      expect(items.first.protectedEmbed, 'zzz');
      expect(items.first.protectedDownload, 'yyy');
      client.close();
    });

    test('getDmcaList rejects non-array non-null result', () async {
      final body = jsonEncode({'msg': 'OK', 'status': 200, 'result': {'bad': true}});
      final client = _clientWithHandler((_) async => http.Response(body, 200));
      await expectLater(client.account.getDmcaList(), throwsA(isA<ApiException>()));
      client.close();
    });
  });

  group('UploadService (getServer, cloneFile, uploadLocalFile)', () {
    test('getServer parses upload_server.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/upload/server');
        return http.Response(_readFixture('upload_server.json'), 200);
      });
      final server = await client.upload.getServer();
      expect(server.url, 'https://xxx.cloudatacdn.com/upload/01');
      client.close();
    });

    test('cloneFile parses file_clone.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/file/clone');
        expect(req.url.queryParameters['file_code'], 'xxx');
        expect(req.url.queryParameters['fld_id'], '42');
        return http.Response(_readFixture('file_clone.json'), 200);
      });
      final cloned = await client.upload.cloneFile('xxx', folderId: '42');
      expect(cloned.fileCode, 'xxx');
      expect(cloned.embedUrl, 'https://dood.la/e/xxx');
      expect(cloned.downloadUrl, 'https://dood.la/d/xxx');
      expect(cloned.protectedDownload, 'https://dood.la/d/yyy');
      expect(cloned.protectedEmbed, 'https://dood.la/e/zzz');
      client.close();
    });
  });

  group('RemoteUploadService (5 operations + convenience helpers)', () {
    test('add parses remote_upload_add.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/upload/url');
        expect(req.url.queryParameters['url'], 'https://example.com/v.mp4');
        expect(req.url.queryParameters['fld_id'], '10');
        expect(req.url.queryParameters['new_title'], 'My Video');
        return http.Response(_readFixture('remote_upload_add.json'), 200);
      });
      final added = await client.remoteUpload.add(
        'https://example.com/v.mp4',
        folderId: '10',
        newTitle: 'My Video',
      );
      expect(added.fileCode, '98zukoh5jqiw');
      expect(added.newTitle, '');
      expect(added.totalSlots, 100);
      expect(added.usedSlots, 0);
      client.close();
    });

    test('list parses remote_upload_list.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/urlupload/list');
        return http.Response(_readFixture('remote_upload_list.json'), 200);
      });
      final items = await client.remoteUpload.list();
      expect(items, hasLength(1));
      expect(items.first.fileCode, '98zukoh5jqiw');
      expect(items.first.folderId, '0');
      expect(items.first.bytesTotal, 0);
      expect(items.first.bytesDownloaded, 0);
      expect(items.first.status, 'working');
      expect(items.first.remoteUrl, 'https://dropbox.com/hukbasd7k3fd');
      client.close();
    });

    test('getStatus parses remote_upload_status.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/urlupload/status');
        expect(req.url.queryParameters['file_code'], 'hjsnr087johj');
        return http.Response(_readFixture('remote_upload_status.json'), 200);
      });
      final items = await client.remoteUpload.getStatus('hjsnr087johj');
      expect(items, hasLength(1));
      expect(items.first.fileCode, 'hjsnr087johj');
      client.close();
    });

    test('getSlots parses remote_upload_slots.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/urlupload/slots');
        return http.Response(_readFixture('remote_upload_slots.json'), 200);
      });
      final slots = await client.remoteUpload.getSlots();
      expect(slots.totalSlots, 100);
      expect(slots.usedSlots, 10);
      client.close();
    });

    test('performActions and convenience helpers parse remote_upload_actions.json', () async {
      final seenQueries = <Map<String, String>>[];
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/urlupload/actions');
        seenQueries.add(req.url.queryParameters);
        return http.Response(_readFixture('remote_upload_actions.json'), 200);
      });
      final r1 = await client.remoteUpload.restartErrors();
      expect(r1.msg, 'Errors restarted');
      expect(r1.status, 200);
      expect(r1.serverTime, '2017-08-11 04:30:07');
      await client.remoteUpload.clearErrors();
      await client.remoteUpload.clearAll();
      await client.remoteUpload.deleteTransfer('abc123');
      expect(seenQueries[0]['restart_errors'], '1');
      expect(seenQueries[1]['clear_errors'], '1');
      expect(seenQueries[2]['clear_all'], '1');
      expect(seenQueries[3]['delete_code'], 'abc123');
      client.close();
    });
  });

  group('FolderService (3 operations + quirks)', () {
    test('create parses folder_create.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/folder/create');
        expect(req.url.queryParameters['name'], 'Movies');
        expect(req.url.queryParameters['parent_id'], '0');
        return http.Response(_readFixture('folder_create.json'), 200);
      });
      final created = await client.folders.create('Movies', parentId: '0');
      expect(created.folderId, '1234567');
      client.close();
    });

    test('rename parses folder_rename.json and folder_rename_string_true.json', () async {
      for (final fixture in ['folder_rename.json', 'folder_rename_string_true.json']) {
        final client = _clientWithHandler((req) async {
          expect(req.url.path, '/api/folder/rename');
          expect(req.url.queryParameters['fld_id'], '123');
          expect(req.url.queryParameters['name'], 'New Name');
          return http.Response(_readFixture(fixture), 200);
        });
        expect(await client.folders.rename('123', 'New Name'), isTrue);
        client.close();
      }
    });

    test('list parses folder_list.json and folder_list_only_folders_missing_files.json', () async {
      final client1 = _clientWithHandler((req) async {
        expect(req.url.path, '/api/folder/list');
        expect(req.url.queryParameters['fld_id'], '0');
        expect(req.url.queryParameters.containsKey('only_folders'), isFalse);
        return http.Response(_readFixture('folder_list.json'), 200);
      });
      final contents1 = await client1.folders.list();
      expect(contents1.folders, hasLength(1));
      expect(contents1.folders.first.folderId, '123');
      expect(contents1.folders.first.code, '67299gduj3');
      expect(contents1.folders.first.name, 'Folder name');
      expect(contents1.files, hasLength(1));
      expect(contents1.files.first.isPublic, isTrue);
      expect(contents1.files.first.canPlay, isTrue);
      expect(contents1.files.first.length, 1234);
      expect(contents1.files.first.views, 1);
      client1.close();

      final client2 = _clientWithHandler((req) async {
        expect(req.url.queryParameters['fld_id'], '123');
        expect(req.url.queryParameters['only_folders'], '1');
        return http.Response(_readFixture('folder_list_only_folders_missing_files.json'), 200);
      });
      final contents2 = await client2.folders.list(folderId: '123', onlyFolders: true);
      expect(contents2.folders, hasLength(1));
      expect(contents2.files, isEmpty);
      client2.close();
    });

    test('list normalizes null folders/files to [] and rejects invalid type', () async {
      final nullBody = jsonEncode({'msg': 'OK', 'status': 200, 'result': {'folders': null, 'files': null}});
      final c1 = _clientWithHandler((_) async => http.Response(nullBody, 200));
      final res = await c1.folders.list();
      expect(res.folders, isEmpty);
      expect(res.files, isEmpty);
      c1.close();

      final badBody = jsonEncode({'msg': 'OK', 'status': 200, 'result': {'folders': 'nope'}});
      final c2 = _clientWithHandler((_) async => http.Response(badBody, 200));
      await expectLater(c2.folders.list(), throwsA(isA<ApiException>()));
      c2.close();
    });
  });

  group('FileService (7 operations + quirks)', () {
    test('list parses file_list.json and file_list_public_field.json', () async {
      final c1 = _clientWithHandler((req) async {
        expect(req.url.path, '/api/file/list');
        expect(req.url.queryParameters['page'], '1');
        expect(req.url.queryParameters['per_page'], '50');
        expect(req.url.queryParameters['fld_id'], '0');
        expect(req.url.queryParameters['created'], '60');
        return http.Response(_readFixture('file_list.json'), 200);
      });
      final page = await c1.files.list(page: 1, perPage: 50, folderId: '0', created: '60');
      expect(page.totalPages, 1);
      expect(page.resultsTotal, 1);
      expect(page.results, 1);
      expect(page.files.first.fileCode, 'xxx');
      expect(page.files.first.isPublic, isTrue);
      c1.close();

      final c2 = _clientWithHandler(
        (_) async => http.Response(_readFixture('file_list_public_field.json'), 200),
      );
      final page2 = await c2.files.list();
      expect(page2.files, hasLength(2));
      expect(page2.files[0].isPublic, isTrue);
      expect(page2.files[0].canPlay, isTrue);
      expect(page2.files[1].isPublic, isFalse);
      expect(page2.files[1].canPlay, isFalse);
      c2.close();
    });

    test('check and checkMany parse file_check.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/file/check');
        expect(req.url.queryParameters['file_code'], anyOf('xxx', 'xxx,yyy'));
        return http.Response(_readFixture('file_check.json'), 200);
      });
      final single = await client.files.check('xxx');
      expect(single.first.status, 'Active');
      expect(single.first.fileCode, 'xxx');
      final many = await client.files.checkMany(['xxx', 'yyy']);
      expect(many, hasLength(1));
      client.close();
    });

    test('getInfo and getInfoMany parse file_info.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/file/info');
        expect(req.url.queryParameters['file_code'], 'xxx,yyy');
        return http.Response(_readFixture('file_info.json'), 200);
      });
      final items = await client.files.getInfoMany(['xxx', 'yyy']);
      expect(items, hasLength(1));
      expect(items.first.fileCode, 'xxx');
      expect(items.first.size, 123456);
      expect(items.first.views, 0);
      expect(items.first.length, 123456);
      expect(items.first.canPlay, isTrue);
      expect(items.first.lastView, isNull);
      expect(items.first.protectedDownload, '/d/zzz');
      expect(items.first.protectedEmbed, '/e/yyy');
      client.close();
    });

    test('getImages and getImagesMany parse file_image.json', () async {
      final client = _clientWithHandler((req) async {
        expect(req.url.path, '/api/file/image');
        expect(req.url.queryParameters['file_code'], 'xxx');
        return http.Response(_readFixture('file_image.json'), 200);
      });
      final imgs = await client.files.getImages('xxx');
      expect(imgs, hasLength(1));
      expect(imgs.first.thumbImg, 'https://img.doodcdn.io/thumbnails/xxx.jpg');
      expect(imgs.first.splashImg, 'https://img.doodcdn.io/splash/xxx.jpg');
      client.close();
    });

    test('rename and move parse file_rename.json and file_move.json', () async {
      final client = _clientWithHandler((req) async {
        if (req.url.path == '/api/file/rename') {
          expect(req.url.queryParameters['file_code'], 'xxx');
          expect(req.url.queryParameters['title'], 'Renamed');
          return http.Response(_readFixture('file_rename.json'), 200);
        }
        expect(req.url.path, '/api/file/move');
        expect(req.url.queryParameters['file_code'], 'xxx');
        expect(req.url.queryParameters['fld_id'], '0');
        return http.Response(_readFixture('file_move.json'), 200);
      });
      expect(await client.files.rename('xxx', 'Renamed'), isTrue);
      expect(await client.files.move('xxx', '0'), isTrue);
      client.close();
    });

    test('search parses search_videos.json, search_videos_live_array.json, search_videos_doc_string_true.json', () async {
      for (final f in ['search_videos.json', 'search_videos_live_array.json']) {
        final client = _clientWithHandler((req) async {
          expect(req.url.path, '/api/search/videos');
          expect(req.url.queryParameters['search_term'], 'test');
          return http.Response(_readFixture(f), 200);
        });
        final items = await client.files.search('test');
        expect(items, hasLength(1));
        expect(items.first.fileCode, 'xxx');
        expect(items.first.isPublic, isTrue);
        client.close();
      }

      final docClient = _clientWithHandler(
        (_) async => http.Response(_readFixture('search_videos_doc_string_true.json'), 200),
      );
      expect(await docClient.files.search('test'), isEmpty);
      docClient.close();
    });

    test('search handles null, empty string, "true"/"false", {} as [] and rejects arbitrary strings/objects', () async {
      for (final ok in [null, '', '  ', 'TRUE', ' false ', <String, Object?>{}]) {
        final body = jsonEncode({'msg': 'OK', 'status': 200, 'result': ok});
        final client = _clientWithHandler((_) async => http.Response(body, 200));
        expect(await client.files.search('q'), isEmpty);
        client.close();
      }
      for (final bad in ['unexpected $_testKey', {'foo': 'bar', 'api_key': _testKey}]) {
        final body = jsonEncode({'msg': 'OK', 'status': 200, 'result': bad});
        final client = _clientWithHandler((_) async => http.Response(body, 200));
        try {
          await client.files.search('q');
          fail('Expected ApiException for $bad');
        } on ApiException catch (e) {
          expect(e.toString(), isNot(contains(_testKey)));
          expect(e.responseSnippet, isNot(contains(_testKey)));
        }
        client.close();
      }
    });
  });

  group('Strict envelope & error fixture parity', () {
    test('maps canonical error fixtures inside HTTP 200', () async {
      final c403 = _clientWithHandler(
        (_) async => http.Response(_readFixture('error_invalid_key_403.json'), 200),
      );
      await expectLater(c403.account.getInfo(), throwsA(isA<AuthenticationException>()));
      c403.close();

      final c404 = _clientWithHandler(
        (_) async => http.Response(_readFixture('error_not_found_404.json'), 200),
      );
      await expectLater(c404.account.getInfo(), throwsA(isA<NotFoundException>()));
      c404.close();

      final c429 = _clientWithHandler(
        (_) async => http.Response(_readFixture('error_rate_limit_429_string_status.json'), 200),
      );
      await expectLater(c429.account.getInfo(), throwsA(isA<RateLimitException>()));
      c429.close();
    });

    test('HTTP 2xx missing/null status matches ONLY 3 canonical auth phrases', () async {
      for (final phrase in ['Invalid key', 'INVALID API KEY', 'Wrong auth here']) {
        final body = jsonEncode({'msg': phrase});
        final client = _clientWithHandler((_) async => http.Response(body, 200));
        await expectLater(client.account.getInfo(), throwsA(isA<AuthenticationException>()));
        client.close();
      }
      for (final other in ['forbidden', 'unauthorized', 'access denied', 'OK']) {
        final body = jsonEncode({'msg': other, 'status': null});
        final client = _clientWithHandler((_) async => http.Response(body, 200));
        await expectLater(
          client.account.getInfo(),
          throwsA(allOf(isA<ApiException>(), isNot(isA<AuthenticationException>()))),
        );
        client.close();
      }
    });

    test('non-2xx does NOT run auth-phrase matching', () async {
      final c404 = _clientWithHandler(
        (_) async => http.Response(jsonEncode({'msg': 'Invalid key'}), 404),
      );
      await expectLater(c404.account.getInfo(), throwsA(isA<NotFoundException>()));
      c404.close();

      final c500 = _clientWithHandler(
        (_) async => http.Response(jsonEncode({'msg': 'forbidden invalid api key'}), 500),
      );
      await expectLater(
        c500.account.getInfo(),
        throwsA(allOf(isA<ApiException>(), isNot(isA<AuthenticationException>()))),
      );
      c500.close();
    });

    test('non-2xx (including 3xx) overridden ONLY by {401, 403, 404, 429}', () async {
      final c302 = _clientWithHandler(
        (_) async => http.Response(jsonEncode({'msg': 'Moved', 'status': 200}), 302),
      );
      await expectLater(
        c302.account.getInfo(),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 302)),
      );
      c302.close();

      final c500to429 = _clientWithHandler(
        (_) async => http.Response(jsonEncode({'msg': 'Slow down', 'status': '429'}), 500),
      );
      await expectLater(c500to429.account.getInfo(), throwsA(isA<RateLimitException>()));
      c500to429.close();

      final c403to500 = _clientWithHandler(
        (_) async => http.Response(jsonEncode({'msg': 'Oops', 'status': 500}), 403),
      );
      await expectLater(c403to500.account.getInfo(), throwsA(isA<AuthenticationException>()));
      c403to500.close();
    });

    test('non-JSON status mapping and CDN HTML 502 fixture', () async {
      final c401 = _clientWithHandler((_) async => http.Response('Unauthorized', 401));
      await expectLater(c401.account.getInfo(), throwsA(isA<AuthenticationException>()));
      c401.close();

      final c403 = _clientWithHandler((_) async => http.Response('<html>Forbidden</html>', 403));
      await expectLater(c403.account.getInfo(), throwsA(isA<AuthenticationException>()));
      c403.close();

      final c404 = _clientWithHandler((_) async => http.Response('Not here', 404));
      await expectLater(c404.account.getInfo(), throwsA(isA<NotFoundException>()));
      c404.close();

      final c429 = _clientWithHandler(
        (_) async => http.Response('Too fast', 429, headers: {'retry-after': '3'}),
      );
      await expectLater(
        c429.account.getInfo(),
        throwsA(isA<RateLimitException>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 3))),
      );
      c429.close();

      final c502 = _clientWithHandler(
        (_) async => http.Response(_readFixture('upload_cdn_html_error.txt'), 502),
      );
      await expectLater(
        c502.account.getInfo(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.responseSnippet, 'snippet', contains('502 Bad Gateway')),
        ),
      );
      c502.close();
    });

    test('rejects floating-point numbers where integer is required', () async {
      final body = jsonEncode({
        'msg': 'OK',
        'status': 200,
        'result': {
          'email': 'a@b.com',
          'balance': '0',
          'storage_used': 12.5,
          'storage_left': 100,
        },
      });
      final client = _clientWithHandler((_) async => http.Response(body, 200));
      await expectLater(client.account.getInfo(), throwsA(isA<ApiException>()));
      client.close();
    });
  });
}
