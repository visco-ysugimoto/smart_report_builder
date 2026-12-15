# 同梱 svg_cache（初回シード）

アプリ起動時、保存先（既定: `%APPDATA%\SmartReportBuilder\svg_cache`）に SVG が無い場合だけ、このフォルダの内容をコピーします。

## 優先関係

1. ユーザーが設定した同期キャッシュ先 / 既に存在する保存先キャッシュ（最優先）
2. 上記が空のときだけ、この同梱 assets をシード
3. SharePoint List からの「リスト更新」承認後の同期結果が最新の正

同梱は「初回の巨大差分を避けるための出発点」であり、マスターは常に**組織の** SharePoint List です。個人用 OneDrive（`*-my.sharepoint.com/personal/...`）は同梱元に使わないでください。

## 認証・差分判定（方針）

- 接続: `Connect-PnPOnline -Interactive`（MSAL キャッシュがあれば UI なしのことがある）。アプリ専用認証は使わない。
- 「変更」: List の `Modified` とローカル mtime の比較。ハッシュ比較はしない。

## リリース前に最新 List を同梱する手順

```powershell
# 組織のサイト / List ID を指定して一時フォルダへ同期（個人サイトは不可）
powershell -NoProfile -ExecutionPolicy Bypass -File tools/sync_svg_list.ps1 `
  -OutDir "preview/assets/bundled_svg_cache" `
  -Site "https://contoso.sharepoint.com/sites/team" `
  -ListId "{xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx}" `
  -Prune

# その後 Flutter ビルド（assets として同梱される）
cd preview
flutter build windows
```

現在リポジトリに置いているのは `tests/fixtures/optical/svg_cache` 相当の小さな開発用セットです。組織の本番 List URL が用意できたら上記で差し替えてください。
