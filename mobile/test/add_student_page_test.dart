import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:students_lab/add_student_page.dart';

void main() {
  testWidgets('keeps form data after a failed save and returns after a retry', (
    tester,
  ) async {
    final writes = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => AddStudentPage(
                    save: (row) async {
                      writes.add(row);
                      if (writes.length == 1) throw StateError('Ошибка записи');
                    },
                  ),
                ),
              ),
              child: const Text('Список студентов'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Список студентов'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    final addButton = find.widgetWithText(FilledButton, 'Добавить студента');
    await tester.enterText(fields.at(0), '  Анна  ');
    await tester.enterText(fields.at(1), 'Информатика');
    await tester.enterText(fields.at(2), '2201');
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.text('Введите целый год от 1900 до 2200'), findsOneWidget);

    await tester.enterText(fields.at(2), '2026');
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ошибка записи'), findsOneWidget);
    final expectedRow = {
      'name': 'Анна',
      'major': 'Информатика',
      'gradYear': 2026,
    };
    expect(writes, [expectedRow]);
    expect(find.text('Информатика'), findsOneWidget);

    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(writes, [expectedRow, expectedRow]);
    expect(find.text('Список студентов'), findsOneWidget);
    expect(find.text('Новый студент'), findsNothing);
  });
}
