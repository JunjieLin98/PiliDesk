import 'package:dlna_dart/dlna.dart';

/// Resolve only the legacy Lebo paths. Dart rejects their first colon as an
/// invalid scheme, while dlna_dart 0.1.3+ joins a leading './' literally.
void normalizeLegacyDlnaControlUrls(DLNADevice device) {
  final urlBase = device.info.URLBase.trim();
  late final base = Uri.parse(urlBase.endsWith('/') ? urlBase : '$urlBase/');
  for (final service in device.info.serviceList) {
    final value = service['controlURL'];
    if (value is! String) continue;
    final path = value.trim();
    final relative = path.startsWith('./') ? path.substring(2) : path;
    if (relative.startsWith('_urn:schemas-upnp-org:service:')) {
      service['controlURL'] = base.resolve('./$relative').toString();
    }
  }
}
