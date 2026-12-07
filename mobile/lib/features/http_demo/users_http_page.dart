import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../../core/theme/app_theme.dart';
import '../../widgets/section_card.dart';

class UsersHttpController extends GetxController {
  final users = <String>[].obs;
  final loading = false.obs;
  final error = RxnString();
  final _client = http.Client();

  static final _endpoint = Uri.parse(
    const String.fromEnvironment(
      'HTTP_EXAMPLE_URL',
      defaultValue: 'https://jsonplaceholder.typicode.com/users',
    ),
  );

  Future<void> load() async {
    if (loading.value) return;
    loading.value = true;
    error.value = null;
    try {
      final response = await _client
          .get(_endpoint)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw StateError('Сервер ответил HTTP ${response.statusCode}.');
      }
      final records = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      final names = records.map((record) => (record as Map)['name'] as String);
      if (!isClosed) users.assignAll(names);
    } on TimeoutException {
      if (!isClosed) error.value = 'Сервер не ответил вовремя.';
    } catch (failure) {
      if (!isClosed) error.value = 'Загрузка не удалась. $failure';
    } finally {
      if (!isClosed) loading.value = false;
    }
  }

  @override
  void onClose() {
    _client.close();
    super.onClose();
  }
}

class UsersHttpPage extends StatefulWidget {
  const UsersHttpPage({super.key});

  @override
  State<UsersHttpPage> createState() => _UsersHttpPageState();
}

class _UsersHttpPageState extends State<UsersHttpPage> {
  late final UsersHttpController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.put(UsersHttpController());
    unawaited(controller.load());
  }

  @override
  void dispose() {
    Get.delete<UsersHttpController>();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('HTTP-запрос · GetX')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Obx(
          () => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              SectionCard(
                title: 'Тестовые пользователи (JSONPlaceholder)',
                icon: Icons.cloud_download_outlined,
                badge: controller.users.isEmpty
                    ? null
                    : '${controller.users.length}',
                children: [
                  OutlinedButton.icon(
                    onPressed: controller.loading.value ? null : controller.load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Загрузить снова'),
                  ),
                  if (controller.loading.value) ...[
                    const SizedBox(height: 16),
                    const LinearProgressIndicator(),
                  ],
                  if (controller.error.value case final error?) ...[
                    const SizedBox(height: 16),
                    Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  if (!controller.loading.value &&
                      controller.error.value == null &&
                      controller.users.isEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Пользователей пока нет.',
                      style: TextStyle(color: StuTheme.muted),
                    ),
                  ],
                  if (controller.users.isNotEmpty) const SizedBox(height: 16),
                  for (final name in controller.users)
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
                          vertical: 4,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: StuTheme.avatarBg,
                          foregroundColor: StuTheme.seed,
                          child: Text(
                            name.trim().isEmpty
                                ? '?'
                                : name.trim().substring(0, 1).toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        title: Text(
                          name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: StuTheme.ink,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
