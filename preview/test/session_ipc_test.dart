import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/session_ipc.dart';

void main() {
  group('SessionReplyGate', () {
    test('rejects mismatched reply id', () {
      final gate = SessionReplyGate();
      final idA = gate.allocateRequestId();
      gate.invalidateGeneration();
      final idB = gate.allocateRequestId();
      final genB = gate.generation;

      expect(
        gate.shouldAcceptReply(
          replyId: idA,
          expectedRequestId: idB,
          waiterGeneration: genB,
        ),
        isFalse,
      );
      expect(
        gate.shouldAcceptReply(
          replyId: idB,
          expectedRequestId: idB,
          waiterGeneration: genB,
        ),
        isTrue,
      );
    });

    test('rejects stale generation after timeout invalidation', () {
      final gate = SessionReplyGate();
      final id = gate.allocateRequestId();
      final staleGeneration = gate.generation;
      gate.invalidateGeneration();

      expect(
        gate.shouldAcceptReply(
          replyId: id,
          expectedRequestId: id,
          waiterGeneration: staleGeneration,
        ),
        isFalse,
      );
    });
  });

  group('late reply simulation', () {
    test('request A timeout then late A must not complete request B', () async {
      final gate = SessionReplyGate();

      final idA = gate.allocateRequestId();
      final genA = gate.generation;
      final waiterA = Completer<String>();

      gate.invalidateGeneration();

      final idB = gate.allocateRequestId();
      final genB = gate.generation;
      final waiterB = Completer<String>();

      expect(idA, isNot(idB));
      expect(genB, greaterThan(genA));

      void deliver(String line, int expectedId, int expectedGen, Completer<String> target) {
        final replyId = SessionReplyGate.replyIdFromLine(line);
        if (!gate.shouldAcceptReply(
          replyId: replyId,
          expectedRequestId: expectedId,
          waiterGeneration: expectedGen,
        )) {
          return;
        }
        if (!target.isCompleted) {
          target.complete(line);
        }
      }

      final lateA = jsonEncode({'id': idA, 'code': 0, 'stdout': 'late-A'});
      deliver(lateA, idB, genB, waiterB);
      expect(waiterB.isCompleted, isFalse);

      final replyB = jsonEncode({'id': idB, 'code': 0, 'stdout': 'ok-B'});
      deliver(replyB, idB, genB, waiterB);
      expect(waiterB.isCompleted, isTrue);
      expect(await waiterB.future, replyB);
      expect(waiterA.isCompleted, isFalse);
    });
  });
}