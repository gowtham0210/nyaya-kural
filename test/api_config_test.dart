import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/data/remote/api_config.dart';

void main() {
  test('release defaults to the production API', () {
    expect(ApiConfig.resolve('', release: true), 'https://nyayaapi.deepwebstudio.dev/api/v1');
  });

  test('debug defaults to the local backend', () {
    expect(ApiConfig.resolve('', release: false), 'http://localhost:5000/api/v1');
  });

  test('an explicit https address is used, without a trailing slash', () {
    expect(ApiConfig.resolve('https://nyayaapi.deepwebstudio.dev/api/v1/', release: true), 'https://nyayaapi.deepwebstudio.dev/api/v1');
    expect(ApiConfig.resolve(' https://nyayaapi.deepwebstudio.dev/api/v1 ', release: true), 'https://nyayaapi.deepwebstudio.dev/api/v1');
  });

  test('debug accepts any address', () {
    expect(ApiConfig.resolve('http://10.0.2.2:5000/api/v1', release: false), 'http://10.0.2.2:5000/api/v1');
  });

  test('a release build refuses plain http, localhost and private addresses', () {
    for (final bad in [
      'http://nyayaapi.deepwebstudio.dev/api/v1',
      'https://localhost:5000/api/v1',
      'https://127.0.0.1/api/v1',
      'https://10.0.2.2/api/v1',
      'https://192.168.1.20/api/v1',
      'https://172.16.0.4/api/v1',
      'not a url',
    ]) {
      expect(() => ApiConfig.resolve(bad, release: true), throwsStateError, reason: bad);
    }
  });

  test('the production constant is the deployed https API', () {
    expect(Uri.parse(ApiConfig.productionUrl).scheme, 'https');
    expect(ApiConfig.productionUrl.endsWith('/api/v1'), isTrue);
  });
}
