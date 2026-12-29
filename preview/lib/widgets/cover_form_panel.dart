import 'package:flutter/material.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/cover_form_dialog.dart';
import 'package:smart_report_preview/widgets/notice_banner.dart';

/// 表紙入力と、入力内容の見た目プレビュー。
class CoverFormPanel extends StatefulWidget {
  const CoverFormPanel({
    super.key,
    required this.request,
    required this.reportName,
    this.onChanged,
    this.initial = const {},
  });

  final Map<String, String> initial;
  final EvaluationRequest request;
  final String reportName;
  final ValueChanged<CoverFormValues>? onChanged;

  @override
  State<CoverFormPanel> createState() => CoverFormPanelState();
}

class CoverFormPanelState extends State<CoverFormPanel> {
  late final TextEditingController _account = TextEditingController(
    text: widget.request.accountName,
  );
  late final TextEditingController _contact = TextEditingController(
    text: widget.request.contactWithHonorific,
  );
  late final TextEditingController _project = TextEditingController(
    text: widget.request.projectName,
  );
  late final TextEditingController _edition = TextEditingController(
    text: editionFromReportName(widget.reportName),
  );
  late final TextEditingController _created = TextEditingController(
    text: formatCoverDate(DateTime.now()),
  );
  late final TextEditingController _updated = TextEditingController(
    text: formatCoverDate(DateTime.now()),
  );
  late final TextEditingController _product = TextEditingController(
    text: widget.request.itemName,
  );
  late final TextEditingController _size = TextEditingController(
    text: widget.request.workSize,
  );
  late final TextEditingController _inspection = TextEditingController(
    text: widget.request.inspection,
  );
  late final TextEditingController _result = TextEditingController();
  late final TextEditingController _opinion = TextEditingController();
  String? _error;
  late final _requiredFields = {
    _account: FocusNode(),
    _contact: FocusNode(),
    _project: FocusNode(),
  };

