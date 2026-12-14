import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

class ExportIssue {
  ExportIssue({
    required this.page,
    required this.elementId,
    required this.message,
    this.code,
  });

  final int page;
  final String elementId;
  final String message;
  final String? code;

  factory ExportIssue.fromJson(Map<String, dynamic> json) {
    final page = json['page'];
    return ExportIssue(
      page: page is int ? page : int.tryParse('$page') ?? 0,
      elementId: '${json['elementId'] ?? ''}',
      message: '${json['message'] ?? ''}',
      code: json['code'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'page': page,
        'elementId': elementId,
        'message': message,
        if (code != null) 'code': code,
      };
}

/// 書き出し前チェックの不足一覧。
class ExportIssueList extends StatelessWidget {
  const ExportIssueList({
    super.key,
    required this.issues,
    this.onSelect,
    this.shrinkWrap = true,
  });

  final List<ExportIssue> issues;
  final ValueChanged<ExportIssue>? onSelect;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListView.separated(
      shrinkWrap: shrinkWrap,
      itemCount: issues.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final issue = issues[index];
        return ListTile(
          title: Text(l10n.timelineIssueItem(issue.page, issue.elementId)),
          subtitle: Text(issue.message),
          trailing: onSelect == null ? null : const Icon(Icons.chevron_right),
          onTap: onSelect == null ? null : () => onSelect!(issue),
        );
      },
    );
  }
}