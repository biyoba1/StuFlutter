import 'package:firebase_core/firebase_core.dart';

const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://hrehlbrtngybrxpldant.supabase.co',
);
const supabaseKey = String.fromEnvironment(
  'SUPABASE_KEY',
  defaultValue: 'sb_publishable_0OD_VkwYjCIkgZo0ghoU4g_l4oS8sbn',
);
const databaseUrl = String.fromEnvironment(
  'FIREBASE_DATABASE_URL',
  defaultValue:
      'https://stuflutter-default-rtdb.europe-west1.firebasedatabase.app',
);
const oauthUrl = String.fromEnvironment('OAUTH_URL');
const googleClient = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
const androidDemoGoogleClient =
    '528078035366-vbbam9jjf0vcs98lrba378v2l251r625.apps.googleusercontent.com';

// Firebase Web App public client identifiers (shared with docs/app.js).
const firebaseWebOptions = FirebaseOptions(
  apiKey: String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
    defaultValue: 'AIzaSyATAc6cbMQ9TlrJDYa0JQamwuNKA6gHBOk',
  ),
  appId: String.fromEnvironment(
    'FIREBASE_WEB_APP_ID',
    defaultValue: '1:528078035366:web:48264eb1d2545bfaad1767',
  ),
  messagingSenderId: String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '528078035366',
  ),
  projectId: String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'stuflutter',
  ),
  authDomain: String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
    defaultValue: 'stuflutter.firebaseapp.com',
  ),
  databaseURL: databaseUrl,
);

// Public Android fallback identifiers when local google-services.json is absent.
const firebaseAndroidDemoOptions = FirebaseOptions(
  apiKey: 'AIzaSyBC28altuj9U-1a7JMZvDJEiZziFJ-Q3bc',
  appId: '1:528078035366:android:74b9029e1b13df3cad1767',
  messagingSenderId: '528078035366',
  projectId: 'stuflutter',
  databaseURL: databaseUrl,
);
