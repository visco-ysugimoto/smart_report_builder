# 光学系レイアウト機能の組み込み手順(Cursor 用)

この文書は、そのまま Cursor に貼って作業を頼めるように書いています。
配置計算のコア(Python、試験済み)はこのパッケージにできています。Cursor の作業は **組み込み(コピー・コマンド登録・Flutter 画面)** だけです。
コアの計算(geometry / dimensions / labels / render_pptx)は VBA 版と一致を確かめてあるので、**中身は書き換えないでください**。
直したい点が出たら、試験(tests/test_optical_layout_golden.py)が通ることを確かめながら直します。

> 更新(v2): 横向きのテンプレート(JP横)では、右に正面図(右寄せ)・左に平面図と設定一覧を並べ、題名の下〜<注釈>の上の空きを使って縮尺を最大にします(「4. 横向きのテンプレートの並べ方」)。前の版は `optical_layout_pkg_v1.zip`。

---

## 0. 作業の前に(必ず)

いまのリポジトリには未コミットの変更があります(docs の pptx 2 つ、preview/lib の dart 9 つなど)。
先にいまの作業をコミットし、新しいブランチで作業してください。

```
git add -A
git commit -m "WIP: 光学系レイアウト組み込み前の作業"
git switch -c feature/optical-layout
```

---

## 1. ファイルのコピー

zip の中身を、リポジトリの同じ場所へコピーします(上書きするファイルはありません。すべて新しいファイル)。

| zip の中 | リポジトリ |
|---|---|
| `src/smart_report_builder/optical_layout/`(フォルダごと) | `src/smart_report_builder/optical_layout/` |
| `src/smart_report_builder/cli/fill_layout.py` | `src/smart_report_builder/cli/fill_layout.py` |
| `tests/test_optical_layout_*.py`(4 つ) | `tests/` |
| `tests/optical_layout_helpers.py` | `tests/` |
| `tests/fixtures/optical/`(フォルダごと) | `tests/fixtures/optical/` |

写さないもの: `pyproject.toml`(パッケージ単体の試験用)、`tools/`、`samples/`、`README.md`、この文書。
`src/smart_report_builder/__init__.py` は zip に入っていません(アプリのものをそのまま使う)。
依存の追加はありません(python-pptx・Pillow・openpyxl だけ)。

---

## 2. コマンドの登録(3 か所)

### 2-1. `src/smart_report_builder/cli/__init__.py`

```python
from . import (
    ...,
    fill_layout,      # 追加
)

_HANDLERS = {
    ...,
    "fill-equipment": fill_equipment.run,
    "layout-spec": fill_layout.run_spec,        # 追加: xlsm → 仕様の初期値
    "layout-preview": fill_layout.run_preview,  # 追加: 確定配置(JSON)とプレビュー PNG
    "fill-layout": fill_layout.run,             # 追加: スライドに描く
}
```

### 2-2. `src/smart_report_builder/edit_session.py`

```python
_DIRECT = {"new-project", "open-pptx", "export-pptx", "fill-cover", "fill-equipment",
           "layout-spec", "layout-preview", "fill-layout"}
```

### 2-3. `preview/lib/roi_persist.dart`

```dart
const _sessionDirectCommands = {
  'new-project', 'open-pptx', 'export-pptx', 'fill-cover', 'fill-equipment',
  'layout-spec', 'layout-preview', 'fill-layout',
};
```

### コマンドの使い方

```
layout-spec    --xlsm <機器リスト.xlsm> --svg-root <svg_cache> --out <optical_layout.json>
layout-preview --spec <optical_layout.json> --stage ST1 --png <out.png> --template <評価レポート.pptx> --svg-root <svg_cache>
               (--stage を省くと全ステージの確定配置 JSON)
fill-layout    <評価レポート.pptx> --spec <optical_layout.json> --svg-root <svg_cache>
               [--out <別名.pptx>] [--slide ST1=Slide_CAM_Layout1 ...]
```

