import 'package:package_info_plus/package_info_plus.dart';

import '../domain/services/app_version_provider.dart';

class PackageInfoVersionProvider implements AppVersionProvider {
  const PackageInfoVersionProvider();

  @override
  Future<String> version() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version} (${info.buildNumber})';
  }
}
