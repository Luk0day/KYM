import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/profile/external/package_info_version_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  test('versão e número do build do app instalado', () async {
    PackageInfo.setMockInitialValues(
      appName: 'KYM',
      packageName: 'br.edu.ifpe.mobile.kym',
      version: '1.0.0',
      buildNumber: '7',
      buildSignature: '',
    );

    expect(await const PackageInfoVersionProvider().version(), '1.0.0 (7)');
  });
}
