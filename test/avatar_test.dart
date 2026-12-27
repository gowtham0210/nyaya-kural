import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/core/widgets/media.dart';
import 'package:nyaya_kural/data/remote/api_config.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/learner_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/backend_content_source.dart';
import 'package:nyaya_kural/features/profile/avatar_picker.dart';

Uint8List jpeg([int extra = 0]) => Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 0, 16, 0x4a, 0x46, 0x49, 0x46, 0, 1, ...List.filled(extra, 0)]);
Uint8List png() => Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13]);
Uint8List webp() => Uint8List.fromList([...'RIFF'.codeUnits, 1, 0, 0, 0, ...'WEBP'.codeUnits]);

final emptyUser = BackendContentSource.emptyLearner('clat');

void main() {
  group('which pictures are accepted', () {
    test('JPEG, PNG and WebP are recognised by their bytes, not by file name', () {
      expect(sniffAvatarType(jpeg()), 'jpeg');
      expect(sniffAvatarType(png()), 'png');
      expect(sniffAvatarType(webp()), 'webp');
    });

    test('anything else is refused with a plain message', () {
      expect(sniffAvatarType(Uint8List.fromList('GIF89a......'.codeUnits)), isNull);
      expect(sniffAvatarType(Uint8List.fromList('<svg xmlns="x"/>'.codeUnits)), isNull);
      expect(avatarProblem(Uint8List.fromList('not a picture at all'.codeUnits)), 'Use a JPEG, PNG or WebP picture.');
      expect(avatarProblem(Uint8List(0)), isNotNull);
      expect(avatarProblem(Uint8List(5)), isNotNull);
    });

    test('too large is refused, exactly at the limit is fine', () {
      expect(avatarProblem(jpeg(avatarMaxBytes - 12)), isNull);
      expect(avatarProblem(jpeg(avatarMaxBytes - 11)), contains('too large'));
    });

    test('a good picture has no problem', () {
      expect(avatarProblem(jpeg()), isNull);
      expect(avatarProblem(png()), isNull);
      expect(avatarProblem(webp()), isNull);
    });
  });

  group('the picture address', () {
    const base = 'https://api.example.org/api/v1';
    test('a saved path is joined to the API origin', () {
      expect(ApiConfig.avatarUrl('/api/v1/avatars/u1?v=3', base: base), 'https://api.example.org/api/v1/avatars/u1?v=3');
    });
    test('an https address is kept; empty and odd values give nothing', () {
      expect(ApiConfig.avatarUrl('https://cdn.example.org/a.jpg', base: base), 'https://cdn.example.org/a.jpg');
      expect(ApiConfig.avatarUrl('', base: base), '');
      expect(ApiConfig.avatarUrl('   ', base: base), '');
      expect(ApiConfig.avatarUrl('javascript:alert(1)', base: base), '');
      expect(ApiConfig.avatarUrl('//evil.example/a.jpg', base: base), '');
      expect(ApiConfig.avatarUrl('ftp://x.example/a.jpg', base: base), '');
    });
    test('the profile exposes the full address, and copyWith keeps it', () {
      final p = emptyUser.copyWith(avatarUrl: '/api/v1/avatars/u1?v=1');
      expect(p.avatarUrl, '/api/v1/avatars/u1?v=1');
      expect(p.pictureUrl, endsWith('/api/v1/avatars/u1?v=1'));
      expect(p.copyWith(name: 'X').avatarUrl, '/api/v1/avatars/u1?v=1');
      expect(emptyUser.pictureUrl, '');
    });
  });

  group('the Avatar widget', () {
    Widget host(Widget w) => MaterialApp(home: Scaffold(body: Center(child: w)));

    testWidgets('with no picture it shows the initial', (t) async {
      await t.pumpWidget(host(const Avatar('Asha', size: 60)));
      expect(find.text('A'), findsOneWidget);
      expect(find.byKey(const Key('avatar-image')), findsNothing);
    });

    testWidgets('with a picture address it asks for the picture and keeps the initial under it as a fallback', (t) async {
      await t.pumpWidget(host(const Avatar('Asha', size: 60, imageUrl: 'https://api.example.org/api/v1/avatars/u1?v=1')));
      expect(find.byKey(const Key('avatar-image')), findsOneWidget);
    });
  });

  group('the upload', () {
    LearnerApi api(http.Response Function(http.BaseRequest r) answer, List<String> seen) {
      final client = MockClient.streaming((req, body) async {
        final path = req.url.path.replaceFirst('/api/v1', '');
        seen.add('${req.method} $path');
        if (path == '/auth/guest') {
          final r = http.Response(jsonEncode({'success': true, 'data': {'user': {'id': 'u-1', 'role': 'learner'}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}}), 201, headers: {'content-type': 'application/json'});
          return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode, headers: r.headers);
        }
        final r = answer(req);
        return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode, headers: {'content-type': 'application/json'});
      });
      final auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
      BackendAuth.instance = auth;
      return LearnerApi(auth: auth);
    }

    http.Response ok(Object d) => http.Response(jsonEncode({'success': true, 'data': d}), 200);
    http.Response err(int s, String code, String m) => http.Response(jsonEncode({'success': false, 'error': {'code': code, 'message': m}}), s);

    test('a saved picture comes back as the address to show', () async {
      final seen = <String>[];
      final a = api((r) => ok({'avatarUrl': '/api/v1/avatars/u-1?v=7'}), seen);
      await BackendAuth.instance.ensureGuest();
      final r = await a.uploadAvatar(jpeg(), filename: 'me.jpg');
      expect(r.url, '/api/v1/avatars/u-1?v=7');
      expect(r.error, isNull);
      expect(seen, contains('PUT /me/avatar'));
    });

    test('the server refusing a large or wrong picture gives a clear message and no address', () async {
      final a = api((r) => err(413, 'PAYLOAD_TOO_LARGE', 'x'), []);
      await BackendAuth.instance.ensureGuest();
      final big = await a.uploadAvatar(jpeg());
      expect((big.url, big.error), (null, 'That picture is too large. Choose one under 2 MB.'));
      final b = api((r) => err(415, 'UNSUPPORTED_IMAGE', 'x'), []);
      await BackendAuth.instance.ensureGuest();
      expect((await b.uploadAvatar(jpeg())).error, 'Use a JPEG, PNG or WebP picture.');
    });

    test('a server failure is reported, never shown as saved', () async {
      final a = api((r) => http.Response('oops', 500), []);
      await BackendAuth.instance.ensureGuest();
      final r = await a.uploadAvatar(jpeg());
      expect(r.url, isNull);
      expect(r.error, isNotEmpty);
    });

    test('removing the picture reports whether it worked', () async {
      final a = api((r) => ok({'avatarUrl': ''}), []);
      await BackendAuth.instance.ensureGuest();
      expect(await a.removeAvatar(), isTrue);
      final b = api((r) => http.Response('oops', 500), []);
      await BackendAuth.instance.ensureGuest();
      expect(await b.removeAvatar(), isFalse);
    });
  });
}
