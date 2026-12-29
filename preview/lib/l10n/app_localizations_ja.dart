// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get language => '言語';

  @override
  String get languageJapanese => '日本語';

  @override
  String get languageEnglish => 'English';

  @override
  String get appearanceTitle => '画面の明るさ';

  @override
  String get appearanceHint => '操作画面だけを切り替えます。スライドと出力は白のままです。';

  @override
  String get appearanceSystem => 'システムに合わせる';

  @override
  String get appearanceLight => 'ライト';

  @override
  String get appearanceDark => 'ダーク';

  @override
  String get cancel => 'キャンセル';

  @override
  String get close => '閉じる';

  @override
  String get ok => 'OK';

  @override
  String get save => '保存';

  @override
  String get add => '追加';

  @override
  String get undoTooltip => '元に戻す (Ctrl+Z。入力欄の中では文字を戻します)';

  @override
  String get redoTooltip => 'やり直す (Ctrl+Y)';

  @override
  String get stepStart => '案件';

  @override
  String get stepDocuments => '表紙・機器';

  @override
  String get stepCamera => 'カメラ';

  @override
  String get stepMaster => '結果レイアウト';

  @override
  String get stepExpand => '展開';

  @override
  String get stepNext => '次へ';

  @override
  String get stepSkip => 'スキップ';

  @override
  String get stepSkipHint => 'この手順の書き込みは行わず、次の手順を開きます。案件データや出力は変更しません。';

  @override
  String get startHeadline => 'レポートを素早く作る';

  @override
  String get startSubtitle => '1 枚目を型として完成させれば、画像一覧から後続のスライドを自動で展開します。';

  @override
  String get workflowGuideTitle => 'この画面でやること';

  @override
  String get workflowGuideCollapse => 'ガイドを閉じる';

  @override
  String get workflowGuideExpand => 'ガイドを開く';

  @override
  String get workflowGuideChecklist => '手順';

  @override
  String get workflowGuideFlow => '全体の流れ';

  @override
  String get workflowStartSummary => '評価案件のフォルダを用意し、レポート用紙と1枚目のレイアウト型を決めます。';

  @override
  String get workflowStartTips =>
      '依頼文をクリップボードから読み取る\n用紙（縦/横）と1枚目の型を選ぶ\n評価フォルダを作成して次へ進む';

  @override
  String get workflowDocumentsSummary => '表紙の内容を確認し、機器リストと合わせてレポートへ書き込みます。';

  @override
  String get workflowDocumentsTips =>
      '表紙の項目を確認・修正する\n必要なら機器リストを開いて整える\n書き込んでカメラ設定へ進む';

  @override
  String get workflowCameraSummary => 'カメラと照明の配置を確認し、レポートのスライドへ反映します。';

  @override
  String get workflowCameraTips =>
      'ステージごとに配置を確認する\nプレビューで位置や角度を調整する\nスライドへ書き込んだら次へ進む';

  @override
  String get workflowMasterSummary => '1枚目を型として仕上げます。画像の割当や見出し・見解を整えてから展開します。';

  @override
  String get workflowMasterTips =>
      '左の一覧へ画像ソースを取り込む\n枠へ画像をドラッグして割り当てる\nタイトル・見解・見出しを整える\n型ができたらスライドを展開する';

  @override
  String get workflowExpandSummary => '展開したスライドを確認し、必要なら個別に直してPPTXを書き出します。';

  @override
  String get workflowExpandTips =>
      'タイムラインでページを選んで確認する\n画像や見解を必要に応じて調整する\n問題なければPPTXとして保存する';

  @override
  String get existingProjectTitle => 'このフォルダにはプロジェクトがあります';

  @override
  String get existingProjectBody =>
      '既存のプロジェクトを開くか、project.json と report.pptx を置き換えて新しく作ります。';

  @override
  String get openExisting => '既存を開く';

  @override
  String get recreateProject => '新しく作り直す';

  @override
  String get newProject => '新規プロジェクト';

  @override
  String get paper => '用紙';

  @override
  String get paperBlank => '16:9 (ブランク)';

  @override
  String get paperLandscape => '評価レポート 横';

  @override
  String get paperPortrait => '評価レポート 縦';

  @override
  String get firstSlideTemplate => '1 枚目の型';

  @override
  String get presetSingle => '1 枚';

  @override
  String get presetHorizontal2 => '横 2 枚';

  @override
  String get presetHorizontal3 => '横 3 枚';

  @override
  String get presetHorizontal4 => '横 4 枚';

  @override
  String get presetVertical2 => '縦 2 枚';

  @override
  String get presetVertical3 => '縦 3 枚';

  @override
  String get presetGrid => '2×2 グリッド';

  @override
  String get presetZoom => '画像 + 拡大';

  @override
  String get createHint => '保存先フォルダを選び、プロジェクトを作成します';

  @override
  String get createButton => 'フォルダを選んで作成';

  @override
  String get openProjectTitle => '既存を開く';

  @override
  String get openProjectBody =>
      'project.json を選ぶと、同じフォルダの layout.json と report.pptx を使って続きから始められます。';

  @override
  String get openProjectButton => 'プロジェクトを開く';

  @override
  String get addText => 'テキストを追加';

  @override
  String get expandWithTemplate => 'この型でスライドを展開';

  @override
  String get exportTitle => 'PPTX を書き出す';

  @override
  String get exportPath => '保存先パス';

  @override
  String get exportAction => '書き出す';

  @override
  String get editFirstSlide => '1枚目を編集';

  @override
  String slideCountLabel(int count) {
    return '$count 枚のスライド';
  }

  @override
  String get reexpand => '再展開';

  @override
  String get saveAsPptx => 'PPTX として保存';

  @override
  String get findingTemplates => '展開時のテンプレート';

  @override
  String findingTokens(Object comment, Object index, Object n, Object page) {
    return '差し込み $page $index $n $comment';
  }

  @override
  String findingTokenHelp(
    Object comment,
    Object comment2,
    Object file,
    Object group,
    Object index,
    Object index1,
    Object n,
    Object page,
    Object slide,
    Object task,
    Object txt,
  ) {
    return '$page ページ番号（$slide も同じ）\n$index 分類の中の番号\n$n 一覧の通し番号\n$group $task $txt $comment $file\n枠ごとなら $index1 $comment2';
  }

  @override
  String get slideTitle => 'スライドタイトル';

  @override
  String slideTitleHint(Object comment, Object group, Object task) {
    return '例: g$group/$task - $comment';
  }

  @override
  String get captionLabel => '説明文 / 見解';

  @override
  String get useCaption => '使う';

  @override
  String captionHint(Object comment, Object index, Object n, Object page) {
    return '例: $pageページ $comment の$index枚目（通し$n）';
  }

  @override
  String get captionPlace => '説明文の位置';

  @override
  String get belowImage => '画像の下';

  @override
  String get aboveImage => '画像の上';

  @override
  String get belowCenter => '画像の下中央';

  @override
  String get captionSize => '説明文のサイズ';

  @override
  String get autosaveHint => '欄の外か 1 秒後に自動で保存されます';

  @override
  String get emptySlide => 'プロジェクトを開くと、ここにスライドが出ます';

  @override
  String get selectZoomSource => '拡大元を選択';

  @override
  String get captionPlaceholder => '（説明文を入力するとここに表示されます）';

  @override
  String get dragResize => 'ドラッグで移動、角で拡大・縮小';

  @override
  String get moveEditPanel => 'パネルをドラッグして移動';

  @override
  String get kind => '種類';

  @override
  String get image => '画像';

  @override
  String get zoomImage => '拡大画像';

  @override
  String get splitFrameLeftRight => '左右に分割';

  @override
  String get splitFrameTopBottom => '上下に分割';

  @override
  String get mergeFrames => '結合';

  @override
  String get mergeFramesHint => 'Ctrl+クリックで複数選択し、隣接する枠を結合できます';

  @override
  String framesSelectedCount(int count) {
    return '$count 枠を選択中';
  }

  @override
  String get splittingFrame => '画像枠を分割しています';

  @override
  String get mergingFrames => '画像枠を結合しています';

  @override
  String get cannotSplitFrame => '画像枠の分割に失敗しました';

  @override
  String get cannotMergeFrames => '画像枠の結合に失敗しました';

  @override
  String get heading => '見出し';

  @override
  String headingHint(Object comment, Object index) {
    return '例: $comment $index';
  }

  @override
  String get headingSize => '見出しのサイズ';

  @override
  String get zoomSource => '拡大元';

  @override
  String get noNormalFrame => '通常の画像枠がありません';

  @override
  String get zoomFrameHint => '拡大する枠';

  @override
  String get roiHint => '赤枠の内側で移動、辺や角で大きさを変えられます';

  @override
  String assignment(String name) {
    return '割当: $name';
  }

  @override
  String get fitFrame => '合わせる';

  @override
  String get shrink => '縮小';

  @override
  String get enlarge => '拡大';

  @override
  String get textLabel => 'テキスト';

  @override
  String get textSize => '文字サイズ';

  @override
  String get frameWidth => '枠の幅';

  @override
  String get boxBorderColor => '枠線の色';

  @override
  String get textColor => '文字の色';

  @override
  String get zoomFrameColor => '拡大枠の色';

  @override
  String get borderNone => 'なし';

  @override
  String get loadingLibraryImages => '画像一覧を読み込んでいます';

  @override
  String get openingResultEditor => '結果レイアウトを開いています';

  @override
  String get workingPleaseWait => '処理中です…';

  @override
  String get borderBlack => '黒';

  @override
  String get borderGray => '灰';

  @override
  String get borderRed => '赤';

  @override
  String get borderBlue => '青';

  @override
  String get borderGreen => '緑';

  @override
  String get borderOrange => '橙';

  @override
  String get borderPurple => '紫';

  @override
  String get deleteThisText => 'このテキストを削除';

  @override
  String get textDragHint => '枠の中をドラッグすると移動、辺や角で幅と高さを変えられます';

  @override
  String issueCount(int count) {
    return '$count 件の不足';
  }

  @override
  String get selectSlideHint => 'スライドを選ぶと、ここで編集できます';

  @override
  String get slideOnlyEdit => 'このスライドだけの編集';

  @override
  String get pageTitle => 'ページタイトル';

  @override
  String get findingBody => '見解・説明';

  @override
  String get deleteSelectedText => '選択中のテキストを削除';

  @override
  String get inspectorHelp =>
      'タイトルと説明文はこのスライドだけに反映されます。画像の見出しは枠を選んで編集し、追加したテキストは枠の辺で幅を変えられます。';

  @override
  String get thisSlideLayout => 'このスライドの並び';

  @override
  String get frameLayout => '枠の並び';

  @override
  String get imageSources => '画像ソース';

  @override
  String imageCount(int count) {
    return '$count 枚';
  }

  @override
  String get filterByName => '名前で絞り込み';

  @override
  String get clearTray => 'トレイを空にする';

  @override
  String get addGroup => '分類を追加';

  @override
  String get classifyByName => 'ファイル名で分類に振り分ける';

  @override
  String get classifyPickedFiles => 'ファイルを選んで振り分け';

  @override
  String get classifyClipboard => 'クリップボードを振り分け';

  @override
  String get classifyWithAi => 'この一覧を AI で振り分け';

  @override
  String get classifyWithCloud => 'クラウドAIへ渡す文を作る';

  @override
  String get removeSource => 'このソースを外す';

  @override
  String movedToCatchAll(String label, int count, String dest) {
    return '「$label」の画像 $count 枚を「$dest」へ移しました';
  }

  @override
  String get importFromVtv => 'VTV から画像を取り込む';

  @override
  String get vtvHint => 'C:\\viscotech\\task のグループとタスクを指定します';

  @override
  String get groupLabel => 'グループ';

  @override
  String get taskLabel => 'タスク';

  @override
  String get importAction => '取り込む';

  @override
  String get noImagesToClassify => '分類する画像がありません';

  @override
  String get classifyingByPrefix => '先頭の記号で分類しています。';

  @override
  String get classifyingByName => 'ファイル名を分類しています。';

  @override
  String get classifyingByInstruction => '指示に沿ってファイル名を分類しています。';

  @override
  String classifyingMissingName(int completed, int total) {
    return '分類名がファイル名に無い画像を見ています（$completed / $total）';
  }

  @override
  String classifyingProgress(int completed, int total) {
    return '指示に沿って分類しています（$completed / $total）';
  }

  @override
  String get classificationUnchanged => '分類の変更はありません';

  @override
  String classificationUpdated(int count) {
    return '$count 枚の分類を更新しました';
  }

  @override
  String get classificationFailed => 'ファイル名の分類に失敗しました';

  @override
  String get noImagesToAdd => '追加できる画像がありません';

  @override
  String addedToGroups(int count) {
    return '$count 枚を分類に追加しました';
  }

  @override
  String unclassifiedImages(int count) {
    return '分類できない画像が $count 枚あります';
  }

  @override
  String get unclassifiedHelp => 'ファイル名に分類名が含まれていません。追加先を選ぶか、これらの画像は追加しません。';

  @override
  String get doNotAdd => '追加しない';

  @override
  String get addToThisGroup => 'この分類に追加';

  @override
  String addedImages(int count) {
    return '$count 枚を追加しました';
  }

  @override
  String get folder => 'フォルダ';

  @override
  String get file => 'ファイル';

  @override
  String get useAll => 'すべて使う';

  @override
  String get clearAll => 'すべて外す';

  @override
  String get sameIndex => '各コメントの同じ番目';

  @override
  String nthImage(int number) {
    return '$number枚目';
  }

  @override
  String get useOnly => 'だけ使う';

  @override
  String get useOnlyTooltip => 'この番目だけを使い、ほかは外します';

  @override
  String get alsoUse => 'この番目も使う対象に加えます';

  @override
  String get classifyInstruction => '分類の指示';

  @override
  String get howToSplit => 'どう分けるか';

  @override
  String get splitHint => '例: 先頭の記号（B や S）ごとに分ける';

  @override
  String get splitWithInstruction => 'この指示で振り分け';

  @override
  String get cloudClassify => 'クラウドAIで振り分け';

  @override
  String get cloudClassifyHelp =>
      'コピーした文をチャットAIに貼ってください。画像は渡しません。返ってきた番号と分類名を下へ貼ると、この一覧へ反映します。';

  @override
  String cloudPromptCount(int count) {
    return '$count 件のファイル名が入ります。分類名は番号で返してもらいます。';
  }

  @override
  String get classifyChipPrefix => '先頭の記号';

  @override
  String get classifyChipPrefixInstruction =>
      '先頭の _ より前だけを分類名にする。_ が無ければ、拡張子を除いた名前にする。';

  @override
  String get classifyChipWord => '共通する語';

  @override
  String get classifyChipWordInstruction =>
      '多くのファイル名に共通する短い語を分類名にする。連番や拡張子は分類名にしない。';

  @override
  String get classifyChipExisting => '今ある分類';

  @override
  String get classifyChipExistingInstruction =>
      '既存の分類名だけを使う。どれにも合わなければ その他。新しい分類名は作らない。';

  @override
  String get classifyChipComment => 'コメント';

  @override
  String get classifyChipCommentInstruction =>
      '付いているコメントのまとまりで分ける。同じコメントは同じ分類名にする。分類名はコメントの中の短い語にし、コメント全文は使わない。コメントが無いファイルは その他。';

  @override
  String get widenTray => '一覧を広げる';

  @override
  String get restoreTrayWidth => '一覧の幅を戻す';

  @override
  String get trayFullscreen => '一覧を全画面にする';

  @override
  String get trayExitFullscreen => '全画面を閉じる';

  @override
  String get copied => 'コピーしました';

  @override
  String get copyPrompt => '文をコピー';

  @override
  String get aiReply => 'AIの返答';

  @override
  String get applyResult => 'この結果を反映';

  @override
  String get groupName => '分類名';

  @override
  String get groupNameHint => '例: 傷';

  @override
  String get addImagesToGroup => 'この分類に画像を追加';

  @override
  String get addFiles => 'ファイルを追加';

  @override
  String get pasteClipboard => 'クリップボードから貼り付け';

  @override
  String get deleteEmptyGroup => 'この分類を削除';

  @override
  String get deleteGroupMove => 'この分類を削除し、画像はその他へ移す';

  @override
  String unusedImage(String name) {
    return '$name（使わない）';
  }

  @override
  String get removeFromList => '一覧から削除';

  @override
  String get trayAddVtvTip => 'VTV のタスクから画像を取り込む（グループ・タスク番号を指定）';

  @override
  String get trayAddFolderTip => 'フォルダ内の画像をまとめて取り込む';

  @override
  String get trayAddFilesTip => '画像ファイルを選んで取り込む';

  @override
  String get trayAddTaskTip => 'タスクファイル（.ziq など）から画像を取り込む';

  @override
  String get trayAddTaskFile => 'タスクファイル';

  @override
  String trayRemovedNotice(String name) {
    return '$name を一覧から外しました';
  }

  @override
  String get stepLockedDocuments => '先に案件フォルダを作成してください';

  @override
  String get stepLockedCamera => '先に表紙・機器を書き込んでください';

  @override
  String get stepLockedMaster => '先にカメラ配置を書き込んでください';

  @override
  String get stepLockedExpand => '先に「この型でスライドを展開」を実行してください';

  @override
  String timelineSlideA11y(int page, String title) {
    return 'ページ $page: $title';
  }

  @override
  String get emptyTrayHint => '上のアイコンから\n画像を取り込みます';

  @override
  String get slides => 'スライド';

  @override
  String get notExpanded => 'まだ展開していません';

  @override
  String get catchAll => 'その他';

  @override
  String get registeredImages => '登録した画像';

  @override
  String get slideOne => 'スライド1';

  @override
  String fileBatchLabel(int count) {
    return 'ファイル $count 件';
  }

  @override
  String get previewModeReal => '実データプレビュー';

  @override
  String get previewModePartial => '一部が実データ';

  @override
  String get previewModeProvisional => '仮プレビュー';

  @override
  String violationUnassigned(String name) {
    return '$name に画像が割り当てられていません';
  }

  @override
  String violationMissingAsset(String name) {
    return '$name の画像ファイルが見つかりません';
  }

  @override
  String violationTextOverflow(String name) {
    return '$name の文章が枠に入りきりません。縦幅を広げるか、文字を小さくしてください';
  }

  @override
  String violationOverlap(String name, String other) {
    return '$name が $other と重なっています';
  }

  @override
  String get violationRoiUnmapped => '拡大範囲を表示できません。拡大元の画像を割り当ててください';

  @override
  String get violationRoiConflict => '同じ拡大画像に拡大範囲が複数あるため、表示していません';

  @override
  String get violationRoiOutOfBounds => '拡大範囲が元画像の外にはみ出しています';

  @override
  String violationInvalidImageSize(String name) {
    return '$name の画像サイズを読み取れません';
  }

  @override
  String violationFrameTooSmall(String name) {
    return '$name の枠が小さすぎます';
  }

  @override
  String violationOutsideSlide(String name) {
    return '$name がスライドの外にはみ出しています';
  }

  @override
  String violationNoRoom(String name) {
    return '$name を置く余白が足りません';
  }

  @override
  String violationWithMessage(String name, String message) {
    return '$name: $message';
  }

  @override
  String get creatingProject => '新規プロジェクトを作成中';

  @override
  String get cannotCreateProject => 'プロジェクトを作れません';

  @override
  String get projectCreated => 'プロジェクトを作成しました';

  @override
  String get openingProject => 'プロジェクトを開いています';

  @override
  String get projectOpened => 'プロジェクトを開きました';

  @override
  String get undoing => '元に戻しています';

  @override
  String get cannotUndo => '操作を戻せません';

  @override
  String get undone => '元に戻しました';

  @override
  String get redoing => 'やり直しています';

  @override
  String get cannotRedo => '操作をやり直せません';

  @override
  String get redone => 'やり直しました';

  @override
  String get saving => '保存しています';

  @override
  String get saved => '保存しました';

  @override
  String get noSlideSelected => 'スライドが選ばれていません';

  @override
  String get updatingTemplate => '型を更新しています';

  @override
  String get cannotChangeTemplate => '型の変更に失敗しました';

  @override
  String get templateUpdated => '型を更新しました';

  @override
  String get updatingRoles => '役割を更新しています';

  @override
  String get cannotChangeRoles => '役割の変更に失敗しました';

  @override
  String get cannotSaveTemplates => 'テンプレートの保存に失敗しました';

  @override
  String get registeringImages => '画像を登録しています';

  @override
  String get cannotRegisterImages => '画像の登録に失敗しました';

  @override
  String registeredCount(int count) {
    return '$count 件を登録しました';
  }

  @override
  String get selectImages => '使う画像にチェックを入れてください';

  @override
  String get expandingSlides => 'スライドを展開しています';

  @override
  String get cannotExpand => '展開に失敗しました';

  @override
  String expandedSlides(int count) {
    return '$count 枚のスライドに展開しました';
  }

  @override
  String get showingSlide => 'スライドを表示しています';

  @override
  String get cannotShowSlide => 'スライドを表示できません';

  @override
  String get updatingSlide => 'スライドを更新しています';

  @override
  String get cannotUpdateSlide => 'スライドの更新に失敗しました';

  @override
  String get updatingImageSize => '画像の大きさを更新しています';

  @override
  String get cannotChangeImageSize => '画像の大きさの変更に失敗しました';

  @override
  String get exportingPptx => 'PPTX を書き出しています';

  @override
  String get cannotExportPptx => 'PPTX の書き出しに失敗しました';

  @override
  String exportedPptx(String path) {
    return 'PPTX を書き出しました: $path';
  }

  @override
  String get cannotRegisterAsAsset => 'この画像を素材として登録できませんでした';

  @override
  String get missingImageBody => '画像の実体がありません';

  @override
  String get missingSource => 'ソースが見つかりません';

  @override
  String get missingTaskCatalog => 'タスクファイルの一覧がありません';

  @override
  String get missingVenv => 'Python 仮想環境が見つかりません。.venv を作ってください';

  @override
  String get errGroupNameRequired => '分類名を入力してください';

  @override
  String get errLibraryMissing => '画像の一覧が見つかりません';

  @override
  String get errDuplicateGroup => '同じ名前の分類があります';

  @override
  String get errCannotOpenProject => 'プロジェクトを開けません';

  @override
  String get errSaveFailed => '保存に失敗しました';

  @override
  String get errProjectNotReady => 'プロジェクトの準備が終わっていません';

  @override
  String get errEditorNotRunning => '編集処理が起動していません';

  @override
  String get errEditorTimeout => '編集処理が応答しません';

  @override
  String get errEditorReply => '編集処理の応答を読めません';

  @override
  String get errRoiAdd => 'ROI の追加に失敗しました';

  @override
  String get errRoiLink => 'ROI の連動を変更できません';

  @override
  String get errRoiCopyId => '複製した ROI の ID がありません';

  @override
  String get errRoiCopy => 'ROI の複製に失敗しました';

  @override
  String get errRoiName => 'ROI の名前を保存できません';

  @override
  String get errRoiUndo => 'ROI の操作を戻せません';

  @override
  String get errRoiRedo => 'ROI の操作をやり直せません';

  @override
  String get imageFileFilter =>
      '画像|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tif;*.tiff;*.webp|すべてのファイル|*.*';

  @override
  String get errPickImage => '画像を選択できません';

  @override
  String get previewDialogTitle => 'プレビューを開く';

  @override
  String get previewFileFilter =>
      'PPTX と配置|*.pptx;*.json|PowerPoint|*.pptx|配置 JSON|*.json';

  @override
  String get errPickFile => 'ファイルを選択できません';

  @override
  String get taskFileFilter =>
      'タスクファイル|*.ziq;*.zit;*.zii;*.zig;*.zia;*.zip|すべてのファイル|*.*';

  @override
  String get errPickTask => 'タスクファイルを選択できません';

  @override
  String get errRegistrationResult => '登録結果を読めません';

  @override
  String get errPickFolder => 'フォルダを選択できません';

  @override
  String get errProjectFormat => 'プロジェクトの形式が違います';

  @override
  String get errAddLayout => 'レイアウトを追加できません';

  @override
  String get errAddSlide => 'スライドを追加できません';

  @override
  String get errChangeSlideLayout => 'スライドのレイアウトを変更できません';

  @override
  String get errDeleteSlide => 'スライドを削除できません';

  @override
  String get errPreviewPptx => 'PPTX をプレビューできません';

  @override
  String get errRegisterList => '一覧を登録できません';

  @override
  String get errSaveAssignment => '割付ルールを保存できません';

  @override
  String get errReadCandidates => '割付候補を読めません';

  @override
  String get errSpreadSlides => 'スライドへ広げられません';

  @override
  String get errMakeCandidates => '割付候補を作れません';

  @override
  String get errApplyCandidates => '割付候補を採用できません';

  @override
  String get errApplyFinding => '見解を反映できません';

  @override
  String get errSavePageTitle => 'ページタイトルを保存できません';

  @override
  String get errCreateProject => 'プロジェクトを作成できません';

  @override
  String get errReadLayoutProposal => 'レイアウト案を読めません';

  @override
  String get errApplyLayoutProposal => 'レイアウト案を適用できません';

  @override
  String get errCreateMasterRoi => 'マスター ROI を作れません';

  @override
  String get errExpandMasterRoi => 'マスター ROI を展開できません';

  @override
  String get errAddTable => '表を追加できません';

  @override
  String get errAddRow => '行を追加できません';

  @override
  String get errAddColumn => '列を追加できません';

  @override
  String get errTransformFrame => '画像枠を変形できません';

  @override
  String get errArrangeZoom => '拡大画像を並べられません';

  @override
  String get errAddFrame => '画像枠を追加できません';

  @override
  String get errDeleteFrame => '画像枠を削除できません';

  @override
  String get errSplitFrame => '画像枠を分割できません';

  @override
  String get errMergeFrames => '画像枠を結合できません';

  @override
  String get errChangeImageKind => '画像の種類を変更できません';

  @override
  String get errCreateGroup => 'グループを作れません';

  @override
  String get errAddToGroup => 'グループに加えられません';

  @override
  String get errRemoveFromGroup => 'グループから外せません';

  @override
  String get errSaveCell => 'セルを保存できません';

  @override
  String get errRegisterImage => '画像を登録できません';

  @override
  String get errDeleteAssetRecord => '素材の記録を削除できません';

  @override
  String get errShareAsset => '素材を共有できません';

  @override
  String get errAssignAsset => '素材を割り当てられません';

  @override
  String get errAssignImage => '画像を割り当てられません';

  @override
  String get errUnassignImage => '画像の割当を外せません';

  @override
  String get errSaveNotePosition => '注釈の位置を保存できません';

  @override
  String get errResetNotePosition => '注釈を自動位置へ戻せません';

  @override
  String get errSaveRoiNote => 'ROI の注釈を保存できません';

  @override
  String get errDeleteRoi => 'ROI の削除に失敗しました';

  @override
  String get errSaveRoi => 'ROI の保存に失敗しました';

  @override
  String get errClipboardEmpty => 'クリップボードに画像がありません';

  @override
  String get errClipboardRead => 'クリップボードを読めません';

  @override
  String get errFolderMissing => 'フォルダが見つかりません';

  @override
  String get errFolderNoImages => 'フォルダ内に画像がありません';

  @override
  String get errNoImageFiles => '画像ファイルがありません';

  @override
  String get errVtvRoot => 'VTVのtaskフォルダが見つかりません';

  @override
  String errVtvFolder(String group, String task) {
    return 'グループ $group、タスク $task の画像フォルダが見つかりません';
  }

  @override
  String errVtvNoImages(String group, String task) {
    return 'グループ $group、タスク $task に画像がありません';
  }

  @override
  String errVtvImagesMissing(String group, String task) {
    return 'グループ $group、タスク $task の画像がありません';
  }

  @override
  String get errTaskMissing => 'タスクファイルが見つかりません';

  @override
  String get errTaskRead => 'タスクファイルを読めません';

  @override
  String get errTaskCatalogTooBig => 'タスクファイルの目録が大きすぎます';

  @override
  String get errEncryptedImage => '暗号化された画像は読めません';

  @override
  String get errImageTooLarge => '画像が大きすぎて読み込めません';

  @override
  String get errUnsupportedCompression => 'この圧縮形式の画像は読めません';

  @override
  String get errTaskImageMissing => 'タスクファイル内の画像が見つかりません';

  @override
  String get errExtractImage => '画像を展開できません';

  @override
  String get errTaskUnsupported => 'このタスクファイルは読めません';

  @override
  String get errTaskTruncated => 'タスクファイルが途中で切れています';

  @override
  String get errClassifyUnreadable => '分類結果を読み取れませんでした';

  @override
  String get errClassifyLines =>
      '分類結果を読み取れませんでした。各行が「ファイル名 => 分類名」になっているか確認してください。';

  @override
  String get errOllamaDown => 'Ollama が起動していません';

  @override
  String get errOllamaTimeout => '分類が時間内に終わりませんでした';

  @override
  String get errOllamaNetwork => 'Ollama と通信できません';

  @override
  String get errOllamaNoModel => 'Ollama にモデルがありません';

  @override
  String get errOllamaBadResponse => 'Ollama の応答が不正です';

  @override
  String get errElementShape => 'element がオブジェクトではない';

  @override
  String get errJsonObject => 'JSON オブジェクトではない';

  @override
  String get errTableRows => 'tableRows が配列ではない';

  @override
  String get errLineEnd => '線の端がオブジェクトではない';

  @override
  String get evalSectionTitle => '評価依頼書';

  @override
  String get evalSectionBody =>
      '評価依頼書をクリップボードにコピーしてから読み込みます。フォルダを作ったあと、用紙の縦横を選んでプロジェクトを作成します。';

  @override
  String get evalReadClipboard => 'クリップボードから読み込む';

  @override
  String get evalReadAgain => '読み直す';

  @override
  String get evalClipboardEmpty => 'クリップボードに文字がありません';

  @override
  String get evalUnreadable =>
      '評価依頼書を読み取れません。案件No、正式案件名、正式取引先名、正式取引担当者名を確認してください。';

  @override
  String get evalDealNo => '案件No';

  @override
  String get evalAccount => '取引先';

  @override
  String get evalProject => '案件名';

  @override
  String get evalContact => '担当者';

  @override
  String get evalFolder => 'フォルダ';

  @override
  String get evalReportName => 'レポート名';

  @override
  String get evalCreateFolder => 'フォルダを作成';

  @override
  String get evalCreatingFolder => 'フォルダを作成しています';

  @override
  String get evalFolderCreated => 'フォルダを作成しました。';

  @override
  String get evalFilesRenamed => 'フォルダを作成し、選んだ向きの評価レポートと機器リストの名前を変えました。';

  @override
  String get evalFolderExists =>
      'この案件のフォルダは既にあります。選んだ向きの評価レポートと機器リストの名前を変えました。';

  @override
  String get evalOverwriteTitle => '同じ案件のフォルダがあります';

  @override
  String get evalOverwriteBody =>
      '既に同じ評価依頼書のフォルダがあります。\n\n上書きする: 選んだ用紙・型でフォルダを作り直します。\n既存を使う: 評価レポートをバックアップし、フォルダ内の用紙・型を読んで続行します。';

  @override
  String get evalOverwrite => '上書きする';

  @override
  String get evalUseExisting => '既存を使う';

  @override
  String get evalOpeningExisting => '既存フォルダを開いています';

  @override
  String get evalFolderOverwritten => '既存フォルダを上書きし、選んだ用紙・型で新規作成しました。';

  @override
  String get evalFolderReused =>
      '既存フォルダを開き、評価レポートのバックアップを取りました。用紙・型はフォルダの内容に合わせています。';

  @override
  String get evalChooseOrientation => '評価レポートの縦か横を選んでから作成してください。';

  @override
  String get evalReportFileMissing => '選んだ向きの評価レポート、または機器リストが見つかりません。';

  @override
  String get evalRootMissing => '評価フォルダの保存先が見つかりません';

  @override
  String get evalTemplateMissing => 'ひな形フォルダが見つかりません';

  @override
  String get evalCreateFailed => 'フォルダを作成できませんでした';

  @override
  String get evalCreateInFolder => '表紙を記入して進む';

  @override
  String get evalPreparedHint => '次へで表紙と機器リストを書きます。';

  @override
  String get documentsTitle => '表紙と機器リスト';

  @override
  String get documentsBody => '表紙と評価結果を確認して書き、続けて機器リストとカメラ視野を評価レポートに記入します。';

  @override
  String get documentsMissing => '先に案件のフォルダを作ってください。';

  @override
  String get cameraMissing => '先に表紙と機器リストを書いてください。';

  @override
  String get coverTitle => '表紙と評価結果';

  @override
  String get coverBody =>
      '依頼書の内容を確認して、表紙と評価結果のスライドに書き込みます。評価結果と見解は空欄のままにして、あとから書けます。';

  @override
  String get coverSectionCover => '表紙';

  @override
  String get coverSectionWork => '作業情報';

  @override
  String get coverSectionResult => '評価結果';

  @override
  String get coverAccount => '取引先';

  @override
  String get coverContact => '担当者';

  @override
  String get coverProject => '案件名';

  @override
  String get coverEdition => '版';

  @override
  String get coverCreated => '初版作成日';

  @override
  String get coverUpdated => '最終更新日';

  @override
  String get coverProduct => '製品名称';

  @override
  String get coverSize => '製品サイズ';

  @override
  String get coverInspection => '検査項目';

  @override
  String get coverResult => '評価結果';

  @override
  String get coverOpinion => '見解';

  @override
  String get coverWrite => '書き込んで進む';

  @override
  String get coverWritten => '表紙と評価結果を評価レポートに記入しました。';

  @override
  String get coverRequired => '取引先、担当者、案件名を入力してください。';

  @override
  String get coverWriting => '表紙と評価結果を書き込んでいます';

  @override
  String get coverWriteFailed => '表紙を書き込めませんでした';

  @override
  String get equipmentWriting => '機器リストとカメラ視野を書き込んでいます';

  @override
  String get equipmentWriteFailed => '機器リストを書き込めませんでした';

  @override
  String get equipmentXlsmMissing => '機器リストの xlsm が見つかりません';

  @override
  String get evalChooseOtherFolder => '別のフォルダを選ぶ';

  @override
  String get evalChooseFolderNeedRequest =>
      '先に依頼書を読み込むか、評価依頼書.txt のある案件フォルダを選んでください。';

  @override
  String get documentsEditEquipment => '機器リストを編集';

  @override
  String get documentsOpenFolder => 'フォルダを開く';

  @override
  String get documentsOpenFailed => 'ファイルまたはフォルダを開けませんでした';

  @override
  String get coverPreviewTitle => '表紙のイメージ（実際のスライドとは異なります）';

  @override
  String get evalDestination => '保存先';

  @override
  String get settingsTooltip => '既定のフォルダとテンプレート';

  @override
  String get settingsTitle => '保存先とひな形の設定';

  @override
  String get settingsBody =>
      'このPCでの標準の保存先やひな形を決めます。空欄の項目は下に示す標準の場所を使います。「参照」で変更し、「保存」すると次回からも使います。';

  @override
  String get settingsCaseRoot => '案件フォルダの作成先';

  @override
  String get settingsCaseRootHint =>
      '評価レポート一式の案件フォルダを作る場所です。空欄なら、このPCの「ドキュメント\\01_評価」を使います。下の行が現在の標準パスです。';

  @override
  String get settingsMasterFolder => 'ひな形フォルダ';

  @override
  String get settingsMasterFolderHint =>
      '新しい案件を作るときにコピーするひな形です。空欄なら、作成先の中で名前が「●新規フォルダ」で始まるフォルダを使います。';

  @override
  String get settingsLandscapePptx => '評価レポート 横のテンプレート';

  @override
  String get settingsPortraitPptx => '評価レポート 縦のテンプレート';

  @override
  String get settingsTemplateHint => '空欄のときは、アプリに同梱されたテンプレートを使います。';

  @override
  String get settingsBrowse => '参照';

  @override
  String get settingsUseDefault => '標準に戻す';

  @override
  String get settingsSave => '保存';

  @override
  String get settingsPathMissing => '指定したフォルダが見つかりません';

  @override
  String get settingsFileMissing => '指定したテンプレートが見つかりません';

  @override
  String get settingsSvgRoot => '部品図フォルダ（svg_cache）';

  @override
  String get settingsSvgRootHint =>
      'オフライン時に使う部品図フォルダです。空欄のときは、初めて使うときにフォルダを選びます。';

  @override
  String get settingsSvgSource => '部品図の参照元';

  @override
  String get settingsSvgOnline => 'オンライン List';

  @override
  String get settingsSvgOffline => 'オフライン フォルダ';

  @override
  String get settingsSvgListHint =>
      '組織の SharePoint「テンプレート図形」List をマスターにします。サイト URL と List ID を入れてから同期すると、このPCにキャッシュします。個人用の OneDrive サイトは使わないでください。';

  @override
  String get settingsSvgListSite => 'List のサイト URL';

  @override
  String get settingsSvgListSiteHint =>
      '例: https://例.sharepoint.com/sites/部署名（組織のサイト。空欄のままだと同期できません）';

  @override
  String get settingsSvgListId => 'List ID（GUID）';

  @override
  String get settingsSvgListIdHint =>
      'List の GUID。SharePoint の List 設定から確認します。空欄のままだと同期できません。';

  @override
  String get settingsSvgClientId => 'アプリ ID（クライアント ID）';

  @override
  String get settingsSvgClientIdHint =>
      'Entra のアプリ登録にあるアプリケーション ID。リダイレクト URI は http://localhost、SharePoint の委任アクセス許可は AllSites.Read。';

  @override
  String get settingsSvgClientIdRequired =>
      '自社の Entra アプリ ID を入力してください。31359c7f-… の PnP 共通アプリは Microsoft が削除したため使えません。';

  @override
  String get settingsSvgAuthMode => '接続方式';

  @override
  String get settingsSvgAuthWebLogin => 'WebLogin';

  @override
  String get settingsSvgAuthWebLoginHint =>
      'サインイン窓で普段どおり Microsoft にサインインします。管理者の許可は不要です。';

  @override
  String get settingsSvgAuthInteractive => 'Interactive';

  @override
  String get settingsSvgAuthInteractiveHint =>
      '自社の Entra アプリ ID で接続します。管理者の許可が必要なことがあります。';

  @override
  String get settingsSvgUseWebLogin =>
      'アプリ登録では接続できません。接続方式を WebLogin に切り替えて、もう一度リスト更新を押してください。';

  @override
  String get settingsSvgPnpMissing => 'PnP.PowerShell が入っていません。自動ではインストールしません。';

  @override
  String get settingsSvgPnpWebLoginUnavailable =>
      'インストール済みの PnP.PowerShell では WebLogin が使えません。自動では更新しません。';

  @override
  String get settingsSvgListRequired => 'List のサイト URL と List ID を入力してください。';

  @override
  String get settingsSvgCache => '同期キャッシュ先';

  @override
  String get settingsSvgCacheHint =>
      '同期した部品図の保存先です。空欄ならアプリのデータフォルダ内の svg_cache を使います。下の行が現在の標準パスです。';

  @override
  String get settingsSvgSync => 'リスト更新';

  @override
  String get settingsSvgSyncing =>
      '図形を取得しています。終わるまで数分かかることがあります。この画面は開いたままにしてください。';

  @override
  String settingsSvgSyncProgressPrepare(int percent, int done, int total) {
    return '図の一覧を確認しています… $percent%（$done / $total）';
  }

  @override
  String settingsSvgSyncProgressDownload(int percent, int done, int total) {
    return '図形を取得しています… $percent%（$done / $total）。この画面は開いたままにしてください。';
  }

  @override
  String get settingsSvgSyncDone => 'リストを更新しました';

  @override
  String get settingsSvgSyncFailed => 'リストの更新に失敗しました';

  @override
  String get settingsSvgChecking =>
      '差分を確認しています。サインイン窓が開いたら、普段どおり Microsoft にサインインしてください。';

  @override
  String get settingsSvgSignInFailed =>
      'Microsoft へのサインインが完了しませんでした。開いたブラウザでサインインしてから、もう一度リスト更新を押してください。';

  @override
  String get settingsSvgUpdateTitle => 'リストの更新';

  @override
  String get settingsSvgUpdateBody => 'SharePoint のリストとキャッシュに次の差分があります。更新しますか？';

  @override
  String get settingsSvgUpdateNone => 'リストとキャッシュに差分はありません。';

  @override
  String get settingsSvgUpdateConfirm => 'キャッシュを更新';

  @override
  String settingsSvgAdded(int count) {
    return '追加 ($count)';
  }

  @override
  String settingsSvgChanged(int count) {
    return '変更 ($count)';
  }

  @override
  String settingsSvgRemoved(int count) {
    return '削除 ($count)';
  }

  @override
  String get settingsSvgUpdateBadge => 'リストに更新があります';

  @override
  String settingsSvgMoreItems(int count) {
    return 'ほか $count 件';
  }

  @override
  String get settingsLayoutColors => 'レイアウトの色';

  @override
  String get settingsLayoutColorsHint =>
      '色見本から選ぶか、カラーマップで指定します。「標準に戻す」で初期色に戻します。';

  @override
  String get settingsDimColor => '寸法線';

  @override
  String get settingsAxisColor => '光軸・カメララベル';

  @override
  String get settingsLightLabelColor => '照明ラベル';

  @override
  String get settingsColorInvalid => '色は #RRGGBB の形式で入力してください';

  @override
  String get settingsColorMap => 'カラーマップ';

  @override
  String get settingsColorMapTitle => '色を選ぶ';

  @override
  String get pptxFileFilter => 'PowerPoint (*.pptx)|*.pptx';

  @override
  String get layoutButton => 'カメラレイアウト';

  @override
  String get layoutTitle => 'カメラレイアウト';

  @override
  String get layoutStages => 'ステージ';

  @override
  String get layoutPattern => '配置パターン';

  @override
  String get layoutSpacing => '間隔 mm';

  @override
  String get layoutSpacingHint => '空欄は自動（最大幅+20）';

  @override
  String get layoutAngles => '角度（空欄は既定）';

  @override
  String get layoutViewFront => '正面図（側面図）';

  @override
  String get layoutViewTop => '平面図（上から）';

  @override
  String get layoutViewRear => '背面図';

  @override
  String get layoutShowLwd => 'LWD を表示';

  @override
  String get layoutShowWd => 'WD を表示';

  @override
  String get layoutWorkWidth => 'ワーク幅 mm';

  @override
  String get layoutCameras => 'カメラ';

  @override
  String get layoutLights => '照明';

  @override
  String get layoutId => 'ID';

  @override
  String get layoutCameraModel => 'カメラ型式';

  @override
  String get layoutLensModel => 'レンズ型式';

  @override
  String get layoutTilt => '角度°';

  @override
  String get layoutWd => 'WD mm';

  @override
  String get layoutOffsetX => '位置X mm';

  @override
  String get layoutOrientation => '向き';

  @override
  String get layoutOrientationNormal => '通常';

  @override
  String get layoutOrientationRot90 => '90°';

  @override
  String get layoutOrientationRot180 => '180°';

  @override
  String get layoutFlags => '注意';

  @override
  String get layoutLightModel => '型式';

  @override
  String get layoutBase => '基準';

  @override
  String get layoutKind => '種類';

  @override
  String get layoutLwd => 'LWD mm';

  @override
  String get layoutLightX => 'X mm';

  @override
  String get layoutLightY => 'Y mm';

  @override
  String get layoutLightSideAngle => '側面角度°';

  @override
  String get layoutLightTopAngle => '上面θ°';

  @override
  String get layoutLightXyOrigin => '照明全体のXY基準';

  @override
  String get layoutLightXyWork => 'ワーク中心';

  @override
  String get layoutLightXyCamera => 'カメラ（WD地点）';

  @override
  String get layoutKindFront => 'フロント';

  @override
  String get layoutKindBacklight => 'バックライト';

  @override
  String get layoutReset => '既定に戻す';

  @override
  String get layoutWrite => 'スライドに書き込む';

  @override
  String get layoutPreview => 'プレビュー';

  @override
  String get layoutNotes => '注意';

  @override
  String get layoutWriting => 'スライドに書き込んでいます';

  @override
  String get layoutLoading => '機器リストから配置を読み込んでいます';

  @override
  String get layoutPreviewing => 'プレビューを更新しています';

  @override
  String get layoutSpecFailed => '機器リストから配置を作れませんでした';

  @override
  String get layoutReload => '再読み込み';

  @override
  String get layoutPreviewFailed => 'プレビューを更新できませんでした';

  @override
  String get layoutWriteFailed => 'スライドに書き込めませんでした';

  @override
  String get layoutSvgTitle => '部品図のフォルダ';

  @override
  String get layoutSvgBody => 'カメラレイアウトは部品図（svg_cache）を読みます。フォルダを選んでください。';

  @override
  String get layoutSvgMissing => '部品図のフォルダが設定されていません';

  @override
  String get layoutNoStages => 'カメラのあるステージがありません';

  @override
  String get layoutNoPreview => 'プレビューはまだありません';

  @override
  String get layoutAutoHint => '空欄は自動';

  @override
  String get layoutSectionPlacement => '配置';

  @override
  String get layoutSectionLightPlace => '照明の位置';

  @override
  String get layoutSectionDisplay => '表示';

  @override
  String get layoutGroupPosition => '位置';

  @override
  String get layoutGroupMount => '取り付け';

  @override
  String get layoutGroupSide => '側面図';

  @override
  String get layoutGroupTop => '上面図';

  @override
  String get layoutZoomIn => '拡大';

  @override
  String get layoutZoomOut => '縮小';

  @override
  String get layoutZoomFit => '全体表示';

  @override
  String get unsavedEditsTitle => '未保存の編集があります';

  @override
  String get discardAndContinue => '破棄して続ける';

  @override
  String get deleteAction => '削除';

  @override
  String get deletePageTitle => 'ページを削除';

  @override
  String deletePageBody(int page) {
    return 'P. $page を削除します。元に戻すで戻せます。';
  }

  @override
  String get slideMenuMoveUp => '上へ';

  @override
  String get slideMenuMoveDown => '下へ';

  @override
  String get slideMenuDuplicate => '複製';

  @override
  String get slideMenuAddEmptyAfter => '後ろに空のページを追加';

  @override
  String get slideMenuAddSectionAfter => '後ろに区切りページを追加';

  @override
  String get slideMenuActions => 'ページの操作';

  @override
  String get slideKindManual => '手動';

  @override
  String get slideKindSection => '区切り';

  @override
  String get inspectorScopeThisSlide => 'このスライドだけ';

  @override
  String get inspectorScopeAllSlides => '同じ型の全スライド';

  @override
  String get inspectorHeadingLocked => 'この枠の見出しは個別に固定';

  @override
  String get inspectorZoomLocked => '拡大範囲は個別に調整済み';

  @override
  String get inspectorMatchSlide1 => '1 枚目に合わせる';

  @override
  String get inspectorBackToAuto => '自動に戻す';

  @override
  String get inspectorLockedTooltip =>
      '手で書いた内容です。再展開しても画像についていき、テンプレートで書き直しません。';

  @override
  String inspectorHelpAllSlides(String token) {
    return 'タイトルと見解はテンプレートとして同じ型の全ページへ反映します。$token などの変数が使えます。手で固定したページは変わりません。見出し・拡大範囲・枠の大きさも全ページに書きます。';
  }

  @override
  String get inspectorHelpShared =>
      '全スライド共通: 画像枠の役割、説明枠の位置と縦幅、文字のサイズと色、追加テキストの位置。';

  @override
  String inspectorAllBanner(int count) {
    return 'この型は $count ページに適用されます';
  }

  @override
  String inspectorLockedPages(int count) {
    return '手で固定したページ: $count 枚（テンプレート更新の対象外）';
  }

  @override
  String get labelAllPages => '（全ページ）';

  @override
  String timelineIssueCount(int count) {
    return '不足 $count 件';
  }

  @override
  String timelineIssueSummary(int count) {
    return '書き出し不足 $count';
  }

  @override
  String timelineIssueItem(int page, String elementId) {
    return 'P. $page · $elementId';
  }

  @override
  String get zoomRegionsHint =>
      '枠をドラッグで移動、右下の角で大きさを変えます。「全ページへ」はそのページの範囲を同じ型の全ページに写します。';

  @override
  String get zoomRegionsTitle => '拡大範囲の一覧';

  @override
  String get zoomRegionsEmpty => '拡大範囲のあるページがありません。';

  @override
  String get zoomBadgeStale => 'ずれ';

  @override
  String get zoomBadgeCustom => '個別';

  @override
  String get zoomApplyAllPages => '全ページへ';

  @override
  String get placeInSelectedFrame => '選択した枠に配置';

  @override
  String get numberRequired => '数値を入力してください';

  @override
  String get coverPreviewHeading => '評価レポート';

  @override
  String get coverPreviewEmptyResult => '（未記入）';

  @override
  String get coverPreviewEmptyOpinion => '（見解は未記入）';

  @override
  String reexpandKeepConfirm(int count) {
    return '現在の $count ページを保持し、未配置の素材を新しいページに追加します。';
  }

  @override
  String get reexpandRebuildAll => '全体を揃える…';

  @override
  String get exportWithWarnings => '警告を確認して出力';

  @override
  String get saveAsEllipsis => '名前を付けて保存…';

  @override
  String get updateThisFile => 'このファイルを更新';

  @override
  String get kindTitle => 'タイトル';

  @override
  String get kindFinding => '見解';

  @override
  String get kindHeading => '見出し';

  @override
  String get kindZoomRegion => '拡大範囲';

  @override
  String get kindPageLayout => 'ページの並び';

  @override
  String reexpandKeepSummary(int count, String added, String total) {
    return '現在の $count ページを保持します。\n追加ページ　$added\n展開後　$total ページ';
  }

  @override
  String reexpandResetSummary(String pages, String deleted, String total) {
    return '変更ページ　$pages\n末尾から削除　$deleted ページ\n展開後　$total ページ';
  }

  @override
  String get reexpandNone => 'なし';

  @override
  String reexpandRetitlePages(int count) {
    return '自動のタイトル・見解を書き直すページ　$count';
  }

  @override
  String reexpandManualPages(int count) {
    return '手動・区切りのページ　$count（中身はそのまま残します）';
  }

  @override
  String get reexpandDisplacedHeading => '前にあったページが無くなるため末尾へ移すページ';

  @override
  String get reexpandMovedHeading => '手修正ごと移動するページ';

  @override
  String reexpandMovedItem(String from, String to) {
    return '　P. $from → P. $to';
  }

  @override
  String get reexpandResetManual => '手修正もすべてリセットする（テンプレートと 1 枚目に戻す）';

  @override
  String get reexpandAllKept => '手修正はすべて保たれます。';

  @override
  String reexpandLostCount(int count) {
    return '失われる手修正 $count 件';
  }

  @override
  String get equipmentUnchanged => '機器構成に変更はありません。';

  @override
  String get noneLabel => 'なし';

  @override
  String get verdictLabel => '判定';

  @override
  String get verdictHold => '保留';

  @override
  String get noticeDetails => '詳細';

  @override
  String get noticeCopy => 'コピー';

  @override
  String get noticeDismiss => '閉じる';

  @override
  String get errorGeneric => '処理に失敗しました。詳細を確認してください';

  @override
  String get expandNeedsImages => '左の「画像ソース」から画像を取り込むと展開できます';

  @override
  String get expandNeedsProject => 'プロジェクトが開かれていません';

  @override
  String get expandNoneIncluded => '使う画像にチェックを入れてください';

  @override
  String get layoutWriteNeedsPreview => 'プレビューの更新が終わると書き込めます';

  @override
  String get layoutWriteInvalid => '数値に誤りがある欄を直してください';

  @override
  String get layoutWriteNoPreview => 'プレビューがまだありません。値を変更するか「再読み込み」を押してください';

  @override
  String get layoutNextNeedsWrite => '先に「スライドに書き込む」を実行してください';

  @override
  String get assignNeedsSelection => '先に左の画像を選び、右の枠をクリックしてください';

  @override
  String get unsavedChanges => '未保存の変更あり';

  @override
  String get saveTooltip => '保存 (Ctrl+S)';

  @override
  String get currentDisplayPrefix => '現在のスライドの表示: ';

  @override
  String get startOpenExisting => '既存の案件フォルダを開く…';

  @override
  String get startCreateElsewhere => '作成先を変えて作成…';

  @override
  String get startNotACaseFolder => '選んだフォルダに評価レポートが見つかりません';

  @override
  String get startRecentTitle => '最近の案件';

  @override
  String get startRecentMissing => '見つかりません';

  @override
  String get startRecentRemove => '一覧から外す';

  @override
  String get startRecentOpen => '最近の案件…';

  @override
  String documentsWriteTarget(String file) {
    return '書き込み先: $file';
  }

  @override
  String documentsEquipmentTarget(String file) {
    return '機器リスト: $file';
  }

  @override
  String get coverDateHint => '例: 2026/12/14';

  @override
  String get layoutWriteAndNext => '書き込んで次へ';

  @override
  String busyElapsed(int seconds) {
    return '経過 $seconds 秒';
  }

  @override
  String get busySlowHint => '画像が多い・大きいと数分かかることがあります。そのままお待ちください';

  @override
  String get busyNearTimeout => '応答待ちの上限（3 分）が近づいています';

  @override
  String get textDeletedUndoHint => 'テキストを削除しました。元に戻すで戻せます';

  @override
  String get canvasZoomOut => '縮小 (Ctrl+-)';

  @override
  String get canvasZoomIn => '拡大 (Ctrl++)';

  @override
  String get canvasZoomFit => '全体表示 (Ctrl+0)';
}
