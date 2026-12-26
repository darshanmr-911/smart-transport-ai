import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_transport_ai/data/services/api_service.dart';

void main() {
  test(
    'two expired requests share one refresh and retry with the new JWT',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var refreshes = 0;
      server.listen((request) async {
        final response = request.response;
        if (request.uri.path == '/auth/refresh/') {
          refreshes++;
          final data = jsonDecode(await utf8.decoder.bind(request).join());
          expect(data['refresh'], 'valid');
          response.write('{"access":"new"}');
        } else if (request.headers.value('authorization') == 'Bearer new') {
          response.write('{"role":"DRIVER"}');
        } else {
          response.statusCode = 401;
          response.write('{"detail":"expired"}');
        }
        await response.close();
      });
      final api = ApiService(baseUrl: 'http://127.0.0.1:${server.port}')
        ..setTokens(access: 'old', refresh: 'valid');
      final profiles = await Future.wait([
        api.fetchCurrentUser(),
        api.fetchCurrentUser(),
      ]);
      expect(profiles.map((p) => p['role']), ['DRIVER', 'DRIVER']);
      expect(refreshes, 1);
    },
  );
}
