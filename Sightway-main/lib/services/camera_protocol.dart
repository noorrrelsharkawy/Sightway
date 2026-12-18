import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class CameraConfig {
  final String ip, ca, _token;
  CameraConfig._(this.ip, this.ca, this._token);

  static String validateIp(String value) {
    final a = InternetAddress.tryParse(value);
    if (a == null || a.type != InternetAddressType.IPv4 || a.address != value) {
      throw const FormatException(
        'Enter the local IPv4 address of your camera.',
      );
    }
    final b = a.rawAddress;
    if (b[0] != 10 &&
        !(b[0] == 172 && b[1] >= 16 && b[1] <= 31) &&
        !(b[0] == 192 && b[1] == 168)) {
      throw const FormatException('Use a private network address.');
    }
    return value;
  }

  static String validatePem(String value) {
    final pem = value.trim();
    if (!RegExp(
          r'^-----BEGIN CERTIFICATE-----\r?\n[a-zA-Z0-9+/=\r\n]+\r?\n-----END CERTIFICATE-----$',
        ).hasMatch(pem) ||
        pem.length > 4096) {
      throw const FormatException('Select the ca.pem certificate.');
    }
    try {
      _context(pem);
    } catch (_) {
      throw const FormatException('Invalid camera certificate.');
    }
    return pem;
  }

  static String validateHeader(String value) {
    final m = RegExp(
      r'^Authorization: Bearer ([a-fA-F0-9]{64})$',
    ).firstMatch(value.trim());
    if (m == null) {
      throw const FormatException(
        'Select the request.header file from your camera.',
      );
    }
    return m[1]!;
  }

  static SecurityContext _context(String pem) =>
      SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(ascii.encode('$pem\n'));
  factory CameraConfig.fromFiles(String ip, String pem, String header) =>
      CameraConfig._(
        validateIp(ip.trim()),
        validatePem(pem),
        validateHeader(header),
      );
  factory CameraConfig.restore(String data) {
    final obj = jsonDecode(data) as Map;
    return CameraConfig.fromFiles(
      obj['ip'],
      obj['ca'],
      'Authorization: Bearer ${obj['token']}',
    );
  }
  String encode() => jsonEncode({'ip': ip, 'ca': ca, 'token': _token});
  SecurityContext get trust => _context(ca);
  HttpClient client() => HttpClient(context: trust)
    ..connectionTimeout = const Duration(seconds: 7)
    ..autoUncompress = false
    ..findProxy = (_) => 'DIRECT';

  Stream<Uint8List> frames(HttpClient client) async* {
    final req = await client
        .getUrl(Uri(scheme: 'https', host: ip, port: 8443, path: '/stream'))
        .timeout(const Duration(seconds: 9));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    final res = await req.close().timeout(const Duration(seconds: 8));
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const FormatException(
        'Access denied. Check the request.header file.',
      );
    }
    if (res.statusCode != 200 ||
        res.headers.contentType?.mimeType != 'multipart/x-mixed-replace' ||
        res.headers.contentType?.parameters['boundary'] != 'frame') {
      throw const FormatException(
        'Unexpected stream format. Check the camera firmware.',
      );
    }
    yield* parseFrames(res).timeout(const Duration(seconds: 4));
  }
}

// The ESP sends HTTP chunks independently of the multipart frame boundaries.
// Never buffer an unbounded header or use an untrusted frame length unchecked.
Stream<Uint8List> parseFrames(Stream<List<int>> bytes) async* {
  final header = <int>[];
  Uint8List? frame;
  int written = 0;
  await for (final chunk in bytes) {
    int i = 0;
    while (i < chunk.length) {
      if (frame == null) {
        header.add(chunk[i++]);
        final n = header.length;
        if (n > 512) throw const FormatException('Image header is too large.');
        if (n < 4 ||
            header[n - 1] != 10 ||
            header[n - 2] != 13 ||
            header[n - 3] != 10 ||
            header[n - 4] != 13) {
          continue;
        }
        final m = RegExp(
          r'^(?:\r\n)?--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ([0-9]{1,6})\r\n\r\n$',
          caseSensitive: false,
        ).firstMatch(ascii.decode(header));
        final count = m == null ? 0 : int.parse(m[1]!);
        if (count < 4 || count > 262144) {
          throw const FormatException('Invalid image size or format.');
        }
        header.clear();
        frame = Uint8List(count);
        written = 0;
      } else {
        final size = (chunk.length - i).clamp(0, frame.length - written);
        frame.setRange(written, written + size, chunk, i);
        i += size;
        written += size;
        if (written == frame.length) {
          if (frame[0] != 255 ||
              frame[1] != 216 ||
              frame[written - 2] != 255 ||
              frame.last != 217) {
            throw const FormatException('Corrupt camera image.');
          }
          yield frame;
          frame = null;
        }
      }
    }
  }
  if (header.isNotEmpty || frame != null) {
    throw const FormatException(
      'The stream ended before the frame was complete.',
    );
  }
}