  @override
  void initState() {
    super.initState();
    final fields = {
      'account': _account, 'contact': _contact, 'project': _project,
      'createdOn': _created, 'updatedOn': _updated, 'productName': _product,
      'productSize': _size, 'inspection': _inspection, 'result': _result,
      'opinion': _opinion,
    };
    for (final entry in widget.initial.entries) {
      fields[entry.key]?.text = entry.value;
    }
    for (final c in _controllers) {
      c.addListener(_emit);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _emit());
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.removeListener(_emit);
      c.dispose();
    }
    for (final node in _requiredFields.values) {
      node.dispose();
    }
    super.dispose();
  }

  List<TextEditingController> get _controllers => [
    _account,
    _contact,
    _project,
    _edition,
    _created,
    _updated,
    _product,
    _size,
    _inspection,
    _result,
    _opinion,
  ];

  CoverFormValues get values => CoverFormValues(
    account: _account.text.trim(),
    contact: _contact.text.trim(),
    project: _project.text.trim(),
    edition: _edition.text.trim(),
    createdOn: _created.text.trim(),
    updatedOn: _updated.text.trim(),
    productName: _product.text.trim(),
    productSize: _size.text.trim(),
    inspection: _inspection.text.trim(),
    result: _result.text.trim(),
    opinion: _opinion.text.trim(),
  );

  void _emit() {
    widget.onChanged?.call(values);
    if (mounted) setState(() {});
  }

  /// 必須が足りなければ false。エラー文言を出す。
  bool validate() {
    for (final field in _requiredFields.entries) {
      if (field.key.text.trim().isEmpty) {
        setState(() => _error = AppLocalizations.of(context).coverRequired);
        field.value.requestFocus();
        return false;
      }
    }
    setState(() => _error = null);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final current = values;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 5,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.coverBody),
                const SizedBox(height: 12),
                Text(
                  l10n.coverSectionCover,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                _field(_account, l10n.coverAccount, const Key('cover-account')),
                _field(_contact, l10n.coverContact, const Key('cover-contact')),
                _field(_project, l10n.coverProject, const Key('cover-project')),
                _field(_edition, l10n.coverEdition, const Key('cover-edition')),
                _field(
                  _created,
                  l10n.coverCreated,
                  const Key('cover-created'),
                  datePickKey: const Key('cover-created-pick'),
                  dateHint: l10n.coverDateHint,
                ),
                _field(
                  _updated,
                  l10n.coverUpdated,
                  const Key('cover-updated'),
                  datePickKey: const Key('cover-updated-pick'),
                  dateHint: l10n.coverDateHint,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.coverSectionWork,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                _field(_product, l10n.coverProduct, const Key('cover-product')),
                _field(_size, l10n.coverSize, const Key('cover-size')),
                _field(
                  _inspection,
                  l10n.coverInspection,
                  const Key('cover-inspection'),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.coverSectionResult,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                _field(_result, l10n.coverResult, const Key('cover-result')),
                _field(
                  _opinion,
                  l10n.coverOpinion,
                  const Key('cover-opinion'),
                  lines: 8,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  NoticeBanner(
                    kind: NoticeKind.error,
                    message: _error!,
                    messageKey: const Key('cover-error'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 4,
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.coverPreviewTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Expanded(child: _CoverSlidePreview(values: current, l10n: l10n)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    Key key, {
    int lines = 1,
    Key? datePickKey,
    String? dateHint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: key,
        controller: controller,
        focusNode: _requiredFields[controller],
        minLines: lines,
        maxLines: lines,
        textAlign: TextAlign.left,
        keyboardType: lines == 1
            ? TextInputType.text
            : TextInputType.multiline,
        decoration: InputDecoration(
          labelText: label,
          hintText: datePickKey != null ? dateHint : null,
          errorText: _requiredFields.containsKey(controller) && controller.text.trim().isEmpty ? _error : null,
          alignLabelWithHint: lines > 1,
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: datePickKey == null
              ? null
              : IconButton(
                  key: datePickKey,
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  onPressed: () => _pickDate(controller),
                ),
        ),
      ),
    );
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final match = RegExp(r'^(\d{4})/(\d{1,2})/(\d{1,2})$').firstMatch(
      controller.text.trim(),
    );
    final initial = match == null
        ? DateTime.now()
        : DateTime(
            int.parse(match.group(1)!),
            int.parse(match.group(2)!),
            int.parse(match.group(3)!),
          );
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    controller.text = formatCoverDate(picked);
  }
}

class _CoverSlidePreview extends StatelessWidget {
  const _CoverSlidePreview({required this.values, required this.l10n});

  final CoverFormValues values;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    // 表紙イメージは実スライドではない。ダーク時だけ面と文字を画面に合わせる。
    final surface = dark ? scheme.surfaceContainerLow : AppTheme.slideSurface;
    final ink = dark ? scheme.onSurface : AppTheme.slideInk;
    final rule = dark ? scheme.outlineVariant : const Color(0xFFD0D7E2);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: ink),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.coverPreviewHeading,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _line(l10n.coverAccount, values.account, ink),
                  _line(l10n.coverContact, values.contact, ink),
                  _line(l10n.coverProject, values.project, ink),
                  _line(l10n.coverEdition, values.edition, ink),
                  _line(l10n.coverCreated, values.createdOn, ink),
                  _line(l10n.coverUpdated, values.updatedOn, ink),
                  Divider(height: 18, color: rule),
                  _line(l10n.coverProduct, values.productName, ink),
                  _line(l10n.coverSize, values.productSize, ink),
                  _line(l10n.coverInspection, values.inspection, ink),
                  const SizedBox(height: 14),
                  Text(
                    l10n.coverSectionResult,
                    style: theme.textTheme.labelLarge?.copyWith(color: ink),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    values.result.isEmpty
                        ? l10n.coverPreviewEmptyResult
                        : values.result,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    values.opinion.isEmpty
                        ? l10n.coverPreviewEmptyOpinion
                        : '${l10n.coverOpinion}：${values.opinion}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(String label, String value, Color ink) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text(
        '$label：${value.isEmpty ? '　' : value}',
        style: TextStyle(
          fontSize: 12,
          height: 1.25,
          color: ink,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
