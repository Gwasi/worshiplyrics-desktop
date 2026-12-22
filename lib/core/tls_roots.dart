import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import '../services/app_log.dart';

bool _installed = false;

/// Adds the bundled Mozilla public root CAs to Dart's default TLS context.
///
/// On Windows, dart:io only trusts roots that are already present in the
/// Windows certificate store and does not trigger Windows' lazy on-demand
/// root download (dart-lang/sdk#52266, dart-lang/http#1146). A freshly
/// installed Windows or a new VM therefore fails every HTTPS handshake with
/// `HandshakeException: Handshake error in client (OS Error:
/// CERTIFICATE_VERIFY_FAILED ...)` while Edge works, because browsers ship
/// their own root list. Adding the public roots here makes the app behave the
/// same way; roots from the system store (e.g. corporate/antivirus proxies)
/// stay trusted because the default context still includes them.
Future<void> installBundledRootCertificates() async {
  if (_installed) return;
  try {
    final pem = await rootBundle.loadString('assets/certs/cacert.pem');
    final blocks = RegExp(
      r'-----BEGIN CERTIFICATE-----'
      r'[\s\S]*?'
      r'-----END CERTIFICATE-----',
    ).allMatches(pem).map((m) => m.group(0)!).toList();
    final context = SecurityContext.defaultContext;
    var added = 0;
    for (final block in blocks) {
      try {
        context.setTrustedCertificatesBytes(utf8.encode(block));
        added++;
      } catch (e) {
        appLog('tls-roots: skipped unreadable bundled root: $e');
      }
    }
    if (added == 0) {
      appLog('tls-roots: no bundled roots installed (${blocks.length} found)');
    }
    _installed = true;
  } catch (e) {
    // Never block startup: if the asset is missing the OS trust store is
    // still used, exactly as before this fix.
    appLog('tls-roots: failed to load bundled CA bundle: $e');
  }
}
