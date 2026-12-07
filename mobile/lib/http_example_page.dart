import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

class HttpExampleController extends GetxController {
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

class HttpExamplePage extends StatefulWidget {
  const HttpExamplePage({super.key});

  @override
  State<HttpExamplePage> createState() => _HttpExamplePageState();
}

class _HttpExamplePageState extends State<HttpExamplePage> {
  late final HttpExampleController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.put(HttpExampleController());
    unawaited(controller.load());
  }

  @override
  void dispose() {
    Get.delete<HttpExampleController>();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('HTTP-запрос · GetX')),
    body: Obx(
      () => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Тестовые пользователи из JSONPlaceholder'),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: controller.loading.value ? null : controller.load,
            child: const Text('Загрузить снова'),
          ),
          if (controller.loading.value) const LinearProgressIndicator(),
          if (controller.error.value case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!controller.loading.value &&
              controller.error.value == null &&
              controller.users.isEmpty)
            const Text('Пользователей пока нет.'),
          for (final name in controller.users) ListTile(title: Text(name)),
        ],
      ),
    ),
  );
}
