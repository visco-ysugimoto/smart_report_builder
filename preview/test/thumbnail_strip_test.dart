import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/thumbnail_strip.dart';

class RecordingService extends Fake implements ReportService {
  final calls = <String>[];

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #loadThumbnails) {
      return Future<List<Map<String, dynamic>>?>.value(const []);
    }
    if (call.memberName == #moveSlide) {
      calls.add('move:${call.positionalArguments[0]}:${call.positionalArguments[1]}');
      return Future<void>.value();
    }
    if (call.memberName == #duplicateSlide) {
      calls.add('duplicate:${call.positionalArguments[0]}');
      return Future<void>.value();
    }
    if (call.memberName == #addSlideAfter) {
      calls.add(
        'add:${call.positionalArguments[0]}:${call.positionalArguments[1]}',
      );
      return Future<void>.value();
    }
    if (call.memberName == #removeSlide) {
      calls.add('remove:${call.positionalArguments[0]}');
      return Future<void>.value();
    }
    if (call.memberName == #activateSlide) {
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
      home: const Scaffold(body: SizedBox(width: 280, child: ThumbnailStrip())),
    ),
  );
}

String _projectJson() => '''
{
  "slides": [
    {"id": "slide-1", "name": "スライド1", "slide": {"title": "一枚目", "bindings": []}},
    {"id": "slide-2", "name": "区切り", "kind": "section", "slide": {"title": "区切り", "bindings": []}},
    {"id": "slide-3", "name": "スライド3", "kind": "manual", "slide": {"title": "手で足した", "bindings": []}}
  ]
}
''';

void main() {
  testWidgets('timeline shows manual and section badges', (tester) async {
    final state = AppState();
    state.updateDocuments(projectJson: _projectJson());
    state.selectSlide('slide-1');
    await tester.pumpWidget(_harness(state, RecordingService()));
    await tester.pump();

    expect(find.byKey(const Key('timeline-badge:slide-2')), findsOneWidget);
    expect(find.text('区切り'), findsWidgets);
    expect(find.byKey(const Key('timeline-badge:slide-3')), findsOneWidget);
    expect(find.text('手動'), findsOneWidget);
  });

  testWidgets('timeline menu duplicate and add empty call the service', (tester) async {
    final state = AppState();
    state.updateDocuments(projectJson: _projectJson());
    state.selectSlide('slide-1');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));
    await tester.pump();

    await tester.tap(find.byKey(const Key('timeline-menu:slide-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('timeline-duplicate:slide-1')));
    await tester.pumpAndSettle();
    expect(service.calls, contains('duplicate:slide-1'));

    await tester.tap(find.byKey(const Key('timeline-menu:slide-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('timeline-add-empty:slide-2')));
    await tester.pumpAndSettle();
    expect(service.calls, contains('add:slide-2:manual'));
  });

  testWidgets('timeline delete asks for confirmation', (tester) async {
    final state = AppState();
    state.updateDocuments(projectJson: _projectJson());
    state.selectSlide('slide-3');
    final service = RecordingService();
    await tester.pumpWidget(_harness(state, service));
    await tester.pump();

    await tester.tap(find.byKey(const Key('timeline-menu:slide-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('timeline-delete:slide-3')));
    await tester.pumpAndSettle();
    expect(service.calls, isEmpty);

    await tester.tap(find.byKey(const Key('timeline-delete-confirm')));
    await tester.pumpAndSettle();
    expect(service.calls, ['remove:slide-3']);
  });

  testWidgets('issue summary chip fits a narrow timeline header', (tester) async {
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if ('${details.exception}'.contains('overflowed')) {
        errors.add(details);
      }
      previous?.call(details);
    };
    addTearDown(() => FlutterError.onError = previous);

    final state = AppState();
    state.updateDocuments(projectJson: _projectJson());
    state.selectSlide('slide-1');
    state.setIssueSummary(
      byPage: const {'slide-1': 2, 'slide-3': 1},
      total: 46,
      issues: const [],
    );
    await tester.pumpWidget(
      AppScope(
        state: state,
        service: RecordingService(),
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SizedBox(width: 200, child: ThumbnailStrip()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('timeline-issue-summary')), findsOneWidget);
    expect(errors, isEmpty);
  });
}
