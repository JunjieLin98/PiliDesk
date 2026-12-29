import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('diagnostic endpoint strips URL credentials and opaque path', () {
    final uri = Uri.parse(
      'https://user:SYNTHETIC_A@api.bilibili.com:8443/SYNTHETIC_B?access_key=SYNTHETIC_C#SYNTHETIC_D',
    );
    expect(
      AccountManager.diagnosticEndpoint(uri),
      'https://api.bilibili.com:8443',
    );
    expect(
      AccountManager.diagnosticEndpoint(Uri.parse('file:///SYNTHETIC_A')),
      '[request endpoint]',
    );
  });
  test('unknown transport error must not expose credentials or URL', () async {
    const uri =
        'https://api.bilibili.com/x?access_key=SYNTHETIC_A&csrf=SYNTHETIC_B';
    final error = DioException(
      requestOptions: RequestOptions(path: uri),
      error: 'request error $uri; Cookie: SESSDATA=SYNTHETIC_C',
    );
    final text = await AccountManager.dioError(error);
    expect(text, isNot(contains('SYNTHETIC_')));
  });
}
