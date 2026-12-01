import 'package:flutter/material.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

/// 表紙と評価結果へ書き込む内容。
class CoverFormValues {
  const CoverFormValues({
    required this.account,
    required this.contact,
    required this.project,
    required this.edition,
    required this.createdOn,
    required this.updatedOn,
    required this.productName,
    required this.productSize,
    required this.inspection,
    required this.result,
    required this.opinion,
  });

  final String account;
  final String contact;
  final String project;
  final String edition;
  final String createdOn;
  final String updatedOn;
  final String productName;
  final String productSize;
  final String inspection;
  final String result;
  final String opinion;

  Map<String, String> toJson() => {
    'account': account,
    'contact': contact,
    'project': project,
    'edition': edition,
    'createdOn': createdOn,
    'updatedOn': updatedOn,
    'productName': productName,
    'productSize': productSize,
    'inspection': inspection,
    'result': result,
    'opinion': opinion,
  };
}

/// 依頼書の内容を確認してから書き込む。キャンセルなら null。
Future<CoverFormValues?> showCoverFormDialog(
  BuildContext context, {
  required EvaluationRequest request,
  required String reportName,
}) {
  return showDialog<CoverFormValues>(
    context: context,
    builder: (dialogContext) => _CoverFormDialog(
      request: request,
      reportName: reportName,
    ),
  );
}

class _CoverFormDialog extends StatefulWidget {
  const _CoverFormDialog({required this.request, required this.reportName});

  final EvaluationRequest request;
  final String reportName;

  @override
  State<_CoverFormDialog> createState() => _CoverFormDialogState();
}

class _CoverFormDialogState extends State<_CoverFormDialog> {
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

  @override
  void dispose() {
    _account.dispose();
    _contact.dispose();
    _project.dispose();
    _edition.dispose();
    _created.dispose();
    _updated.dispose();
    _product.dispose();
    _size.dispose();
    _inspection.dispose();
    _result.dispose();
    _opinion.dispose();
    super.dispose();
  }

  void _submit() {
    final account = _account.text.trim();
    final contact = _contact.text.trim();
    final project = _project.text.trim();
    if (account.isEmpty || contact.isEmpty || project.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).coverRequired);
      return;
    }
    Navigator.of(context).pop(
      CoverFormValues(
        account: account,
        contact: contact,
        project: project,
        edition: _edition.text.trim(),
        createdOn: _created.text.trim(),
        updatedOn: _updated.text.trim(),
        productName: _product.text.trim(),
        productSize: _size.text.trim(),
        inspection: _inspection.text.trim(),
        result: _result.text.trim(),
        opinion: _opinion.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.coverTitle),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.coverBody),
              const SizedBox(height: 16),
              Text(
                l10n.coverSectionCover,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              _field(_account, l10n.coverAccount, const Key('cover-account')),
              _field(_contact, l10n.coverContact, const Key('cover-contact')),
              _field(_project, l10n.coverProject, const Key('cover-project')),
              _field(_edition, l10n.coverEdition, const Key('cover-edition')),
              _field(_created, l10n.coverCreated, const Key('cover-created')),
              _field(_updated, l10n.coverUpdated, const Key('cover-updated')),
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
                Text(
                  _error!,
                  key: const Key('cover-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('cover-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('cover-write'),
          onPressed: _submit,
          child: Text(l10n.coverWrite),
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    Key key, {
    int lines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: key,
        controller: controller,
        minLines: lines,
        maxLines: lines,
        textAlign: TextAlign.left,
        keyboardType: lines == 1
            ? TextInputType.text
            : TextInputType.multiline,
        decoration: InputDecoration(
          labelText: label,
          alignLabelWithHint: lines > 1,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}
