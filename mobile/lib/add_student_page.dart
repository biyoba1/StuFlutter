import 'package:flutter/material.dart';

class AddStudentPage extends StatefulWidget {
  const AddStudentPage({super.key, required this.save});

  final Future<void> Function(Map<String, dynamic> row) save;

  @override
  State<AddStudentPage> createState() => _AddStudentPageState();
}

class _AddStudentPageState extends State<AddStudentPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final major = TextEditingController();
  final year = TextEditingController();
  bool saving = false;
  String? error;

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save({
        'name': name.text.trim(),
        'major': major.text.trim(),
        'gradYear': int.parse(year.text.trim()),
      });
      if (mounted) Navigator.of(context).pop();
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = failure.toString();
      });
    }
  }

  @override
  void dispose() {
    name.dispose();
    major.dispose();
    year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Новый студент')),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: name,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Имя'),
              validator: requiredText,
            ),
            TextFormField(
              controller: major,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'Специальность'),
              validator: requiredText,
            ),
            TextFormField(
              controller: year,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Год выпуска'),
              validator: (text) {
                final value = int.tryParse(text?.trim() ?? '');
                return value == null || value < 1900 || value > 2200
                    ? 'Введите целый год от 1900 до 2200'
                    : null;
              },
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: saving ? null : save,
              child: const Text('Добавить студента'),
            ),
            if (saving) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
  );

  String? requiredText(String? value) =>
      (value ?? '').trim().isEmpty ? 'Заполните поле' : null;
}
