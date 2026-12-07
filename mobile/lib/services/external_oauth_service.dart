import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import '../core/config/app_config.dart';

Future<void> signInWithExternalOAuth(String provider) async {
  final server = Uri.tryParse(oauthUrl);
  if (server == null || server.scheme != 'https' || !server.hasAuthority) {
    throw StateError('Укажите HTTPS-адрес OAUTH_URL.');
  }
  final random = Random.secure();
  String encode(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');
  final verifier = encode(List.generate(32, (_) => random.nextInt(256)));
  final start = server
      .resolve('/login/$provider')
      .replace(
        queryParameters: {
          'mobile': '1',
          'challenge': encode(sha256.convert(utf8.encode(verifier)).bytes),
        },
      );
  final result = Uri.parse(
    await FlutterWebAuth2.authenticate(
      url: start.toString(),
      callbackUrlScheme: 'studentsoauth',
    ),
  );
  final ticket = result.queryParameters['ticket'];
  if (result.host != 'callback' || ticket == null) {
    throw StateError('Провайдер отклонил вход или вход был отменён.');
  }
  final response = await http
      .post(
        server.resolve('/exchange'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'ticket': ticket, 'verifier': verifier}),
      )
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) throw StateError('Код входа не принят.');
  final token = (jsonDecode(response.body) as Map)['token'] as String;
  await fb.FirebaseAuth.instance.signInWithCustomToken(token);
}
