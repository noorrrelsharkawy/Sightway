// Usage: dart run tool/camera_loopback.dart <temporary-test-credentials-folder>
// This fixture requires a test certificate with IP SAN 192.168.22.16, never a real device key.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:blind_stick_app/services/camera_protocol.dart';

Future<void> main(List<String> args) async {
  final dir = args.single;
  final local = InternetAddress.loopbackIPv4;
  final ca = File('$dir/ca.pem').readAsStringSync();
  final header = File('$dir/request.header').readAsStringSync();
  final ctx = SecurityContext()
    ..useCertificateChain('$dir/certificate.pem')
    ..usePrivateKey('$dir/key.pem');
  final server = await HttpServer.bindSecure(local, 0, ctx);
  int hits = 0;
  final jpeg = File('assets/test_images/bus.jpg').readAsBytesSync();
  final events = server.listen((request) async {
    hits++;
    if (request.uri.path != '/stream' ||
        request.method != 'GET' ||
        request.headers.host != '192.168.22.16' ||
        request.headers.port != 8443) {
      throw StateError('Unexpected endpoint');
    }
    final response = request.response;
    if (request.headers.value('Authorization') !=
        header.split(': ').last.trim()) {
      response.statusCode = 401;
    } else if (hits == 3) {
      response.statusCode = 302;
      response.headers.set('Location', 'https://192.168.22.16:8443/other');
    } else {
      response.headers.set(
        'Content-Type',
        'multipart/x-mixed-replace; boundary=frame',
      );
      response.add(
        ascii.encode(
          '\r\n--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ${jpeg.length}\r\n\r\n',
        ),
      );
      response.add(jpeg);
    }
    await response.close();
  }, onError: (Object _) {});
  Future<void> run(String ip, String h, Type? failure) async {
    final conf = CameraConfig.restore(
      CameraConfig.fromFiles(ip, ca, h).encode(),
    );
    final client = conf.client();
    client.connectionFactory = (uri, _, _) async {
      final socket = await Socket.connect(local, server.port);
      return ConnectionTask.fromSocket(
        SecureSocket.secure(socket, host: uri.host, context: conf.trust),
        socket.destroy,
      );
    };
    try {
      final frame = await conf.frames(client).first;
      if (failure != null || frame.length != jpeg.length) {
        throw StateError('Unexpected frame');
      }
    } catch (e) {
      if (!((e is HandshakeException && failure == HandshakeException) ||
          (e is FormatException && failure == FormatException))) {
        rethrow;
      }
    } finally {
      client.close(force: true);
    }
  }

  try {
    await run('192.168.22.16', header, null);
    await run(
      '192.168.22.16',
      'Authorization: Bearer ${'a' * 64}',
      FormatException,
    );
    await run('192.168.22.16', header, FormatException);
    await run('192.168.22.17', header, HandshakeException);
    if (hits != 3) {
      throw StateError('Authorization was sent to unexpected endpoint');
    }
    stdout.writeln(
      'PASS TLS streaming, rejected token, redirect blocked, IP mismatch rejected before sending credentials.',
    );
  } finally {
    await server.close(force: true);
    await events.cancel();
  }
}
