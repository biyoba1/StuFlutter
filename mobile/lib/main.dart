import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'add_student_page.dart';
import 'cloud_config.dart';
import 'http_example_page.dart';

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
    MaterialApp(
      title: 'StuFlutter',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff5457d6)),
        scaffoldBackgroundColor: const Color(0xfff5f6fc),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xfff5f6fc),
          foregroundColor: Color(0xff252747),
          centerTitle: false,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xfffafaff),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xffe1e3ef)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: StudentsPage(
        firebaseReady: firebaseReady,
        serverClientId: serverClientId,
      ),
    ),
  );
}

Future<void> loginExternal(String provider) async {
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

class StudentsPage extends StatefulWidget {
  const StudentsPage({
    super.key,
    required this.firebaseReady,
    required this.serverClientId,
  });

  final bool firebaseReady;
  final String? serverClientId;
  @override
  State<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends State<StudentsPage> {
  static const modes = [
    'Supabase · без Realtime',
    'Supabase · с Realtime',
    'Firebase · без Realtime',
    'Firebase · с Realtime',
  ];
  static const providers = {
    'github': 'GitHub',
    'google': 'Google / Gmail',
    'yandex': 'Яндекс ID',
    'vk': 'VK ID',
  };
  static const externalProviders = {'yandex', 'vk'};
  final emailForm = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  int mode = 0, view = 0, request = 0;
  bool busy = false, messageIsError = false;
  String? account, uid, message;
  List<Map<String, dynamic>> rows = [];
  Future<List<Map<String, dynamic>>>? manualStudents;
  StreamSubscription<dynamic>? authChanges, dataChanges;
  sb.RealtimeChannel? channel;
  Future<void>? googleInit;

  bool get firebase => mode >= 2;
  bool get live => mode.isOdd;
  bool get configured => firebase
      ? widget.firebaseReady
      : supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
  sb.SupabaseClient get supabase => sb.Supabase.instance.client;
  fb.FirebaseAuth get auth => fb.FirebaseAuth.instance;
  DatabaseReference get students => FirebaseDatabase.instanceFor(
    app: Firebase.app(),
    databaseURL: databaseUrl,
  ).ref('lab_students');
  Query get latest => students.limitToLast(100);

  @override
  void initState() {
    super.initState();
    observe();
  }

  void stopData() {
    unawaited(dataChanges?.cancel());
    dataChanges = null;
    final previous = channel;
    channel = null;
    if (previous != null) {
      unawaited(supabase.removeChannel(previous).then<void>((_) {}));
    }
  }

  void observe() {
    unawaited(authChanges?.cancel());
    final selected = mode;
    if (!configured) return;
    if (firebase) {
      authChanges = auth.authStateChanges().listen((user) {
        if (mounted && mode == selected) {
          showAccount(
            user?.uid,
            user?.displayName ?? user?.email ?? 'Пользователь',
          );
        }
      }, onError: showError);
    } else {
      void update(sb.User? user) {
        final meta = user?.userMetadata;
        final label =
            meta?['full_name'] ??
            meta?['name'] ??
            meta?['user_name'] ??
            user?.email ??
            'Пользователь';
        if (mounted && mode == selected) {
          showAccount(user?.id, label.toString());
        }
      }

      authChanges = supabase.auth.onAuthStateChange.listen(
        (state) => update(state.session?.user),
        onError: showError,
      );
      update(supabase.auth.currentUser);
    }
  }

  void showAccount(String? id, String label) {
    if (uid == id) return;
    stopData();
    final current = ++view;
    setState(() {
      uid = id;
      account = id == null ? null : label;
      rows = [];
      manualStudents = id != null && !live ? readStudents() : null;
    });
    if (id == null) return;
    if (live && firebase) {
      dataChanges = latest.onValue.listen(
        (event) {
          if (mounted && view == current) {
            request++;
            setState(() => rows = decode(event.snapshot));
          }
        },
        onError: (Object error) {
          if (view == current) showError(error);
        },
      );
    } else if (live) {
      channel = supabase
          .channel('mobile-students-$current')
          .onPostgresChanges(
            event: sb.PostgresChangeEvent.all,
            schema: 'public',
            table: 'lab_students',
            callback: (_) {
              if (view == current) unawaited(refresh());
            },
          )
          .subscribe((status, error) {
            if (view != current || !mounted) return;
            if (status == sb.RealtimeSubscribeStatus.subscribed) {
              unawaited(refresh());
            }
            if (error != null) showError(error);
          });
    }
  }

  List<Map<String, dynamic>> decode(DataSnapshot snapshot) => snapshot.children
      .where((child) => child.value is Map)
      .map((child) => Map<String, dynamic>.from(child.value as Map))
      .toList()
      .reversed
      .toList();

  Future<List<Map<String, dynamic>>> readStudents() async {
    if (firebase) return decode(await latest.get());
    return await supabase
        .from('lab_students')
        .select('name,major,gradYear')
        .order('id', ascending: false)
        .limit(100);
  }

  Future<void> refresh() async {
    if (!live) {
      setState(() => manualStudents = readStudents());
      return;
    }
    final current = view, read = ++request;
    try {
      final records = await readStudents();
      if (mounted && view == current && request == read) {
        setState(() => rows = records);
      }
    } catch (error) {
      if (view == current && request == read) showError(error);
    }
  }

  void showError(Object error) {
    if (mounted) {
      setState(() {
        message = error.toString();
        messageIsError = true;
      });
    }
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
      messageIsError = false;
    });
    try {
      await task();
    } catch (error) {
      showError(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> login(String provider) async {
    if (!firebase) {
      final option = switch (provider) {
        'github' => sb.OAuthProvider.github,
        'google' => sb.OAuthProvider.google,
        _ => throw ArgumentError.value(provider, 'provider'),
      };
      final redirectTo = kIsWeb
          ? Uri.base.resolve(Uri.base.path).toString()
          : 'studentslab://auth';
      await supabase.auth.signInWithOAuth(option, redirectTo: redirectTo);
      return;
    }
    if (externalProviders.contains(provider)) {
      await loginExternal(provider);
    } else if (provider == 'github') {
      final github = fb.GithubAuthProvider();
      try {
        if (kIsWeb) {
          await auth.signInWithPopup(github);
        } else {
          await auth.signInWithProvider(github);
        }
      } on fb.FirebaseAuthException catch (error) {
        if (error.code != 'account-exists-with-different-credential') rethrow;
        throw StateError(
          'Войдите прежним способом, например через Google, и нажмите '
          '«Привязать GitHub».',
        );
      }
    } else if (kIsWeb) {
      await auth.signInWithPopup(fb.GoogleAuthProvider());
    } else {
      await (googleInit ??= GoogleSignIn.instance.initialize(
        serverClientId: widget.serverClientId,
      ));
      final user = await GoogleSignIn.instance.authenticate();
      await auth.signInWithCredential(
        fb.GoogleAuthProvider.credential(idToken: user.authentication.idToken),
      );
    }
  }

  Future<void> loginEmail({bool signup = false}) async {
    if (!emailForm.currentState!.validate()) return;
    if (signup) {
      final redirectTo = kIsWeb
          ? Uri.base.resolve(Uri.base.path).toString()
          : 'studentslab://auth';
      final response = await supabase.auth.signUp(
        email: email.text.trim(),
        password: password.text,
        emailRedirectTo: redirectTo,
      );
      if (!mounted) return;
      password.clear();
      if (response.session == null) {
        setState(
          () => message =
              'Аккаунт создан. Подтвердите email по ссылке из письма, затем войдите.',
        );
      }
    } else {
      await supabase.auth.signInWithPassword(
        email: email.text.trim(),
        password: password.text,
      );
      if (mounted) password.clear();
    }
  }

  bool get canLinkGithub =>
      firebase &&
      auth.currentUser?.providerData.any(
            (provider) => provider.providerId == 'github.com',
          ) ==
          false;

  Future<void> linkGithub() async {
    final user = auth.currentUser;
    if (user == null) return;
    final provider = fb.GithubAuthProvider();
    if (kIsWeb) {
      await user.linkWithPopup(provider);
    } else {
      await user.linkWithProvider(provider);
    }
  }

  Future<void> openAddStudent() async {
    final current = view;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AddStudentPage(save: (row) => insert(row, current)),
      ),
    );
  }

  Future<void> insert(Map<String, dynamic> row, int current) async {
    if (!mounted || current != view || uid == null) {
      throw StateError('Вернитесь к списку и войдите в аккаунт снова.');
    }
    if (firebase) {
      await students.push().set(row);
    } else {
      await supabase.from('lab_students').insert(row);
    }
    if (!mounted || current != view) return;
    if (!live) await refresh();
  }

  @override
  void dispose() {
    view++;
    stopData();
    unawaited(authChanges?.cancel());
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: Icon(
        Icons.school_rounded,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: const Text(
        'StuFlutter',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const HttpExamplePage()),
          ),
          child: const Text('HTTP · GetX'),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Студенты',
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: const Color(0xff252747),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ваша учебная группа в одном месте.',
              style: TextStyle(color: Color(0xff636780)),
            ),
            const SizedBox(height: 24),
            panel('Подключение', Icons.storage_rounded, [
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Вариант работы с базой',
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: mode,
                    isExpanded: true,
                    isDense: true,
                    items: List.generate(
                      modes.length,
                      (i) => DropdownMenuItem(value: i, child: Text(modes[i])),
                    ),
                    onChanged: busy
                        ? null
                        : (value) {
                            if (value == null || value == mode) return;
                            stopData();
                            view++;
                            password.clear();
                            setState(() {
                              mode = value;
                              uid = null;
                              account = null;
                              message = null;
                              messageIsError = false;
                              rows = [];
                              manualStudents = null;
                            });
                            observe();
                          },
                  ),
                ),
              ),
              if (!configured) ...[
                const SizedBox(height: 16),
                const Text(
                  'Добавьте настройки подключения согласно README.',
                  style: TextStyle(color: Color(0xff636780)),
                ),
              ],
            ]),
            if (configured && account == null)
              panel('Авторизация', Icons.lock_outline_rounded, [
                if (!firebase)
                  Form(
                    key: emailForm,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Войдите по email или создайте аккаунт. После регистрации подтвердите почту.',
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            hintText: 'you@example.com',
                          ),
                          validator: (value) =>
                              RegExp(
                                r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                              ).hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Введите корректный email',
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: password,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.password],
                          decoration: const InputDecoration(
                            labelText: 'Пароль',
                            hintText: 'Не менее 6 символов',
                          ),
                          validator: (value) => (value?.length ?? 0) >= 6
                              ? null
                              : 'Не менее 6 символов',
                          onFieldSubmitted: (_) {
                            if (!busy) unawaited(run(() => loginEmail()));
                          },
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: busy ? null : () => run(() => loginEmail()),
                          child: const Text('Войти'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => run(() => loginEmail(signup: true)),
                          child: const Text('Создать аккаунт'),
                        ),
                      ],
                    ),
                  ),
                if (firebase) ...[
                  const Text('Выберите удобный способ входа.'),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in providers.entries.where(
                        (entry) =>
                            !kIsWeb || !externalProviders.contains(entry.key),
                      ))
                        OutlinedButton(
                          onPressed:
                              busy ||
                                  (externalProviders.contains(entry.key) &&
                                      oauthUrl.isEmpty)
                              ? null
                              : () => run(() => login(entry.key)),
                          child: Text(entry.value),
                        ),
                    ],
                  ),
                ],
              ]),
            if (account != null) ...[
              panel('Ваш профиль', Icons.account_circle_outlined, [
                Text(account!, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                if (canLinkGithub) ...[
                  OutlinedButton(
                    onPressed: busy ? null : () => run(linkGithub),
                    child: const Text('Привязать GitHub'),
                  ),
                  const SizedBox(height: 8),
                ],
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          if (firebase) {
                            await auth.signOut();
                          } else {
                            await supabase.auth.signOut(
                              scope: sb.SignOutScope.local,
                            );
                          }
                        }),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Выйти'),
                ),
              ]),
              panel(
                live ? 'Список студентов · ${rows.length}' : 'Список студентов',
                Icons.groups_outlined,
                [
                  FilledButton.icon(
                    onPressed: busy ? null : openAddStudent,
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Добавить студента'),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: busy ? null : refresh,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Обновить список'),
                  ),
                  const SizedBox(height: 8),
                  if (live)
                    studentList(rows)
                  else
                    FutureBuilder<List<Map<String, dynamic>>>(
                      key: ValueKey(view),
                      future: manualStudents,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return Text('Ошибка загрузки: ${snapshot.error}');
                        }
                        return studentList(snapshot.data ?? []);
                      },
                    ),
                ],
              ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (message != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  message!,
                  style: TextStyle(
                    color: messageIsError
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget studentList(List<Map<String, dynamic>> students) {
    if (students.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Text(
          'В списке пока нет записей. Нажмите «Добавить студента» выше.',
          style: TextStyle(color: Color(0xff636780)),
        ),
      );
    }
    return Column(
      children: [
        for (final row in students)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
              tileColor: const Color(0xfff5f6fc),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: CircleAvatar(
                backgroundColor: const Color(0xffe9eaff),
                child: Icon(
                  Icons.person_outline_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              title: Text(row['name'].toString()),
              subtitle: Text('${row['major']} · выпуск ${row['gradYear']}'),
            ),
          ),
      ],
    );
  }

  Widget panel(String title, IconData icon, List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    color: Colors.white,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: const BorderSide(color: Color(0xffe1e3ef)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    ),
  );
}
