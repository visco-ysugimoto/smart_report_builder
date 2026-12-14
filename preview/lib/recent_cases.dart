import 'dart:convert';
import 'dart:io';

import 'package:smart_report_preview/app_settings.dart';

/// 最近開いた評価案件の 1 件。
class RecentCase {
  const RecentCase({
    required this.caseDirectory,
    required this.projectNo,
    required this.accountName,
    required this.projectName,
    required this.openedAt,
  });

  final String caseDirectory;
  final String projectNo;
  final String accountName;
  final String projectName;
  final DateTime openedAt;

  factory RecentCase.fromJson(Map<String, dynamic> json) {
    return RecentCase(
      caseDirectory: '${json['caseDirectory'] ?? ''}',
      projectNo: '${json['projectNo'] ?? ''}',
      accountName: '${json['accountName'] ?? ''}',
      projectName: '${json['projectName'] ?? ''}',
      openedAt: DateTime.tryParse('${json['openedAt'] ?? ''}') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'caseDirectory': caseDirectory,
    'projectNo': projectNo,
    'accountName': accountName,
    'projectName': projectName,
    'openedAt': openedAt.toIso8601String(),
  };
}

/// `recent_cases.json` への読み書き（最大 10 件）。
class RecentCases {
  RecentCases._();

  static const _maxEntries = 10;

  static File _file() => File(
    '${smartReportStorageRoot()}${Platform.pathSeparator}recent_cases.json',
  );

  static Future<List<RecentCase>> load() async {
    try {
      final file = _file();
      if (!await file.exists()) return [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return [];
      return [
        for (final raw in decoded)
          if (raw is Map<String, dynamic>) RecentCase.fromJson(raw),
      ];
    } on IOException {
      return [];
    } on FormatException {
      return [];
    }
  }

  static Future<void> record(RecentCase entry) async {
    var items = await load();
    items.removeWhere((c) => c.caseDirectory == entry.caseDirectory);
    items.insert(0, entry);
    if (items.length > _maxEntries) {
      items = items.sublist(0, _maxEntries);
    }
    final file = _file();
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('.recent-');
    try {
      final pending = File('${staging.path}${Platform.pathSeparator}recent_cases.json');
      await pending.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(items.map((e) => e.toJson()).toList())}\n',
        flush: true,
      );
      await pending.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  static Future<void> remove(String caseDirectory) async {
    final items = await load()
      ..removeWhere((c) => c.caseDirectory == caseDirectory);
    final file = _file();
    if (!await file.parent.exists()) return;
    final staging = await file.parent.createTemp('.recent-');
    try {
      final pending = File('${staging.path}${Platform.pathSeparator}recent_cases.json');
      await pending.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(items.map((e) => e.toJson()).toList())}\n',
        flush: true,
      );
      await pending.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}