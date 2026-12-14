import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppSaveIntent extends Intent {
  const AppSaveIntent();
}

class AppUndoIntent extends Intent {
  const AppUndoIntent();
}

class AppRedoIntent extends Intent {
  const AppRedoIntent();
}

class CanvasDeselectIntent extends Intent {
  const CanvasDeselectIntent();
}

class CanvasDeleteIntent extends Intent {
  const CanvasDeleteIntent();
}

class CanvasZoomInIntent extends Intent {
  const CanvasZoomInIntent();
}

class CanvasZoomOutIntent extends Intent {
  const CanvasZoomOutIntent();
}

class CanvasZoomFitIntent extends Intent {
  const CanvasZoomFitIntent();
}

class ExpandPrevSlideIntent extends Intent {
  const ExpandPrevSlideIntent();
}

class ExpandNextSlideIntent extends Intent {
  const ExpandNextSlideIntent();
}

/// キャンバス／展開画面用のショートカット（フォーカスは各 Widget 側で判定）。
Map<ShortcutActivator, Intent> canvasShortcutMap() {
  return const {
    SingleActivator(LogicalKeyboardKey.escape): CanvasDeselectIntent(),
    SingleActivator(LogicalKeyboardKey.delete): CanvasDeleteIntent(),
    SingleActivator(LogicalKeyboardKey.backspace): CanvasDeleteIntent(),
    SingleActivator(LogicalKeyboardKey.equal, control: true):
        CanvasZoomInIntent(),
    SingleActivator(LogicalKeyboardKey.numpadAdd, control: true):
        CanvasZoomInIntent(),
    SingleActivator(LogicalKeyboardKey.minus, control: true):
        CanvasZoomOutIntent(),
    SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true):
        CanvasZoomOutIntent(),
    SingleActivator(LogicalKeyboardKey.digit0, control: true):
        CanvasZoomFitIntent(),
    SingleActivator(LogicalKeyboardKey.numpad0, control: true):
        CanvasZoomFitIntent(),
  };
}

/// テキスト入力欄にフォーカスがあるときは、アプリ全体の Undo/Redo を奪わない。
bool isTextEditingFocused() {
  final focus = FocusManager.instance.primaryFocus;
  if (focus == null || !focus.hasFocus) return false;
  final context = focus.context;
  if (context == null) return false;
  if (context.widget is EditableText) return true;
  return context.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// グローバル保存・Undo/Redo。入力欄のフォーカス中は Undo/Redo をスキップする。
class AppShortcutScope extends StatelessWidget {
  const AppShortcutScope({
    super.key,
    required this.onSave,
    required this.onUndo,
    required this.onRedo,
    required this.child,
  });

  final VoidCallback onSave;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.keyS, control: true): AppSaveIntent(),
        SingleActivator(LogicalKeyboardKey.keyZ, control: true): AppUndoIntent(),
        SingleActivator(LogicalKeyboardKey.keyY, control: true): AppRedoIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          AppSaveIntent: CallbackAction<AppSaveIntent>(onInvoke: (_) {
            onSave();
            return null;
          }),
          AppUndoIntent: CallbackAction<AppUndoIntent>(onInvoke: (_) {
            if (!isTextEditingFocused()) onUndo();
            return null;
          }),
          AppRedoIntent: CallbackAction<AppRedoIntent>(onInvoke: (_) {
            if (!isTextEditingFocused()) onRedo();
            return null;
          }),
        },
        child: Focus(autofocus: true, child: child),
      ),
    );
  }
}