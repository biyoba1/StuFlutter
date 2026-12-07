import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../services/external_oauth_service.dart';
import '../../widgets/section_card.dart';
import '../http_demo/users_http_page.dart';
import 'student_form_page.dart';

class StudentsHomePage extends StatefulWidget {
  const StudentsHomePage({
    super.key,
    required this.firebaseReady,
    required this.serverClientId,
  });

  final bool firebaseReady;
  final String? serverClientId;

  @override
  State<StudentsHomePage> createState() => _StudentsHomePageState();
}

class _StudentsHomePageState extends State<StudentsHomePage> {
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
      await signInWithExternalOAuth(provider);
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
        builder: (_) => StudentFormPage(onSave: (row) => insert(row, current)),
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
      titleSpacing: 20,
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: StuTheme.heroGradient,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.school_rounded,
              size: 19,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'StuFlutter',
            style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: FilledButton.tonalIcon(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const UsersHttpPage()),
            ),
            icon: const Icon(Icons.cloud_download_outlined, size: 18),
            label: const Text('HTTP · GetX'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: StuTheme.avatarBg,
              foregroundColor: StuTheme.seed,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 18),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: StuTheme.heroGradient,
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x38312e81),
                    blurRadius: 28,
                    offset: Offset(0, 14),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x28ffffff),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      live ? 'Realtime синхронизация' : 'Ручное обновление',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Студенты',
                    style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Ваша учебная группа в одном месте — сравнивайте ручное обновление и Realtime.',
                    style: TextStyle(
                      color: Color(0xdcffffff),
                      fontSize: 14.5,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            SectionCard(
              title: 'Подключение',
              icon: Icons.storage_rounded,
              children: [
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
                        (i) =>
                            DropdownMenuItem(value: i, child: Text(modes[i])),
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
                    style: TextStyle(color: StuTheme.muted),
                  ),
                ],
              ],
            ),
            if (configured && account == null)
              SectionCard(
                title: 'Авторизация',
                icon: Icons.lock_outline_rounded,
                children: [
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
                            onPressed: busy
                                ? null
                                : () => run(() => loginEmail()),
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
                ],
              ),
            if (account != null) ...[
              SectionCard(
                title: 'Ваш профиль',
                icon: Icons.account_circle_outlined,
                children: [
                  Text(
                    account!,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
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
                ],
              ),
              SectionCard(
                title: 'Список студентов',
                icon: Icons.groups_outlined,
                badge: live ? '${rows.length}' : null,
                children: [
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
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: messageIsError
                      ? const Color(0xfffef2f2)
                      : StuTheme.avatarBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: messageIsError
                        ? const Color(0xfffecaca)
                        : const Color(0xffc7d2fe),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      messageIsError
                          ? Icons.error_outline_rounded
                          : Icons.info_outline_rounded,
                      size: 20,
                      color: messageIsError
                          ? Theme.of(context).colorScheme.error
                          : StuTheme.seed,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        message!,
                        style: TextStyle(
                          color: messageIsError
                              ? Theme.of(context).colorScheme.error
                              : StuTheme.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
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
          style: TextStyle(color: StuTheme.muted),
        ),
      );
    }
    return Column(
      children: [
        for (final row in students)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: StuTheme.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StuTheme.border),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              leading: CircleAvatar(
                backgroundColor: StuTheme.avatarBg,
                foregroundColor: StuTheme.seed,
                child: Text(
                  row['name'].toString().trim().isEmpty
                      ? '?'
                      : row['name']
                            .toString()
                            .trim()
                            .substring(0, 1)
                            .toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              title: Text(
                row['name'].toString(),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: StuTheme.ink,
                ),
              ),
              subtitle: Text(
                row['major'].toString(),
                style: const TextStyle(color: StuTheme.muted),
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: StuTheme.chipBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${row['gradYear']}',
                  style: const TextStyle(
                    color: StuTheme.chipInk,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