- 成功: 終了コード 0、標準出力に JSON(layout-spec は --out があれば `saved …`)。
- 失敗: 終了コード 1、標準エラーに日本語のメッセージ(そのまま画面に出せる)。fill-equipment と同じ扱い。
- 単独でも動きます: `python -m smart_report_builder.optical_layout fill-layout …`

### svg_cache の場所

部品図フォルダ(例 `C:\Users\ysugimoto.VISCO\pnpwork\layout_tool\svg_cache`)は、アプリの設定に 1 つ持たせ
(`app_settings.dart` に `svgRoot` を足す。初回はフォルダ選択ダイアログ)、毎回 `--svg-root` で渡します。
環境変数 `OPTICAL_LAYOUT_SVG_ROOT` でも指定できます。中身は書き換えません(読むだけ)。

---

## 3. JSON の約束(optical_layout.json、schema_version 1)

保存場所: 評価レポートと同じフォルダ `<reportDirectory>/optical_layout.json`。
JSON Schema は `python -m smart_report_builder.optical_layout layout-schema` で出ます。
**null = 自動**(コアが決める)。画面で値を入れたら、その値が優先されます。単位は mm と度。

```jsonc
{
  "schema_version": 1,
  "work_width_mm": 60.0,          // ワークの幅
  "scale": null,                  // 1mm = scale pt。null = 範囲に合わせて自動(最大 1)
  "show_settings": true,          // スライドに設定一覧(型式・角度・WD・注意)を書く
  "svg_root": null,               // 通常は null(--svg-root で渡す)
  "stages": [{
    "name": "ST1",
    "pattern": "並列",            // 並列 / 対向(上下) / 対向(左右) / 直角 / V字(「対向」= 上下)
    "params": [],                 // 並列: [間隔mm](空 = 最大幅+20)、それ以外: [角度, 角度, …](空 = 既定)
    "views": ["front"],           // 既定は正面図(側面図)だけ。平面図も出すとき ["front","top"](同じスライドに。縦向きは上下、横向きは右に正面図・左に平面図)
    "work_width_mm": null,        // このステージだけのワーク幅
    "slide_name": null,           // 描く先のスライド名(p:cSld@name)。null = 自動
    "area_pt": null               // 描く範囲 [left, top, width, height] pt。null = 自動(縦向き: 題名・単位の下〜<注釈>の上 / 横向き: 題名の下〜<注釈>の上で本文などの文字を避ける)
  }],
  "cameras": [{
    "id": "Cam1-1", "stage": "ST1",
    "camera_model": "VTC-D050M0A-SE", "lens_model": "MGTL0345VM",
    "camera_fig": 1,
    "cable_model": null,          // null = カメラ型式から自動(-SE → VT Digital E SE)、"" = ケーブルなし
    "table_cable_model": "VTCC-3SSRN003H",   // 表の型式(記録用)
    "wd_mm": null,                // null = レンズ図の WD → wd_catalog_mm の順(図面優先)
    "wd_catalog_mm": 111.0,       // Master(レンズ) の WD(予備)
    "tilt_deg": null,             // null = パターンで決める
    "offset_x_mm": null,          // ピント面中心の左右位置。null = パターンで決める
    "flags": []                   // 読み込み時の注意(表記ゆれ・代用など)。表示用
  }],
  "lights": [{
    "id": "Cam1-1_L1", "stage": "ST1", "model": "IFVA-50WHV",
    "base": "Cam1-1",             // 基準のカメラ id か "ワーク"
    "fig": 1,
    "kind": "coaxial",            // coaxial(同軸) / backlight(面照明 = ワークの下から透過) / other
    "distance_mm": null,          // null = coaxial: (WD-照明の厚み)/2、backlight: 20、other: WD/2
    "angle_deg": null,            // null = coaxial・other 0°、backlight 180°
    "table_model": "IFVA-50WHV", "name": "疑似同軸落射照明(白)…", "flags": []
  }]
}
```

