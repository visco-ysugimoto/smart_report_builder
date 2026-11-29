import 'package:smart_report_preview/l10n/app_localizations.dart';

/// 差し込み記号は翻訳せず、説明文だけ言語を切り替える。
String findingTokenLine(AppLocalizations l10n) {
  return l10n.findingTokens('{comment}', '{index}', '{n}', '{page}');
}

String findingTokenHelpText(AppLocalizations l10n) {
  return l10n.findingTokenHelp(
    '{comment}',
    '{comment2}',
    '{file}',
    '{group}',
    '{index}',
    '{index1}',
    '{n}',
    '{page}',
    '{slide}',
    '{task}',
    '{txt}',
  );
}

String slideTitleHintText(AppLocalizations l10n) {
  return l10n.slideTitleHint('{comment}', '{group}', '{task}');
}

String captionHintText(AppLocalizations l10n) {
  return l10n.captionHint('{comment}', '{index}', '{n}', '{page}');
}

String headingHintText(AppLocalizations l10n) {
  return l10n.headingHint('{comment}', '{index}');
}

/// 保存している分類名やソース名のうち、アプリが付けた定型だけを表示言語にする。
String localizeUiLabel(String label, AppLocalizations l10n) {
  switch (label) {
    case 'その他':
      return l10n.catchAll;
    case '登録した画像':
      return l10n.registeredImages;
    case 'スライド1':
      return l10n.slideOne;
  }
  const mark = ' / その他';
  if (label.endsWith(mark)) {
    return '${label.substring(0, label.length - 'その他'.length)}${l10n.catchAll}';
  }
  final files = RegExp(r'^ファイル (\d+) 件$').firstMatch(label);
  if (files != null) {
    return l10n.fileBatchLabel(int.parse(files.group(1)!));
  }
  return label;
}
