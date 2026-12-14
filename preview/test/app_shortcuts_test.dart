import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/app_shortcuts.dart';

void main() {
  testWidgets('Ctrl+S always invokes save', (tester) async {
    var saves = 0;
  var undos = 0;
  var redos = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AppShortcutScope(
          onSave: () => saves++,
          onUndo: () => undos++,
          onRedo: () => redos++,
          child: const Scaffold(body: SizedBox()),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();

    expect(saves, 1);
    expect(undos, 0);
    expect(redos, 0);
  });

  testWidgets('Ctrl+Z/Y invoke undo/redo when no text field is focused', (
    tester,
  ) async {
    var saves = 0;
    var undos = 0;
    var redos = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AppShortcutScope(
          onSave: () => saves++,
          onUndo: () => undos++,
          onRedo: () => redos++,
          child: const Scaffold(body: SizedBox()),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(undos, 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(redos, 1);
    expect(saves, 0);
  });

  testWidgets('Ctrl+Z/Y are ignored while a TextField is focused', (tester) async {
    var undos = 0;
    var redos = 0;
    final field = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: AppShortcutScope(
          onSave: () {},
          onUndo: () => undos++,
          onRedo: () => redos++,
          child: Scaffold(
            body: TextField(
              key: const Key('shortcut-field'),
              focusNode: field,
              controller: TextEditingController(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    field.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(undos, 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(redos, 0);
  });

  test('isTextEditingFocused is false without focus', () {
    expect(isTextEditingFocused(), isFalse);
  });
}