角度の決まり: カメラ = 光軸の向き。**0° = 真下、+ = 時計回り、+90° = 右から水平、-90° = 左から水平、180° = 下から上**。
照明 = 基準(カメラの光軸の逆向き、基準=ワークなら真上)からの時計回りの角度。照明は常にピント面中心を向く。
「角度」と「位置X」のどちらかを入れたカメラは、パターンの対象から外れます(入れた値をそのまま使う)。

---

## 4. Flutter の画面(「カメラレイアウト」画面)

開始画面の「機器リストを書き込む」(`_writeEquipment`)の後に、「カメラレイアウト」ボタンを足し、この画面を開きます。

### 開いたとき
1. `<reportDirectory>/optical_layout.json` があれば読む(前回の入力を残す)。
2. なければ `layout-spec --xlsm <見つけた xlsm> --svg-root <設定> --out <reportDirectory>/optical_layout.json` を呼んで作る。
3. `layout-preview --spec … --stage <選択中> --png <一時ファイル> --template <評価レポート.pptx>` でプレビューを出す。

### 画面の構成
- 左: **ステージの一覧**(ST1、ST2 …)。選ぶと右側がそのステージに切り替わる。
- 右上: ステージの設定
  - **配置パターン**(ドロップダウン): 並列 / 対向(上下) / 対向(左右) / 直角 / V字
  - **パラメータ**: 並列なら「間隔 mm」(空欄 = 自動)、それ以外は「角度」をカメラの数だけ(空欄 = 既定)
  - **表示**(チェックボックス): ☑ 正面図(側面図、既定でオン) / ☐ 平面図(上から)
  - ワーク幅 mm(空欄 = 全体の値 60)
- 右中: **カメラの表**(1 行 = 1 台): ID・カメラ型式・レンズ型式(表示のみ、候補は `layout-models`)・
  **角度°**・**WD mm**(空欄 = 図面の WD を薄く表示)・**位置X mm**・注意(flags)
- 右下: **照明の表**(1 行 = 1 台): ID・型式・基準(カメラ ID / ワーク)・種類(同軸/面照明/その他)・**距離 mm**・**角度°**
- 下: **プレビュー**(PNG)と、確定配置 JSON の `notes`(干渉の注意など)の一覧
- ボタン: 「既定に戻す」(そのステージの入力欄を null に戻す)、「スライドに書き込む」

### 入力のきまり
- 空欄は JSON の null(自動)。数値は半角に直して保存。
- 値を変えたら 0.4 秒ほど待ってから(デバウンス)optical_layout.json を保存し、`layout-preview` を呼び直す。
- プレビューの JSON(`cameras[].tilt_deg / wd_mm / wd_source`、`lights[].distance_mm / angle_deg`)を、
  空欄のセルの薄い文字(自動で決まった値)として表示する。
- `notes` に「干渉の可能性」があれば、黄色の注意として出す(配置は止めない)。

### 横向きのテンプレートの並べ方(JP横)
並べ方はコア(`scene.build_scene`、`render_pptx.layout_region`)が決めます。画面側で位置を計算する必要はありません。
- 縦向き = "stack": 正面図 → 平面図 → 設定一覧(上から)。
- 横向き = "columns": 右の列に正面図(右寄せ)、左の列に平面図(上)と設定一覧(下)。題名の下〜<注釈>の上を使い、
  本文・「単位」・「側面図」などテンプレートの文字は避ける。左右の境目は縮尺が最大になる位置。
- ラベル・寸法の文字も含めて範囲に収まるように縮尺を決める。
- プレビューの JSON の `arrangement` / `regions_pt` で確認できる(画面に出す必要はない)。
- テンプレートの「側面図」の文字は動かしません(左の列の上に残る)。気になる場合はテンプレート側で消すか、PowerPoint で動かしてください。

