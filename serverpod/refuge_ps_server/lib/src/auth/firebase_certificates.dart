import 'dart:convert';
import 'dart:io';

/// Google's published x509 certificates for Firebase ID tokens.
const secureTokenCertificateUrl =
    'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com';

/// Loads `kid` to certificate PEM. Callers inject a stand-in in tests.
Future<Map<String, String>> fetchSecureTokenCertificates({
  Uri? url,
  HttpClient? client,
}) async {
  final http = client ?? HttpClient();
  try {
    final request = await http.getUrl(
      url ?? Uri.parse(secureTokenCertificateUrl),
    );
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200) {
      throw CertificateFetchException('certificate fetch failed');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const CertificateFetchException(
        'certificate document is not a map',
      );
    }
    return decoded.map(
      (key, value) => MapEntry(key.toString(), value.toString()),
    );
  } finally {
    if (client == null) http.close(force: true);
  }
}

class CertificateFetchException implements Exception {
  const CertificateFetchException(this.message);
  final String message;
}
