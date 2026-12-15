# 同梱 svg_cache（初回シード）

アプリ起動時、保存先（既定: `%APPDATA%\SmartReportBuilder\svg_cache`）に SVG が無い場合だけ、このフォルダの内容をコピーします。

## 優先関係

1. ユーザーが設定した同期キャッシュ先 / 既に存在する保存先キャッシュ（最優先）
2. 上記が空のときだけ、この同梱 assets をシード
3. SharePoint List からの「リスト更新」承認後の同期結果が最新の正

同梱は「初回の巨大差分を避けるための出発点」であり、マスターは常に組織の SharePoint List です。

## リリース前に最新 List を同梱する手順

```powershell
# 組織のサイト / List ID を指定して一時フォルダへ同期
powershell -NoProfile -ExecutionPolicy Bypass -File tools/sync_svg_list.ps1 `
  -OutDir "preview/assets/bundled_svg_cache" `
  -Site "https://contoso.sharepoint.com/sites/team" `
  -ListId "{xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx}" `
  -Prune

# その後 Flutter ビルド（assets として同梱される）
cd preview
flutter build windows
```

開発用には `tests/fixtures/optical/svg_cache` 相当の小さなセットを置いています。製品ビルドでは上記で本番 List に差し替えてください。
