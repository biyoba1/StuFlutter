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
      'https://studyflutter-6a402-default-rtdb.europe-west1.firebasedatabase.app',
);
const oauthUrl = String.fromEnvironment('OAUTH_URL');
const googleClient = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
const androidDemoGoogleClient =
    '188817309892-4finbmak0vqf650du3in2sc69omsu3m5.apps.googleusercontent.com';

// Firebase Web App uses public client identifiers, also used by docs/index.html.
const firebaseWebOptions = FirebaseOptions(
  apiKey: String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
    defaultValue: 'AIzaSyA4983eqcZ8MrZQ9lRF4MWVFnVPUiHtFLQ',
  ),
  appId: String.fromEnvironment(
    'FIREBASE_WEB_APP_ID',
    defaultValue: '1:188817309892:web:b7044f3e8bdd028891c991',
  ),
  messagingSenderId: String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '188817309892',
  ),
  projectId: String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'studyflutter-6a402',
  ),
  authDomain: String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
    defaultValue: 'studyflutter-6a402.firebaseapp.com',
  ),
  databaseURL: databaseUrl,
);

// Public identifiers from the Android app already registered for the demo.
// A local google-services.json, when supplied, takes priority over these.
const firebaseAndroidDemoOptions = FirebaseOptions(
  apiKey: 'AIzaSyDQ79nAxfzk8B7Gu64OQnwHg7F-GTCajuw',
  appId: '1:188817309892:android:d0d168bf6770471491c991',
  messagingSenderId: '188817309892',
  projectId: 'studyflutter-6a402',
  databaseURL: databaseUrl,
);
