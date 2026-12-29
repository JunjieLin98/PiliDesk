import 'dart:io';

import 'package:dio_http2_adapter/dio_http2_adapter.dart';

/// An HTTP proxy endpoint, not a URL or a PAC program.
final class ProxyEndpoint {
  final String host;
  final int port;
  final Uri uri;

  ProxyEndpoint._(this.host, this.port)
    : uri = Uri(scheme: 'http', host: host, port: port);

  static ProxyEndpoint? tryParse(String rawHost, String rawPort) {
    var host = rawHost.trim();
    final portText = rawPort.trim();
    if (!RegExp(r'^[0-9]{1,5}$').hasMatch(portText)) return null;
    final port = int.tryParse(portText);
    if (port == null || port < 1 || port > 65535 || host.isEmpty) return null;
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
      final address = InternetAddress.tryParse(host);
      if (address == null ||
          address.type != InternetAddressType.IPv6 ||
          host.contains('%')) {
        return null;
      }
      return ProxyEndpoint._(address.address, port);
    }
    if (host.contains('%')) return null;
    final address = InternetAddress.tryParse(host);
    if (address != null) return ProxyEndpoint._(address.address, port);
    // Reject malformed numerical IP literals instead of allowing ambiguous
    // resolver interpretations, and validate each DNS label explicitly.
    if (RegExp(r'^[0-9.]+$').hasMatch(host)) return null;
    final dns = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
    if (dns.isEmpty ||
        dns.length > 253 ||
        !dns
            .split('.')
            .every(
              (label) =>
                  label.length <= 63 &&
                  RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$')
                      .hasMatch(label),
            )) {
      return null;
    }
    return ProxyEndpoint._(host, port);
  }

  // URI normalization omits the default HTTP port, but a PAC PROXY directive
  // always needs an explicit port. IPv6 literals require brackets.
  String get directive =>
      'PROXY ${host.contains(':') ? '[$host]' : host}:$port';
}

/// Windows never bypasses TLS verification, including developer/debug modes
/// and legacy stored preferences. Other platforms keep their explicit policy.
final class ClientNetworkPolicy {
  final bool proxyEnabled;
  final ProxyEndpoint? proxy;
  final bool allowUntrustedCertificates;

  ClientNetworkPolicy({
    required this.proxyEnabled,
    required String host,
    required String port,
    required bool windows,
    required bool debugMode,
    required bool userOptOut,
  }) : proxy = proxyEnabled ? ProxyEndpoint.tryParse(host, port) : null,
       allowUntrustedCertificates = permitsUntrustedCertificates(
         windows: windows,
         debugMode: debugMode,
         userOptOut: userOptOut,
       );

  static bool permitsUntrustedCertificates({
    required bool windows,
    required bool debugMode,
    required bool userOptOut,
  }) => !windows && (debugMode || userOptOut);

  ProxyEndpoint _requiredProxy() =>
      proxy ?? (throw const FormatException('Invalid configured system proxy'));

  void configureHttpClient(HttpClient client) {
    client.badCertificateCallback = allowUntrustedCertificates
        ? (_, _, _) => true
        : null;
    if (proxyEnabled) {
      // Invalid old settings must not silently send traffic around the proxy.
      // Throw on a request, rather than during construction or app startup.
      client.findProxy = (_) => _requiredProxy().directive;
    }
  }

  void configureHttp2(ClientSetting client) {
    client.onBadCertificate = allowUntrustedCertificates ? (_) => true : null;
    if (proxyEnabled) client.proxy = _requiredProxy().uri;
  }
}
