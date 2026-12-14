import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';

class RecordingService extends Fake implements ReportService {
  final edits = <Map<Symbol, dynamic>>[];
  final unlocks = <String>[];

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #editSlide) {
      edits.add(Map<Symbol, dynamic>.from(call.namedArguments));
      return Future<void>.value();
    }
    if (call.memberName == #unlockManual) {
      unlocks.add('${call.namedArguments[#slideId]}/${call.namedArguments[#target]}');
      return Future<void>.value();
    }
    return super.noSuchMethod(call);
  }
}

Widget _harness(AppState state, ReportService service) {
  return AppScope(
    state: state,
    service: service,
    child: MaterialApp(
      locale: const Locale('ja'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: SlideInspector()),
    ),
  );
}

String _twoSlideJson({
  required String aTitle,
  required String aFinding,
  required String bTitle,
  required String bFinding,
}) {
  return '{"slides":['
      '{"id":"A","slide":{"title":"$aTitle","bindings":[{"elementId":"text-caption","text":"$aFinding"}]}},'
      '{"id":"B","slide":{"title":"$bTitle","bindings":[{"elementId":"text-caption","text":"$bFinding"}]}}'
      ']}';
}

void main() {
  testWidgets('UX-01: switching slides keeps ID and text from the same edit', (
    tester,
  ) async {
    final state = AppState();
    state.updateDocuments(
      projectJson: _twoSlideJson(
        aTitle: 'A title',
        aFinding: 'A finding',
        bTitle: 'B title',
        bFinding: 'B finding',
      ),
    );
    state.selectSlide('A');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));

    await tester.enterText(
      find.byKey(const Key('inspector-title')),
      'edited A title',
    );
    await tester.enterText(
      find.byKey(const Key('inspector-finding')),
      'edited A finding',
    );

    state.selectSlide('B');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));

    expect(service.edits, hasLength(1));
    expect(service.edits.single[#slideId], 'A');
    expect(service.edits.single[#title], 'edited A title');
    expect(service.edits.single[#caption], 'edited A finding');
  });

  testWidgets('UX-01: flush before save sends draft for original slide only', (
    tester,
  ) async {
    final state = AppState();
    state.updateDocuments(
      projectJson: _twoSlideJson(
        aTitle: 'A title',
        aFinding: 'A finding',
        bTitle: 'B title',
        bFinding: 'B finding',
      ),
    );
    state.selectSlide('A');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));

    await tester.enterText(
      find.byKey(const Key('inspector-title')),
      'saved A',
    );
    state.selectSlide('B');
    await tester.pump();
    await state.flushSlideEdit();

    expect(service.edits, hasLength(1));
    expect(service.edits.single[#slideId], 'A');
    expect(service.edits.single[#title], 'saved A');
    expect(service.edits.single[#caption], 'A finding');
  });

  testWidgets('UX-01: navigating without edits does not call editSlide', (
    tester,
  ) async {
    final state = AppState();
    state.updateDocuments(
      projectJson: _twoSlideJson(
        aTitle: 'A title',
        aFinding: 'A finding',
        bTitle: 'B title',
        bFinding: 'B finding',
      ),
    );
    state.selectSlide('A');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));

    state.selectSlide('B');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    await state.flushSlideEdit();

    expect(service.edits, isEmpty);
  });

  testWidgets('a hand-written title shows the lock and can go back to auto', (
    tester,
  ) async {
    final state = AppState();
    state.updateDocuments(
      projectJson: '{"slides":['
          '{"id":"A","slide":{"title":"手書き","titleLocked":true,"bindings":['
          '{"elementId":"text-caption","text":"自動"}]}}]}',
    );
    state.selectSlide('A');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));

    expect(find.byKey(const Key('inspector-unlock-title')), findsOneWidget);
    expect(find.byKey(const Key('inspector-unlock-caption')), findsNothing);
    await tester.tap(find.byKey(const Key('inspector-unlock-title')));
    await tester.pump();
    expect(service.unlocks, ['A/title']);
  });

  testWidgets('UX-03: model title change updates field after undo-like sync', (
    tester,
  ) async {
    final state = AppState();
    state.updateDocuments(
      projectJson: _twoSlideJson(
        aTitle: 'A title',
        aFinding: 'A finding',
        bTitle: 'B title',
        bFinding: 'B finding',
      ),
    );
    state.selectSlide('A');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));
    await tester.pump();

    state.updateDocuments(
      projectJson: _twoSlideJson(
        aTitle: 'from model',
        aFinding: 'A finding',
        bTitle: 'B title',
        bFinding: 'B finding',
      ),
    );
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byKey(const Key('inspector-title'))).controller?.text,
      'from model',
    );
  });

  testWidgets('UX-03: composing range skips title sync from model', (
    tester,
  ) async {
    final state = AppState();
    state.updateDocuments(
      projectJson: _twoSlideJson(
        aTitle: 'A title',
        aFinding: 'A finding',
        bTitle: 'B title',
        bFinding: 'B finding',
      ),
    );
    state.selectSlide('A');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));

    final field = find.byKey(const Key('inspector-title'));
    await tester.showKeyboard(field);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'か',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      ),
    );
    await tester.pump();

    state.updateDocuments(
      projectJson: _twoSlideJson(
        aTitle: 'from model',
        aFinding: 'A finding',
        bTitle: 'B title',
        bFinding: 'B finding',
      ),
    );
    await tester.pump();

    expect(
      tester.widget<TextField>(field).controller?.text,
      'か',
    );
  });
}
