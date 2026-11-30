import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:babelfloat/state/babel_controller.dart';

void main() {
  test('downloadFileResumable preserves .part on cancel and resumes via HTTP 206 Range',
      () async {
    final payload = List<int>.generate(64 * 1024, (i) => i & 0xFF);
    var requestedRangeHeader = '';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((req) async {
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range != null && range.startsWith('bytes=')) {
        requestedRangeHeader = range;
        final start = int.parse(range.substring(6).split('-').first);
        final slice = payload.sublist(start);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${payload.length - 1}/${payload.length}',
        );
        req.response.headers.contentLength = slice.length;
        req.response.add(slice);
      } else {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentLength = payload.length;
        req.response.add(payload.sublist(0, 16 * 1024));
        await req.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        req.response.add(payload.sublist(16 * 1024));
      }
      await req.response.close();
    });

    final tmpDir = await Directory.systemTemp.createTemp('babel_resume_test_');
    addTearDown(() {
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });
    final destFile = File('${tmpDir.path}/model.bin');
    final partFile = File('${destFile.path}.part');
    final url = 'http://127.0.0.1:${server.port}/model.bin';
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    // Pass 1: cancel mid-transfer after receiving first 16 KB chunk
    var cancelNow = false;
    await BabelAppController.downloadFileResumable(
      client: client,
      url: url,
      destFile: destFile,
      isCancelled: () => cancelNow,
      onProgress: (received, _) {
        if (received >= 16 * 1024) cancelNow = true;
      },
    );

    expect(destFile.existsSync(), isFalse);
    expect(partFile.existsSync(), isTrue);
    final partialLen = partFile.lengthSync();
    expect(partialLen, greaterThan(0));
    expect(partialLen, lessThan(payload.length));

    // Pass 2: resume cleanly from partialLen via HTTP 206 Partial Content
    await BabelAppController.downloadFileResumable(
      client: client,
      url: url,
      destFile: destFile,
      isCancelled: () => false,
    );

    expect(requestedRangeHeader, equals('bytes=$partialLen-'));
    expect(destFile.existsSync(), isTrue);
    expect(partFile.existsSync(), isFalse);
    expect(destFile.readAsBytesSync(), equals(payload));
  });
}