### 書き込み
「スライドに書き込む」で `fill-layout <評価レポート.pptx> --spec <optical_layout.json> --svg-root <設定>` を呼ぶ。
- 1 ステージ = 1 枚。描く先は「Slide_CAM_Layout…」のスライド(なければ題名「カメラレイアウト」のスライド)を順に使い、
  足りなければ最後のレイアウトのスライドを複製して足す(題名の「(ステージN)」も合わせる)。
- 2 回目以降は、前に描いた `OL_` の図形だけを消して描き直す(手で直した PowerPoint の図形は、OL_ で始まらない名前なら残る)。
- 出力の JSON `filled[]` のスライド番号・縮尺・notes を画面に出す。

---

## 5. 作業の順番(アプリの流れ)

1. 評価レポートを作る(既存)
2. 表紙・結果(fill-cover、既存)
3. 機器リスト(fill-equipment、既存)
4. **カメラレイアウト画面**: layout-spec(初回だけ)→ 入力とプレビュー(layout-preview)→ fill-layout
5. PowerPoint で微調整(グループ `OL_layout_<ステージ>` の中の図・ラベルを少し動かす程度)

---

## 6. 試験と受け入れ基準

```
python -m pytest tests -q
```

- 既存の試験がすべて通ること。
- 追加の試験 `tests/test_optical_layout_*.py`(61 件)がすべて通ること。
  - golden: VBA 版の 8 件の試験結果と、全部品の位置・回転が 0.001mm / 0.001° 以内、寸法の文字と線の長さが一致
  - model: JSON の往復、検査のエラーメッセージ
  - spec_reader: 機器リスト(docs/機器リスト.xlsm があれば実物も)
  - render: スライドへの書き込み(SVG と PNG の両方、ラベルは 1 行で重ならない、再実行で増えない、スライドの複製)、
    docs の評価レポート 2 つ(JP縦・JP横)にも描けること、コマンドの終了コード、
    横向きの並べ方(右に正面図・右寄せ、左に平面図と設定一覧、テンプレートの文字を避ける、ラベルが範囲内で重ならない、
    JP横 の縮尺が前の版より大きい)、縦向きでラベルが範囲内

画面の受け入れ基準:
- 機器リストのある評価フォルダで画面を開くと、ステージとカメラ・照明が一覧に出て、プレビューが表示される。
- パターンを「対向(左右)」にすると、角度が -90° / +90°(1 台目が左)になり、プレビューが変わる。
- 平面図にチェックを入れると、同じスライドに平面図が出る(既定は正面図だけ)。
  縦向きのテンプレートでは正面図の下、横向きのテンプレート(JP横)では左の列(正面図は右の列に右寄せ)。
- 横向きのテンプレートで正面図だけのとき、正面図は右寄せで、本文(カメラ:/レンズ:…)の右側の空きも使って大きく描かれる。
- WD を空欄にすると図面の WD(例 152.6)が使われ、入力すればその値になる。
- 「スライドに書き込む」を 2 回押しても、スライドの枚数と図形の数が増えない。
- 書き込んだ評価レポートを PowerPoint で開くと、図が SVG で表示され、ラベルが 1 行で重ならない。

---

## 7. Cursor への依頼文(このまま貼る)

```
docs/optical_layout/CURSOR_IMPLEMENTATION_GUIDE.md の手順で、光学系レイアウト機能を組み込んでください。
- まず手順 0 のとおり、いまの作業をコミットして feature/optical-layout ブランチを作る。
- src/smart_report_builder/optical_layout/ の中身(計算・描画)は書き換えない。必要な変更があれば先に相談する。
- 手順 2 の 3 か所にコマンドを登録し、手順 4 の「カメラレイアウト」画面を Flutter に作る。
- 文言は l10n に足す(日本語)。svg_cache のフォルダは設定に持たせる。
- 最後に python -m pytest tests -q と flutter test を実行し、AGENTS.md の報告フォーマットで報告する。
```

(この文書をリポジトリに置くなら `docs/optical_layout/` に入れてください。)
