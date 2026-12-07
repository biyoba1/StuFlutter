import 'package:flutter/material.dart';

import '../../widgets/section_card.dart';

class StudentFormPage extends StatefulWidget {
  const StudentFormPage({super.key, required this.onSave});

  final Future<void> Function(Map<String, dynamic> row) onSave;

  @override
  State<StudentFormPage> createState() => _StudentFormPageState();
}

class _StudentFormPageState extends State<StudentFormPage> {
  final formKey = GlobalKey<FormState>();
  final nameController = TextEditingController();
  final majorController = TextEditingController();
  final yearController = TextEditingController();
  bool saving = false;
  String? error;

  Future<void> submit() async {
    if (saving || !formKey.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onSave({
        'name': nameController.text.trim(),
        'major': majorController.text.trim(),
        'gradYear': int.parse(yearController.text.trim()),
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
    nameController.dispose();
    majorController.dispose();
    yearController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Новый студент')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Form(
            key: formKey,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SectionCard(
                  title: 'Карточка студента',
                  icon: Icons.person_add_alt_1_rounded,
                  children: [
                    TextFormField(
                      controller: nameController,
                      maxLength: 100,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Имя',
                        hintText: 'Алексей Смирнов',
                      ),
                      validator: requiredText,
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: majorController,
                      maxLength: 120,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Специальность',
                        hintText: 'Программная инженерия',
                      ),
                      validator: requiredText,
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: yearController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Год выпуска',
                        hintText: '2027',
                      ),
                      validator: (text) {
                        final value = int.tryParse(text?.trim() ?? '');
                        return value == null || value < 1900 || value > 2200
                            ? 'Введите целый год от 1900 до 2200'
                            : null;
                      },
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: saving ? null : submit,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Добавить студента'),
                    ),
                    if (saving) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  String? requiredText(String? value) =>
      (value ?? '').trim().isEmpty ? 'Заполните поле' : null;
}
