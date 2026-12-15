# 同梱 svg_cache（初回シード）

アプリ起動時、保存先（既定: `%APPDATA%\SmartReportBuilder\svg_cache`）に SVG が無い場合だけ、このフォルダの内容をコピーします。

## 優先関係

1. ユーザーが設定した同期キャッシュ先 / 既に存在する保存先キャッシュ（最優先）
2. 上記が空のときだけ、この同梱 assets をシード
3. SharePoint List からの「リスト更新」承認後の同期結果が最新の正

同梱は「初回の巨大差分を避けるための出発点」です。マスターは設定画面で指定する SharePoint List です。  
**サイト URL / List ID をこのリポジトリやアプリ既定値に埋め込まないでください**（個人用 OneDrive サイトも含む）。

## 認証・差分判定

- 接続の既定: `Connect-PnPOnline -UseWebLogin`（サインイン窓。アプリ登録は不要）
- 代替: `Connect-PnPOnline -Interactive -LaunchBrowser -ClientId`（自社 Entra アプリ）
- 「変更」: List の `Modified` とローカル mtime の比較（ハッシュ比較なし）

## 同梱キャッシュの再生成（本番サイト確定後など）

サイト URL と List ID は**引数で渡すだけ**にし、スクリプトや README に書かない。

```powershell
# リポジトリルートで実行。個人サイトを既定値にしないこと。
powershell -NoProfile -ExecutionPolicy Bypass -File tools/bundle_svg_cache.ps1 `
  -Site "<組織の SharePoint サイト URL>" `
  -ListId "<List の GUID>" `
  -ClientId "<Entra アプリのクライアント ID>"

# 生成後は SVG 本体に個人名・個人パスが無いことを確認してからコミット
cd preview
flutter build windows
```

`tools/bundle_svg_cache.ps1` は `tools/sync_svg_list.ps1` を呼び、`preview/assets/bundled_svg_cache` 配下の SVG を差し替えます（ログや JSON などの副産物は同梱しません）。
