import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
  ];

  /// No description provided for @language.
  ///
  /// In ja, this message translates to:
  /// **'言語'**
  String get language;

  /// No description provided for @languageJapanese.
  ///
  /// In ja, this message translates to:
  /// **'日本語'**
  String get languageJapanese;

  /// No description provided for @languageEnglish.
  ///
  /// In ja, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @appearanceTitle.
  ///
  /// In ja, this message translates to:
  /// **'画面の明るさ'**
  String get appearanceTitle;

  /// No description provided for @appearanceHint.
  ///
  /// In ja, this message translates to:
  /// **'操作画面だけを切り替えます。スライドと出力は白のままです。'**
  String get appearanceHint;

  /// No description provided for @appearanceSystem.
  ///
  /// In ja, this message translates to:
  /// **'システムに合わせる'**
  String get appearanceSystem;

  /// No description provided for @appearanceLight.
  ///
  /// In ja, this message translates to:
  /// **'ライト'**
  String get appearanceLight;

  /// No description provided for @appearanceDark.
  ///
  /// In ja, this message translates to:
  /// **'ダーク'**
  String get appearanceDark;

  /// No description provided for @cancel.
  ///
  /// In ja, this message translates to:
  /// **'キャンセル'**
  String get cancel;

  /// No description provided for @close.
  ///
  /// In ja, this message translates to:
  /// **'閉じる'**
  String get close;

  /// No description provided for @ok.
  ///
  /// In ja, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @save.
  ///
  /// In ja, this message translates to:
  /// **'保存'**
  String get save;

  /// No description provided for @add.
  ///
  /// In ja, this message translates to:
  /// **'追加'**
  String get add;

  /// No description provided for @undoTooltip.
  ///
  /// In ja, this message translates to:
  /// **'元に戻す (Ctrl+Z。入力欄の中では文字を戻します)'**
  String get undoTooltip;

  /// No description provided for @redoTooltip.
  ///
  /// In ja, this message translates to:
  /// **'やり直す (Ctrl+Y)'**
  String get redoTooltip;

  /// No description provided for @stepStart.
  ///
  /// In ja, this message translates to:
  /// **'案件'**
  String get stepStart;

  /// No description provided for @stepDocuments.
  ///
  /// In ja, this message translates to:
  /// **'表紙・機器'**
  String get stepDocuments;

  /// No description provided for @stepCamera.
  ///
  /// In ja, this message translates to:
  /// **'カメラ'**
  String get stepCamera;

  /// No description provided for @stepMaster.
  ///
  /// In ja, this message translates to:
  /// **'結果レイアウト'**
  String get stepMaster;

  /// No description provided for @stepExpand.
  ///
  /// In ja, this message translates to:
  /// **'展開'**
  String get stepExpand;

  /// No description provided for @stepNext.
  ///
  /// In ja, this message translates to:
  /// **'次へ'**
  String get stepNext;

  /// No description provided for @stepSkip.
  ///
  /// In ja, this message translates to:
  /// **'スキップ'**
  String get stepSkip;

  /// No description provided for @stepSkipHint.
  ///
  /// In ja, this message translates to:
  /// **'この手順の書き込みは行わず、次の手順を開きます。案件データや出力は変更しません。'**
  String get stepSkipHint;

  /// No description provided for @startHeadline.
  ///
  /// In ja, this message translates to:
  /// **'レポートを素早く作る'**
  String get startHeadline;

  /// No description provided for @startSubtitle.
  ///
  /// In ja, this message translates to:
  /// **'1 枚目を型として完成させれば、画像一覧から後続のスライドを自動で展開します。'**
  String get startSubtitle;

  /// No description provided for @workflowGuideTitle.
  ///
  /// In ja, this message translates to:
  /// **'この画面でやること'**
  String get workflowGuideTitle;

  /// No description provided for @workflowGuideCollapse.
  ///
  /// In ja, this message translates to:
  /// **'ガイドを閉じる'**
  String get workflowGuideCollapse;

  /// No description provided for @workflowGuideExpand.
  ///
  /// In ja, this message translates to:
  /// **'ガイドを開く'**
  String get workflowGuideExpand;

  /// No description provided for @workflowGuideChecklist.
  ///
  /// In ja, this message translates to:
  /// **'手順'**
  String get workflowGuideChecklist;

  /// No description provided for @workflowGuideFlow.
  ///
  /// In ja, this message translates to:
  /// **'全体の流れ'**
  String get workflowGuideFlow;

  /// No description provided for @workflowStartSummary.
  ///
  /// In ja, this message translates to:
  /// **'評価案件のフォルダを用意し、レポート用紙と1枚目のレイアウト型を決めます。'**
  String get workflowStartSummary;

  /// No description provided for @workflowStartTips.
  ///
  /// In ja, this message translates to:
  /// **'依頼文をクリップボードから読み取る\n用紙（縦/横）と1枚目の型を選ぶ\n評価フォルダを作成して次へ進む'**
  String get workflowStartTips;

  /// No description provided for @workflowDocumentsSummary.
  ///
  /// In ja, this message translates to:
  /// **'表紙の内容を確認し、機器リストと合わせてレポートへ書き込みます。'**
  String get workflowDocumentsSummary;

  /// No description provided for @workflowDocumentsTips.
  ///
  /// In ja, this message translates to:
  /// **'表紙の項目を確認・修正する\n必要なら機器リストを開いて整える\n書き込んでカメラ設定へ進む'**
  String get workflowDocumentsTips;

  /// No description provided for @workflowCameraSummary.
  ///
  /// In ja, this message translates to:
  /// **'カメラと照明の配置を確認し、レポートのスライドへ反映します。'**
  String get workflowCameraSummary;

  /// No description provided for @workflowCameraTips.
  ///
  /// In ja, this message translates to:
  /// **'ステージごとに配置を確認する\nプレビューで位置や角度を調整する\nスライドへ書き込んだら次へ進む'**
  String get workflowCameraTips;

  /// No description provided for @workflowMasterSummary.
  ///
  /// In ja, this message translates to:
  /// **'1枚目を型として仕上げます。画像の割当や見出し・見解を整えてから展開します。'**
  String get workflowMasterSummary;

  /// No description provided for @workflowMasterTips.
  ///
  /// In ja, this message translates to:
  /// **'左の一覧へ画像ソースを取り込む\n枠へ画像をドラッグして割り当てる\nタイトル・見解・見出しを整える\n型ができたらスライドを展開する'**
  String get workflowMasterTips;

  /// No description provided for @workflowExpandSummary.
  ///
  /// In ja, this message translates to:
  /// **'展開したスライドを確認し、必要なら個別に直してPPTXを書き出します。'**
  String get workflowExpandSummary;

  /// No description provided for @workflowExpandTips.
  ///
  /// In ja, this message translates to:
  /// **'タイムラインでページを選んで確認する\n画像や見解を必要に応じて調整する\n問題なければPPTXとして保存する'**
  String get workflowExpandTips;

  /// No description provided for @existingProjectTitle.
  ///
  /// In ja, this message translates to:
  /// **'このフォルダにはプロジェクトがあります'**
  String get existingProjectTitle;

  /// No description provided for @existingProjectBody.
  ///
  /// In ja, this message translates to:
  /// **'既存のプロジェクトを開くか、project.json と report.pptx を置き換えて新しく作ります。'**
  String get existingProjectBody;

  /// No description provided for @openExisting.
  ///
  /// In ja, this message translates to:
  /// **'既存を開く'**
  String get openExisting;

  /// No description provided for @recreateProject.
  ///
  /// In ja, this message translates to:
  /// **'新しく作り直す'**
  String get recreateProject;

  /// No description provided for @newProject.
  ///
  /// In ja, this message translates to:
  /// **'新規プロジェクト'**
  String get newProject;

  /// No description provided for @paper.
  ///
  /// In ja, this message translates to:
  /// **'用紙'**
  String get paper;

  /// No description provided for @paperBlank.
  ///
  /// In ja, this message translates to:
  /// **'16:9 (ブランク)'**
  String get paperBlank;

  /// No description provided for @paperLandscape.
  ///
  /// In ja, this message translates to:
  /// **'評価レポート 横'**
  String get paperLandscape;

  /// No description provided for @paperPortrait.
  ///
  /// In ja, this message translates to:
  /// **'評価レポート 縦'**
  String get paperPortrait;

  /// No description provided for @firstSlideTemplate.
  ///
  /// In ja, this message translates to:
  /// **'1 枚目の型'**
  String get firstSlideTemplate;

  /// No description provided for @presetSingle.
  ///
  /// In ja, this message translates to:
  /// **'1 枚'**
  String get presetSingle;

  /// No description provided for @presetHorizontal2.
  ///
  /// In ja, this message translates to:
  /// **'横 2 枚'**
  String get presetHorizontal2;

  /// No description provided for @presetHorizontal3.
  ///
  /// In ja, this message translates to:
  /// **'横 3 枚'**
  String get presetHorizontal3;

  /// No description provided for @presetHorizontal4.
  ///
  /// In ja, this message translates to:
  /// **'横 4 枚'**
  String get presetHorizontal4;

  /// No description provided for @presetVertical2.
  ///
  /// In ja, this message translates to:
  /// **'縦 2 枚'**
  String get presetVertical2;

  /// No description provided for @presetVertical3.
  ///
  /// In ja, this message translates to:
  /// **'縦 3 枚'**
  String get presetVertical3;

  /// No description provided for @presetGrid.
  ///
  /// In ja, this message translates to:
  /// **'2×2 グリッド'**
  String get presetGrid;

  /// No description provided for @presetZoom.
  ///
  /// In ja, this message translates to:
  /// **'画像 + 拡大'**
  String get presetZoom;

  /// No description provided for @createHint.
  ///
  /// In ja, this message translates to:
  /// **'保存先フォルダを選び、プロジェクトを作成します'**
  String get createHint;

  /// No description provided for @createButton.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを選んで作成'**
  String get createButton;

  /// No description provided for @openProjectTitle.
  ///
  /// In ja, this message translates to:
  /// **'既存を開く'**
  String get openProjectTitle;

  /// No description provided for @openProjectBody.
  ///
  /// In ja, this message translates to:
  /// **'project.json を選ぶと、同じフォルダの layout.json と report.pptx を使って続きから始められます。'**
  String get openProjectBody;

  /// No description provided for @openProjectButton.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを開く'**
  String get openProjectButton;

  /// No description provided for @addText.
  ///
  /// In ja, this message translates to:
  /// **'テキストを追加'**
  String get addText;

  /// No description provided for @expandWithTemplate.
  ///
  /// In ja, this message translates to:
  /// **'この型でスライドを展開'**
  String get expandWithTemplate;

  /// No description provided for @exportTitle.
  ///
  /// In ja, this message translates to:
  /// **'PPTX を書き出す'**
  String get exportTitle;

  /// No description provided for @exportPath.
  ///
  /// In ja, this message translates to:
  /// **'保存先パス'**
  String get exportPath;

  /// No description provided for @exportAction.
  ///
  /// In ja, this message translates to:
  /// **'書き出す'**
  String get exportAction;

  /// No description provided for @editFirstSlide.
  ///
  /// In ja, this message translates to:
  /// **'1枚目を編集'**
  String get editFirstSlide;

  /// No description provided for @slideCountLabel.
  ///
  /// In ja, this message translates to:
  /// **'{count} 枚のスライド'**
  String slideCountLabel(int count);

  /// No description provided for @reexpand.
  ///
  /// In ja, this message translates to:
  /// **'再展開'**
  String get reexpand;

  /// No description provided for @saveAsPptx.
  ///
  /// In ja, this message translates to:
  /// **'PPTX として保存'**
  String get saveAsPptx;

  /// No description provided for @findingTemplates.
  ///
  /// In ja, this message translates to:
  /// **'展開時のテンプレート'**
  String get findingTemplates;

  /// No description provided for @findingTokens.
  ///
  /// In ja, this message translates to:
  /// **'差し込み {page} {index} {n} {comment}'**
  String findingTokens(Object comment, Object index, Object n, Object page);

  /// No description provided for @findingTokenHelp.
  ///
  /// In ja, this message translates to:
  /// **'{page} ページ番号（{slide} も同じ）\n{index} 分類の中の番号\n{n} 一覧の通し番号\n{group} {task} {txt} {comment} {file}\n枠ごとなら {index1} {comment2}'**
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
  );

  /// No description provided for @slideTitle.
  ///
  /// In ja, this message translates to:
  /// **'スライドタイトル'**
  String get slideTitle;

  /// No description provided for @slideTitleHint.
  ///
  /// In ja, this message translates to:
  /// **'例: g{group}/{task} - {comment}'**
  String slideTitleHint(Object comment, Object group, Object task);

  /// No description provided for @captionLabel.
  ///
  /// In ja, this message translates to:
  /// **'説明文 / 見解'**
  String get captionLabel;

  /// No description provided for @useCaption.
  ///
  /// In ja, this message translates to:
  /// **'使う'**
  String get useCaption;

  /// No description provided for @captionHint.
  ///
  /// In ja, this message translates to:
  /// **'例: {page}ページ {comment} の{index}枚目（通し{n}）'**
  String captionHint(Object comment, Object index, Object n, Object page);

  /// No description provided for @captionPlace.
  ///
  /// In ja, this message translates to:
  /// **'説明文の位置'**
  String get captionPlace;

  /// No description provided for @belowImage.
  ///
  /// In ja, this message translates to:
  /// **'画像の下'**
  String get belowImage;

  /// No description provided for @aboveImage.
  ///
  /// In ja, this message translates to:
  /// **'画像の上'**
  String get aboveImage;

  /// No description provided for @belowCenter.
  ///
  /// In ja, this message translates to:
  /// **'画像の下中央'**
  String get belowCenter;

  /// No description provided for @captionSize.
  ///
  /// In ja, this message translates to:
  /// **'説明文のサイズ'**
  String get captionSize;

  /// No description provided for @autosaveHint.
  ///
  /// In ja, this message translates to:
  /// **'欄の外か 1 秒後に自動で保存されます'**
  String get autosaveHint;

  /// No description provided for @emptySlide.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを開くと、ここにスライドが出ます'**
  String get emptySlide;

  /// No description provided for @selectZoomSource.
  ///
  /// In ja, this message translates to:
  /// **'拡大元を選択'**
  String get selectZoomSource;

  /// No description provided for @captionPlaceholder.
  ///
  /// In ja, this message translates to:
  /// **'（説明文を入力するとここに表示されます）'**
  String get captionPlaceholder;

  /// No description provided for @dragResize.
  ///
  /// In ja, this message translates to:
  /// **'ドラッグで移動、角で拡大・縮小'**
  String get dragResize;

  /// No description provided for @moveEditPanel.
  ///
  /// In ja, this message translates to:
  /// **'パネルをドラッグして移動'**
  String get moveEditPanel;

  /// No description provided for @kind.
  ///
  /// In ja, this message translates to:
  /// **'種類'**
  String get kind;

  /// No description provided for @image.
  ///
  /// In ja, this message translates to:
  /// **'画像'**
  String get image;

  /// No description provided for @zoomImage.
  ///
  /// In ja, this message translates to:
  /// **'拡大画像'**
  String get zoomImage;

  /// No description provided for @splitFrameLeftRight.
  ///
  /// In ja, this message translates to:
  /// **'左右に分割'**
  String get splitFrameLeftRight;

  /// No description provided for @splitFrameTopBottom.
  ///
  /// In ja, this message translates to:
  /// **'上下に分割'**
  String get splitFrameTopBottom;

  /// No description provided for @mergeFrames.
  ///
  /// In ja, this message translates to:
  /// **'結合'**
  String get mergeFrames;

  /// No description provided for @mergeFramesHint.
  ///
  /// In ja, this message translates to:
  /// **'Ctrl+クリックで複数選択し、隣接する枠を結合できます'**
  String get mergeFramesHint;

  /// No description provided for @framesSelectedCount.
  ///
  /// In ja, this message translates to:
  /// **'{count} 枠を選択中'**
  String framesSelectedCount(int count);

  /// No description provided for @splittingFrame.
  ///
  /// In ja, this message translates to:
  /// **'画像枠を分割しています'**
  String get splittingFrame;

  /// No description provided for @mergingFrames.
  ///
  /// In ja, this message translates to:
  /// **'画像枠を結合しています'**
  String get mergingFrames;

  /// No description provided for @cannotSplitFrame.
  ///
  /// In ja, this message translates to:
  /// **'画像枠の分割に失敗しました'**
  String get cannotSplitFrame;

  /// No description provided for @cannotMergeFrames.
  ///
  /// In ja, this message translates to:
  /// **'画像枠の結合に失敗しました'**
  String get cannotMergeFrames;

  /// No description provided for @heading.
  ///
  /// In ja, this message translates to:
  /// **'見出し'**
  String get heading;

  /// No description provided for @headingHint.
  ///
  /// In ja, this message translates to:
  /// **'例: {comment} {index}'**
  String headingHint(Object comment, Object index);

  /// No description provided for @headingSize.
  ///
  /// In ja, this message translates to:
  /// **'見出しのサイズ'**
  String get headingSize;

  /// No description provided for @zoomSource.
  ///
  /// In ja, this message translates to:
  /// **'拡大元'**
  String get zoomSource;

  /// No description provided for @noNormalFrame.
  ///
  /// In ja, this message translates to:
  /// **'通常の画像枠がありません'**
  String get noNormalFrame;

  /// No description provided for @zoomFrameHint.
  ///
  /// In ja, this message translates to:
  /// **'拡大する枠'**
  String get zoomFrameHint;

  /// No description provided for @roiHint.
  ///
  /// In ja, this message translates to:
  /// **'赤枠の内側で移動、辺や角で大きさを変えられます'**
  String get roiHint;

  /// No description provided for @assignment.
  ///
  /// In ja, this message translates to:
  /// **'割当: {name}'**
  String assignment(String name);

  /// No description provided for @fitFrame.
  ///
  /// In ja, this message translates to:
  /// **'合わせる'**
  String get fitFrame;

  /// No description provided for @shrink.
  ///
  /// In ja, this message translates to:
  /// **'縮小'**
  String get shrink;

  /// No description provided for @enlarge.
  ///
  /// In ja, this message translates to:
  /// **'拡大'**
  String get enlarge;

  /// No description provided for @textLabel.
  ///
  /// In ja, this message translates to:
  /// **'テキスト'**
  String get textLabel;

  /// No description provided for @textSize.
  ///
  /// In ja, this message translates to:
  /// **'文字サイズ'**
  String get textSize;

  /// No description provided for @frameWidth.
  ///
  /// In ja, this message translates to:
  /// **'枠の幅'**
  String get frameWidth;

  /// No description provided for @boxBorderColor.
  ///
  /// In ja, this message translates to:
  /// **'枠線の色'**
  String get boxBorderColor;

  /// No description provided for @textColor.
  ///
  /// In ja, this message translates to:
  /// **'文字の色'**
  String get textColor;

  /// No description provided for @zoomFrameColor.
  ///
  /// In ja, this message translates to:
  /// **'拡大枠の色'**
  String get zoomFrameColor;

  /// No description provided for @borderNone.
  ///
  /// In ja, this message translates to:
  /// **'なし'**
  String get borderNone;

  /// No description provided for @loadingLibraryImages.
  ///
  /// In ja, this message translates to:
  /// **'画像一覧を読み込んでいます'**
  String get loadingLibraryImages;

  /// No description provided for @openingResultEditor.
  ///
  /// In ja, this message translates to:
  /// **'結果レイアウトを開いています'**
  String get openingResultEditor;

  /// No description provided for @workingPleaseWait.
  ///
  /// In ja, this message translates to:
  /// **'処理中です…'**
  String get workingPleaseWait;

  /// No description provided for @borderBlack.
  ///
  /// In ja, this message translates to:
  /// **'黒'**
  String get borderBlack;

  /// No description provided for @borderGray.
  ///
  /// In ja, this message translates to:
  /// **'灰'**
  String get borderGray;

  /// No description provided for @borderRed.
  ///
  /// In ja, this message translates to:
  /// **'赤'**
  String get borderRed;

  /// No description provided for @borderBlue.
  ///
  /// In ja, this message translates to:
  /// **'青'**
  String get borderBlue;

  /// No description provided for @borderGreen.
  ///
  /// In ja, this message translates to:
  /// **'緑'**
  String get borderGreen;

  /// No description provided for @borderOrange.
  ///
  /// In ja, this message translates to:
  /// **'橙'**
  String get borderOrange;

  /// No description provided for @borderPurple.
  ///
  /// In ja, this message translates to:
  /// **'紫'**
  String get borderPurple;

  /// No description provided for @deleteThisText.
  ///
  /// In ja, this message translates to:
  /// **'このテキストを削除'**
  String get deleteThisText;

  /// No description provided for @textDragHint.
  ///
  /// In ja, this message translates to:
  /// **'枠の中をドラッグすると移動、辺や角で幅と高さを変えられます'**
  String get textDragHint;

  /// No description provided for @issueCount.
  ///
  /// In ja, this message translates to:
  /// **'{count} 件の不足'**
  String issueCount(int count);

  /// No description provided for @selectSlideHint.
  ///
  /// In ja, this message translates to:
  /// **'スライドを選ぶと、ここで編集できます'**
  String get selectSlideHint;

  /// No description provided for @slideOnlyEdit.
  ///
  /// In ja, this message translates to:
  /// **'このスライドだけの編集'**
  String get slideOnlyEdit;

  /// No description provided for @pageTitle.
  ///
  /// In ja, this message translates to:
  /// **'ページタイトル'**
  String get pageTitle;

  /// No description provided for @findingBody.
  ///
  /// In ja, this message translates to:
  /// **'見解・説明'**
  String get findingBody;

  /// No description provided for @deleteSelectedText.
  ///
  /// In ja, this message translates to:
  /// **'選択中のテキストを削除'**
  String get deleteSelectedText;

  /// No description provided for @inspectorHelp.
  ///
  /// In ja, this message translates to:
  /// **'タイトルと説明文はこのスライドだけに反映されます。画像の見出しは枠を選んで編集し、追加したテキストは枠の辺で幅を変えられます。'**
  String get inspectorHelp;

  /// No description provided for @thisSlideLayout.
  ///
  /// In ja, this message translates to:
  /// **'このスライドの並び'**
  String get thisSlideLayout;

  /// No description provided for @frameLayout.
  ///
  /// In ja, this message translates to:
  /// **'枠の並び'**
  String get frameLayout;

  /// No description provided for @imageSources.
  ///
  /// In ja, this message translates to:
  /// **'画像ソース'**
  String get imageSources;

  /// No description provided for @imageCount.
  ///
  /// In ja, this message translates to:
  /// **'{count} 枚'**
  String imageCount(int count);

  /// No description provided for @filterByName.
  ///
  /// In ja, this message translates to:
  /// **'名前で絞り込み'**
  String get filterByName;

  /// No description provided for @clearTray.
  ///
  /// In ja, this message translates to:
  /// **'トレイを空にする'**
  String get clearTray;

  /// No description provided for @addGroup.
  ///
  /// In ja, this message translates to:
  /// **'分類を追加'**
  String get addGroup;

  /// No description provided for @classifyByName.
  ///
  /// In ja, this message translates to:
  /// **'ファイル名で分類に振り分ける'**
  String get classifyByName;

  /// No description provided for @classifyPickedFiles.
  ///
  /// In ja, this message translates to:
  /// **'ファイルを選んで振り分け'**
  String get classifyPickedFiles;

  /// No description provided for @classifyClipboard.
  ///
  /// In ja, this message translates to:
  /// **'クリップボードを振り分け'**
  String get classifyClipboard;

  /// No description provided for @classifyWithAi.
  ///
  /// In ja, this message translates to:
  /// **'この一覧を AI で振り分け'**
  String get classifyWithAi;

  /// No description provided for @classifyWithCloud.
  ///
  /// In ja, this message translates to:
  /// **'クラウドAIへ渡す文を作る'**
  String get classifyWithCloud;

  /// No description provided for @removeSource.
  ///
  /// In ja, this message translates to:
  /// **'このソースを外す'**
  String get removeSource;

  /// No description provided for @movedToCatchAll.
  ///
  /// In ja, this message translates to:
  /// **'「{label}」の画像 {count} 枚を「{dest}」へ移しました'**
  String movedToCatchAll(String label, int count, String dest);

  /// No description provided for @importFromVtv.
  ///
  /// In ja, this message translates to:
  /// **'VTV から画像を取り込む'**
  String get importFromVtv;

  /// No description provided for @vtvHint.
  ///
  /// In ja, this message translates to:
  /// **'C:\\viscotech\\task のグループとタスクを指定します'**
  String get vtvHint;

  /// No description provided for @groupLabel.
  ///
  /// In ja, this message translates to:
  /// **'グループ'**
  String get groupLabel;

  /// No description provided for @taskLabel.
  ///
  /// In ja, this message translates to:
  /// **'タスク'**
  String get taskLabel;

  /// No description provided for @importAction.
  ///
  /// In ja, this message translates to:
  /// **'取り込む'**
  String get importAction;

  /// No description provided for @noImagesToClassify.
  ///
  /// In ja, this message translates to:
  /// **'分類する画像がありません'**
  String get noImagesToClassify;

  /// No description provided for @classifyingByPrefix.
  ///
  /// In ja, this message translates to:
  /// **'先頭の記号で分類しています。'**
  String get classifyingByPrefix;

  /// No description provided for @classifyingByName.
  ///
  /// In ja, this message translates to:
  /// **'ファイル名を分類しています。'**
  String get classifyingByName;

  /// No description provided for @classifyingByInstruction.
  ///
  /// In ja, this message translates to:
  /// **'指示に沿ってファイル名を分類しています。'**
  String get classifyingByInstruction;

  /// No description provided for @classifyingMissingName.
  ///
  /// In ja, this message translates to:
  /// **'分類名がファイル名に無い画像を見ています（{completed} / {total}）'**
  String classifyingMissingName(int completed, int total);

  /// No description provided for @classifyingProgress.
  ///
  /// In ja, this message translates to:
  /// **'指示に沿って分類しています（{completed} / {total}）'**
  String classifyingProgress(int completed, int total);

  /// No description provided for @classificationUnchanged.
  ///
  /// In ja, this message translates to:
  /// **'分類の変更はありません'**
  String get classificationUnchanged;

  /// No description provided for @classificationUpdated.
  ///
  /// In ja, this message translates to:
  /// **'{count} 枚の分類を更新しました'**
  String classificationUpdated(int count);

  /// No description provided for @classificationFailed.
  ///
  /// In ja, this message translates to:
  /// **'ファイル名の分類に失敗しました'**
  String get classificationFailed;

  /// No description provided for @noImagesToAdd.
  ///
  /// In ja, this message translates to:
  /// **'追加できる画像がありません'**
  String get noImagesToAdd;

  /// No description provided for @addedToGroups.
  ///
  /// In ja, this message translates to:
  /// **'{count} 枚を分類に追加しました'**
  String addedToGroups(int count);

  /// No description provided for @unclassifiedImages.
  ///
  /// In ja, this message translates to:
  /// **'分類できない画像が {count} 枚あります'**
  String unclassifiedImages(int count);

  /// No description provided for @unclassifiedHelp.
  ///
  /// In ja, this message translates to:
  /// **'ファイル名に分類名が含まれていません。追加先を選ぶか、これらの画像は追加しません。'**
  String get unclassifiedHelp;

  /// No description provided for @doNotAdd.
  ///
  /// In ja, this message translates to:
  /// **'追加しない'**
  String get doNotAdd;

  /// No description provided for @addToThisGroup.
  ///
  /// In ja, this message translates to:
  /// **'この分類に追加'**
  String get addToThisGroup;

  /// No description provided for @addedImages.
  ///
  /// In ja, this message translates to:
  /// **'{count} 枚を追加しました'**
  String addedImages(int count);

  /// No description provided for @folder.
  ///
  /// In ja, this message translates to:
  /// **'フォルダ'**
  String get folder;

  /// No description provided for @file.
  ///
  /// In ja, this message translates to:
  /// **'ファイル'**
  String get file;

  /// No description provided for @useAll.
  ///
  /// In ja, this message translates to:
  /// **'すべて使う'**
  String get useAll;

  /// No description provided for @clearAll.
  ///
  /// In ja, this message translates to:
  /// **'すべて外す'**
  String get clearAll;

  /// No description provided for @sameIndex.
  ///
  /// In ja, this message translates to:
  /// **'各コメントの同じ番目'**
  String get sameIndex;

  /// No description provided for @nthImage.
  ///
  /// In ja, this message translates to:
  /// **'{number}枚目'**
  String nthImage(int number);

  /// No description provided for @useOnly.
  ///
  /// In ja, this message translates to:
  /// **'だけ使う'**
  String get useOnly;

  /// No description provided for @useOnlyTooltip.
  ///
  /// In ja, this message translates to:
  /// **'この番目だけを使い、ほかは外します'**
  String get useOnlyTooltip;

  /// No description provided for @alsoUse.
  ///
  /// In ja, this message translates to:
  /// **'この番目も使う対象に加えます'**
  String get alsoUse;

  /// No description provided for @classifyInstruction.
  ///
  /// In ja, this message translates to:
  /// **'分類の指示'**
  String get classifyInstruction;

  /// No description provided for @howToSplit.
  ///
  /// In ja, this message translates to:
  /// **'どう分けるか'**
  String get howToSplit;

  /// No description provided for @splitHint.
  ///
  /// In ja, this message translates to:
  /// **'例: 先頭の記号（B や S）ごとに分ける'**
  String get splitHint;

  /// No description provided for @splitWithInstruction.
  ///
  /// In ja, this message translates to:
  /// **'この指示で振り分け'**
  String get splitWithInstruction;

  /// No description provided for @cloudClassify.
  ///
  /// In ja, this message translates to:
  /// **'クラウドAIで振り分け'**
  String get cloudClassify;

  /// No description provided for @cloudClassifyHelp.
  ///
  /// In ja, this message translates to:
  /// **'コピーした文をチャットAIに貼ってください。画像は渡しません。返ってきた番号と分類名を下へ貼ると、この一覧へ反映します。'**
  String get cloudClassifyHelp;

  /// No description provided for @cloudPromptCount.
  ///
  /// In ja, this message translates to:
  /// **'{count} 件のファイル名が入ります。分類名は番号で返してもらいます。'**
  String cloudPromptCount(int count);

  /// No description provided for @classifyChipPrefix.
  ///
  /// In ja, this message translates to:
  /// **'先頭の記号'**
  String get classifyChipPrefix;

  /// No description provided for @classifyChipPrefixInstruction.
  ///
  /// In ja, this message translates to:
  /// **'先頭の _ より前だけを分類名にする。_ が無ければ、拡張子を除いた名前にする。'**
  String get classifyChipPrefixInstruction;

  /// No description provided for @classifyChipWord.
  ///
  /// In ja, this message translates to:
  /// **'共通する語'**
  String get classifyChipWord;

  /// No description provided for @classifyChipWordInstruction.
  ///
  /// In ja, this message translates to:
  /// **'多くのファイル名に共通する短い語を分類名にする。連番や拡張子は分類名にしない。'**
  String get classifyChipWordInstruction;

  /// No description provided for @classifyChipExisting.
  ///
  /// In ja, this message translates to:
  /// **'今ある分類'**
  String get classifyChipExisting;

  /// No description provided for @classifyChipExistingInstruction.
  ///
  /// In ja, this message translates to:
  /// **'既存の分類名だけを使う。どれにも合わなければ その他。新しい分類名は作らない。'**
  String get classifyChipExistingInstruction;

  /// No description provided for @classifyChipComment.
  ///
  /// In ja, this message translates to:
  /// **'コメント'**
  String get classifyChipComment;

  /// No description provided for @classifyChipCommentInstruction.
  ///
  /// In ja, this message translates to:
  /// **'付いているコメントのまとまりで分ける。同じコメントは同じ分類名にする。分類名はコメントの中の短い語にし、コメント全文は使わない。コメントが無いファイルは その他。'**
  String get classifyChipCommentInstruction;

  /// No description provided for @widenTray.
  ///
  /// In ja, this message translates to:
  /// **'一覧を広げる'**
  String get widenTray;

  /// No description provided for @restoreTrayWidth.
  ///
  /// In ja, this message translates to:
  /// **'一覧の幅を戻す'**
  String get restoreTrayWidth;

  /// No description provided for @trayFullscreen.
  ///
  /// In ja, this message translates to:
  /// **'一覧を全画面にする'**
  String get trayFullscreen;

  /// No description provided for @trayExitFullscreen.
  ///
  /// In ja, this message translates to:
  /// **'全画面を閉じる'**
  String get trayExitFullscreen;

  /// No description provided for @copied.
  ///
  /// In ja, this message translates to:
  /// **'コピーしました'**
  String get copied;

  /// No description provided for @copyPrompt.
  ///
  /// In ja, this message translates to:
  /// **'文をコピー'**
  String get copyPrompt;

  /// No description provided for @aiReply.
  ///
  /// In ja, this message translates to:
  /// **'AIの返答'**
  String get aiReply;

  /// No description provided for @applyResult.
  ///
  /// In ja, this message translates to:
  /// **'この結果を反映'**
  String get applyResult;

  /// No description provided for @groupName.
  ///
  /// In ja, this message translates to:
  /// **'分類名'**
  String get groupName;

  /// No description provided for @groupNameHint.
  ///
  /// In ja, this message translates to:
  /// **'例: 傷'**
  String get groupNameHint;

  /// No description provided for @addImagesToGroup.
  ///
  /// In ja, this message translates to:
  /// **'この分類に画像を追加'**
  String get addImagesToGroup;

  /// No description provided for @addFiles.
  ///
  /// In ja, this message translates to:
  /// **'ファイルを追加'**
  String get addFiles;

  /// No description provided for @pasteClipboard.
  ///
  /// In ja, this message translates to:
  /// **'クリップボードから貼り付け'**
  String get pasteClipboard;

  /// No description provided for @deleteEmptyGroup.
  ///
  /// In ja, this message translates to:
  /// **'この分類を削除'**
  String get deleteEmptyGroup;

  /// No description provided for @deleteGroupMove.
  ///
  /// In ja, this message translates to:
  /// **'この分類を削除し、画像はその他へ移す'**
  String get deleteGroupMove;

  /// No description provided for @unusedImage.
  ///
  /// In ja, this message translates to:
  /// **'{name}（使わない）'**
  String unusedImage(String name);

  /// No description provided for @removeFromList.
  ///
  /// In ja, this message translates to:
  /// **'一覧から削除'**
  String get removeFromList;

  /// No description provided for @trayAddVtvTip.
  ///
  /// In ja, this message translates to:
  /// **'VTV のタスクから画像を取り込む（グループ・タスク番号を指定）'**
  String get trayAddVtvTip;

  /// No description provided for @trayAddFolderTip.
  ///
  /// In ja, this message translates to:
  /// **'フォルダ内の画像をまとめて取り込む'**
  String get trayAddFolderTip;

  /// No description provided for @trayAddFilesTip.
  ///
  /// In ja, this message translates to:
  /// **'画像ファイルを選んで取り込む'**
  String get trayAddFilesTip;

  /// No description provided for @trayAddTaskTip.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイル（.ziq など）から画像を取り込む'**
  String get trayAddTaskTip;

  /// No description provided for @trayAddTaskFile.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイル'**
  String get trayAddTaskFile;

  /// No description provided for @trayRemovedNotice.
  ///
  /// In ja, this message translates to:
  /// **'{name} を一覧から外しました'**
  String trayRemovedNotice(String name);

  /// No description provided for @stepLockedDocuments.
  ///
  /// In ja, this message translates to:
  /// **'先に案件フォルダを作成してください'**
  String get stepLockedDocuments;

  /// No description provided for @stepLockedCamera.
  ///
  /// In ja, this message translates to:
  /// **'先に表紙・機器を書き込んでください'**
  String get stepLockedCamera;

  /// No description provided for @stepLockedMaster.
  ///
  /// In ja, this message translates to:
  /// **'先にカメラ配置を書き込んでください'**
  String get stepLockedMaster;

  /// No description provided for @stepLockedExpand.
  ///
  /// In ja, this message translates to:
  /// **'先に「この型でスライドを展開」を実行してください'**
  String get stepLockedExpand;

  /// No description provided for @timelineSlideA11y.
  ///
  /// In ja, this message translates to:
  /// **'ページ {page}: {title}'**
  String timelineSlideA11y(int page, String title);

  /// No description provided for @emptyTrayHint.
  ///
  /// In ja, this message translates to:
  /// **'上のアイコンから\n画像を取り込みます'**
  String get emptyTrayHint;

  /// No description provided for @slides.
  ///
  /// In ja, this message translates to:
  /// **'スライド'**
  String get slides;

  /// No description provided for @notExpanded.
  ///
  /// In ja, this message translates to:
  /// **'まだ展開していません'**
  String get notExpanded;

  /// No description provided for @catchAll.
  ///
  /// In ja, this message translates to:
  /// **'その他'**
  String get catchAll;

  /// No description provided for @registeredImages.
  ///
  /// In ja, this message translates to:
  /// **'登録した画像'**
  String get registeredImages;

  /// No description provided for @slideOne.
  ///
  /// In ja, this message translates to:
  /// **'スライド1'**
  String get slideOne;

  /// No description provided for @fileBatchLabel.
  ///
  /// In ja, this message translates to:
  /// **'ファイル {count} 件'**
  String fileBatchLabel(int count);

  /// No description provided for @previewModeReal.
  ///
  /// In ja, this message translates to:
  /// **'実データプレビュー'**
  String get previewModeReal;

  /// No description provided for @previewModePartial.
  ///
  /// In ja, this message translates to:
  /// **'一部が実データ'**
  String get previewModePartial;

  /// No description provided for @previewModeProvisional.
  ///
  /// In ja, this message translates to:
  /// **'仮プレビュー'**
  String get previewModeProvisional;

  /// No description provided for @violationUnassigned.
  ///
  /// In ja, this message translates to:
  /// **'{name} に画像が割り当てられていません'**
  String violationUnassigned(String name);

  /// No description provided for @violationMissingAsset.
  ///
  /// In ja, this message translates to:
  /// **'{name} の画像ファイルが見つかりません'**
  String violationMissingAsset(String name);

  /// No description provided for @violationTextOverflow.
  ///
  /// In ja, this message translates to:
  /// **'{name} の文章が枠に入りきりません。縦幅を広げるか、文字を小さくしてください'**
  String violationTextOverflow(String name);

  /// No description provided for @violationOverlap.
  ///
  /// In ja, this message translates to:
  /// **'{name} が {other} と重なっています'**
  String violationOverlap(String name, String other);

  /// No description provided for @violationRoiUnmapped.
  ///
  /// In ja, this message translates to:
  /// **'拡大範囲を表示できません。拡大元の画像を割り当ててください'**
  String get violationRoiUnmapped;

  /// No description provided for @violationRoiConflict.
  ///
  /// In ja, this message translates to:
  /// **'同じ拡大画像に拡大範囲が複数あるため、表示していません'**
  String get violationRoiConflict;

  /// No description provided for @violationRoiOutOfBounds.
  ///
  /// In ja, this message translates to:
  /// **'拡大範囲が元画像の外にはみ出しています'**
  String get violationRoiOutOfBounds;

  /// No description provided for @violationInvalidImageSize.
  ///
  /// In ja, this message translates to:
  /// **'{name} の画像サイズを読み取れません'**
  String violationInvalidImageSize(String name);

  /// No description provided for @violationFrameTooSmall.
  ///
  /// In ja, this message translates to:
  /// **'{name} の枠が小さすぎます'**
  String violationFrameTooSmall(String name);

  /// No description provided for @violationOutsideSlide.
  ///
  /// In ja, this message translates to:
  /// **'{name} がスライドの外にはみ出しています'**
  String violationOutsideSlide(String name);

  /// No description provided for @violationNoRoom.
  ///
  /// In ja, this message translates to:
  /// **'{name} を置く余白が足りません'**
  String violationNoRoom(String name);

  /// No description provided for @violationWithMessage.
  ///
  /// In ja, this message translates to:
  /// **'{name}: {message}'**
  String violationWithMessage(String name, String message);

  /// No description provided for @creatingProject.
  ///
  /// In ja, this message translates to:
  /// **'新規プロジェクトを作成中'**
  String get creatingProject;

  /// No description provided for @cannotCreateProject.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを作れません'**
  String get cannotCreateProject;

  /// No description provided for @projectCreated.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを作成しました'**
  String get projectCreated;

  /// No description provided for @openingProject.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを開いています'**
  String get openingProject;

  /// No description provided for @projectOpened.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを開きました'**
  String get projectOpened;

  /// No description provided for @undoing.
  ///
  /// In ja, this message translates to:
  /// **'元に戻しています'**
  String get undoing;

  /// No description provided for @cannotUndo.
  ///
  /// In ja, this message translates to:
  /// **'操作を戻せません'**
  String get cannotUndo;

  /// No description provided for @undone.
  ///
  /// In ja, this message translates to:
  /// **'元に戻しました'**
  String get undone;

  /// No description provided for @redoing.
  ///
  /// In ja, this message translates to:
  /// **'やり直しています'**
  String get redoing;

  /// No description provided for @cannotRedo.
  ///
  /// In ja, this message translates to:
  /// **'操作をやり直せません'**
  String get cannotRedo;

  /// No description provided for @redone.
  ///
  /// In ja, this message translates to:
  /// **'やり直しました'**
  String get redone;

  /// No description provided for @saving.
  ///
  /// In ja, this message translates to:
  /// **'保存しています'**
  String get saving;

  /// No description provided for @saved.
  ///
  /// In ja, this message translates to:
  /// **'保存しました'**
  String get saved;

  /// No description provided for @noSlideSelected.
  ///
  /// In ja, this message translates to:
  /// **'スライドが選ばれていません'**
  String get noSlideSelected;

  /// No description provided for @updatingTemplate.
  ///
  /// In ja, this message translates to:
  /// **'型を更新しています'**
  String get updatingTemplate;

  /// No description provided for @cannotChangeTemplate.
  ///
  /// In ja, this message translates to:
  /// **'型の変更に失敗しました'**
  String get cannotChangeTemplate;

  /// No description provided for @templateUpdated.
  ///
  /// In ja, this message translates to:
  /// **'型を更新しました'**
  String get templateUpdated;

  /// No description provided for @updatingRoles.
  ///
  /// In ja, this message translates to:
  /// **'役割を更新しています'**
  String get updatingRoles;

  /// No description provided for @cannotChangeRoles.
  ///
  /// In ja, this message translates to:
  /// **'役割の変更に失敗しました'**
  String get cannotChangeRoles;

  /// No description provided for @cannotSaveTemplates.
  ///
  /// In ja, this message translates to:
  /// **'テンプレートの保存に失敗しました'**
  String get cannotSaveTemplates;

  /// No description provided for @registeringImages.
  ///
  /// In ja, this message translates to:
  /// **'画像を登録しています'**
  String get registeringImages;

  /// No description provided for @cannotRegisterImages.
  ///
  /// In ja, this message translates to:
  /// **'画像の登録に失敗しました'**
  String get cannotRegisterImages;

  /// No description provided for @registeredCount.
  ///
  /// In ja, this message translates to:
  /// **'{count} 件を登録しました'**
  String registeredCount(int count);

  /// No description provided for @selectImages.
  ///
  /// In ja, this message translates to:
  /// **'使う画像にチェックを入れてください'**
  String get selectImages;

  /// No description provided for @expandingSlides.
  ///
  /// In ja, this message translates to:
  /// **'スライドを展開しています'**
  String get expandingSlides;

  /// No description provided for @cannotExpand.
  ///
  /// In ja, this message translates to:
  /// **'展開に失敗しました'**
  String get cannotExpand;

  /// No description provided for @expandedSlides.
  ///
  /// In ja, this message translates to:
  /// **'{count} 枚のスライドに展開しました'**
  String expandedSlides(int count);

  /// No description provided for @showingSlide.
  ///
  /// In ja, this message translates to:
  /// **'スライドを表示しています'**
  String get showingSlide;

  /// No description provided for @cannotShowSlide.
  ///
  /// In ja, this message translates to:
  /// **'スライドを表示できません'**
  String get cannotShowSlide;

  /// No description provided for @updatingSlide.
  ///
  /// In ja, this message translates to:
  /// **'スライドを更新しています'**
  String get updatingSlide;

  /// No description provided for @cannotUpdateSlide.
  ///
  /// In ja, this message translates to:
  /// **'スライドの更新に失敗しました'**
  String get cannotUpdateSlide;

  /// No description provided for @updatingImageSize.
  ///
  /// In ja, this message translates to:
  /// **'画像の大きさを更新しています'**
  String get updatingImageSize;

  /// No description provided for @cannotChangeImageSize.
  ///
  /// In ja, this message translates to:
  /// **'画像の大きさの変更に失敗しました'**
  String get cannotChangeImageSize;

  /// No description provided for @exportingPptx.
  ///
  /// In ja, this message translates to:
  /// **'PPTX を書き出しています'**
  String get exportingPptx;

  /// No description provided for @cannotExportPptx.
  ///
  /// In ja, this message translates to:
  /// **'PPTX の書き出しに失敗しました'**
  String get cannotExportPptx;

  /// No description provided for @exportedPptx.
  ///
  /// In ja, this message translates to:
  /// **'PPTX を書き出しました: {path}'**
  String exportedPptx(String path);

  /// No description provided for @cannotRegisterAsAsset.
  ///
  /// In ja, this message translates to:
  /// **'この画像を素材として登録できませんでした'**
  String get cannotRegisterAsAsset;

  /// No description provided for @missingImageBody.
  ///
  /// In ja, this message translates to:
  /// **'画像の実体がありません'**
  String get missingImageBody;

  /// No description provided for @missingSource.
  ///
  /// In ja, this message translates to:
  /// **'ソースが見つかりません'**
  String get missingSource;

  /// No description provided for @missingTaskCatalog.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイルの一覧がありません'**
  String get missingTaskCatalog;

  /// No description provided for @missingVenv.
  ///
  /// In ja, this message translates to:
  /// **'Python 仮想環境が見つかりません。.venv を作ってください'**
  String get missingVenv;

  /// No description provided for @errGroupNameRequired.
  ///
  /// In ja, this message translates to:
  /// **'分類名を入力してください'**
  String get errGroupNameRequired;

  /// No description provided for @errLibraryMissing.
  ///
  /// In ja, this message translates to:
  /// **'画像の一覧が見つかりません'**
  String get errLibraryMissing;

  /// No description provided for @errDuplicateGroup.
  ///
  /// In ja, this message translates to:
  /// **'同じ名前の分類があります'**
  String get errDuplicateGroup;

  /// No description provided for @errCannotOpenProject.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを開けません'**
  String get errCannotOpenProject;

  /// No description provided for @errSaveFailed.
  ///
  /// In ja, this message translates to:
  /// **'保存に失敗しました'**
  String get errSaveFailed;

  /// No description provided for @errProjectNotReady.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトの準備が終わっていません'**
  String get errProjectNotReady;

  /// No description provided for @errEditorNotRunning.
  ///
  /// In ja, this message translates to:
  /// **'編集処理が起動していません'**
  String get errEditorNotRunning;

  /// No description provided for @errEditorTimeout.
  ///
  /// In ja, this message translates to:
  /// **'編集処理が応答しません'**
  String get errEditorTimeout;

  /// No description provided for @errEditorReply.
  ///
  /// In ja, this message translates to:
  /// **'編集処理の応答を読めません'**
  String get errEditorReply;

  /// No description provided for @errRoiAdd.
  ///
  /// In ja, this message translates to:
  /// **'ROI の追加に失敗しました'**
  String get errRoiAdd;

  /// No description provided for @errRoiLink.
  ///
  /// In ja, this message translates to:
  /// **'ROI の連動を変更できません'**
  String get errRoiLink;

  /// No description provided for @errRoiCopyId.
  ///
  /// In ja, this message translates to:
  /// **'複製した ROI の ID がありません'**
  String get errRoiCopyId;

  /// No description provided for @errRoiCopy.
  ///
  /// In ja, this message translates to:
  /// **'ROI の複製に失敗しました'**
  String get errRoiCopy;

  /// No description provided for @errRoiName.
  ///
  /// In ja, this message translates to:
  /// **'ROI の名前を保存できません'**
  String get errRoiName;

  /// No description provided for @errRoiUndo.
  ///
  /// In ja, this message translates to:
  /// **'ROI の操作を戻せません'**
  String get errRoiUndo;

  /// No description provided for @errRoiRedo.
  ///
  /// In ja, this message translates to:
  /// **'ROI の操作をやり直せません'**
  String get errRoiRedo;

  /// No description provided for @imageFileFilter.
  ///
  /// In ja, this message translates to:
  /// **'画像|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tif;*.tiff;*.webp|すべてのファイル|*.*'**
  String get imageFileFilter;

  /// No description provided for @errPickImage.
  ///
  /// In ja, this message translates to:
  /// **'画像を選択できません'**
  String get errPickImage;

  /// No description provided for @previewDialogTitle.
  ///
  /// In ja, this message translates to:
  /// **'プレビューを開く'**
  String get previewDialogTitle;

  /// No description provided for @previewFileFilter.
  ///
  /// In ja, this message translates to:
  /// **'PPTX と配置|*.pptx;*.json|PowerPoint|*.pptx|配置 JSON|*.json'**
  String get previewFileFilter;

  /// No description provided for @errPickFile.
  ///
  /// In ja, this message translates to:
  /// **'ファイルを選択できません'**
  String get errPickFile;

  /// No description provided for @taskFileFilter.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイル|*.ziq;*.zit;*.zii;*.zig;*.zia;*.zip|すべてのファイル|*.*'**
  String get taskFileFilter;

  /// No description provided for @errPickTask.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイルを選択できません'**
  String get errPickTask;

  /// No description provided for @errRegistrationResult.
  ///
  /// In ja, this message translates to:
  /// **'登録結果を読めません'**
  String get errRegistrationResult;

  /// No description provided for @errPickFolder.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを選択できません'**
  String get errPickFolder;

  /// No description provided for @errProjectFormat.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトの形式が違います'**
  String get errProjectFormat;

  /// No description provided for @errAddLayout.
  ///
  /// In ja, this message translates to:
  /// **'レイアウトを追加できません'**
  String get errAddLayout;

  /// No description provided for @errAddSlide.
  ///
  /// In ja, this message translates to:
  /// **'スライドを追加できません'**
  String get errAddSlide;

  /// No description provided for @errChangeSlideLayout.
  ///
  /// In ja, this message translates to:
  /// **'スライドのレイアウトを変更できません'**
  String get errChangeSlideLayout;

  /// No description provided for @errDeleteSlide.
  ///
  /// In ja, this message translates to:
  /// **'スライドを削除できません'**
  String get errDeleteSlide;

  /// No description provided for @errPreviewPptx.
  ///
  /// In ja, this message translates to:
  /// **'PPTX をプレビューできません'**
  String get errPreviewPptx;

  /// No description provided for @errRegisterList.
  ///
  /// In ja, this message translates to:
  /// **'一覧を登録できません'**
  String get errRegisterList;

  /// No description provided for @errSaveAssignment.
  ///
  /// In ja, this message translates to:
  /// **'割付ルールを保存できません'**
  String get errSaveAssignment;

  /// No description provided for @errReadCandidates.
  ///
  /// In ja, this message translates to:
  /// **'割付候補を読めません'**
  String get errReadCandidates;

  /// No description provided for @errSpreadSlides.
  ///
  /// In ja, this message translates to:
  /// **'スライドへ広げられません'**
  String get errSpreadSlides;

  /// No description provided for @errMakeCandidates.
  ///
  /// In ja, this message translates to:
  /// **'割付候補を作れません'**
  String get errMakeCandidates;

  /// No description provided for @errApplyCandidates.
  ///
  /// In ja, this message translates to:
  /// **'割付候補を採用できません'**
  String get errApplyCandidates;

  /// No description provided for @errApplyFinding.
  ///
  /// In ja, this message translates to:
  /// **'見解を反映できません'**
  String get errApplyFinding;

  /// No description provided for @errSavePageTitle.
  ///
  /// In ja, this message translates to:
  /// **'ページタイトルを保存できません'**
  String get errSavePageTitle;

  /// No description provided for @errCreateProject.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトを作成できません'**
  String get errCreateProject;

  /// No description provided for @errReadLayoutProposal.
  ///
  /// In ja, this message translates to:
  /// **'レイアウト案を読めません'**
  String get errReadLayoutProposal;

  /// No description provided for @errApplyLayoutProposal.
  ///
  /// In ja, this message translates to:
  /// **'レイアウト案を適用できません'**
  String get errApplyLayoutProposal;

  /// No description provided for @errCreateMasterRoi.
  ///
  /// In ja, this message translates to:
  /// **'マスター ROI を作れません'**
  String get errCreateMasterRoi;

  /// No description provided for @errExpandMasterRoi.
  ///
  /// In ja, this message translates to:
  /// **'マスター ROI を展開できません'**
  String get errExpandMasterRoi;

  /// No description provided for @errAddTable.
  ///
  /// In ja, this message translates to:
  /// **'表を追加できません'**
  String get errAddTable;

  /// No description provided for @errAddRow.
  ///
  /// In ja, this message translates to:
  /// **'行を追加できません'**
  String get errAddRow;

  /// No description provided for @errAddColumn.
  ///
  /// In ja, this message translates to:
  /// **'列を追加できません'**
  String get errAddColumn;

  /// No description provided for @errTransformFrame.
  ///
  /// In ja, this message translates to:
  /// **'画像枠を変形できません'**
  String get errTransformFrame;

  /// No description provided for @errArrangeZoom.
  ///
  /// In ja, this message translates to:
  /// **'拡大画像を並べられません'**
  String get errArrangeZoom;

  /// No description provided for @errAddFrame.
  ///
  /// In ja, this message translates to:
  /// **'画像枠を追加できません'**
  String get errAddFrame;

  /// No description provided for @errDeleteFrame.
  ///
  /// In ja, this message translates to:
  /// **'画像枠を削除できません'**
  String get errDeleteFrame;

  /// No description provided for @errSplitFrame.
  ///
  /// In ja, this message translates to:
  /// **'画像枠を分割できません'**
  String get errSplitFrame;

  /// No description provided for @errMergeFrames.
  ///
  /// In ja, this message translates to:
  /// **'画像枠を結合できません'**
  String get errMergeFrames;

  /// No description provided for @errChangeImageKind.
  ///
  /// In ja, this message translates to:
  /// **'画像の種類を変更できません'**
  String get errChangeImageKind;

  /// No description provided for @errCreateGroup.
  ///
  /// In ja, this message translates to:
  /// **'グループを作れません'**
  String get errCreateGroup;

  /// No description provided for @errAddToGroup.
  ///
  /// In ja, this message translates to:
  /// **'グループに加えられません'**
  String get errAddToGroup;

  /// No description provided for @errRemoveFromGroup.
  ///
  /// In ja, this message translates to:
  /// **'グループから外せません'**
  String get errRemoveFromGroup;

  /// No description provided for @errSaveCell.
  ///
  /// In ja, this message translates to:
  /// **'セルを保存できません'**
  String get errSaveCell;

  /// No description provided for @errRegisterImage.
  ///
  /// In ja, this message translates to:
  /// **'画像を登録できません'**
  String get errRegisterImage;

  /// No description provided for @errDeleteAssetRecord.
  ///
  /// In ja, this message translates to:
  /// **'素材の記録を削除できません'**
  String get errDeleteAssetRecord;

  /// No description provided for @errShareAsset.
  ///
  /// In ja, this message translates to:
  /// **'素材を共有できません'**
  String get errShareAsset;

  /// No description provided for @errAssignAsset.
  ///
  /// In ja, this message translates to:
  /// **'素材を割り当てられません'**
  String get errAssignAsset;

  /// No description provided for @errAssignImage.
  ///
  /// In ja, this message translates to:
  /// **'画像を割り当てられません'**
  String get errAssignImage;

  /// No description provided for @errUnassignImage.
  ///
  /// In ja, this message translates to:
  /// **'画像の割当を外せません'**
  String get errUnassignImage;

  /// No description provided for @errSaveNotePosition.
  ///
  /// In ja, this message translates to:
  /// **'注釈の位置を保存できません'**
  String get errSaveNotePosition;

  /// No description provided for @errResetNotePosition.
  ///
  /// In ja, this message translates to:
  /// **'注釈を自動位置へ戻せません'**
  String get errResetNotePosition;

  /// No description provided for @errSaveRoiNote.
  ///
  /// In ja, this message translates to:
  /// **'ROI の注釈を保存できません'**
  String get errSaveRoiNote;

  /// No description provided for @errDeleteRoi.
  ///
  /// In ja, this message translates to:
  /// **'ROI の削除に失敗しました'**
  String get errDeleteRoi;

  /// No description provided for @errSaveRoi.
  ///
  /// In ja, this message translates to:
  /// **'ROI の保存に失敗しました'**
  String get errSaveRoi;

  /// No description provided for @errClipboardEmpty.
  ///
  /// In ja, this message translates to:
  /// **'クリップボードに画像がありません'**
  String get errClipboardEmpty;

  /// No description provided for @errClipboardRead.
  ///
  /// In ja, this message translates to:
  /// **'クリップボードを読めません'**
  String get errClipboardRead;

  /// No description provided for @errFolderMissing.
  ///
  /// In ja, this message translates to:
  /// **'フォルダが見つかりません'**
  String get errFolderMissing;

  /// No description provided for @errFolderNoImages.
  ///
  /// In ja, this message translates to:
  /// **'フォルダ内に画像がありません'**
  String get errFolderNoImages;

  /// No description provided for @errNoImageFiles.
  ///
  /// In ja, this message translates to:
  /// **'画像ファイルがありません'**
  String get errNoImageFiles;

  /// No description provided for @errVtvRoot.
  ///
  /// In ja, this message translates to:
  /// **'VTVのtaskフォルダが見つかりません'**
  String get errVtvRoot;

  /// No description provided for @errVtvFolder.
  ///
  /// In ja, this message translates to:
  /// **'グループ {group}、タスク {task} の画像フォルダが見つかりません'**
  String errVtvFolder(String group, String task);

  /// No description provided for @errVtvNoImages.
  ///
  /// In ja, this message translates to:
  /// **'グループ {group}、タスク {task} に画像がありません'**
  String errVtvNoImages(String group, String task);

  /// No description provided for @errVtvImagesMissing.
  ///
  /// In ja, this message translates to:
  /// **'グループ {group}、タスク {task} の画像がありません'**
  String errVtvImagesMissing(String group, String task);

  /// No description provided for @errTaskMissing.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイルが見つかりません'**
  String get errTaskMissing;

  /// No description provided for @errTaskRead.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイルを読めません'**
  String get errTaskRead;

  /// No description provided for @errTaskCatalogTooBig.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイルの目録が大きすぎます'**
  String get errTaskCatalogTooBig;

  /// No description provided for @errEncryptedImage.
  ///
  /// In ja, this message translates to:
  /// **'暗号化された画像は読めません'**
  String get errEncryptedImage;

  /// No description provided for @errImageTooLarge.
  ///
  /// In ja, this message translates to:
  /// **'画像が大きすぎて読み込めません'**
  String get errImageTooLarge;

  /// No description provided for @errUnsupportedCompression.
  ///
  /// In ja, this message translates to:
  /// **'この圧縮形式の画像は読めません'**
  String get errUnsupportedCompression;

  /// No description provided for @errTaskImageMissing.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイル内の画像が見つかりません'**
  String get errTaskImageMissing;

  /// No description provided for @errExtractImage.
  ///
  /// In ja, this message translates to:
  /// **'画像を展開できません'**
  String get errExtractImage;

  /// No description provided for @errTaskUnsupported.
  ///
  /// In ja, this message translates to:
  /// **'このタスクファイルは読めません'**
  String get errTaskUnsupported;

  /// No description provided for @errTaskTruncated.
  ///
  /// In ja, this message translates to:
  /// **'タスクファイルが途中で切れています'**
  String get errTaskTruncated;

  /// No description provided for @errClassifyUnreadable.
  ///
  /// In ja, this message translates to:
  /// **'分類結果を読み取れませんでした'**
  String get errClassifyUnreadable;

  /// No description provided for @errClassifyLines.
  ///
  /// In ja, this message translates to:
  /// **'分類結果を読み取れませんでした。各行が「ファイル名 => 分類名」になっているか確認してください。'**
  String get errClassifyLines;

  /// No description provided for @errOllamaDown.
  ///
  /// In ja, this message translates to:
  /// **'Ollama が起動していません'**
  String get errOllamaDown;

  /// No description provided for @errOllamaTimeout.
  ///
  /// In ja, this message translates to:
  /// **'分類が時間内に終わりませんでした'**
  String get errOllamaTimeout;

  /// No description provided for @errOllamaNetwork.
  ///
  /// In ja, this message translates to:
  /// **'Ollama と通信できません'**
  String get errOllamaNetwork;

  /// No description provided for @errOllamaNoModel.
  ///
  /// In ja, this message translates to:
  /// **'Ollama にモデルがありません'**
  String get errOllamaNoModel;

  /// No description provided for @errOllamaBadResponse.
  ///
  /// In ja, this message translates to:
  /// **'Ollama の応答が不正です'**
  String get errOllamaBadResponse;

  /// No description provided for @errElementShape.
  ///
  /// In ja, this message translates to:
  /// **'element がオブジェクトではない'**
  String get errElementShape;

  /// No description provided for @errJsonObject.
  ///
  /// In ja, this message translates to:
  /// **'JSON オブジェクトではない'**
  String get errJsonObject;

  /// No description provided for @errTableRows.
  ///
  /// In ja, this message translates to:
  /// **'tableRows が配列ではない'**
  String get errTableRows;

  /// No description provided for @errLineEnd.
  ///
  /// In ja, this message translates to:
  /// **'線の端がオブジェクトではない'**
  String get errLineEnd;

  /// No description provided for @evalSectionTitle.
  ///
  /// In ja, this message translates to:
  /// **'評価依頼書'**
  String get evalSectionTitle;

  /// No description provided for @evalSectionBody.
  ///
  /// In ja, this message translates to:
  /// **'評価依頼書をクリップボードにコピーしてから読み込みます。フォルダを作ったあと、用紙の縦横を選んでプロジェクトを作成します。'**
  String get evalSectionBody;

  /// No description provided for @evalReadClipboard.
  ///
  /// In ja, this message translates to:
  /// **'クリップボードから読み込む'**
  String get evalReadClipboard;

  /// No description provided for @evalReadAgain.
  ///
  /// In ja, this message translates to:
  /// **'読み直す'**
  String get evalReadAgain;

  /// No description provided for @evalClipboardEmpty.
  ///
  /// In ja, this message translates to:
  /// **'クリップボードに文字がありません'**
  String get evalClipboardEmpty;

  /// No description provided for @evalUnreadable.
  ///
  /// In ja, this message translates to:
  /// **'評価依頼書を読み取れません。案件No、正式案件名、正式取引先名、正式取引担当者名を確認してください。'**
  String get evalUnreadable;

  /// No description provided for @evalDealNo.
  ///
  /// In ja, this message translates to:
  /// **'案件No'**
  String get evalDealNo;

  /// No description provided for @evalAccount.
  ///
  /// In ja, this message translates to:
  /// **'取引先'**
  String get evalAccount;

  /// No description provided for @evalProject.
  ///
  /// In ja, this message translates to:
  /// **'案件名'**
  String get evalProject;

  /// No description provided for @evalContact.
  ///
  /// In ja, this message translates to:
  /// **'担当者'**
  String get evalContact;

  /// No description provided for @evalFolder.
  ///
  /// In ja, this message translates to:
  /// **'フォルダ'**
  String get evalFolder;

  /// No description provided for @evalReportName.
  ///
  /// In ja, this message translates to:
  /// **'レポート名'**
  String get evalReportName;

  /// No description provided for @evalCreateFolder.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを作成'**
  String get evalCreateFolder;

  /// No description provided for @evalCreatingFolder.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを作成しています'**
  String get evalCreatingFolder;

  /// No description provided for @evalFolderCreated.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを作成しました。'**
  String get evalFolderCreated;

  /// No description provided for @evalFilesRenamed.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを作成し、選んだ向きの評価レポートと機器リストの名前を変えました。'**
  String get evalFilesRenamed;

  /// No description provided for @evalFolderExists.
  ///
  /// In ja, this message translates to:
  /// **'この案件のフォルダは既にあります。選んだ向きの評価レポートと機器リストの名前を変えました。'**
  String get evalFolderExists;

  /// No description provided for @evalOverwriteTitle.
  ///
  /// In ja, this message translates to:
  /// **'同じ案件のフォルダがあります'**
  String get evalOverwriteTitle;

  /// No description provided for @evalOverwriteBody.
  ///
  /// In ja, this message translates to:
  /// **'既に同じ評価依頼書のフォルダがあります。\n\n上書きする: 選んだ用紙・型でフォルダを作り直します。\n既存を使う: 評価レポートをバックアップし、フォルダ内の用紙・型を読んで続行します。'**
  String get evalOverwriteBody;

  /// No description provided for @evalOverwrite.
  ///
  /// In ja, this message translates to:
  /// **'上書きする'**
  String get evalOverwrite;

  /// No description provided for @evalUseExisting.
  ///
  /// In ja, this message translates to:
  /// **'既存を使う'**
  String get evalUseExisting;

  /// No description provided for @evalOpeningExisting.
  ///
  /// In ja, this message translates to:
  /// **'既存フォルダを開いています'**
  String get evalOpeningExisting;

  /// No description provided for @evalFolderOverwritten.
  ///
  /// In ja, this message translates to:
  /// **'既存フォルダを上書きし、選んだ用紙・型で新規作成しました。'**
  String get evalFolderOverwritten;

  /// No description provided for @evalFolderReused.
  ///
  /// In ja, this message translates to:
  /// **'既存フォルダを開き、評価レポートのバックアップを取りました。用紙・型はフォルダの内容に合わせています。'**
  String get evalFolderReused;

  /// No description provided for @evalChooseOrientation.
  ///
  /// In ja, this message translates to:
  /// **'評価レポートの縦か横を選んでから作成してください。'**
  String get evalChooseOrientation;

  /// No description provided for @evalReportFileMissing.
  ///
  /// In ja, this message translates to:
  /// **'選んだ向きの評価レポート、または機器リストが見つかりません。'**
  String get evalReportFileMissing;

  /// No description provided for @evalRootMissing.
  ///
  /// In ja, this message translates to:
  /// **'評価フォルダの保存先が見つかりません'**
  String get evalRootMissing;

  /// No description provided for @evalTemplateMissing.
  ///
  /// In ja, this message translates to:
  /// **'ひな形フォルダが見つかりません'**
  String get evalTemplateMissing;

  /// No description provided for @evalCreateFailed.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを作成できませんでした'**
  String get evalCreateFailed;

  /// No description provided for @evalCreateInFolder.
  ///
  /// In ja, this message translates to:
  /// **'表紙を記入して進む'**
  String get evalCreateInFolder;

  /// No description provided for @evalPreparedHint.
  ///
  /// In ja, this message translates to:
  /// **'次へで表紙と機器リストを書きます。'**
  String get evalPreparedHint;

  /// No description provided for @documentsTitle.
  ///
  /// In ja, this message translates to:
  /// **'表紙と機器リスト'**
  String get documentsTitle;

  /// No description provided for @documentsBody.
  ///
  /// In ja, this message translates to:
  /// **'表紙と評価結果を確認して書き、続けて機器リストとカメラ視野を評価レポートに記入します。'**
  String get documentsBody;

  /// No description provided for @documentsMissing.
  ///
  /// In ja, this message translates to:
  /// **'先に案件のフォルダを作ってください。'**
  String get documentsMissing;

  /// No description provided for @cameraMissing.
  ///
  /// In ja, this message translates to:
  /// **'先に表紙と機器リストを書いてください。'**
  String get cameraMissing;

  /// No description provided for @coverTitle.
  ///
  /// In ja, this message translates to:
  /// **'表紙と評価結果'**
  String get coverTitle;

  /// No description provided for @coverBody.
  ///
  /// In ja, this message translates to:
  /// **'依頼書の内容を確認して、表紙と評価結果のスライドに書き込みます。評価結果と見解は空欄のままにして、あとから書けます。'**
  String get coverBody;

  /// No description provided for @coverSectionCover.
  ///
  /// In ja, this message translates to:
  /// **'表紙'**
  String get coverSectionCover;

  /// No description provided for @coverSectionWork.
  ///
  /// In ja, this message translates to:
  /// **'作業情報'**
  String get coverSectionWork;

  /// No description provided for @coverSectionResult.
  ///
  /// In ja, this message translates to:
  /// **'評価結果'**
  String get coverSectionResult;

  /// No description provided for @coverAccount.
  ///
  /// In ja, this message translates to:
  /// **'取引先'**
  String get coverAccount;

  /// No description provided for @coverContact.
  ///
  /// In ja, this message translates to:
  /// **'担当者'**
  String get coverContact;

  /// No description provided for @coverProject.
  ///
  /// In ja, this message translates to:
  /// **'案件名'**
  String get coverProject;

  /// No description provided for @coverEdition.
  ///
  /// In ja, this message translates to:
  /// **'版'**
  String get coverEdition;

  /// No description provided for @coverCreated.
  ///
  /// In ja, this message translates to:
  /// **'初版作成日'**
  String get coverCreated;

  /// No description provided for @coverUpdated.
  ///
  /// In ja, this message translates to:
  /// **'最終更新日'**
  String get coverUpdated;

  /// No description provided for @coverProduct.
  ///
  /// In ja, this message translates to:
  /// **'製品名称'**
  String get coverProduct;

  /// No description provided for @coverSize.
  ///
  /// In ja, this message translates to:
  /// **'製品サイズ'**
  String get coverSize;

  /// No description provided for @coverInspection.
  ///
  /// In ja, this message translates to:
  /// **'検査項目'**
  String get coverInspection;

  /// No description provided for @coverResult.
  ///
  /// In ja, this message translates to:
  /// **'評価結果'**
  String get coverResult;

  /// No description provided for @coverOpinion.
  ///
  /// In ja, this message translates to:
  /// **'見解'**
  String get coverOpinion;

  /// No description provided for @coverWrite.
  ///
  /// In ja, this message translates to:
  /// **'書き込んで進む'**
  String get coverWrite;

  /// No description provided for @coverWritten.
  ///
  /// In ja, this message translates to:
  /// **'表紙と評価結果を評価レポートに記入しました。'**
  String get coverWritten;

  /// No description provided for @coverRequired.
  ///
  /// In ja, this message translates to:
  /// **'取引先、担当者、案件名を入力してください。'**
  String get coverRequired;

  /// No description provided for @coverWriting.
  ///
  /// In ja, this message translates to:
  /// **'表紙と評価結果を書き込んでいます'**
  String get coverWriting;

  /// No description provided for @coverWriteFailed.
  ///
  /// In ja, this message translates to:
  /// **'表紙を書き込めませんでした'**
  String get coverWriteFailed;

  /// No description provided for @equipmentWriting.
  ///
  /// In ja, this message translates to:
  /// **'機器リストとカメラ視野を書き込んでいます'**
  String get equipmentWriting;

  /// No description provided for @equipmentWriteFailed.
  ///
  /// In ja, this message translates to:
  /// **'機器リストを書き込めませんでした'**
  String get equipmentWriteFailed;

  /// No description provided for @equipmentXlsmMissing.
  ///
  /// In ja, this message translates to:
  /// **'機器リストの xlsm が見つかりません'**
  String get equipmentXlsmMissing;

  /// No description provided for @evalChooseOtherFolder.
  ///
  /// In ja, this message translates to:
  /// **'別のフォルダを選ぶ'**
  String get evalChooseOtherFolder;

  /// No description provided for @evalChooseFolderNeedRequest.
  ///
  /// In ja, this message translates to:
  /// **'先に依頼書を読み込むか、評価依頼書.txt のある案件フォルダを選んでください。'**
  String get evalChooseFolderNeedRequest;

  /// No description provided for @documentsEditEquipment.
  ///
  /// In ja, this message translates to:
  /// **'機器リストを編集'**
  String get documentsEditEquipment;

  /// No description provided for @documentsOpenFolder.
  ///
  /// In ja, this message translates to:
  /// **'フォルダを開く'**
  String get documentsOpenFolder;

  /// No description provided for @documentsOpenFailed.
  ///
  /// In ja, this message translates to:
  /// **'ファイルまたはフォルダを開けませんでした'**
  String get documentsOpenFailed;

  /// No description provided for @coverPreviewTitle.
  ///
  /// In ja, this message translates to:
  /// **'表紙のイメージ（実際のスライドとは異なります）'**
  String get coverPreviewTitle;

  /// No description provided for @evalDestination.
  ///
  /// In ja, this message translates to:
  /// **'保存先'**
  String get evalDestination;

  /// No description provided for @settingsTooltip.
  ///
  /// In ja, this message translates to:
  /// **'既定のフォルダとテンプレート'**
  String get settingsTooltip;

  /// No description provided for @settingsTitle.
  ///
  /// In ja, this message translates to:
  /// **'保存先とひな形の設定'**
  String get settingsTitle;

  /// No description provided for @settingsBody.
  ///
  /// In ja, this message translates to:
  /// **'このPCでの標準の保存先やひな形を決めます。空欄の項目は下に示す標準の場所を使います。「参照」で変更し、「保存」すると次回からも使います。'**
  String get settingsBody;

  /// No description provided for @settingsCaseRoot.
  ///
  /// In ja, this message translates to:
  /// **'案件フォルダの作成先'**
  String get settingsCaseRoot;

  /// No description provided for @settingsCaseRootHint.
  ///
  /// In ja, this message translates to:
  /// **'評価レポート一式の案件フォルダを作る場所です。空欄なら、このPCの「ドキュメント\\01_評価」を使います。下の行が現在の標準パスです。'**
  String get settingsCaseRootHint;

  /// No description provided for @settingsMasterFolder.
  ///
  /// In ja, this message translates to:
  /// **'ひな形フォルダ'**
  String get settingsMasterFolder;

  /// No description provided for @settingsMasterFolderHint.
  ///
  /// In ja, this message translates to:
  /// **'新しい案件を作るときにコピーするひな形です。空欄なら、作成先の中で名前が「●新規フォルダ」で始まるフォルダを使います。'**
  String get settingsMasterFolderHint;

  /// No description provided for @settingsLandscapePptx.
  ///
  /// In ja, this message translates to:
  /// **'評価レポート 横のテンプレート'**
  String get settingsLandscapePptx;

  /// No description provided for @settingsPortraitPptx.
  ///
  /// In ja, this message translates to:
  /// **'評価レポート 縦のテンプレート'**
  String get settingsPortraitPptx;

  /// No description provided for @settingsTemplateHint.
  ///
  /// In ja, this message translates to:
  /// **'空欄のときは、アプリに同梱されたテンプレートを使います。'**
  String get settingsTemplateHint;

  /// No description provided for @settingsBrowse.
  ///
  /// In ja, this message translates to:
  /// **'参照'**
  String get settingsBrowse;

  /// No description provided for @settingsUseDefault.
  ///
  /// In ja, this message translates to:
  /// **'標準に戻す'**
  String get settingsUseDefault;

  /// No description provided for @settingsSave.
  ///
  /// In ja, this message translates to:
  /// **'保存'**
  String get settingsSave;

  /// No description provided for @settingsPathMissing.
  ///
  /// In ja, this message translates to:
  /// **'指定したフォルダが見つかりません'**
  String get settingsPathMissing;

  /// No description provided for @settingsFileMissing.
  ///
  /// In ja, this message translates to:
  /// **'指定したテンプレートが見つかりません'**
  String get settingsFileMissing;

  /// No description provided for @settingsSvgRoot.
  ///
  /// In ja, this message translates to:
  /// **'部品図フォルダ（svg_cache）'**
  String get settingsSvgRoot;

  /// No description provided for @settingsSvgRootHint.
  ///
  /// In ja, this message translates to:
  /// **'オフライン時に使う部品図フォルダです。空欄のときは、初めて使うときにフォルダを選びます。'**
  String get settingsSvgRootHint;

  /// No description provided for @settingsSvgSource.
  ///
  /// In ja, this message translates to:
  /// **'部品図の参照元'**
  String get settingsSvgSource;

  /// No description provided for @settingsSvgOnline.
  ///
  /// In ja, this message translates to:
  /// **'オンライン List'**
  String get settingsSvgOnline;

  /// No description provided for @settingsSvgOffline.
  ///
  /// In ja, this message translates to:
  /// **'オフライン フォルダ'**
  String get settingsSvgOffline;

  /// No description provided for @settingsSvgListHint.
  ///
  /// In ja, this message translates to:
  /// **'組織の SharePoint「テンプレート図形」List をマスターにします。サイト URL と List ID を入れてから同期すると、このPCにキャッシュします。個人用の OneDrive サイトは使わないでください。'**
  String get settingsSvgListHint;

  /// No description provided for @settingsSvgListSite.
  ///
  /// In ja, this message translates to:
  /// **'List のサイト URL'**
  String get settingsSvgListSite;

  /// No description provided for @settingsSvgListSiteHint.
  ///
  /// In ja, this message translates to:
  /// **'例: https://例.sharepoint.com/sites/部署名（組織のサイト。空欄のままだと同期できません）'**
  String get settingsSvgListSiteHint;

  /// No description provided for @settingsSvgListId.
  ///
  /// In ja, this message translates to:
  /// **'List ID（GUID）'**
  String get settingsSvgListId;

  /// No description provided for @settingsSvgListIdHint.
  ///
  /// In ja, this message translates to:
  /// **'List の GUID。SharePoint の List 設定から確認します。空欄のままだと同期できません。'**
  String get settingsSvgListIdHint;

  /// No description provided for @settingsSvgClientId.
  ///
  /// In ja, this message translates to:
  /// **'アプリ ID（クライアント ID）'**
  String get settingsSvgClientId;

  /// No description provided for @settingsSvgClientIdHint.
  ///
  /// In ja, this message translates to:
  /// **'Entra のアプリ登録にあるアプリケーション ID。リダイレクト URI は http://localhost、SharePoint の委任アクセス許可は AllSites.Read。'**
  String get settingsSvgClientIdHint;

  /// No description provided for @settingsSvgClientIdRequired.
  ///
  /// In ja, this message translates to:
  /// **'自社の Entra アプリ ID を入力してください。31359c7f-… の PnP 共通アプリは Microsoft が削除したため使えません。'**
  String get settingsSvgClientIdRequired;

  /// No description provided for @settingsSvgAuthMode.
  ///
  /// In ja, this message translates to:
  /// **'接続方式'**
  String get settingsSvgAuthMode;

  /// No description provided for @settingsSvgAuthWebLogin.
  ///
  /// In ja, this message translates to:
  /// **'WebLogin'**
  String get settingsSvgAuthWebLogin;

  /// No description provided for @settingsSvgAuthWebLoginHint.
  ///
  /// In ja, this message translates to:
  /// **'サインイン窓で普段どおり Microsoft にサインインします。管理者の許可は不要です。'**
  String get settingsSvgAuthWebLoginHint;

  /// No description provided for @settingsSvgAuthInteractive.
  ///
  /// In ja, this message translates to:
  /// **'Interactive'**
  String get settingsSvgAuthInteractive;

  /// No description provided for @settingsSvgAuthInteractiveHint.
  ///
  /// In ja, this message translates to:
  /// **'自社の Entra アプリ ID で接続します。管理者の許可が必要なことがあります。'**
  String get settingsSvgAuthInteractiveHint;

  /// No description provided for @settingsSvgUseWebLogin.
  ///
  /// In ja, this message translates to:
  /// **'アプリ登録では接続できません。接続方式を WebLogin に切り替えて、もう一度リスト更新を押してください。'**
  String get settingsSvgUseWebLogin;

  /// No description provided for @settingsSvgPnpMissing.
  ///
  /// In ja, this message translates to:
  /// **'PnP.PowerShell が入っていません。自動ではインストールしません。'**
  String get settingsSvgPnpMissing;

  /// No description provided for @settingsSvgPnpWebLoginUnavailable.
  ///
  /// In ja, this message translates to:
  /// **'インストール済みの PnP.PowerShell では WebLogin が使えません。自動では更新しません。'**
  String get settingsSvgPnpWebLoginUnavailable;

  /// No description provided for @settingsSvgListRequired.
  ///
  /// In ja, this message translates to:
  /// **'List のサイト URL と List ID を入力してください。'**
  String get settingsSvgListRequired;

  /// No description provided for @settingsSvgCache.
  ///
  /// In ja, this message translates to:
  /// **'同期キャッシュ先'**
  String get settingsSvgCache;

  /// No description provided for @settingsSvgCacheHint.
  ///
  /// In ja, this message translates to:
  /// **'同期した部品図の保存先です。空欄ならアプリのデータフォルダ内の svg_cache を使います。下の行が現在の標準パスです。'**
  String get settingsSvgCacheHint;

  /// No description provided for @settingsSvgSync.
  ///
  /// In ja, this message translates to:
  /// **'リスト更新'**
  String get settingsSvgSync;

  /// No description provided for @settingsSvgSyncing.
  ///
  /// In ja, this message translates to:
  /// **'図形を取得しています。終わるまで数分かかることがあります。この画面は開いたままにしてください。'**
  String get settingsSvgSyncing;

  /// No description provided for @settingsSvgSyncProgressPrepare.
  ///
  /// In ja, this message translates to:
  /// **'図の一覧を確認しています… {percent}%（{done} / {total}）'**
  String settingsSvgSyncProgressPrepare(int percent, int done, int total);

  /// No description provided for @settingsSvgSyncProgressDownload.
  ///
  /// In ja, this message translates to:
  /// **'図形を取得しています… {percent}%（{done} / {total}）。この画面は開いたままにしてください。'**
  String settingsSvgSyncProgressDownload(int percent, int done, int total);

  /// No description provided for @settingsSvgSyncDone.
  ///
  /// In ja, this message translates to:
  /// **'リストを更新しました'**
  String get settingsSvgSyncDone;

  /// No description provided for @settingsSvgSyncFailed.
  ///
  /// In ja, this message translates to:
  /// **'リストの更新に失敗しました'**
  String get settingsSvgSyncFailed;

  /// No description provided for @settingsSvgChecking.
  ///
  /// In ja, this message translates to:
  /// **'差分を確認しています。サインイン窓が開いたら、普段どおり Microsoft にサインインしてください。'**
  String get settingsSvgChecking;

  /// No description provided for @settingsSvgSignInFailed.
  ///
  /// In ja, this message translates to:
  /// **'Microsoft へのサインインが完了しませんでした。開いたブラウザでサインインしてから、もう一度リスト更新を押してください。'**
  String get settingsSvgSignInFailed;

  /// No description provided for @settingsSvgUpdateTitle.
  ///
  /// In ja, this message translates to:
  /// **'リストの更新'**
  String get settingsSvgUpdateTitle;

  /// No description provided for @settingsSvgUpdateBody.
  ///
  /// In ja, this message translates to:
  /// **'SharePoint のリストとキャッシュに次の差分があります。更新しますか？'**
  String get settingsSvgUpdateBody;

  /// No description provided for @settingsSvgUpdateNone.
  ///
  /// In ja, this message translates to:
  /// **'リストとキャッシュに差分はありません。'**
  String get settingsSvgUpdateNone;

  /// No description provided for @settingsSvgUpdateConfirm.
  ///
  /// In ja, this message translates to:
  /// **'キャッシュを更新'**
  String get settingsSvgUpdateConfirm;

  /// No description provided for @settingsSvgAdded.
  ///
  /// In ja, this message translates to:
  /// **'追加 ({count})'**
  String settingsSvgAdded(int count);

  /// No description provided for @settingsSvgChanged.
  ///
  /// In ja, this message translates to:
  /// **'変更 ({count})'**
  String settingsSvgChanged(int count);

  /// No description provided for @settingsSvgRemoved.
  ///
  /// In ja, this message translates to:
  /// **'削除 ({count})'**
  String settingsSvgRemoved(int count);

  /// No description provided for @settingsSvgUpdateBadge.
  ///
  /// In ja, this message translates to:
  /// **'リストに更新があります'**
  String get settingsSvgUpdateBadge;

  /// No description provided for @settingsSvgMoreItems.
  ///
  /// In ja, this message translates to:
  /// **'ほか {count} 件'**
  String settingsSvgMoreItems(int count);

  /// No description provided for @settingsLayoutColors.
  ///
  /// In ja, this message translates to:
  /// **'レイアウトの色'**
  String get settingsLayoutColors;

  /// No description provided for @settingsLayoutColorsHint.
  ///
  /// In ja, this message translates to:
  /// **'色見本から選ぶか、カラーマップで指定します。「標準に戻す」で初期色に戻します。'**
  String get settingsLayoutColorsHint;

  /// No description provided for @settingsDimColor.
  ///
  /// In ja, this message translates to:
  /// **'寸法線'**
  String get settingsDimColor;

  /// No description provided for @settingsAxisColor.
  ///
  /// In ja, this message translates to:
  /// **'光軸・カメララベル'**
  String get settingsAxisColor;

  /// No description provided for @settingsLightLabelColor.
  ///
  /// In ja, this message translates to:
  /// **'照明ラベル'**
  String get settingsLightLabelColor;

  /// No description provided for @settingsColorInvalid.
  ///
  /// In ja, this message translates to:
  /// **'色は #RRGGBB の形式で入力してください'**
  String get settingsColorInvalid;

  /// No description provided for @settingsColorMap.
  ///
  /// In ja, this message translates to:
  /// **'カラーマップ'**
  String get settingsColorMap;

  /// No description provided for @settingsColorMapTitle.
  ///
  /// In ja, this message translates to:
  /// **'色を選ぶ'**
  String get settingsColorMapTitle;

  /// No description provided for @pptxFileFilter.
  ///
  /// In ja, this message translates to:
  /// **'PowerPoint (*.pptx)|*.pptx'**
  String get pptxFileFilter;

  /// No description provided for @layoutButton.
  ///
  /// In ja, this message translates to:
  /// **'カメラレイアウト'**
  String get layoutButton;

  /// No description provided for @layoutTitle.
  ///
  /// In ja, this message translates to:
  /// **'カメラレイアウト'**
  String get layoutTitle;

  /// No description provided for @layoutStages.
  ///
  /// In ja, this message translates to:
  /// **'ステージ'**
  String get layoutStages;

  /// No description provided for @layoutPattern.
  ///
  /// In ja, this message translates to:
  /// **'配置パターン'**
  String get layoutPattern;

  /// No description provided for @layoutSpacing.
  ///
  /// In ja, this message translates to:
  /// **'間隔 mm'**
  String get layoutSpacing;

  /// No description provided for @layoutSpacingHint.
  ///
  /// In ja, this message translates to:
  /// **'空欄は自動（最大幅+20）'**
  String get layoutSpacingHint;

  /// No description provided for @layoutAngles.
  ///
  /// In ja, this message translates to:
  /// **'角度（空欄は既定）'**
  String get layoutAngles;

  /// No description provided for @layoutViewFront.
  ///
  /// In ja, this message translates to:
  /// **'正面図（側面図）'**
  String get layoutViewFront;

  /// No description provided for @layoutViewTop.
  ///
  /// In ja, this message translates to:
  /// **'平面図（上から）'**
  String get layoutViewTop;

  /// No description provided for @layoutViewRear.
  ///
  /// In ja, this message translates to:
  /// **'背面図'**
  String get layoutViewRear;

  /// No description provided for @layoutShowLwd.
  ///
  /// In ja, this message translates to:
  /// **'LWD を表示'**
  String get layoutShowLwd;

  /// No description provided for @layoutShowWd.
  ///
  /// In ja, this message translates to:
  /// **'WD を表示'**
  String get layoutShowWd;

  /// No description provided for @layoutWorkWidth.
  ///
  /// In ja, this message translates to:
  /// **'ワーク幅 mm'**
  String get layoutWorkWidth;

  /// No description provided for @layoutCameras.
  ///
  /// In ja, this message translates to:
  /// **'カメラ'**
  String get layoutCameras;

  /// No description provided for @layoutLights.
  ///
  /// In ja, this message translates to:
  /// **'照明'**
  String get layoutLights;

  /// No description provided for @layoutId.
  ///
  /// In ja, this message translates to:
  /// **'ID'**
  String get layoutId;

  /// No description provided for @layoutCameraModel.
  ///
  /// In ja, this message translates to:
  /// **'カメラ型式'**
  String get layoutCameraModel;

  /// No description provided for @layoutLensModel.
  ///
  /// In ja, this message translates to:
  /// **'レンズ型式'**
  String get layoutLensModel;

  /// No description provided for @layoutTilt.
  ///
  /// In ja, this message translates to:
  /// **'角度°'**
  String get layoutTilt;

  /// No description provided for @layoutWd.
  ///
  /// In ja, this message translates to:
  /// **'WD mm'**
  String get layoutWd;

  /// No description provided for @layoutOffsetX.
  ///
  /// In ja, this message translates to:
  /// **'位置X mm'**
  String get layoutOffsetX;

  /// No description provided for @layoutOrientation.
  ///
  /// In ja, this message translates to:
  /// **'向き'**
  String get layoutOrientation;

  /// No description provided for @layoutOrientationNormal.
  ///
  /// In ja, this message translates to:
  /// **'通常'**
  String get layoutOrientationNormal;

  /// No description provided for @layoutOrientationRot90.
  ///
  /// In ja, this message translates to:
  /// **'90°'**
  String get layoutOrientationRot90;

  /// No description provided for @layoutOrientationRot180.
  ///
  /// In ja, this message translates to:
  /// **'180°'**
  String get layoutOrientationRot180;

  /// No description provided for @layoutFlags.
  ///
  /// In ja, this message translates to:
  /// **'注意'**
  String get layoutFlags;

  /// No description provided for @layoutLightModel.
  ///
  /// In ja, this message translates to:
  /// **'型式'**
  String get layoutLightModel;

  /// No description provided for @layoutBase.
  ///
  /// In ja, this message translates to:
  /// **'基準'**
  String get layoutBase;

  /// No description provided for @layoutKind.
  ///
  /// In ja, this message translates to:
  /// **'種類'**
  String get layoutKind;

  /// No description provided for @layoutLwd.
  ///
  /// In ja, this message translates to:
  /// **'LWD mm'**
  String get layoutLwd;

  /// No description provided for @layoutLightX.
  ///
  /// In ja, this message translates to:
  /// **'X mm'**
  String get layoutLightX;

  /// No description provided for @layoutLightY.
  ///
  /// In ja, this message translates to:
  /// **'Y mm'**
  String get layoutLightY;

  /// No description provided for @layoutLightSideAngle.
  ///
  /// In ja, this message translates to:
  /// **'側面角度°'**
  String get layoutLightSideAngle;

  /// No description provided for @layoutLightTopAngle.
  ///
  /// In ja, this message translates to:
  /// **'上面θ°'**
  String get layoutLightTopAngle;

  /// No description provided for @layoutLightXyOrigin.
  ///
  /// In ja, this message translates to:
  /// **'照明全体のXY基準'**
  String get layoutLightXyOrigin;

  /// No description provided for @layoutLightXyWork.
  ///
  /// In ja, this message translates to:
  /// **'ワーク中心'**
  String get layoutLightXyWork;

  /// No description provided for @layoutLightXyCamera.
  ///
  /// In ja, this message translates to:
  /// **'カメラ（WD地点）'**
  String get layoutLightXyCamera;

  /// No description provided for @layoutKindFront.
  ///
  /// In ja, this message translates to:
  /// **'フロント'**
  String get layoutKindFront;

  /// No description provided for @layoutKindBacklight.
  ///
  /// In ja, this message translates to:
  /// **'バックライト'**
  String get layoutKindBacklight;

  /// No description provided for @layoutReset.
  ///
  /// In ja, this message translates to:
  /// **'既定に戻す'**
  String get layoutReset;

  /// No description provided for @layoutWrite.
  ///
  /// In ja, this message translates to:
  /// **'スライドに書き込む'**
  String get layoutWrite;

  /// No description provided for @layoutPreview.
  ///
  /// In ja, this message translates to:
  /// **'プレビュー'**
  String get layoutPreview;

  /// No description provided for @layoutNotes.
  ///
  /// In ja, this message translates to:
  /// **'注意'**
  String get layoutNotes;

  /// No description provided for @layoutWriting.
  ///
  /// In ja, this message translates to:
  /// **'スライドに書き込んでいます'**
  String get layoutWriting;

  /// No description provided for @layoutLoading.
  ///
  /// In ja, this message translates to:
  /// **'機器リストから配置を読み込んでいます'**
  String get layoutLoading;

  /// No description provided for @layoutPreviewing.
  ///
  /// In ja, this message translates to:
  /// **'プレビューを更新しています'**
  String get layoutPreviewing;

  /// No description provided for @layoutSpecFailed.
  ///
  /// In ja, this message translates to:
  /// **'機器リストから配置を作れませんでした'**
  String get layoutSpecFailed;

  /// No description provided for @layoutReload.
  ///
  /// In ja, this message translates to:
  /// **'再読み込み'**
  String get layoutReload;

  /// No description provided for @layoutPreviewFailed.
  ///
  /// In ja, this message translates to:
  /// **'プレビューを更新できませんでした'**
  String get layoutPreviewFailed;

  /// No description provided for @layoutWriteFailed.
  ///
  /// In ja, this message translates to:
  /// **'スライドに書き込めませんでした'**
  String get layoutWriteFailed;

  /// No description provided for @layoutSvgTitle.
  ///
  /// In ja, this message translates to:
  /// **'部品図のフォルダ'**
  String get layoutSvgTitle;

  /// No description provided for @layoutSvgBody.
  ///
  /// In ja, this message translates to:
  /// **'カメラレイアウトは部品図（svg_cache）を読みます。フォルダを選んでください。'**
  String get layoutSvgBody;

  /// No description provided for @layoutSvgMissing.
  ///
  /// In ja, this message translates to:
  /// **'部品図のフォルダが設定されていません'**
  String get layoutSvgMissing;

  /// No description provided for @layoutNoStages.
  ///
  /// In ja, this message translates to:
  /// **'カメラのあるステージがありません'**
  String get layoutNoStages;

  /// No description provided for @layoutNoPreview.
  ///
  /// In ja, this message translates to:
  /// **'プレビューはまだありません'**
  String get layoutNoPreview;

  /// No description provided for @layoutAutoHint.
  ///
  /// In ja, this message translates to:
  /// **'空欄は自動'**
  String get layoutAutoHint;

  /// No description provided for @layoutSectionPlacement.
  ///
  /// In ja, this message translates to:
  /// **'配置'**
  String get layoutSectionPlacement;

  /// No description provided for @layoutSectionLightPlace.
  ///
  /// In ja, this message translates to:
  /// **'照明の位置'**
  String get layoutSectionLightPlace;

  /// No description provided for @layoutSectionDisplay.
  ///
  /// In ja, this message translates to:
  /// **'表示'**
  String get layoutSectionDisplay;

  /// No description provided for @layoutGroupPosition.
  ///
  /// In ja, this message translates to:
  /// **'位置'**
  String get layoutGroupPosition;

  /// No description provided for @layoutGroupMount.
  ///
  /// In ja, this message translates to:
  /// **'取り付け'**
  String get layoutGroupMount;

  /// No description provided for @layoutGroupSide.
  ///
  /// In ja, this message translates to:
  /// **'側面図'**
  String get layoutGroupSide;

  /// No description provided for @layoutGroupTop.
  ///
  /// In ja, this message translates to:
  /// **'上面図'**
  String get layoutGroupTop;

  /// No description provided for @layoutZoomIn.
  ///
  /// In ja, this message translates to:
  /// **'拡大'**
  String get layoutZoomIn;

  /// No description provided for @layoutZoomOut.
  ///
  /// In ja, this message translates to:
  /// **'縮小'**
  String get layoutZoomOut;

  /// No description provided for @layoutZoomFit.
  ///
  /// In ja, this message translates to:
  /// **'全体表示'**
  String get layoutZoomFit;

  /// No description provided for @unsavedEditsTitle.
  ///
  /// In ja, this message translates to:
  /// **'未保存の編集があります'**
  String get unsavedEditsTitle;

  /// No description provided for @discardAndContinue.
  ///
  /// In ja, this message translates to:
  /// **'破棄して続ける'**
  String get discardAndContinue;

  /// No description provided for @deleteAction.
  ///
  /// In ja, this message translates to:
  /// **'削除'**
  String get deleteAction;

  /// No description provided for @deletePageTitle.
  ///
  /// In ja, this message translates to:
  /// **'ページを削除'**
  String get deletePageTitle;

  /// No description provided for @deletePageBody.
  ///
  /// In ja, this message translates to:
  /// **'P. {page} を削除します。元に戻すで戻せます。'**
  String deletePageBody(int page);

  /// No description provided for @slideMenuMoveUp.
  ///
  /// In ja, this message translates to:
  /// **'上へ'**
  String get slideMenuMoveUp;

  /// No description provided for @slideMenuMoveDown.
  ///
  /// In ja, this message translates to:
  /// **'下へ'**
  String get slideMenuMoveDown;

  /// No description provided for @slideMenuDuplicate.
  ///
  /// In ja, this message translates to:
  /// **'複製'**
  String get slideMenuDuplicate;

  /// No description provided for @slideMenuAddEmptyAfter.
  ///
  /// In ja, this message translates to:
  /// **'後ろに空のページを追加'**
  String get slideMenuAddEmptyAfter;

  /// No description provided for @slideMenuAddSectionAfter.
  ///
  /// In ja, this message translates to:
  /// **'後ろに区切りページを追加'**
  String get slideMenuAddSectionAfter;

  /// No description provided for @slideMenuActions.
  ///
  /// In ja, this message translates to:
  /// **'ページの操作'**
  String get slideMenuActions;

  /// No description provided for @slideKindManual.
  ///
  /// In ja, this message translates to:
  /// **'手動'**
  String get slideKindManual;

  /// No description provided for @slideKindSection.
  ///
  /// In ja, this message translates to:
  /// **'区切り'**
  String get slideKindSection;

  /// No description provided for @inspectorScopeThisSlide.
  ///
  /// In ja, this message translates to:
  /// **'このスライドだけ'**
  String get inspectorScopeThisSlide;

  /// No description provided for @inspectorScopeAllSlides.
  ///
  /// In ja, this message translates to:
  /// **'同じ型の全スライド'**
  String get inspectorScopeAllSlides;

  /// No description provided for @inspectorHeadingLocked.
  ///
  /// In ja, this message translates to:
  /// **'この枠の見出しは個別に固定'**
  String get inspectorHeadingLocked;

  /// No description provided for @inspectorZoomLocked.
  ///
  /// In ja, this message translates to:
  /// **'拡大範囲は個別に調整済み'**
  String get inspectorZoomLocked;

  /// No description provided for @inspectorMatchSlide1.
  ///
  /// In ja, this message translates to:
  /// **'1 枚目に合わせる'**
  String get inspectorMatchSlide1;

  /// No description provided for @inspectorBackToAuto.
  ///
  /// In ja, this message translates to:
  /// **'自動に戻す'**
  String get inspectorBackToAuto;

  /// No description provided for @inspectorLockedTooltip.
  ///
  /// In ja, this message translates to:
  /// **'手で書いた内容です。再展開しても画像についていき、テンプレートで書き直しません。'**
  String get inspectorLockedTooltip;

  /// No description provided for @inspectorHelpAllSlides.
  ///
  /// In ja, this message translates to:
  /// **'タイトルと見解はテンプレートとして同じ型の全ページへ反映します。{token} などの変数が使えます。手で固定したページは変わりません。見出し・拡大範囲・枠の大きさも全ページに書きます。'**
  String inspectorHelpAllSlides(String token);

  /// No description provided for @inspectorHelpShared.
  ///
  /// In ja, this message translates to:
  /// **'全スライド共通: 画像枠の役割、説明枠の位置と縦幅、文字のサイズと色、追加テキストの位置。'**
  String get inspectorHelpShared;

  /// No description provided for @inspectorAllBanner.
  ///
  /// In ja, this message translates to:
  /// **'この型は {count} ページに適用されます'**
  String inspectorAllBanner(int count);

  /// No description provided for @inspectorLockedPages.
  ///
  /// In ja, this message translates to:
  /// **'手で固定したページ: {count} 枚（テンプレート更新の対象外）'**
  String inspectorLockedPages(int count);

  /// No description provided for @labelAllPages.
  ///
  /// In ja, this message translates to:
  /// **'（全ページ）'**
  String get labelAllPages;

  /// No description provided for @timelineIssueCount.
  ///
  /// In ja, this message translates to:
  /// **'不足 {count} 件'**
  String timelineIssueCount(int count);

  /// No description provided for @timelineIssueSummary.
  ///
  /// In ja, this message translates to:
  /// **'書き出し不足 {count}'**
  String timelineIssueSummary(int count);

  /// No description provided for @timelineIssueItem.
  ///
  /// In ja, this message translates to:
  /// **'P. {page} · {elementId}'**
  String timelineIssueItem(int page, String elementId);

  /// No description provided for @zoomRegionsHint.
  ///
  /// In ja, this message translates to:
  /// **'枠をドラッグで移動、右下の角で大きさを変えます。「全ページへ」はそのページの範囲を同じ型の全ページに写します。'**
  String get zoomRegionsHint;

  /// No description provided for @zoomRegionsTitle.
  ///
  /// In ja, this message translates to:
  /// **'拡大範囲の一覧'**
  String get zoomRegionsTitle;

  /// No description provided for @zoomRegionsEmpty.
  ///
  /// In ja, this message translates to:
  /// **'拡大範囲のあるページがありません。'**
  String get zoomRegionsEmpty;

  /// No description provided for @zoomBadgeStale.
  ///
  /// In ja, this message translates to:
  /// **'ずれ'**
  String get zoomBadgeStale;

  /// No description provided for @zoomBadgeCustom.
  ///
  /// In ja, this message translates to:
  /// **'個別'**
  String get zoomBadgeCustom;

  /// No description provided for @zoomApplyAllPages.
  ///
  /// In ja, this message translates to:
  /// **'全ページへ'**
  String get zoomApplyAllPages;

  /// No description provided for @placeInSelectedFrame.
  ///
  /// In ja, this message translates to:
  /// **'選択した枠に配置'**
  String get placeInSelectedFrame;

  /// No description provided for @numberRequired.
  ///
  /// In ja, this message translates to:
  /// **'数値を入力してください'**
  String get numberRequired;

  /// No description provided for @coverPreviewHeading.
  ///
  /// In ja, this message translates to:
  /// **'評価レポート'**
  String get coverPreviewHeading;

  /// No description provided for @coverPreviewEmptyResult.
  ///
  /// In ja, this message translates to:
  /// **'（未記入）'**
  String get coverPreviewEmptyResult;

  /// No description provided for @coverPreviewEmptyOpinion.
  ///
  /// In ja, this message translates to:
  /// **'（見解は未記入）'**
  String get coverPreviewEmptyOpinion;

  /// No description provided for @reexpandKeepConfirm.
  ///
  /// In ja, this message translates to:
  /// **'現在の {count} ページを保持し、未配置の素材を新しいページに追加します。'**
  String reexpandKeepConfirm(int count);

  /// No description provided for @reexpandRebuildAll.
  ///
  /// In ja, this message translates to:
  /// **'全体を揃える…'**
  String get reexpandRebuildAll;

  /// No description provided for @exportWithWarnings.
  ///
  /// In ja, this message translates to:
  /// **'警告を確認して出力'**
  String get exportWithWarnings;

  /// No description provided for @saveAsEllipsis.
  ///
  /// In ja, this message translates to:
  /// **'名前を付けて保存…'**
  String get saveAsEllipsis;

  /// No description provided for @updateThisFile.
  ///
  /// In ja, this message translates to:
  /// **'このファイルを更新'**
  String get updateThisFile;

  /// No description provided for @kindTitle.
  ///
  /// In ja, this message translates to:
  /// **'タイトル'**
  String get kindTitle;

  /// No description provided for @kindFinding.
  ///
  /// In ja, this message translates to:
  /// **'見解'**
  String get kindFinding;

  /// No description provided for @kindHeading.
  ///
  /// In ja, this message translates to:
  /// **'見出し'**
  String get kindHeading;

  /// No description provided for @kindZoomRegion.
  ///
  /// In ja, this message translates to:
  /// **'拡大範囲'**
  String get kindZoomRegion;

  /// No description provided for @kindPageLayout.
  ///
  /// In ja, this message translates to:
  /// **'ページの並び'**
  String get kindPageLayout;

  /// No description provided for @reexpandKeepSummary.
  ///
  /// In ja, this message translates to:
  /// **'現在の {count} ページを保持します。\n追加ページ　{added}\n展開後　{total} ページ'**
  String reexpandKeepSummary(int count, String added, String total);

  /// No description provided for @reexpandResetSummary.
  ///
  /// In ja, this message translates to:
  /// **'変更ページ　{pages}\n末尾から削除　{deleted} ページ\n展開後　{total} ページ'**
  String reexpandResetSummary(String pages, String deleted, String total);

  /// No description provided for @reexpandNone.
  ///
  /// In ja, this message translates to:
  /// **'なし'**
  String get reexpandNone;

  /// No description provided for @reexpandRetitlePages.
  ///
  /// In ja, this message translates to:
  /// **'自動のタイトル・見解を書き直すページ　{count}'**
  String reexpandRetitlePages(int count);

  /// No description provided for @reexpandManualPages.
  ///
  /// In ja, this message translates to:
  /// **'手動・区切りのページ　{count}（中身はそのまま残します）'**
  String reexpandManualPages(int count);

  /// No description provided for @reexpandDisplacedHeading.
  ///
  /// In ja, this message translates to:
  /// **'前にあったページが無くなるため末尾へ移すページ'**
  String get reexpandDisplacedHeading;

  /// No description provided for @reexpandMovedHeading.
  ///
  /// In ja, this message translates to:
  /// **'手修正ごと移動するページ'**
  String get reexpandMovedHeading;

  /// No description provided for @reexpandMovedItem.
  ///
  /// In ja, this message translates to:
  /// **'　P. {from} → P. {to}'**
  String reexpandMovedItem(String from, String to);

  /// No description provided for @reexpandResetManual.
  ///
  /// In ja, this message translates to:
  /// **'手修正もすべてリセットする（テンプレートと 1 枚目に戻す）'**
  String get reexpandResetManual;

  /// No description provided for @reexpandAllKept.
  ///
  /// In ja, this message translates to:
  /// **'手修正はすべて保たれます。'**
  String get reexpandAllKept;

  /// No description provided for @reexpandLostCount.
  ///
  /// In ja, this message translates to:
  /// **'失われる手修正 {count} 件'**
  String reexpandLostCount(int count);

  /// No description provided for @equipmentUnchanged.
  ///
  /// In ja, this message translates to:
  /// **'機器構成に変更はありません。'**
  String get equipmentUnchanged;

  /// No description provided for @noneLabel.
  ///
  /// In ja, this message translates to:
  /// **'なし'**
  String get noneLabel;

  /// No description provided for @verdictLabel.
  ///
  /// In ja, this message translates to:
  /// **'判定'**
  String get verdictLabel;

  /// No description provided for @verdictHold.
  ///
  /// In ja, this message translates to:
  /// **'保留'**
  String get verdictHold;

  /// No description provided for @noticeDetails.
  ///
  /// In ja, this message translates to:
  /// **'詳細'**
  String get noticeDetails;

  /// No description provided for @noticeCopy.
  ///
  /// In ja, this message translates to:
  /// **'コピー'**
  String get noticeCopy;

  /// No description provided for @noticeDismiss.
  ///
  /// In ja, this message translates to:
  /// **'閉じる'**
  String get noticeDismiss;

  /// No description provided for @errorGeneric.
  ///
  /// In ja, this message translates to:
  /// **'処理に失敗しました。詳細を確認してください'**
  String get errorGeneric;

  /// No description provided for @expandNeedsImages.
  ///
  /// In ja, this message translates to:
  /// **'左の「画像ソース」から画像を取り込むと展開できます'**
  String get expandNeedsImages;

  /// No description provided for @expandNeedsProject.
  ///
  /// In ja, this message translates to:
  /// **'プロジェクトが開かれていません'**
  String get expandNeedsProject;

  /// No description provided for @expandNoneIncluded.
  ///
  /// In ja, this message translates to:
  /// **'使う画像にチェックを入れてください'**
  String get expandNoneIncluded;

  /// No description provided for @layoutWriteNeedsPreview.
  ///
  /// In ja, this message translates to:
  /// **'プレビューの更新が終わると書き込めます'**
  String get layoutWriteNeedsPreview;

  /// No description provided for @layoutWriteInvalid.
  ///
  /// In ja, this message translates to:
  /// **'数値に誤りがある欄を直してください'**
  String get layoutWriteInvalid;

  /// No description provided for @layoutWriteNoPreview.
  ///
  /// In ja, this message translates to:
  /// **'プレビューがまだありません。値を変更するか「再読み込み」を押してください'**
  String get layoutWriteNoPreview;

  /// No description provided for @layoutNextNeedsWrite.
  ///
  /// In ja, this message translates to:
  /// **'先に「スライドに書き込む」を実行してください'**
  String get layoutNextNeedsWrite;

  /// No description provided for @assignNeedsSelection.
  ///
  /// In ja, this message translates to:
  /// **'先に左の画像を選び、右の枠をクリックしてください'**
  String get assignNeedsSelection;

  /// No description provided for @unsavedChanges.
  ///
  /// In ja, this message translates to:
  /// **'未保存の変更あり'**
  String get unsavedChanges;

  /// No description provided for @saveTooltip.
  ///
  /// In ja, this message translates to:
  /// **'保存 (Ctrl+S)'**
  String get saveTooltip;

  /// No description provided for @currentDisplayPrefix.
  ///
  /// In ja, this message translates to:
  /// **'現在のスライドの表示: '**
  String get currentDisplayPrefix;

  /// No description provided for @startOpenExisting.
  ///
  /// In ja, this message translates to:
  /// **'既存の案件フォルダを開く…'**
  String get startOpenExisting;

  /// No description provided for @startCreateElsewhere.
  ///
  /// In ja, this message translates to:
  /// **'作成先を変えて作成…'**
  String get startCreateElsewhere;

  /// No description provided for @startNotACaseFolder.
  ///
  /// In ja, this message translates to:
  /// **'選んだフォルダに評価レポートが見つかりません'**
  String get startNotACaseFolder;

  /// No description provided for @startRecentTitle.
  ///
  /// In ja, this message translates to:
  /// **'最近の案件'**
  String get startRecentTitle;

  /// No description provided for @startRecentMissing.
  ///
  /// In ja, this message translates to:
  /// **'見つかりません'**
  String get startRecentMissing;

  /// No description provided for @startRecentRemove.
  ///
  /// In ja, this message translates to:
  /// **'一覧から外す'**
  String get startRecentRemove;

  /// No description provided for @startRecentOpen.
  ///
  /// In ja, this message translates to:
  /// **'最近の案件…'**
  String get startRecentOpen;

  /// No description provided for @documentsWriteTarget.
  ///
  /// In ja, this message translates to:
  /// **'書き込み先: {file}'**
  String documentsWriteTarget(String file);

  /// No description provided for @documentsEquipmentTarget.
  ///
  /// In ja, this message translates to:
  /// **'機器リスト: {file}'**
  String documentsEquipmentTarget(String file);

  /// No description provided for @coverDateHint.
  ///
  /// In ja, this message translates to:
  /// **'例: 2026/12/14'**
  String get coverDateHint;

  /// No description provided for @layoutWriteAndNext.
  ///
  /// In ja, this message translates to:
  /// **'書き込んで次へ'**
  String get layoutWriteAndNext;

  /// No description provided for @busyElapsed.
  ///
  /// In ja, this message translates to:
  /// **'経過 {seconds} 秒'**
  String busyElapsed(int seconds);

  /// No description provided for @busySlowHint.
  ///
  /// In ja, this message translates to:
  /// **'画像が多い・大きいと数分かかることがあります。そのままお待ちください'**
  String get busySlowHint;

  /// No description provided for @busyNearTimeout.
  ///
  /// In ja, this message translates to:
  /// **'応答待ちの上限（3 分）が近づいています'**
  String get busyNearTimeout;

  /// No description provided for @textDeletedUndoHint.
  ///
  /// In ja, this message translates to:
  /// **'テキストを削除しました。元に戻すで戻せます'**
  String get textDeletedUndoHint;

  /// No description provided for @canvasZoomOut.
  ///
  /// In ja, this message translates to:
  /// **'縮小 (Ctrl+-)'**
  String get canvasZoomOut;

  /// No description provided for @canvasZoomIn.
  ///
  /// In ja, this message translates to:
  /// **'拡大 (Ctrl++)'**
  String get canvasZoomIn;

  /// No description provided for @canvasZoomFit.
  ///
  /// In ja, this message translates to:
  /// **'全体表示 (Ctrl+0)'**
  String get canvasZoomFit;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ja'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
