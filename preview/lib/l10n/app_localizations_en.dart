// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get language => 'Language';

  @override
  String get languageJapanese => '日本語';

  @override
  String get languageEnglish => 'English';

  @override
  String get appearanceTitle => 'Screen brightness';

  @override
  String get appearanceHint =>
      'Changes the app screens only. Slides and exported files stay light.';

  @override
  String get appearanceSystem => 'Match system';

  @override
  String get appearanceLight => 'Light';

  @override
  String get appearanceDark => 'Dark';

  @override
  String get cancel => 'Cancel';

  @override
  String get close => 'Close';

  @override
  String get ok => 'OK';

  @override
  String get save => 'Save';

  @override
  String get add => 'Add';

  @override
  String get undoTooltip => 'Undo (Ctrl+Z; edits text when a field is focused)';

  @override
  String get redoTooltip => 'Redo (Ctrl+Y)';

  @override
  String get stepStart => 'Case';

  @override
  String get stepDocuments => 'Cover and equipment';

  @override
  String get stepCamera => 'Cameras';

  @override
  String get stepMaster => 'Result layout';

  @override
  String get stepExpand => 'Expand';

  @override
  String get stepNext => 'Next';

  @override
  String get stepSkip => 'Skip';

  @override
  String get stepSkipHint =>
      'Opens the next step without writing. Existing case data and output stay unchanged.';

  @override
  String get startHeadline => 'Build a report quickly';

  @override
  String get startSubtitle =>
      'Finish the first slide as a template, and later slides are created from the image list.';

  @override
  String get workflowGuideTitle => 'What to do here';

  @override
  String get workflowGuideCollapse => 'Hide guide';

  @override
  String get workflowGuideExpand => 'Show guide';

  @override
  String get workflowGuideChecklist => 'Steps';

  @override
  String get workflowGuideFlow => 'Overall flow';

  @override
  String get workflowStartSummary =>
      'Prepare the evaluation folder and choose the paper size and first-slide layout.';

  @override
  String get workflowStartTips =>
      'Read the request from the clipboard\nChoose paper orientation and the first-slide layout\nCreate the evaluation folder and continue';

  @override
  String get workflowDocumentsSummary =>
      'Check the cover fields and write them into the report with the equipment list.';

  @override
  String get workflowDocumentsTips =>
      'Review and edit the cover fields\nOpen the equipment list if needed\nWrite them into the report and continue';

  @override
  String get workflowCameraSummary =>
      'Review camera and lighting placement, then write them onto the slides.';

  @override
  String get workflowCameraTips =>
      'Check each stage layout\nAdjust position and angles in the preview\nWrite to the slides, then continue';

  @override
  String get workflowMasterSummary =>
      'Finish the first slide as the template. Assign images and set titles or captions before expanding.';

  @override
  String get workflowMasterTips =>
      'Import image sources into the left tray\nDrag images onto frames\nSet title, caption, and headings\nExpand slides when the template is ready';

  @override
  String get workflowExpandSummary =>
      'Review the expanded slides, adjust individual pages if needed, then export the PPTX.';

  @override
  String get workflowExpandTips =>
      'Pick pages in the timeline to review\nAdjust images or captions as needed\nSave as PPTX when ready';

  @override
  String get existingProjectTitle => 'This folder already has a project';

  @override
  String get existingProjectBody =>
      'Open the existing project, or replace project.json and report.pptx with a new one.';

  @override
  String get openExisting => 'Open existing';

  @override
  String get recreateProject => 'Create again';

  @override
  String get newProject => 'New project';

  @override
  String get paper => 'Paper';

  @override
  String get paperBlank => '16:9 (blank)';

  @override
  String get paperLandscape => 'Evaluation report, landscape';

  @override
  String get paperPortrait => 'Evaluation report, portrait';

  @override
  String get firstSlideTemplate => 'First-slide template';

  @override
  String get presetSingle => '1 image';

  @override
  String get presetHorizontal2 => '2 across';

  @override
  String get presetHorizontal3 => '3 across';

  @override
  String get presetHorizontal4 => '4 across';

  @override
  String get presetVertical2 => '2 down';

  @override
  String get presetVertical3 => '3 down';

  @override
  String get presetGrid => '2×2 grid';

  @override
  String get presetZoom => 'Image + zoom';

  @override
  String get createHint => 'Choose a folder and create the project';

  @override
  String get createButton => 'Choose folder and create';

  @override
  String get openProjectTitle => 'Open existing';

  @override
  String get openProjectBody =>
      'Choose project.json to continue with the layout.json and report.pptx in the same folder.';

  @override
  String get openProjectButton => 'Open project';

  @override
  String get addText => 'Add text';

  @override
  String get expandWithTemplate => 'Expand slides from this template';

  @override
  String get exportTitle => 'Export PPTX';

  @override
  String get exportPath => 'Save path';

  @override
  String get exportAction => 'Export';

  @override
  String get editFirstSlide => 'Edit first slide';

  @override
  String slideCountLabel(int count) {
    return '$count slides';
  }

  @override
  String get reexpand => 'Expand again';

  @override
  String get saveAsPptx => 'Save as PPTX';

  @override
  String get findingTemplates => 'Templates for expansion';

  @override
  String findingTokens(Object comment, Object index, Object n, Object page) {
    return 'Placeholders $page $index $n $comment';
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
    return '$page page number ($slide is the same)\n$index number within the group\n$n number across the list\n$group $task $txt $comment $file\nPer frame: $index1 $comment2';
  }

  @override
  String get slideTitle => 'Slide title';

  @override
  String slideTitleHint(Object comment, Object group, Object task) {
    return 'Example: g$group/$task - $comment';
  }

  @override
  String get captionLabel => 'Caption / finding';

  @override
  String get useCaption => 'Use';

  @override
  String captionHint(Object comment, Object index, Object n, Object page) {
    return 'Example: page $page, image $index of $comment (no. $n)';
  }

  @override
  String get captionPlace => 'Caption position';

  @override
  String get belowImage => 'Below the image';

  @override
  String get aboveImage => 'Above the image';

  @override
  String get belowCenter => 'Centered below the image';

  @override
  String get captionSize => 'Caption size';

  @override
  String get autosaveHint =>
      'Saved when you leave the field, or after 1 second';

  @override
  String get emptySlide => 'Open a project to show the slide here';

  @override
  String get selectZoomSource => 'Choose the source';

  @override
  String get captionPlaceholder => '(Enter a caption to show it here)';

  @override
  String get dragResize => 'Drag to move, corners to resize';

  @override
  String get moveEditPanel => 'Drag the panel to move it';

  @override
  String get kind => 'Kind';

  @override
  String get image => 'Image';

  @override
  String get zoomImage => 'Zoomed image';

  @override
  String get splitFrameLeftRight => 'Split left / right';

  @override
  String get splitFrameTopBottom => 'Split top / bottom';

  @override
  String get mergeFrames => 'Merge';

  @override
  String get mergeFramesHint =>
      'Ctrl+click to multi-select, then merge adjacent frames';

  @override
  String framesSelectedCount(int count) {
    return '$count frames selected';
  }

  @override
  String get splittingFrame => 'Splitting the image frame';

  @override
  String get mergingFrames => 'Merging the image frames';

  @override
  String get cannotSplitFrame => 'Could not split the image frame';

  @override
  String get cannotMergeFrames => 'Could not merge the image frames';

  @override
  String get heading => 'Heading';

  @override
  String headingHint(Object comment, Object index) {
    return 'Example: $comment $index';
  }

  @override
  String get headingSize => 'Heading size';

  @override
  String get zoomSource => 'Zoom source';

  @override
  String get noNormalFrame => 'No normal image frame';

  @override
  String get zoomFrameHint => 'Frame to zoom';

  @override
  String get roiHint =>
      'Drag inside the red frame to move it, or the edges to resize';

  @override
  String assignment(String name) {
    return 'Assigned: $name';
  }

  @override
  String get fitFrame => 'Fit';

  @override
  String get shrink => 'Shrink';

  @override
  String get enlarge => 'Enlarge';

  @override
  String get textLabel => 'Text';

  @override
  String get textSize => 'Text size';

  @override
  String get frameWidth => 'Frame width';

  @override
  String get boxBorderColor => 'Border color';

  @override
  String get textColor => 'Text color';

  @override
  String get zoomFrameColor => 'Zoom frame color';

  @override
  String get borderNone => 'None';

  @override
  String get loadingLibraryImages => 'Loading image list';

  @override
  String get openingResultEditor => 'Opening the result layout';

  @override
  String get workingPleaseWait => 'Working…';

  @override
  String get borderBlack => 'Black';

  @override
  String get borderGray => 'Gray';

  @override
  String get borderRed => 'Red';

  @override
  String get borderBlue => 'Blue';

  @override
  String get borderGreen => 'Green';

  @override
  String get borderOrange => 'Orange';

  @override
  String get borderPurple => 'Purple';

  @override
  String get deleteThisText => 'Delete this text';

  @override
  String get textDragHint =>
      'Drag inside the frame to move it, or the edges to change the size';

  @override
  String issueCount(int count) {
    return '$count issues';
  }

  @override
  String get selectSlideHint => 'Select a slide to edit it here';

  @override
  String get slideOnlyEdit => 'Edits for this slide only';

  @override
  String get pageTitle => 'Page title';

  @override
  String get findingBody => 'Finding / caption';

  @override
  String get deleteSelectedText => 'Delete the selected text';

  @override
  String get inspectorHelp =>
      'The title and caption apply only to this slide. Edit an image heading by selecting its frame. Added text can be resized from the frame edges.';

  @override
  String get thisSlideLayout => 'Layout of this slide';

  @override
  String get frameLayout => 'Frame layout';

  @override
  String get imageSources => 'Image sources';

  @override
  String imageCount(int count) {
    return '$count images';
  }

  @override
  String get filterByName => 'Filter by name';

  @override
  String get clearTray => 'Clear tray';

  @override
  String get addGroup => 'Add a group';

  @override
  String get classifyByName => 'Group by file name';

  @override
  String get classifyPickedFiles => 'Choose files to group';

  @override
  String get classifyClipboard => 'Group the clipboard';

  @override
  String get classifyWithAi => 'Group this list with AI';

  @override
  String get classifyWithCloud => 'Make a prompt for a cloud AI';

  @override
  String get removeSource => 'Remove this source';

  @override
  String movedToCatchAll(String label, int count, String dest) {
    return 'Moved $count images from \"$label\" to \"$dest\"';
  }

  @override
  String get importFromVtv => 'Import images from VTV';

  @override
  String get vtvHint => 'Enter the group and task under C:\\viscotech\\task';

  @override
  String get groupLabel => 'Group';

  @override
  String get taskLabel => 'Task';

  @override
  String get importAction => 'Import';

  @override
  String get noImagesToClassify => 'No images to group';

  @override
  String get classifyingByPrefix => 'Grouping by the leading mark.';

  @override
  String get classifyingByName => 'Grouping by file name.';

  @override
  String get classifyingByInstruction =>
      'Grouping file names from the instruction.';

  @override
  String classifyingMissingName(int completed, int total) {
    return 'Looking at images whose names do not contain a group ($completed / $total)';
  }

  @override
  String classifyingProgress(int completed, int total) {
    return 'Grouping from the instruction ($completed / $total)';
  }

  @override
  String get classificationUnchanged => 'No group changes';

  @override
  String classificationUpdated(int count) {
    return 'Updated groups for $count images';
  }

  @override
  String get classificationFailed => 'Could not group by file name';

  @override
  String get noImagesToAdd => 'No images to add';

  @override
  String addedToGroups(int count) {
    return 'Added $count images to groups';
  }

  @override
  String unclassifiedImages(int count) {
    return '$count images could not be grouped';
  }

  @override
  String get unclassifiedHelp =>
      'The file name does not contain a group name. Choose where to add them, or leave them out.';

  @override
  String get doNotAdd => 'Do not add';

  @override
  String get addToThisGroup => 'Add to this group';

  @override
  String addedImages(int count) {
    return 'Added $count images';
  }

  @override
  String get folder => 'Folder';

  @override
  String get file => 'Files';

  @override
  String get useAll => 'Use all';

  @override
  String get clearAll => 'Clear all';

  @override
  String get sameIndex => 'Same position in each comment';

  @override
  String nthImage(int number) {
    return 'No. $number';
  }

  @override
  String get useOnly => 'Only this';

  @override
  String get useOnlyTooltip => 'Use only this position and clear the others';

  @override
  String get alsoUse => 'Also use this position';

  @override
  String get classifyInstruction => 'Grouping instruction';

  @override
  String get howToSplit => 'How to split';

  @override
  String get splitHint => 'Example: split by the leading mark (B or S)';

  @override
  String get splitWithInstruction => 'Group with this instruction';

  @override
  String get cloudClassify => 'Group with a cloud AI';

  @override
  String get cloudClassifyHelp =>
      'Paste the copied text into a chat AI. No images are included. Paste the numbered labels it returns below to update this list.';

  @override
  String cloudPromptCount(int count) {
    return '$count file names are included. The reply should be a number and a label.';
  }

  @override
  String get classifyChipPrefix => 'Leading mark';

  @override
  String get classifyChipPrefixInstruction =>
      'Use the prefix before the first _ as the label. If there is no _, use the name without its extension.';

  @override
  String get classifyChipWord => 'Shared word';

  @override
  String get classifyChipWordInstruction =>
      'Use a short word shared by many file names. Do not use serial numbers or extensions as the label.';

  @override
  String get classifyChipExisting => 'Existing groups';

  @override
  String get classifyChipExistingInstruction =>
      'Use only the existing group names. If none fit, use Other. Do not invent a new name.';

  @override
  String get classifyChipComment => 'Comment';

  @override
  String get classifyChipCommentInstruction =>
      'Group by the attached comment. Files with the same comment share a label. Use a short word from the comment, not the whole comment. Files without a comment are Other.';

  @override
  String get widenTray => 'Widen the list';

  @override
  String get restoreTrayWidth => 'Restore the list width';

  @override
  String get trayFullscreen => 'Show the list full screen';

  @override
  String get trayExitFullscreen => 'Leave full screen';

  @override
  String get copied => 'Copied';

  @override
  String get copyPrompt => 'Copy text';

  @override
  String get aiReply => 'AI reply';

  @override
  String get applyResult => 'Apply this result';

  @override
  String get groupName => 'Group name';

  @override
  String get groupNameHint => 'Example: scratch';

  @override
  String get addImagesToGroup => 'Add images to this group';

  @override
  String get addFiles => 'Add files';

  @override
  String get pasteClipboard => 'Paste from clipboard';

  @override
  String get deleteEmptyGroup => 'Delete this group';

  @override
  String get deleteGroupMove =>
      'Delete this group and move its images to Other';

  @override
  String unusedImage(String name) {
    return '$name (unused)';
  }

  @override
  String get removeFromList => 'Remove from list';

  @override
  String get trayAddVtvTip =>
      'Import images from a VTV task (specify group and task number)';

  @override
  String get trayAddFolderTip => 'Import all images from a folder';

  @override
  String get trayAddFilesTip => 'Pick image files to import';

  @override
  String get trayAddTaskTip => 'Import images from a task file (.ziq, etc.)';

  @override
  String get trayAddTaskFile => 'Task file';

  @override
  String trayRemovedNotice(String name) {
    return 'Removed $name from the list';
  }

  @override
  String get stepLockedDocuments => 'Create the case folder first';

  @override
  String get stepLockedCamera => 'Write the cover and equipment slides first';

  @override
  String get stepLockedMaster => 'Write the camera layout first';

  @override
  String get stepLockedExpand =>
      'Run \"Expand slides with this template\" first';

  @override
  String timelineSlideA11y(int page, String title) {
    return 'Page $page: $title';
  }

  @override
  String get emptyTrayHint => 'Use the icons above\nto import images';

  @override
  String get slides => 'Slides';

  @override
  String get notExpanded => 'Not expanded yet';

  @override
  String get catchAll => 'Other';

  @override
  String get registeredImages => 'Registered images';

  @override
  String get slideOne => 'Slide 1';

  @override
  String fileBatchLabel(int count) {
    return '$count files';
  }

  @override
  String get previewModeReal => 'Live data preview';

  @override
  String get previewModePartial => 'Partly live data';

  @override
  String get previewModeProvisional => 'Draft preview';

  @override
  String violationUnassigned(String name) {
    return 'No image is assigned to $name';
  }

  @override
  String violationMissingAsset(String name) {
    return 'The image file for $name was not found';
  }

  @override
  String violationTextOverflow(String name) {
    return 'The text in $name does not fit. Make the frame taller or the text smaller';
  }

  @override
  String violationOverlap(String name, String other) {
    return '$name overlaps $other';
  }

  @override
  String get violationRoiUnmapped =>
      'The zoom region cannot be shown. Assign the source image';

  @override
  String get violationRoiConflict =>
      'This zoom image has more than one region, so none is shown';

  @override
  String get violationRoiOutOfBounds =>
      'The zoom region extends outside the source image';

  @override
  String violationInvalidImageSize(String name) {
    return 'The image size of $name could not be read';
  }

  @override
  String violationFrameTooSmall(String name) {
    return 'The frame for $name is too small';
  }

  @override
  String violationOutsideSlide(String name) {
    return '$name extends outside the slide';
  }

  @override
  String violationNoRoom(String name) {
    return 'There is not enough room to place $name';
  }

  @override
  String violationWithMessage(String name, String message) {
    return '$name: $message';
  }

  @override
  String get creatingProject => 'Creating a new project';

  @override
  String get cannotCreateProject => 'Could not create the project';

  @override
  String get projectCreated => 'Project created';

  @override
  String get openingProject => 'Opening the project';

  @override
  String get projectOpened => 'Project opened';

  @override
  String get undoing => 'Undoing';

  @override
  String get cannotUndo => 'Could not undo';

  @override
  String get undone => 'Undone';

  @override
  String get redoing => 'Redoing';

  @override
  String get cannotRedo => 'Could not redo';

  @override
  String get redone => 'Redone';

  @override
  String get saving => 'Saving';

  @override
  String get saved => 'Saved';

  @override
  String get noSlideSelected => 'No slide is selected';

  @override
  String get updatingTemplate => 'Updating the template';

  @override
  String get cannotChangeTemplate => 'Could not change the template';

  @override
  String get templateUpdated => 'Template updated';

  @override
  String get updatingRoles => 'Updating roles';

  @override
  String get cannotChangeRoles => 'Could not change the roles';

  @override
  String get cannotSaveTemplates => 'Could not save the templates';

  @override
  String get registeringImages => 'Registering images';

  @override
  String get cannotRegisterImages => 'Could not register the images';

  @override
  String registeredCount(int count) {
    return 'Registered $count images';
  }

  @override
  String get selectImages => 'Check the images to use';

  @override
  String get expandingSlides => 'Expanding slides';

  @override
  String get cannotExpand => 'Could not expand';

  @override
  String expandedSlides(int count) {
    return 'Expanded into $count slides';
  }

  @override
  String get showingSlide => 'Showing the slide';

  @override
  String get cannotShowSlide => 'Could not show the slide';

  @override
  String get updatingSlide => 'Updating the slide';

  @override
  String get cannotUpdateSlide => 'Could not update the slide';

  @override
  String get updatingImageSize => 'Updating the image size';

  @override
  String get cannotChangeImageSize => 'Could not change the image size';

  @override
  String get exportingPptx => 'Exporting PPTX';

  @override
  String get cannotExportPptx => 'Could not export the PPTX';

  @override
  String exportedPptx(String path) {
    return 'Exported PPTX: $path';
  }

  @override
  String get cannotRegisterAsAsset =>
      'Could not register this image as an asset';

  @override
  String get missingImageBody => 'The image data is missing';

  @override
  String get missingSource => 'The source was not found';

  @override
  String get missingTaskCatalog => 'The task file has no listing';

  @override
  String get missingVenv =>
      'The Python virtual environment was not found. Create .venv';

  @override
  String get errGroupNameRequired => 'Enter a group name';

  @override
  String get errLibraryMissing => 'The image list was not found';

  @override
  String get errDuplicateGroup => 'A group with this name already exists';

  @override
  String get errCannotOpenProject => 'Could not open the project';

  @override
  String get errSaveFailed => 'Could not save';

  @override
  String get errProjectNotReady => 'The project is not ready';

  @override
  String get errEditorNotRunning => 'The editor process is not running';

  @override
  String get errEditorTimeout => 'The editor process did not respond';

  @override
  String get errEditorReply => 'Could not read the editor response';

  @override
  String get errRoiAdd => 'Could not add the ROI';

  @override
  String get errRoiLink => 'Could not change the ROI link';

  @override
  String get errRoiCopyId => 'The copied ROI has no id';

  @override
  String get errRoiCopy => 'Could not copy the ROI';

  @override
  String get errRoiName => 'Could not save the ROI name';

  @override
  String get errRoiUndo => 'Could not undo the ROI change';

  @override
  String get errRoiRedo => 'Could not redo the ROI change';

  @override
  String get imageFileFilter =>
      'Images|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tif;*.tiff;*.webp|All files|*.*';

  @override
  String get errPickImage => 'Could not choose an image';

  @override
  String get previewDialogTitle => 'Open preview';

  @override
  String get previewFileFilter =>
      'PPTX and layout|*.pptx;*.json|PowerPoint|*.pptx|Layout JSON|*.json';

  @override
  String get errPickFile => 'Could not choose a file';

  @override
  String get taskFileFilter =>
      'Task files|*.ziq;*.zit;*.zii;*.zig;*.zia;*.zip|All files|*.*';

  @override
  String get errPickTask => 'Could not choose a task file';

  @override
  String get errRegistrationResult => 'Could not read the registration result';

  @override
  String get errPickFolder => 'Could not choose a folder';

  @override
  String get errProjectFormat => 'The project format is not recognized';

  @override
  String get errAddLayout => 'Could not add a layout';

  @override
  String get errAddSlide => 'Could not add a slide';

  @override
  String get errChangeSlideLayout => 'Could not change the slide layout';

  @override
  String get errDeleteSlide => 'Could not delete the slide';

  @override
  String get errPreviewPptx => 'Could not preview the PPTX';

  @override
  String get errRegisterList => 'Could not register the list';

  @override
  String get errSaveAssignment => 'Could not save the assignment rule';

  @override
  String get errReadCandidates => 'Could not read the assignment candidates';

  @override
  String get errSpreadSlides => 'Could not spread onto slides';

  @override
  String get errMakeCandidates => 'Could not create assignment candidates';

  @override
  String get errApplyCandidates => 'Could not apply the assignment candidates';

  @override
  String get errApplyFinding => 'Could not apply the finding';

  @override
  String get errSavePageTitle => 'Could not save the page title';

  @override
  String get errCreateProject => 'Could not create the project';

  @override
  String get errReadLayoutProposal => 'Could not read the layout proposal';

  @override
  String get errApplyLayoutProposal => 'Could not apply the layout proposal';

  @override
  String get errCreateMasterRoi => 'Could not create the master ROI';

  @override
  String get errExpandMasterRoi => 'Could not expand the master ROI';

  @override
  String get errAddTable => 'Could not add a table';

  @override
  String get errAddRow => 'Could not add a row';

  @override
  String get errAddColumn => 'Could not add a column';

  @override
  String get errTransformFrame => 'Could not reshape the image frame';

  @override
  String get errArrangeZoom => 'Could not arrange the zoomed images';

  @override
  String get errAddFrame => 'Could not add an image frame';

  @override
  String get errDeleteFrame => 'Could not delete the image frame';

  @override
  String get errSplitFrame => 'Could not split the image frame';

  @override
  String get errMergeFrames => 'Could not merge the image frames';

  @override
  String get errChangeImageKind => 'Could not change the image kind';

  @override
  String get errCreateGroup => 'Could not create the group';

  @override
  String get errAddToGroup => 'Could not add to the group';

  @override
  String get errRemoveFromGroup => 'Could not remove from the group';

  @override
  String get errSaveCell => 'Could not save the cell';

  @override
  String get errRegisterImage => 'Could not register the image';

  @override
  String get errDeleteAssetRecord => 'Could not delete the asset record';

  @override
  String get errShareAsset => 'Could not share the asset';

  @override
  String get errAssignAsset => 'Could not assign the asset';

  @override
  String get errAssignImage => 'Could not assign the image';

  @override
  String get errUnassignImage => 'Could not clear the image assignment';

  @override
  String get errSaveNotePosition => 'Could not save the note position';

  @override
  String get errResetNotePosition =>
      'Could not return the note to its automatic position';

  @override
  String get errSaveRoiNote => 'Could not save the ROI note';

  @override
  String get errDeleteRoi => 'Could not delete the ROI';

  @override
  String get errSaveRoi => 'Could not save the ROI';

  @override
  String get errClipboardEmpty => 'The clipboard has no image';

  @override
  String get errClipboardRead => 'Could not read the clipboard';

  @override
  String get errFolderMissing => 'The folder was not found';

  @override
  String get errFolderNoImages => 'The folder has no images';

  @override
  String get errNoImageFiles => 'There are no image files';

  @override
  String get errVtvRoot => 'The VTV task folder was not found';

  @override
  String errVtvFolder(String group, String task) {
    return 'No image folder for group $group, task $task';
  }

  @override
  String errVtvNoImages(String group, String task) {
    return 'No images for group $group, task $task';
  }

  @override
  String errVtvImagesMissing(String group, String task) {
    return 'No images for group $group, task $task';
  }

  @override
  String get errTaskMissing => 'The task file was not found';

  @override
  String get errTaskRead => 'Could not read the task file';

  @override
  String get errTaskCatalogTooBig => 'The task file catalog is too large';

  @override
  String get errEncryptedImage => 'Encrypted images cannot be read';

  @override
  String get errImageTooLarge => 'The image is too large to read';

  @override
  String get errUnsupportedCompression =>
      'This image compression cannot be read';

  @override
  String get errTaskImageMissing =>
      'The image inside the task file was not found';

  @override
  String get errExtractImage => 'Could not extract the image';

  @override
  String get errTaskUnsupported => 'This task file cannot be read';

  @override
  String get errTaskTruncated => 'The task file is truncated';

  @override
  String get errClassifyUnreadable => 'Could not read the grouping result';

  @override
  String get errClassifyLines =>
      'Could not read the grouping result. Each line should look like \"file name => group\".';

  @override
  String get errOllamaDown => 'Ollama is not running';

  @override
  String get errOllamaTimeout => 'Grouping did not finish in time';

  @override
  String get errOllamaNetwork => 'Could not reach Ollama';

  @override
  String get errOllamaNoModel => 'Ollama has no model';

  @override
  String get errOllamaBadResponse => 'The Ollama response is invalid';

  @override
  String get errElementShape => 'An element is not an object';

  @override
  String get errJsonObject => 'The JSON value is not an object';

  @override
  String get errTableRows => 'tableRows is not an array';

  @override
  String get errLineEnd => 'A line endpoint is not an object';

  @override
  String get evalSectionTitle => 'Evaluation request';

  @override
  String get evalSectionBody =>
      'Copy the evaluation request, then read it. After the folder is created, choose portrait or landscape and create the project.';

  @override
  String get evalReadClipboard => 'Read from clipboard';

  @override
  String get evalReadAgain => 'Read again';

  @override
  String get evalClipboardEmpty => 'The clipboard has no text';

  @override
  String get evalUnreadable =>
      'Could not read the evaluation request. Check the deal number, project name, account name, and contact name.';

  @override
  String get evalDealNo => 'Deal no.';

  @override
  String get evalAccount => 'Account';

  @override
  String get evalProject => 'Project';

  @override
  String get evalContact => 'Contact';

  @override
  String get evalFolder => 'Folder';

  @override
  String get evalReportName => 'Report name';

  @override
  String get evalCreateFolder => 'Create folder';

  @override
  String get evalCreatingFolder => 'Creating the folder';

  @override
  String get evalFolderCreated => 'Folder created.';

  @override
  String get evalFilesRenamed =>
      'Folder created, and the selected report and equipment list were renamed.';

  @override
  String get evalFolderExists =>
      'This deal already has a folder. The selected report and equipment list were renamed.';

  @override
  String get evalOverwriteTitle => 'This deal already has a folder';

  @override
  String get evalOverwriteBody =>
      'A folder for this evaluation request already exists.\n\nOverwrite: recreate it with the paper size and layout you selected.\nUse existing: back up the evaluation report, then continue with the paper size and layout found in the folder.';

  @override
  String get evalOverwrite => 'Overwrite';

  @override
  String get evalUseExisting => 'Use existing';

  @override
  String get evalOpeningExisting => 'Opening the existing folder';

  @override
  String get evalFolderOverwritten =>
      'The existing folder was overwritten and recreated with the selected paper size and layout.';

  @override
  String get evalFolderReused =>
      'Opened the existing folder and backed up the evaluation report. Paper size and layout follow the folder contents.';

  @override
  String get evalChooseOrientation =>
      'Choose the landscape or portrait evaluation report before creating.';

  @override
  String get evalReportFileMissing =>
      'The selected report template or the equipment list was not found.';

  @override
  String get evalRootMissing => 'The evaluation folder location was not found';

  @override
  String get evalTemplateMissing => 'The template folder was not found';

  @override
  String get evalCreateFailed => 'Could not create the folder';

  @override
  String get evalCreateInFolder => 'Write the cover and continue';

  @override
  String get evalPreparedHint =>
      'Next writes the cover and the equipment list.';

  @override
  String get documentsTitle => 'Cover and equipment';

  @override
  String get documentsBody =>
      'Check the cover and the result, write them, then write the equipment list and the camera FOV into the report.';

  @override
  String get documentsMissing => 'Create the case folder first.';

  @override
  String get cameraMissing => 'Write the cover and the equipment list first.';

  @override
  String get coverTitle => 'Cover and result';

  @override
  String get coverBody =>
      'Check the request, then write it onto the cover and the result slide. Leave the result and the opinion blank if you will fill them in later.';

  @override
  String get coverSectionCover => 'Cover';

  @override
  String get coverSectionWork => 'Work details';

  @override
  String get coverSectionResult => 'Result';

  @override
  String get coverAccount => 'Account';

  @override
  String get coverContact => 'Contact';

  @override
  String get coverProject => 'Project';

  @override
  String get coverEdition => 'Edition';

  @override
  String get coverCreated => 'Created';

  @override
  String get coverUpdated => 'Updated';

  @override
  String get coverProduct => 'Product';

  @override
  String get coverSize => 'Size';

  @override
  String get coverInspection => 'Inspection';

  @override
  String get coverResult => 'Result';

  @override
  String get coverOpinion => 'Opinion';

  @override
  String get coverWrite => 'Write and continue';

  @override
  String get coverWritten =>
      'The cover and the result slide were written into the evaluation report.';

  @override
  String get coverRequired => 'Enter the account, contact, and project.';

  @override
  String get coverWriting => 'Writing the cover and the result slide';

  @override
  String get coverWriteFailed => 'Could not write the cover';

  @override
  String get equipmentWriting => 'Writing the equipment list and camera FOV';

  @override
  String get equipmentWriteFailed => 'Could not write the equipment list';

  @override
  String get equipmentXlsmMissing =>
      'The equipment list workbook was not found';

  @override
  String get evalChooseOtherFolder => 'Choose another folder';

  @override
  String get evalChooseFolderNeedRequest =>
      'Read the request first, or choose a case folder that contains 評価依頼書.txt.';

  @override
  String get documentsEditEquipment => 'Edit equipment list';

  @override
  String get documentsOpenFolder => 'Open folder';

  @override
  String get documentsOpenFailed => 'Could not open the file or folder';

  @override
  String get coverPreviewTitle => 'Cover image (differs from the actual slide)';

  @override
  String get evalDestination => 'Destination';

  @override
  String get settingsTooltip => 'Default folders and templates';

  @override
  String get settingsTitle => 'Folders and templates';

  @override
  String get settingsBody =>
      'Choose the standard folders and templates for this PC. Empty fields use the built-in defaults shown below. Use Browse to change a path, then Save to keep it for next time.';

  @override
  String get settingsCaseRoot => 'Where case folders are created';

  @override
  String get settingsCaseRootHint =>
      'Where new evaluation case folders are created. When empty, this PC uses Documents\\01_評価. The line below is the current default path.';

  @override
  String get settingsMasterFolder => 'Template folder';

  @override
  String get settingsMasterFolderHint =>
      'Copied when creating a new case. When empty, a folder whose name starts with 「●新規フォルダ」 inside the case root is used.';

  @override
  String get settingsLandscapePptx => 'Landscape report template';

  @override
  String get settingsPortraitPptx => 'Portrait report template';

  @override
  String get settingsTemplateHint =>
      'When empty, the template bundled with the app is used.';

  @override
  String get settingsBrowse => 'Browse';

  @override
  String get settingsUseDefault => 'Use default';

  @override
  String get settingsSave => 'Save';

  @override
  String get settingsPathMissing => 'That folder was not found';

  @override
  String get settingsFileMissing => 'That template was not found';

  @override
  String get settingsSvgRoot => 'Part drawings (svg_cache)';

  @override
  String get settingsSvgRootHint =>
      'Local part drawings for offline mode. When empty, you choose the folder the first time.';

  @override
  String get settingsSvgSource => 'Part drawing source';

  @override
  String get settingsSvgOnline => 'Online List';

  @override
  String get settingsSvgOffline => 'Offline folder';

  @override
  String get settingsSvgListHint =>
      'Use your organization\'s SharePoint Template Shapes List as the master. Enter the site URL and List ID, then sync to cache drawings on this PC. Do not use a personal OneDrive site.';

  @override
  String get settingsSvgListSite => 'List site URL';

  @override
  String get settingsSvgListSiteHint =>
      'Example: https://contoso.sharepoint.com/sites/team (organization site; sync needs a value)';

  @override
  String get settingsSvgListId => 'List ID (GUID)';

  @override
  String get settingsSvgListIdHint =>
      'The List GUID from SharePoint list settings. Sync needs a value.';

  @override
  String get settingsSvgClientId => 'App ID (client ID)';

  @override
  String get settingsSvgClientIdHint =>
      'Application ID from your Entra app registration. Redirect URI http://localhost, SharePoint delegated permission AllSites.Read.';

  @override
  String get settingsSvgClientIdRequired =>
      'Enter your organization\'s Entra app ID. The shared PnP app 31359c7f-… was removed by Microsoft and cannot be used.';

  @override
  String get settingsSvgAuthMode => 'Connection';

  @override
  String get settingsSvgAuthWebLogin => 'WebLogin';

  @override
  String get settingsSvgAuthWebLoginHint =>
      'Sign in with Microsoft in the login window. Administrator approval is not required.';

  @override
  String get settingsSvgAuthInteractive => 'Interactive';

  @override
  String get settingsSvgAuthInteractiveHint =>
      'Connect with your organization\'s Entra app ID. Administrator approval may be required.';

  @override
  String get settingsSvgUseWebLogin =>
      'The app registration cannot connect. Switch the connection to WebLogin and update the list again.';

  @override
  String get settingsSvgPnpMissing =>
      'PnP.PowerShell is not installed. This app will not install it for you.';

  @override
  String get settingsSvgPnpWebLoginUnavailable =>
      'The installed PnP.PowerShell cannot use WebLogin. This app will not update it for you.';

  @override
  String get settingsSvgListRequired =>
      'Enter both the List site URL and the List ID.';

  @override
  String get settingsSvgCache => 'Sync cache folder';

  @override
  String get settingsSvgCacheHint =>
      'Where synced part drawings are stored. When empty, the app data svg_cache folder is used. The line below is the current default path.';

  @override
  String get settingsSvgSync => 'Update list';

  @override
  String get settingsSvgSyncing =>
      'Downloading drawings. This can take several minutes. Keep this window open.';

  @override
  String settingsSvgSyncProgressPrepare(int percent, int done, int total) {
    return 'Checking the drawing list… $percent% ($done / $total)';
  }

  @override
  String settingsSvgSyncProgressDownload(int percent, int done, int total) {
    return 'Downloading drawings… $percent% ($done / $total). Keep this window open.';
  }

  @override
  String get settingsSvgSyncDone => 'List cache updated';

  @override
  String get settingsSvgSyncFailed => 'Could not update the list cache';

  @override
  String get settingsSvgChecking =>
      'Checking for differences. If a sign-in window opens, sign in to Microsoft as usual.';

  @override
  String get settingsSvgSignInFailed =>
      'Microsoft sign-in did not finish. Sign in in the browser that opened, then update the list again.';

  @override
  String get settingsSvgUpdateTitle => 'Update list cache';

  @override
  String get settingsSvgUpdateBody =>
      'The SharePoint list and local cache differ as follows. Update the cache?';

  @override
  String get settingsSvgUpdateNone => 'The list and cache are already in sync.';

  @override
  String get settingsSvgUpdateConfirm => 'Update cache';

  @override
  String settingsSvgAdded(int count) {
    return 'Added ($count)';
  }

  @override
  String settingsSvgChanged(int count) {
    return 'Changed ($count)';
  }

  @override
  String settingsSvgRemoved(int count) {
    return 'Removed ($count)';
  }

  @override
  String get settingsSvgUpdateBadge => 'List updates available';

  @override
  String settingsSvgMoreItems(int count) {
    return '$count more';
  }

  @override
  String get settingsLayoutColors => 'Layout colors';

  @override
  String get settingsLayoutColorsHint =>
      'Pick a swatch or open the color map. Use \"Use default\" to reset.';

  @override
  String get settingsDimColor => 'Dimension lines';

  @override
  String get settingsAxisColor => 'Axis / camera labels';

  @override
  String get settingsLightLabelColor => 'Light labels';

  @override
  String get settingsColorInvalid => 'Colors must look like #RRGGBB';

  @override
  String get settingsColorMap => 'Color map';

  @override
  String get settingsColorMapTitle => 'Pick a color';

  @override
  String get pptxFileFilter => 'PowerPoint (*.pptx)|*.pptx';

  @override
  String get layoutButton => 'Camera layout';

  @override
  String get layoutTitle => 'Camera layout';

  @override
  String get layoutStages => 'Stages';

  @override
  String get layoutPattern => 'Arrangement';

  @override
  String get layoutSpacing => 'Spacing mm';

  @override
  String get layoutSpacingHint => 'Empty means automatic (widest part + 20)';

  @override
  String get layoutAngles => 'Angles (empty means the default)';

  @override
  String get layoutViewFront => 'Front view (side)';

  @override
  String get layoutViewTop => 'Top view';

  @override
  String get layoutViewRear => 'Rear view';

  @override
  String get layoutShowLwd => 'Show LWD';

  @override
  String get layoutShowWd => 'Show WD';

  @override
  String get layoutWorkWidth => 'Work width mm';

  @override
  String get layoutCameras => 'Cameras';

  @override
  String get layoutLights => 'Lights';

  @override
  String get layoutId => 'ID';

  @override
  String get layoutCameraModel => 'Camera';

  @override
  String get layoutLensModel => 'Lens';

  @override
  String get layoutTilt => 'Angle°';

  @override
  String get layoutWd => 'WD mm';

  @override
  String get layoutOffsetX => 'Position X mm';

  @override
  String get layoutOrientation => 'Mount';

  @override
  String get layoutOrientationNormal => 'Normal';

  @override
  String get layoutOrientationRot90 => '90°';

  @override
  String get layoutOrientationRot180 => '180°';

  @override
  String get layoutFlags => 'Notes';

  @override
  String get layoutLightModel => 'Model';

  @override
  String get layoutBase => 'Base';

  @override
  String get layoutKind => 'Kind';

  @override
  String get layoutLwd => 'LWD mm';

  @override
  String get layoutLightX => 'X mm';

  @override
  String get layoutLightY => 'Y mm';

  @override
  String get layoutLightSideAngle => 'Side angle°';

  @override
  String get layoutLightTopAngle => 'Top θ°';

  @override
  String get layoutLightXyOrigin => 'XY origin for all lights';

  @override
  String get layoutLightXyWork => 'Work center';

  @override
  String get layoutLightXyCamera => 'Camera (WD point)';

  @override
  String get layoutKindFront => 'Front';

  @override
  String get layoutKindBacklight => 'Backlight';

  @override
  String get layoutReset => 'Restore defaults';

  @override
  String get layoutWrite => 'Write to slides';

  @override
  String get layoutPreview => 'Preview';

  @override
  String get layoutNotes => 'Notes';

  @override
  String get layoutWriting => 'Writing the slides';

  @override
  String get layoutLoading => 'Reading the layout from the equipment list';

  @override
  String get layoutPreviewing => 'Updating the preview';

  @override
  String get layoutSpecFailed =>
      'Could not build a layout from the equipment list';

  @override
  String get layoutReload => 'Reload';

  @override
  String get layoutPreviewFailed => 'Could not update the preview';

  @override
  String get layoutWriteFailed => 'Could not write the slides';

  @override
  String get layoutSvgTitle => 'Part drawing folder';

  @override
  String get layoutSvgBody =>
      'Camera layout reads part drawings (svg_cache). Choose the folder.';

  @override
  String get layoutSvgMissing => 'The part drawing folder is not set';

  @override
  String get layoutNoStages => 'There is no stage with a camera';

  @override
  String get layoutNoPreview => 'No preview yet';

  @override
  String get layoutAutoHint => 'Empty means automatic';

  @override
  String get layoutSectionPlacement => 'Placement';

  @override
  String get layoutSectionLightPlace => 'Light position';

  @override
  String get layoutSectionDisplay => 'Display';

  @override
  String get layoutGroupPosition => 'Position';

  @override
  String get layoutGroupMount => 'Mount';

  @override
  String get layoutGroupSide => 'Side view';

  @override
  String get layoutGroupTop => 'Top view';

  @override
  String get layoutZoomIn => 'Zoom in';

  @override
  String get layoutZoomOut => 'Zoom out';

  @override
  String get layoutZoomFit => 'Fit to view';

  @override
  String get unsavedEditsTitle => 'You have unsaved changes';

  @override
  String get discardAndContinue => 'Discard changes';

  @override
  String get deleteAction => 'Delete';

  @override
  String get deletePageTitle => 'Delete page';

  @override
  String deletePageBody(int page) {
    return 'Delete page $page. You can undo this.';
  }

  @override
  String get slideMenuMoveUp => 'Move up';

  @override
  String get slideMenuMoveDown => 'Move down';

  @override
  String get slideMenuDuplicate => 'Duplicate';

  @override
  String get slideMenuAddEmptyAfter => 'Add empty page after';

  @override
  String get slideMenuAddSectionAfter => 'Add section page after';

  @override
  String get slideMenuActions => 'Page actions';

  @override
  String get slideKindManual => 'Manual';

  @override
  String get slideKindSection => 'Section';

  @override
  String get inspectorScopeThisSlide => 'This slide';

  @override
  String get inspectorScopeAllSlides => 'All slides of this layout';

  @override
  String get inspectorHeadingLocked => 'Heading fixed on this slide';

  @override
  String get inspectorZoomLocked => 'Zoom region adjusted on this slide';

  @override
  String get inspectorMatchSlide1 => 'Match slide 1';

  @override
  String get inspectorBackToAuto => 'Back to auto';

  @override
  String get inspectorLockedTooltip =>
      'Edited by hand. Follows its image on re-expand and is not rewritten by templates.';

  @override
  String inspectorHelpAllSlides(String token) {
    return 'Title and finding are saved as templates for every page of this layout. Variables such as $token work. Pages you fixed by hand keep their text. Headings, zoom regions and frame sizes apply to every page.';
  }

  @override
  String get inspectorHelpShared =>
      'Shared by all slides: frame roles, caption position and height, text size and color, added text position.';

  @override
  String inspectorAllBanner(int count) {
    return 'This layout applies to $count pages';
  }

  @override
  String inspectorLockedPages(int count) {
    return 'Manually locked pages: $count (skipped by template updates)';
  }

  @override
  String get labelAllPages => '(all pages)';

  @override
  String timelineIssueCount(int count) {
    return '$count export issues';
  }

  @override
  String timelineIssueSummary(int count) {
    return '$count export issues';
  }

  @override
  String timelineIssueItem(int page, String elementId) {
    return 'P. $page · $elementId';
  }

  @override
  String get zoomRegionsHint =>
      'Drag a region to move it, or its lower-right corner to resize. \"All pages\" copies that page\'s region to every page.';

  @override
  String get zoomRegionsTitle => 'Zoom regions';

  @override
  String get zoomRegionsEmpty => 'No page has a zoom region.';

  @override
  String get zoomBadgeStale => 'Stale';

  @override
  String get zoomBadgeCustom => 'Custom';

  @override
  String get zoomApplyAllPages => 'All pages';

  @override
  String get placeInSelectedFrame => 'Place in selected frame';

  @override
  String get numberRequired => 'Enter a number';

  @override
  String get coverPreviewHeading => 'Evaluation report';

  @override
  String get coverPreviewEmptyResult => '(empty)';

  @override
  String get coverPreviewEmptyOpinion => '(finding empty)';

  @override
  String reexpandKeepConfirm(int count) {
    return 'Keep the current $count pages and append pages for unassigned images.';
  }

  @override
  String get reexpandRebuildAll => 'Rebuild all…';

  @override
  String get exportWithWarnings => 'Export with warnings';

  @override
  String get saveAsEllipsis => 'Save as…';

  @override
  String get updateThisFile => 'Update this file';

  @override
  String get kindTitle => 'Title';

  @override
  String get kindFinding => 'Finding';

  @override
  String get kindHeading => 'Heading';

  @override
  String get kindZoomRegion => 'Zoom region';

  @override
  String get kindPageLayout => 'Page layout';

  @override
  String reexpandKeepSummary(int count, String added, String total) {
    return 'Keeping $count page(s).\nNew pages: $added\nFinal pages: $total';
  }

  @override
  String reexpandResetSummary(String pages, String deleted, String total) {
    return 'Changed pages: $pages\nRemoved from end: $deleted\nFinal pages: $total';
  }

  @override
  String get reexpandNone => 'none';

  @override
  String reexpandRetitlePages(int count) {
    return 'Pages with auto text rewritten: $count';
  }

  @override
  String reexpandManualPages(int count) {
    return 'Manual / section pages: $count (kept as they are)';
  }

  @override
  String get reexpandDisplacedHeading =>
      'Moved to the end (their preceding page is gone)';

  @override
  String get reexpandMovedHeading => 'Pages moving with their edits';

  @override
  String reexpandMovedItem(String from, String to) {
    return '  P. $from -> P. $to';
  }

  @override
  String get reexpandResetManual =>
      'Also reset manual edits (back to templates and slide 1)';

  @override
  String get reexpandAllKept => 'All manual edits are kept.';

  @override
  String reexpandLostCount(int count) {
    return '$count manual edit(s) will be lost';
  }

  @override
  String get equipmentUnchanged => 'Equipment list is unchanged.';

  @override
  String get noneLabel => 'None';

  @override
  String get verdictLabel => 'Verdict';

  @override
  String get verdictHold => 'Hold';

  @override
  String get noticeDetails => 'Details';

  @override
  String get noticeCopy => 'Copy';

  @override
  String get noticeDismiss => 'Dismiss';

  @override
  String get errorGeneric => 'Something went wrong. Check the details.';

  @override
  String get expandNeedsImages =>
      'Import images from Image sources on the left to expand';

  @override
  String get expandNeedsProject => 'No project is open';

  @override
  String get expandNoneIncluded => 'Check the images you want to use';

  @override
  String get layoutWriteNeedsPreview =>
      'Wait until the preview finishes updating';

  @override
  String get layoutWriteInvalid => 'Fix the fields with invalid numbers';

  @override
  String get layoutWriteNoPreview =>
      'No preview yet. Change a value or press Reload';

  @override
  String get layoutNextNeedsWrite => 'Write to the slide first';

  @override
  String get assignNeedsSelection =>
      'Select an image on the left and a frame on the right first';

  @override
  String get unsavedChanges => 'Unsaved changes';

  @override
  String get saveTooltip => 'Save (Ctrl+S)';

  @override
  String get currentDisplayPrefix => 'Current slide display: ';

  @override
  String get startOpenExisting => 'Open an existing case folder…';

  @override
  String get startCreateElsewhere => 'Create in another folder…';

  @override
  String get startNotACaseFolder =>
      'No evaluation report was found in the folder you chose';

  @override
  String get startRecentTitle => 'Recent cases';

  @override
  String get startRecentMissing => 'Not found';

  @override
  String get startRecentRemove => 'Remove from list';

  @override
  String get startRecentOpen => 'Recent cases…';

  @override
  String documentsWriteTarget(String file) {
    return 'Write target: $file';
  }

  @override
  String documentsEquipmentTarget(String file) {
    return 'Equipment list: $file';
  }

  @override
  String get coverDateHint => 'Example: 2026/12/14';

  @override
  String get layoutWriteAndNext => 'Write and continue';

  @override
  String busyElapsed(int seconds) {
    return 'Elapsed ${seconds}s';
  }

  @override
  String get busySlowHint =>
      'Large or many images can take several minutes. Please wait.';

  @override
  String get busyNearTimeout => 'The wait limit (3 minutes) is almost reached';

  @override
  String get textDeletedUndoHint => 'Text deleted. Use Undo to restore it';

  @override
  String get canvasZoomOut => 'Zoom out (Ctrl+-)';

  @override
  String get canvasZoomIn => 'Zoom in (Ctrl++)';

  @override
  String get canvasZoomFit => 'Fit to view (Ctrl+0)';
}
