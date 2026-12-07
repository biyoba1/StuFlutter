import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'features/students/students_home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty) {
    await sb.Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  }
  var firebaseReady = false;
  var serverClientId = googleClient.isEmpty ? null : googleClient;
  if (databaseUrl.isNotEmpty) {
    try {
      if (kIsWeb) {
        await Firebase.initializeApp(options: firebaseWebOptions);
      } else {
        try {
          await Firebase.initializeApp();
        } on Exception catch (error) {
          final missingNativeOptions = switch (error) {
            FirebaseException(:final code) => code == 'not-initialized',
            PlatformException(:final message) =>
              message?.contains(
                    'Failed to load FirebaseOptions from resource',
                  ) ??
                  false,
            _ => false,
          };
          if (defaultTargetPlatform != TargetPlatform.android ||
              !missingNativeOptions) {
            rethrow;
          }
          await Firebase.initializeApp(options: firebaseAndroidDemoOptions);
          serverClientId ??= androidDemoGoogleClient;
        }
      }
      firebaseReady = true;
    } on Exception catch (error) {
      debugPrint('Firebase initialization: $error');
    }
  }
  runApp(
    StuFlutterApp(
      firebaseReady: firebaseReady,
      serverClientId: serverClientId,
    ),
  );
}

class StuFlutterApp extends StatelessWidget {
  const StuFlutterApp({
    super.key,
    required this.firebaseReady,
    required this.serverClientId,
  });

  final bool firebaseReady;
  final String? serverClientId;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'StuFlutter',
    debugShowCheckedModeBanner: false,
    theme: StuTheme.light(),
    home: StudentsHomePage(
      firebaseReady: firebaseReady,
      serverClientId: serverClientId,
    ),
  );
}
