import 'dart:convert';

/// ReportSession の stdin/stdout 応答が、待ち受け中の要求と一致するか判定する。
class SessionReplyGate {
  int generation = 0;
  int _nextRequestId = 1;

  int allocateRequestId() => _nextRequestId++;

  void invalidateGeneration() {
    generation += 1;
  }

  bool shouldAcceptReply({
    required int? replyId,
    required int expectedRequestId,
    required int waiterGeneration,
  }) {
    if (replyId != expectedRequestId) {
      return false;
    }
    if (waiterGeneration != generation) {
      return false;
    }
    return true;
  }

  static int? replyIdFromLine(String line) {
    if (line.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) {
        return null;
      }
      final id = decoded['id'];
      if (id is int) {
        return id;
      }
      if (id is num) {
        return id.toInt();
      }
    } catch (_) {
      return null;
    }
    return null;
  }
}